import type { RequestEvent } from "@sveltejs/kit";
import { describe, expect, it, vi } from "vitest";
import { GET } from "./+server.ts";

type FetchMock = ReturnType<typeof vi.fn<typeof fetch>>;

function mockFetch(impl?: (...args: Parameters<typeof fetch>) => Promise<Response>): FetchMock {
	return vi.fn<typeof fetch>(impl);
}

function makeEvent(
	options: {
		url?: string;
		pbToken?: string;
		authHeader?: string;
		fetch?: FetchMock;
	} = {},
) {
	const rawUrl = options.url ?? "http://localhost/api/v1/community/reels";
	const url = new URL(rawUrl);
	const headers: Record<string, string> = {};
	if (options.authHeader) {
		headers["Authorization"] = options.authHeader;
	}
	const request = new Request(url, {
		method: "GET",
		headers,
	});
	const fetchMock = options.fetch ?? mockFetch();
	return {
		event: {
			url,
			request,
			locals: {
				pb: {
					baseURL: "http://pb.internal",
					authStore: { token: options.pbToken ?? "" },
				},
			},
			fetch: fetchMock,
		} as unknown as RequestEvent,
		fetchMock,
	};
}

describe("GET /api/v1/community/reels", () => {
	it("forwards allowlisted params and strips arbitrary/unknown query params", async () => {
		const payload = { items: [], nextCursor: "", hasMore: false };
		const fetchMock = mockFetch(async () => Response.json(payload, { status: 200 }));
		const { event } = makeEvent({
			url: "http://localhost/api/v1/community/reels?tab=nearby&limit=18&cursor=abc123&lat=45.44&lon=25.46&radiusM=25000&foo=bar&debug=1&admin=true",
			fetch: fetchMock,
		});

		const res = await GET(event);

		expect(res.status).toBe(200);
		expect(await res.json()).toEqual(payload);
		expect(fetchMock).toHaveBeenCalledOnce();

		const [calledUrl, init] = fetchMock.mock.calls[0];
		const forwarded = new URL(String(calledUrl));
		expect(`${forwarded.origin}${forwarded.pathname}`).toBe("http://pb.internal/community/reels");
		expect(forwarded.searchParams.get("tab")).toBe("nearby");
		expect(forwarded.searchParams.get("limit")).toBe("18");
		expect(forwarded.searchParams.get("cursor")).toBe("abc123");
		expect(forwarded.searchParams.get("lat")).toBe("45.44");
		expect(forwarded.searchParams.get("lon")).toBe("25.46");
		expect(forwarded.searchParams.get("radiusM")).toBe("25000");
		expect(forwarded.searchParams.has("foo")).toBe(false);
		expect(forwarded.searchParams.has("debug")).toBe(false);
		expect(forwarded.searchParams.has("admin")).toBe(false);
		expect(init?.method).toBe("GET");
	});

	it("works anonymously without Authorization header", async () => {
		const fetchMock = mockFetch(async () =>
			Response.json({ items: [{ id: "log1:0" }], nextCursor: "", hasMore: false }, { status: 200 }),
		);
		const { event } = makeEvent({
			url: "http://localhost/api/v1/community/reels",
			fetch: fetchMock,
		});

		const res = await GET(event);

		expect(res.status).toBe(200);
		expect(await res.json()).toEqual({
			items: [{ id: "log1:0" }],
			nextCursor: "",
			hasMore: false,
		});
		const [calledUrl, init] = fetchMock.mock.calls[0];
		expect(calledUrl).toBe("http://pb.internal/community/reels");
		const headers = new Headers(init?.headers);
		expect(headers.get("Accept")).toBe("application/json");
		expect(headers.has("Authorization")).toBe(false);
	});

	it("forwards Bearer token from locals.pb.authStore.token when authenticated", async () => {
		const fetchMock = mockFetch(async () =>
			Response.json({ items: [], nextCursor: "", hasMore: false }, { status: 200 }),
		);
		const { event } = makeEvent({
			url: "http://localhost/api/v1/community/reels?tab=friends",
			pbToken: "pb-user-jwt-789",
			fetch: fetchMock,
		});

		const res = await GET(event);

		expect(res.status).toBe(200);
		const [calledUrl, init] = fetchMock.mock.calls[0];
		expect(calledUrl).toBe("http://pb.internal/community/reels?tab=friends");
		const headers = new Headers(init?.headers);
		expect(headers.get("Accept")).toBe("application/json");
		expect(headers.get("Authorization")).toBe("Bearer pb-user-jwt-789");
	});

	it("maps backend HTTP errors, non-JSON error bodies, and network failures cleanly", async () => {
		const fetch400 = mockFetch(async () =>
			Response.json({ code: "bad_request", message: "Invalid tab parameter" }, { status: 400 }),
		);
		const badReq = makeEvent({
			url: "http://localhost/api/v1/community/reels?tab=invalid",
			fetch: fetch400,
		});
		const res400 = await GET(badReq.event);
		expect(res400.status).toBe(400);
		expect(await res400.json()).toEqual({
			code: "bad_request",
			message: "Invalid tab parameter",
		});

		const fetch502 = mockFetch(async () => new Response("upstream bad gateway", { status: 502 }));
		const badGateway = makeEvent({ fetch: fetch502 });
		const res502 = await GET(badGateway.event);
		expect(res502.status).toBe(502);
		expect(await res502.json()).toEqual({ message: "upstream bad gateway" });

		const fetchDown = mockFetch(async () => {
			throw new Error("ECONNREFUSED");
		});
		const down = makeEvent({ fetch: fetchDown });
		const res503 = await GET(down.event);
		expect(res503.status).toBe(503);
		expect(await res503.json()).toEqual({ message: "backend_unavailable" });
	});
});
