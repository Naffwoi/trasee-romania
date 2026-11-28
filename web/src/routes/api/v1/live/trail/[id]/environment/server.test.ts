import { afterEach, describe, expect, it, vi } from "vitest";
import { GET } from "./+server";

function mockEvent(query = "", id = "trail1234567890") {
	const url = new URL(`http://localhost/api/v1/live/trail/${id}/environment${query}`);
	return {
		params: { id },
		url,
		request: new Request(url.toString(), { method: "GET" }),
		locals: {},
	} as never;
}

describe("GET /api/v1/live/trail/[id]/environment", () => {
	afterEach(() => vi.restoreAllMocks());

	it("validates and forwards arriveAt, topEle, topLat, topLon, and maxEle", async () => {
		let capturedUrl = "";
		vi.stubGlobal(
			"fetch",
			vi.fn(async (url: RequestInfo | URL) => {
				capturedUrl = String(url);
				return Response.json({ weather: null, gorgeFlood: null, hazards: [] });
			}) as typeof fetch,
		);

		const arriveAt = "2026-06-15T14:30:00+03:00";
		const res = await GET(
			mockEvent(
				`?maxEle=2505&arriveAt=${encodeURIComponent(arriveAt)}&topEle=2544.6&topLat=45.4458&topLon=25.4563`,
			),
		);
		expect(res.status).toBe(200);

		const parsed = new URL(capturedUrl);
		expect(parsed.pathname).toBe("/live/trail/trail1234567890/environment");
		expect(parsed.searchParams.get("maxEle")).toBe("2505");
		expect(parsed.searchParams.get("arriveAt")).toBe(arriveAt);
		expect(parsed.searchParams.get("topEle")).toBe("2545");
		expect(parsed.searchParams.get("topLat")).toBe("45.4458");
		expect(parsed.searchParams.get("topLon")).toBe("25.4563");
	});

	it("omits invalid arriveAt, out-of-range topEle, and incomplete or out-of-range topLat/topLon", async () => {
		let capturedUrl = "";
		vi.stubGlobal(
			"fetch",
			vi.fn(async (url: RequestInfo | URL) => {
				capturedUrl = String(url);
				return Response.json({ weather: null, gorgeFlood: null, hazards: [] });
			}) as typeof fetch,
		);

		const res = await GET(
			mockEvent("?arriveAt=not-a-date&topEle=12000&topLat=95&topLon=25.45"),
		);
		expect(res.status).toBe(200);

		const parsed = new URL(capturedUrl);
		expect(parsed.searchParams.has("arriveAt")).toBe(false);
		expect(parsed.searchParams.has("topEle")).toBe(false);
		expect(parsed.searchParams.has("topLat")).toBe(false);
		expect(parsed.searchParams.has("topLon")).toBe(false);
	});

	it("omits topLat when topLon is missing", async () => {
		let capturedUrl = "";
		vi.stubGlobal(
			"fetch",
			vi.fn(async (url: RequestInfo | URL) => {
				capturedUrl = String(url);
				return Response.json({ weather: null, gorgeFlood: null, hazards: [] });
			}) as typeof fetch,
		);

		const res = await GET(mockEvent("?topLat=45.4458"));
		expect(res.status).toBe(200);

		const parsed = new URL(capturedUrl);
		expect(parsed.searchParams.has("topLat")).toBe(false);
		expect(parsed.searchParams.has("topLon")).toBe(false);
	});
});
