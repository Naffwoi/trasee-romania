import type { RequestEvent } from "@sveltejs/kit";
import { afterEach, describe, expect, it, vi } from "vitest";
import { GET as getStartPhotos } from "./+server.ts";
import { POST as reportStartPhoto } from "../../../trail-start-photos/[id]/report/+server.ts";
import { GET as getStreetPreview } from "../../../live/street-preview/+server.ts";

type FetchMock = ReturnType<typeof vi.fn<typeof fetch>>;

function mockFetch(impl?: (...args: Parameters<typeof fetch>) => Promise<Response>): FetchMock {
	return vi.fn<typeof fetch>(impl);
}

function makeEvent(
	options: {
		id?: string;
		url?: string;
		method?: string;
		body?: string;
		pbToken?: string;
		authHeader?: string;
		fetch?: FetchMock;
		baseURL?: string;
	} = {},
) {
	const rawUrl = options.url ?? "http://localhost/api/v1/trails/trail-1/start-photos";
	const url = new URL(rawUrl);
	const headers: Record<string, string> = {};
	if (options.body !== undefined) {
		headers["Content-Type"] = "application/json";
	}
	if (options.authHeader) {
		headers["Authorization"] = options.authHeader;
	}
	const request = new Request(url, {
		method: options.method ?? "GET",
		headers,
		body: options.body,
	});
	const fetchMock = options.fetch ?? mockFetch();
	return {
		event: {
			params: { id: options.id ?? "" },
			url,
			request,
			locals: {
				pb: {
					baseURL: options.baseURL ?? "http://pb.internal/",
					authStore: { token: options.pbToken ?? "" },
				},
			},
			fetch: fetchMock,
		} as unknown as RequestEvent,
		fetchMock,
	};
}

describe("GET /api/v1/trails/[id]/start-photos", () => {
	it("returns 400 missing_trail_id on empty or whitespace params.id without calling backend", async () => {
		for (const badId of ["", "   ", "\t\n"]) {
			const fetchMock = mockFetch();
			const { event } = makeEvent({ id: badId, fetch: fetchMock });

			const res = await getStartPhotos(event);

			expect(res.status).toBe(400);
			expect(await res.json()).toEqual({ message: "missing_trail_id" });
			expect(fetchMock).not.toHaveBeenCalled();
		}
	});

	it("proxies /api/v1/trails/<encodedId>/start-photos with Cache-Control: no-store", async () => {
		const payload = {
			photos: [
				{
					id: "sp_1",
					trail: "trail/42",
					author: "u_1",
					author_name: "Ana Pop",
					photo_url: "/api/v1/files/trail_start_photos/sp_1/start.jpg",
					thumb_url: "/api/v1/files/trail_start_photos/sp_1/start.jpg?thumb=300x300",
					created: "2026-05-01T10:00:00Z",
					status: "visible",
				},
			],
			visible_count: 1,
			needs_photo: false,
			can_contribute: true,
			mapillary_start: { image_id: "998877", lat: 45.5, lon: 25.5 },
			mapillary_photo: {
				id: "mly-998877",
				provider: "mapillary",
				thumbUrl: "https://example.com/mly.jpg",
				fullUrl: "https://example.com/mly.jpg",
				capturedAt: "2025-09-01",
				distanceM: 12,
				attribution: "© Mapillary contributors (CC BY-SA 4.0)",
			},
		};
		const fetchMock = mockFetch(async () => Response.json(payload, { status: 200 }));
		const { event } = makeEvent({
			id: "  trail/42  ",
			fetch: fetchMock,
		});

		const res = await getStartPhotos(event);

		expect(res.status).toBe(200);
		expect(res.headers.get("Cache-Control")).toBe("no-store");
		expect(await res.json()).toEqual(payload);
		expect(fetchMock).toHaveBeenCalledOnce();

		const [calledUrl, init] = fetchMock.mock.calls[0];
		expect(calledUrl).toBe("http://pb.internal/api/v1/trails/trail%2F42/start-photos");
		expect(init?.method).toBe("GET");
		expect(new Headers(init?.headers).get("Accept")).toBe("application/json");
	});

	it("maps backend errors and network outages cleanly", async () => {
		const fetch404 = mockFetch(async () =>
			Response.json({ code: "not_found", message: "Trail not found" }, { status: 404 }),
		);
		const res404 = await getStartPhotos(makeEvent({ id: "missing_tr", fetch: fetch404 }).event);
		expect(res404.status).toBe(404);
		expect(res404.headers.get("Cache-Control")).toBe("no-store");
		expect(await res404.json()).toEqual({ code: "not_found", message: "Trail not found" });

		const fetchDown = mockFetch(async () => {
			throw new Error("ECONNREFUSED");
		});
		const resDown = await getStartPhotos(makeEvent({ id: "tr_1", fetch: fetchDown }).event);
		expect(resDown.status).toBe(503);
		expect(await resDown.json()).toEqual({ message: "backend_unavailable" });
	});
});

