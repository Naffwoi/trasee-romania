import type { RequestEvent } from "@sveltejs/kit";
import { describe, expect, it, vi } from "vitest";
import { GET as getGooglePhotos } from "./+server.ts";
import { GET as getGooglePhotoMedia } from "./media/+server.ts";

type FetchMock = ReturnType<typeof vi.fn<typeof fetch>>;

function mockFetch(impl?: (...args: Parameters<typeof fetch>) => Promise<Response>): FetchMock {
	return vi.fn<typeof fetch>(impl);
}

function makeEvent(
	options: {
		id?: string;
		url?: string;
		fetch?: FetchMock;
		baseURL?: string;
	} = {},
) {
	const rawUrl = options.url ?? "http://localhost/api/v1/trails/trail-1/google-photos";
	const url = new URL(rawUrl);
	const request = new Request(url, { method: "GET" });
	const fetchMock = options.fetch ?? mockFetch();
	return {
		event: {
			params: { id: options.id ?? "" },
			url,
			request,
			locals: {
				pb: {
					baseURL: options.baseURL ?? "http://pb.internal/",
					authStore: { token: "" },
				},
			},
			fetch: fetchMock,
		} as unknown as RequestEvent,
		fetchMock,
	};
}

describe("GET /api/v1/trails/[id]/google-photos", () => {
	it("returns 400 missing_trail_id on empty or whitespace params.id without calling backend", async () => {
		for (const badId of ["", "   ", "\t\n"]) {
			const fetchMock = mockFetch();
			const { event } = makeEvent({ id: badId, fetch: fetchMock });

			const res = await getGooglePhotos(event);

			expect(res.status).toBe(400);
			expect(await res.json()).toEqual({ message: "missing_trail_id" });
			expect(fetchMock).not.toHaveBeenCalled();
		}
	});

	it("proxies /api/v1/trails/<encodedId>/google-photos with Cache-Control: no-store", async () => {
		const payload = {
			configured: true,
			placeId: "ChIJ12345",
			displayName: "Via Ferrata Astragalus",
			rating: 4.8,
			userRatingCount: 142,
			photos: [
				{
					name: "places/ChIJ12345/photos/abc",
					widthPx: 1200,
					heightPx: 900,
					authorName: "Ana Pop",
					proxyUrl:
						"/api/v1/trails/trail%2F42/google-photos/media?name=places%2FChIJ12345%2Fphotos%2Fabc&maxWidthPx=1200",
				},
			],
		};
		const fetchMock = mockFetch(async () => Response.json(payload, { status: 200 }));
		const { event } = makeEvent({
			id: "  trail/42  ",
			url: "http://localhost/api/v1/trails/trail%2F42/google-photos",
			fetch: fetchMock,
		});

		const res = await getGooglePhotos(event);

		expect(res.status).toBe(200);
		expect(res.headers.get("Cache-Control")).toBe("no-store");
		expect(await res.json()).toEqual(payload);
		expect(fetchMock).toHaveBeenCalledOnce();

		const [calledUrl, init] = fetchMock.mock.calls[0];
		expect(calledUrl).toBe("http://pb.internal/api/v1/trails/trail%2F42/google-photos");
		expect(init?.method).toBe("GET");
		const headers = new Headers(init?.headers);
		expect(headers.get("Accept")).toBe("application/json");
	});

	it("maps backend JSON errors and network failures cleanly", async () => {
		const fetch503 = mockFetch(async () =>
			Response.json({ message: "google_places_unconfigured" }, { status: 503 }),
		);
		const res503 = await getGooglePhotos(makeEvent({ id: "tr_1", fetch: fetch503 }).event);
		expect(res503.status).toBe(503);
		expect(res503.headers.get("Cache-Control")).toBe("no-store");
		expect(await res503.json()).toEqual({ message: "google_places_unconfigured" });

		const fetchDown = mockFetch(async () => {
			throw new Error("ECONNREFUSED");
		});
		const resDown = await getGooglePhotos(makeEvent({ id: "tr_1", fetch: fetchDown }).event);
		expect(resDown.status).toBe(503);
		expect(await resDown.json()).toEqual({ message: "backend_unavailable" });
	});
});

