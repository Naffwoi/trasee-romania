import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
	WATCH_POLL_INTERVAL_MS,
	buildWatchApiUrl,
	computeMembersBounds,
	createVisibilityAwarePoller,
	fetchWatchSnapshot,
	formatWatchUpdatedAge,
	parseWatchPayload,
	type WatchMemberDto,
} from "./watch_view.ts";

describe("watch_view pure helpers", () => {
	it("drops members without a real fix (0,0)", () => {
		const parsed = parseWatchPayload({
			expiresAt: "2026-11-20T22:00:00Z",
			members: [
				{ displayName: "Fara GPS", lat: 0, lon: 0, updatedAt: "2026-11-20T10:00:00Z" },
				{ displayName: "Ana", lat: 45.4, lon: 25.5, updatedAt: "2026-11-20T10:00:00Z" },
			],
		});
		expect(parsed?.members.map((m) => m.displayName)).toEqual(["Ana"]);
	});

	it("builds encoded watch API URLs", () => {
		expect(buildWatchApiUrl("  abc_123-XYZ  ")).toBe("/api/v1/live/watch/abc_123-XYZ");
		expect(buildWatchApiUrl("tok/with?chars")).toBe("/api/v1/live/watch/tok%2Fwith%3Fchars");
	});

	it("parses and sanitizes watch payload without relying on memberId", () => {
		const parsed = parseWatchPayload({
			trailId: "trail-1",
			trailName: "Vf. Omu",
			expiresAt: "2026-11-20T22:00:00Z",
			members: [
				{
					displayName: "Andrei",
					colorHex: "#0f766e",
					lat: 45.4458,
					lon: 25.4563,
					updatedAt: "2026-11-20T10:00:00Z",
					inNavigation: true,
					offTrail: true,
					stationary: false,
				},
				{
					displayName: "   ",
					colorHex: "javascript:alert(1)",
					lat: 45.45,
					lon: 25.46,
					updatedAt: "2026-11-20T10:01:00Z",
				},
				{
					// Invalid coords dropped
					displayName: "Bad",
					lat: Number.NaN,
					lon: 25.46,
				},
			],
		});

		expect(parsed).toEqual({
			trailId: "trail-1",
			trailName: "Vf. Omu",
			expiresAt: "2026-11-20T22:00:00Z",
			members: [
				{
					displayName: "Andrei",
					colorHex: "#0f766e",
					lat: 45.4458,
					lon: 25.4563,
					updatedAt: "2026-11-20T10:00:00Z",
					inNavigation: true,
					offTrail: true,
					stationary: false,
				},
				{
					displayName: "Drumeț",
					colorHex: "#142420",
					lat: 45.45,
					lon: 25.46,
					updatedAt: "2026-11-20T10:01:00Z",
					inNavigation: false,
					offTrail: false,
					stationary: false,
				},
			],
		});
		expect(parseWatchPayload(null)).toBeNull();
		expect(parseWatchPayload({})).toBeNull();
	});

	it("parses eta_at, extendedMinutes, and statusBanner for family ETA display (S0-4)", () => {
		const parsed = parseWatchPayload({
			trailName: "Jepii Mici",
			expiresAt: "2026-11-26T22:00:00Z",
			eta_at: "2026-11-26T18:30:00Z",
			extendedMinutes: 30,
			statusBanner: "ETA prelungit cu +30 min · sosire estimată 18:30 UTC",
			members: [],
		});
		expect(parsed).toEqual({
			trailName: "Jepii Mici",
			expiresAt: "2026-11-26T22:00:00Z",
			etaAt: "2026-11-26T18:30:00Z",
			extendedMinutes: 30,
			statusBanner: "ETA prelungit cu +30 min · sosire estimată 18:30 UTC",
			members: [],
		});
	});

	it("fetches watch snapshots with no-store and no cookies, handling 200/404/429/network errors", async () => {
		const mockFetch = vi.fn<typeof fetch>();

		mockFetch.mockResolvedValueOnce(
			new Response(
				JSON.stringify({
					trailName: "Piatra Craiului",
					expiresAt: "2026-11-20T22:00:00Z",
					members: [
						{
							displayName: "Elena",
							colorHex: "#0369a1",
							lat: 45.52,
							lon: 25.21,
							updatedAt: "2026-11-20T10:00:00Z",
							inNavigation: true,
							offTrail: false,
							stationary: false,
						},
					],
				}),
				{ status: 200, headers: { "Content-Type": "application/json" } },
			),
		);

		const okRes = await fetchWatchSnapshot("token_abc_1234567890", mockFetch);
		expect(okRes.ok).toBe(true);
		if (okRes.ok) {
			expect(okRes.data.trailName).toBe("Piatra Craiului");
			expect(okRes.data.members).toHaveLength(1);
		}
		expect(mockFetch).toHaveBeenCalledWith(
			"/api/v1/live/watch/token_abc_1234567890",
			expect.objectContaining({
				method: "GET",
				cache: "no-store",
				credentials: "omit",
			}),
		);

		mockFetch.mockResolvedValueOnce(new Response(JSON.stringify({ code: "not_found" }), { status: 404 }));
		const nfRes = await fetchWatchSnapshot("revoked_token", mockFetch);
		expect(nfRes).toEqual({ ok: false, status: 404, kind: "not_found" });

		mockFetch.mockResolvedValueOnce(new Response(JSON.stringify({ code: "rate_limited" }), { status: 429 }));
		const rlRes = await fetchWatchSnapshot("token_abc_1234567890", mockFetch);
		expect(rlRes).toEqual({ ok: false, status: 429, kind: "rate_limited" });

		mockFetch.mockRejectedValueOnce(new Error("offline"));
		const errRes = await fetchWatchSnapshot("token_abc_1234567890", mockFetch);
		expect(errRes).toEqual({ ok: false, status: 0, kind: "error" });
	});

	it("computes bounding boxes for member coordinates", () => {
		expect(computeMembersBounds([])).toBeNull();
		const m1: WatchMemberDto = {
			displayName: "A",
			colorHex: "#242734",
			lat: 45.4,
			lon: 25.5,
			updatedAt: "2026-11-20T10:00:00Z",
			inNavigation: true,
			offTrail: false,
			stationary: false,
		};
		expect(computeMembersBounds([m1])).toEqual([
			[25.5, 45.4],
			[25.5, 45.4],
		]);
		const m2: WatchMemberDto = { ...m1, displayName: "B", lat: 45.6, lon: 25.2 };
		expect(computeMembersBounds([m1, m2])).toEqual([
			[25.2, 45.4],
			[25.5, 45.6],
		]);
	});

	it("computes updated age in minutes and marks stale positions", () => {
		const nowMs = Date.parse("2026-11-20T10:10:00Z");
		expect(formatWatchUpdatedAge("2026-11-20T10:09:40Z", nowMs)).toEqual({
			minutes: 0,
			isStale: false,
		});
		expect(formatWatchUpdatedAge("2026-11-20T10:07:00Z", nowMs)).toEqual({
			minutes: 3,
			isStale: false,
		});
		expect(formatWatchUpdatedAge("2026-11-20T10:03:00Z", nowMs)).toEqual({
			minutes: 7,
			isStale: true,
		});
	});
});