describe("POST /api/v1/trail-start-photos/[id]/report", () => {
	it("returns 400 on empty photo id and 401 when unauthenticated", async () => {
		const fetchMock = mockFetch();
		const resBadId = await reportStartPhoto(
			makeEvent({
				id: "  ",
				url: "http://localhost/api/v1/trail-start-photos//report",
				method: "POST",
				pbToken: "tok-1",
				body: JSON.stringify({ reason: "wrong_place" }),
				fetch: fetchMock,
			}).event,
		);
		expect(resBadId.status).toBe(400);
		expect(await resBadId.json()).toEqual({ message: "missing_photo_id" });

		const resUnauth = await reportStartPhoto(
			makeEvent({
				id: "sp_1",
				url: "http://localhost/api/v1/trail-start-photos/sp_1/report",
				method: "POST",
				body: JSON.stringify({ reason: "wrong_place" }),
				fetch: fetchMock,
			}).event,
		);
		expect(resUnauth.status).toBe(401);
		expect(fetchMock).not.toHaveBeenCalled();
	});

	it("forwards authenticated JSON POST to Go /api/v1/trail-start-photos/<id>/report", async () => {
		const fetchMock = mockFetch(async () =>
			Response.json(
				{ already_reported: false, report_count: 1, status: "visible", hidden: false },
				{ status: 201 },
			),
		);
		const { event } = makeEvent({
			id: "sp/99",
			url: "http://localhost/api/v1/trail-start-photos/sp%2F99/report",
			method: "POST",
			pbToken: "pb-user-token",
			body: JSON.stringify({ reason: "not_trailhead" }),
			fetch: fetchMock,
		});

		const res = await reportStartPhoto(event);

		expect(res.status).toBe(201);
		expect(await res.json()).toEqual({
			already_reported: false,
			report_count: 1,
			status: "visible",
			hidden: false,
		});
		const [calledUrl, init] = fetchMock.mock.calls[0];
		expect(calledUrl).toBe("http://pb.internal/api/v1/trail-start-photos/sp%2F99/report");
		expect(init?.method).toBe("POST");
		const headers = new Headers(init?.headers);
		expect(headers.get("Authorization")).toBe("Bearer pb-user-token");
		expect(headers.get("Content-Type")).toBe("application/json");
		expect(init?.body).toBe(JSON.stringify({ reason: "not_trailhead" }));
	});
});

describe("GET /api/v1/live/street-preview optional trail_id", () => {
	afterEach(() => {
		vi.unstubAllGlobals();
	});

	it("forwards safe trail_id and omits unsafe trail_id values", async () => {
		const globalFetch = mockFetch(async () => Response.json({ photos: [] }, { status: 200 }));
		vi.stubGlobal("fetch", globalFetch);

		const resValid = await getStreetPreview(
			makeEvent({
				url: "http://localhost/api/v1/live/street-preview?lat=45.4&lon=25.5&trail_id=trail_abc-123",
			}).event,
		);
		expect(resValid.status).toBe(200);
		expect(String(globalFetch.mock.calls[0][0])).toContain(
			"/live/street-preview?lat=45.400000&lon=25.500000&trail_id=trail_abc-123",
		);

		globalFetch.mockClear();
		const resUnsafe = await getStreetPreview(
			makeEvent({
				url: "http://localhost/api/v1/live/street-preview?lat=45.4&lon=25.5&trail_id=../bad",
			}).event,
		);
		expect(resUnsafe.status).toBe(200);
		expect(String(globalFetch.mock.calls[0][0])).toMatch(
			/\/live\/street-preview\?lat=45\.400000&lon=25\.500000$/,
		);
	});
});