describe("GET /api/v1/trails/[id]/google-photos/media", () => {
	it("returns 400 missing_trail_id on empty or whitespace params.id without calling backend", async () => {
		for (const badId of ["", "   "]) {
			const fetchMock = mockFetch();
			const { event } = makeEvent({
				id: badId,
				url: "http://localhost/api/v1/trails//google-photos/media?name=places/p1/photos/ph1&maxWidthPx=800",
				fetch: fetchMock,
			});

			const res = await getGooglePhotoMedia(event);

			expect(res.status).toBe(400);
			expect(await res.json()).toEqual({ message: "missing_trail_id" });
			expect(fetchMock).not.toHaveBeenCalled();
		}
	});

	it("forwards name and maxWidthPx and preserves 302 Location redirect with Cache-Control: no-store without downloading bytes", async () => {
		const upstreamLocation = "https://lh3.googleusercontent.com/places/signed-photo-url=w1200";
		const upstreamResponse = new Response("should-not-be-read", {
			status: 302,
			headers: { Location: upstreamLocation },
		});
		const textSpy = vi.spyOn(upstreamResponse, "text");
		const arrayBufferSpy = vi.spyOn(upstreamResponse, "arrayBuffer");
		const fetchMock = mockFetch(async () => upstreamResponse);

		const { event } = makeEvent({
			id: "trail/99",
			url: "http://localhost/api/v1/trails/trail%2F99/google-photos/media?name=places%2FChIJ123%2Fphotos%2Fabc&maxWidthPx=1200",
			fetch: fetchMock,
		});

		const res = await getGooglePhotoMedia(event);

		expect(res.status).toBe(302);
		expect(res.headers.get("Location")).toBe(upstreamLocation);
		expect(res.headers.get("Cache-Control")).toBe("no-store");
		expect(res.body).toBeNull();
		expect(textSpy).not.toHaveBeenCalled();
		expect(arrayBufferSpy).not.toHaveBeenCalled();
		expect(fetchMock).toHaveBeenCalledOnce();

		const [calledUrl, init] = fetchMock.mock.calls[0];
		const forwarded = new URL(String(calledUrl));
		expect(`${forwarded.origin}${forwarded.pathname}`).toBe(
			"http://pb.internal/api/v1/trails/trail%2F99/google-photos/media",
		);
		expect(forwarded.searchParams.get("name")).toBe("places/ChIJ123/photos/abc");
		expect(forwarded.searchParams.get("maxWidthPx")).toBe("1200");
		expect(init?.method).toBe("GET");
		expect(init?.redirect).toBe("manual");
	});

	it("maps backend 400 and 503 JSON errors cleanly with Cache-Control: no-store", async () => {
		const fetch400 = mockFetch(async () =>
			Response.json({ message: "invalid_photo_name" }, { status: 400 }),
		);
		const res400 = await getGooglePhotoMedia(
			makeEvent({
				id: "tr_1",
				url: "http://localhost/api/v1/trails/tr_1/google-photos/media?name=bad",
				fetch: fetch400,
			}).event,
		);
		expect(res400.status).toBe(400);
		expect(res400.headers.get("Cache-Control")).toBe("no-store");
		expect(await res400.json()).toEqual({ message: "invalid_photo_name" });

		const fetch503 = mockFetch(async () =>
			Response.json({ message: "google_places_unavailable" }, { status: 503 }),
		);
		const res503 = await getGooglePhotoMedia(
			makeEvent({
				id: "tr_1",
				url: "http://localhost/api/v1/trails/tr_1/google-photos/media?name=places/p1/photos/ph1&maxWidthPx=800",
				fetch: fetch503,
			}).event,
		);
		expect(res503.status).toBe(503);
		expect(res503.headers.get("Cache-Control")).toBe("no-store");
		expect(await res503.json()).toEqual({ message: "google_places_unavailable" });

		const fetchDown = mockFetch(async () => {
			throw new Error("ECONNREFUSED");
		});
		const resDown = await getGooglePhotoMedia(
			makeEvent({
				id: "tr_1",
				url: "http://localhost/api/v1/trails/tr_1/google-photos/media?name=places/p1/photos/ph1",
				fetch: fetchDown,
			}).event,
		);
		expect(resDown.status).toBe(503);
		expect(await resDown.json()).toEqual({ message: "backend_unavailable" });
	});
});