describe("createVisibilityAwarePoller", () => {
	beforeEach(() => {
		vi.useFakeTimers();
	});

	afterEach(() => {
		vi.useRealTimers();
	});

	it("polls every 30s only while visible, pauses when hidden, and refreshes immediately on return", () => {
		let state: DocumentVisibilityState = "visible";
		const listeners = new Set<() => void>();
		const emitVisibility = () => {
			for (const cb of listeners) {
				cb();
			}
		};
		const onTick = vi.fn();

		const poller = createVisibilityAwarePoller({
			intervalMs: WATCH_POLL_INTERVAL_MS,
			onTick,
			getVisibilityState: () => state,
			addVisibilityListener: (cb) => {
				listeners.add(cb);
				return () => {
					listeners.delete(cb);
				};
			},
		});

		poller.start();
		expect(onTick).toHaveBeenCalledTimes(1);

		vi.advanceTimersByTime(30_000);
		expect(onTick).toHaveBeenCalledTimes(2);

		vi.advanceTimersByTime(30_000);
		expect(onTick).toHaveBeenCalledTimes(3);

		// Tab goes hidden: polling pauses completely
		state = "hidden";
		emitVisibility();
		vi.advanceTimersByTime(5 * 60_000);
		expect(onTick).toHaveBeenCalledTimes(3);

		// Tab becomes visible again: immediate refresh + resumes 30s interval
		state = "visible";
		emitVisibility();
		expect(onTick).toHaveBeenCalledTimes(4);

		vi.advanceTimersByTime(30_000);
		expect(onTick).toHaveBeenCalledTimes(5);

		// Stop cleans up everything
		poller.stop();
		expect(listeners.size).toBe(0);
		vi.advanceTimersByTime(120_000);
		expect(onTick).toHaveBeenCalledTimes(5);
	});
});
