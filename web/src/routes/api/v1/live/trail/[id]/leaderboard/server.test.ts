import { afterEach, describe, expect, it, vi } from "vitest";
import { GET } from "./+server";

function mockEvent(query = "", id = "trail1234567890", actorId?: string) {
	const url = new URL(`http://localhost/api/v1/live/trail/${id}/leaderboard${query}`);
	return {
		params: { id },
		url,
		request: new Request(url.toString(), { method: "GET" }),
		locals: actorId ? { user: { actor: actorId } } : {},
	} as never;
}

describe("GET /api/v1/live/trail/[id]/leaderboard", () => {
	afterEach(() => vi.restoreAllMocks());

	it("returns 400 when trail id is empty", async () => {
		const res = await GET(mockEvent("", "   "));
		expect(res.status).toBe(400);
		expect(await res.json()).toEqual({ message: "invalid_trail_id" });
	});

	it("forwards validated period and limit plus actor header to PocketBase /live/trail/{id}/leaderboard", async () => {
		let capturedUrl = "";
		let capturedActorId: string | null = null;
		vi.stubGlobal(
			"fetch",
			vi.fn(async (url: RequestInfo | URL, init?: RequestInit) => {
				capturedUrl = String(url);
				capturedActorId = new Headers(init?.headers).get("x-actor-id");
				return Response.json({ entries: [], me: null, total: 0 });
			}) as typeof fetch,
		);

		const res = await GET(mockEvent("?period=friends&limit=25", "trail1234567890", "actor1234567890"));
		expect(res.status).toBe(200);

		const parsed = new URL(capturedUrl);
		expect(parsed.pathname).toBe("/live/trail/trail1234567890/leaderboard");
		expect(parsed.searchParams.get("period")).toBe("friends");
		expect(parsed.searchParams.get("limit")).toBe("25");
		expect(capturedActorId).toBe("actor1234567890");
	});

	it("forwards the signed-in user's auth token so me/friends resolve upstream", async () => {
		let capturedAuth: string | null = null;
		vi.stubGlobal(
			"fetch",
			vi.fn(async (_url: RequestInfo | URL, init?: RequestInit) => {
				capturedAuth = new Headers(init?.headers).get("authorization");
				return Response.json({ entries: [], me: null, total: 0 });
			}) as typeof fetch,
		);
		const event = mockEvent("?period=friends", "trail1234567890", "actor1234567890") as unknown as {
			locals: Record<string, unknown>;
		};
		event.locals.pb = { authStore: { token: "pb-token-abc" } };
		await GET(event as never);
		expect(capturedAuth).toBe("Bearer pb-token-abc");
	});

	it("accepts month and all periods and drops invalid period or out-of-range limit", async () => {
		const urls: URL[] = [];
		vi.stubGlobal(
			"fetch",
			vi.fn(async (url: RequestInfo | URL) => {
				urls.push(new URL(String(url)));
				return Response.json({ entries: [], me: null, total: 0 });
			}) as typeof fetch,
		);

		expect((await GET(mockEvent("?period=month&limit=1"))).status).toBe(200);
		expect((await GET(mockEvent("?period=all&limit=50"))).status).toBe(200);
		expect((await GET(mockEvent("?period=year&limit=51"))).status).toBe(200);
		expect((await GET(mockEvent("?period=bad&limit=0"))).status).toBe(200);
		expect((await GET(mockEvent("?limit=12.5"))).status).toBe(200);

		expect(urls[0].searchParams.get("period")).toBe("month");
		expect(urls[0].searchParams.get("limit")).toBe("1");
		expect(urls[1].searchParams.get("period")).toBe("all");
		expect(urls[1].searchParams.get("limit")).toBe("50");
		expect(urls[2].searchParams.has("period")).toBe(false);
		expect(urls[2].searchParams.has("limit")).toBe(false);
		expect(urls[3].searchParams.has("period")).toBe(false);
		expect(urls[3].searchParams.has("limit")).toBe(false);
		expect(urls[4].searchParams.has("limit")).toBe(false);
	});
});
