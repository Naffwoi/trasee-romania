import { describe, expect, it } from "vitest";
import {
	findCoLocatedPeerIds,
	fuseCooperativeGps,
	GroupConsensusGuard,
} from "./cooperative_gps_fusion";
import { GpsPaceCoaster } from "./gps_pace_coaster";
import { computeOffTrailEntryThreshold } from "./route_map_matcher";
import { FAR_PREVIEW_THRESHOLD_METERS, type NavTrackPoint } from "./types";

const sampleTrack: NavTrackPoint[] = Array.from({ length: 21 }, (_, i) => ({
	lat: 45.44 + i * 0.00045, // ~50m per step
	lon: 25.55,
	ele: 1000 + i * 2,
	distanceM: i * 50,
	gradePct: 4,
}));

describe("fuseCooperativeGps (Inverse-Variance Weighting + Proximity Gate)", () => {
	it("exports FAR_PREVIEW_THRESHOLD_METERS = 3000", () => {
		expect(FAR_PREVIEW_THRESHOLD_METERS).toBe(3_000);
	});

	it("sharpens noisy canopy GPS (60m) using a nearby group peer (6m) within overlap radius", () => {
		const now = 1_700_000_000_000;
		const res = fuseCooperativeGps(
			{ lat: 45.44, lon: 25.5504, accuracy: 60, timestampMs: now },
			[
				{
					memberId: "peer-1",
					lat: 45.44,
					lon: 25.55,
					accuracy: 6,
					updatedAtMs: now - 2_000,
				},
			],
			new Set(),
			now,
		);
		expect(res).not.toBeNull();
		expect(res!.source).toBe("cooperative");
		expect(res!.fusedPeerCount).toBe(1);
		expect(res!.accuracy).toBeLessThan(12);
		expect(Math.abs(res!.lon - 25.55)).toBeLessThan(0.0001);
	});

	it("ignores a group peer standing 300m behind so user position is never pulled backward", () => {
		const now = 1_700_000_000_000;
		const res = fuseCooperativeGps(
			{ lat: 45.445, lon: 25.55, accuracy: 45, timestampMs: now },
			[
				{
					memberId: "peer-lagging",
					lat: 45.442, // ~333m behind
					lon: 25.55,
					accuracy: 5,
					updatedAtMs: now - 1_000,
				},
			],
			new Set(),
			now,
		);
		expect(res).not.toBeNull();
		expect(res!.source).toBe("self");
		expect(res!.fusedPeerCount).toBe(0);
		expect(res!.lat).toBeCloseTo(45.445, 6);
	});

	it("enforces freshness (<=30s), clock-skew (>=-5s), peer accuracy (0 < acc <= 60), and self accuracy (>12m) gates", () => {
		const now = 1_700_000_000_000;
		// Sharp own fix (8m <= 12m) stays "self" even with nearby peer
		const sharpSelf = fuseCooperativeGps(
			{ lat: 45.44, lon: 25.55, accuracy: 8, timestampMs: now },
			[
				{
					memberId: "peer-1",
					lat: 45.44,
					lon: 25.5501,
					accuracy: 5,
					updatedAtMs: now - 1_000,
				},
			],
			new Set(),
			now,
		);
		expect(sharpSelf!.source).toBe("self");
		expect(sharpSelf!.fusedPeerCount).toBe(0);

		// A peer 20s old is accepted (within 30s parity window with Dart app)
		const peer20s = fuseCooperativeGps(
			{ lat: 45.44, lon: 25.55, accuracy: 35, timestampMs: now },
			[
				{
					memberId: "peer-20s",
					lat: 45.44,
					lon: 25.5501,
					accuracy: 5,
					updatedAtMs: now - 20_000,
				},
			],
			new Set(),
			now,
		);
		expect(peer20s!.source).toBe("cooperative");
		expect(peer20s!.fusedPeerCount).toBe(1);
		expect(
			findCoLocatedPeerIds(
				{ lat: 45.44, lon: 25.55, accuracy: 15 },
				[
					{
						memberId: "peer-20s",
						lat: 45.44,
						lon: 25.5501,
						accuracy: 5,
						updatedAtMs: now - 20_000,
					},
				],
				now,
			).has("peer-20s"),
		).toBe(true);

		// Stale peer (>30s), noisy peer (>60m), and future-skewed peer (>5s ahead) are rejected
		const rejectedPeers = fuseCooperativeGps(
			{ lat: 45.44, lon: 25.55, accuracy: 35, timestampMs: now },
			[
				{
					memberId: "peer-stale",
					lat: 45.44,
					lon: 25.5501,
					accuracy: 5,
					updatedAtMs: now - 31_000,
				},
				{
					memberId: "peer-noisy",
					lat: 45.44,
					lon: 25.5501,
					accuracy: 65,
					updatedAtMs: now - 1_000,
				},
				{
					memberId: "peer-future-skew",
					lat: 45.44,
					lon: 25.5501,
					accuracy: 5,
					updatedAtMs: now + 6_000,
				},
			],
			new Set(),
			now,
		);
		expect(rejectedPeers!.source).toBe("self");
		expect(rejectedPeers!.fusedPeerCount).toBe(0);

		// Small clock skew (<=5s in the future) is tolerated per Dart app (-5000 ms guard)
		const smallSkew = fuseCooperativeGps(
			{ lat: 45.44, lon: 25.55, accuracy: 35, timestampMs: now },
			[
				{
					memberId: "peer-skew-ok",
					lat: 45.44,
					lon: 25.5501,
					accuracy: 5,
					updatedAtMs: now + 4_000,
				},
			],
			new Set(),
			now,
		);
		expect(smallSkew!.source).toBe("cooperative");
		expect(smallSkew!.fusedPeerCount).toBe(1);
		expect(
			findCoLocatedPeerIds(
				{ lat: 45.44, lon: 25.55, accuracy: 15 },
				[
					{
						memberId: "peer-future-skew",
						lat: 45.44,
						lon: 25.5501,
						accuracy: 5,
						updatedAtMs: now + 6_000,
					},
					{
						memberId: "peer-skew-ok",
						lat: 45.44,
						lon: 25.5501,
						accuracy: 5,
						updatedAtMs: now + 4_000,
					},
				],
				now,
			),
		).toEqual(new Set(["peer-skew-ok"]));
	});

	it("uses group-tether when own GPS has dropped out (>6s) and co-located peer is fresh", () => {
		const now = 1_700_000_010_000;
		const coLocated = findCoLocatedPeerIds(
			{ lat: 45.441, lon: 25.55, accuracy: 12 },
			[
				{
					memberId: "peer-1",
					lat: 45.4411,
					lon: 25.55,
					accuracy: 7,
					updatedAtMs: now - 11_000,
				},
				{
					memberId: "peer-far",
					lat: 45.45,
					lon: 25.55,
					accuracy: 5,
					updatedAtMs: now - 11_000,
				},
			],
			now - 10_000,
		);
		expect(coLocated.has("peer-1")).toBe(true);
		expect(coLocated.has("peer-far")).toBe(false);

		const res = fuseCooperativeGps(
			null,
			[
				{
					memberId: "peer-1",
					lat: 45.441,
					lon: 25.55,
					accuracy: 7,
					updatedAtMs: now - 3_000,
				},
			],
			coLocated,
			now,
		);
		expect(res).not.toBeNull();
		expect(res!.source).toBe("group-tether");
		expect(res!.fusedPeerCount).toBe(1);
		expect(res!.lat).toBeCloseTo(45.441, 6);
		expect(res!.accuracy).toBeCloseTo(Math.hypot(7, 15), 5);

		// Non-co-located or stale peer returns null when selfFix === null
		expect(
			fuseCooperativeGps(
				null,
				[
					{
						memberId: "peer-stranger",
						lat: 45.441,
						lon: 25.55,
						accuracy: 7,
						updatedAtMs: now - 2_000,
					},
				],
				new Set(["peer-1"]),
				now,
			),
		).toBeNull();

		// Tether rejects app's 99m stale wire marker (kGroupStaleWireAccuracyM), >60m noisy peers,
		// >30s stale peers, and >5s future-skewed peers, while accepting a 20s-old fresh peer.
		expect(
			fuseCooperativeGps(
				null,
				[
					{
						memberId: "peer-1",
						lat: 45.441,
						lon: 25.55,
						accuracy: 99,
						updatedAtMs: now - 2_000,
					},
				],
				new Set(["peer-1"]),
				now,
			),
		).toBeNull();

		expect(
			fuseCooperativeGps(
				null,
				[
					{
						memberId: "peer-1",
						lat: 45.441,
						lon: 25.55,
						accuracy: 65,
						updatedAtMs: now - 2_000,
					},
				],
				new Set(["peer-1"]),
				now,
			),
		).toBeNull();

		expect(
			fuseCooperativeGps(
				null,
				[
					{
						memberId: "peer-1",
						lat: 45.441,
						lon: 25.55,
						accuracy: 8,
						updatedAtMs: now + 6_000,
					},
				],
				new Set(["peer-1"]),
				now,
			),
		).toBeNull();

		const tether20s = fuseCooperativeGps(
			null,
			[
				{
					memberId: "peer-1",
					lat: 45.441,
					lon: 25.55,
					accuracy: 8,
					updatedAtMs: now - 20_000,
				},
			],
			new Set(["peer-1"]),
			now,
		);
		expect(tether20s).not.toBeNull();
		expect(tether20s!.source).toBe("group-tether");

		// NAV-11: multi-peer group-tether uses inverse-variance weighting across all fresh co-located peers
		const multiTether = fuseCooperativeGps(
			null,
			[
				{
					memberId: "peer-a",
					lat: 45.441,
					lon: 25.55,
					accuracy: 8,
					updatedAtMs: now - 2_000,
				},
				{
					memberId: "peer-b",
					lat: 45.4412,
					lon: 25.55,
					accuracy: 8,
					updatedAtMs: now - 2_000,
				},
			],
			new Set(["peer-a", "peer-b"]),
			now,
		);
		expect(multiTether).not.toBeNull();
		expect(multiTether!.source).toBe("group-tether");
		expect(multiTether!.fusedPeerCount).toBe(2);
		expect(multiTether!.lat).toBeCloseTo(45.4411, 5);
		expect(multiTether!.accuracy).toBeLessThan(Math.hypot(8, 15));
	});

	it("NAV-11: GroupConsensusGuard holds sudden >40m jumps when co-located peers remain at anchor and user is stationary", () => {
		const guard = new GroupConsensusGuard();
		const t0 = 1_700_000_000_000;
		const peerAtAnchor = {
			memberId: "peer-1",
			lat: 45.44,
			lon: 25.55005,
			accuracy: 8,
			updatedAtMs: t0 + 4_000,
		};

		// First fix sets anchor
		const d0 = guard.evaluate({
			fix: { lat: 45.44, lon: 25.55, accuracy: 10, timestampMs: t0, stationary: true },
			peers: [peerAtAnchor],
			nowMs: t0,
		});
		expect(d0.held).toBe(false);
		expect(d0.reason).toBe("firstFix");

		// Jump ~80m north while peer is still at anchor and user is stationary -> held!
		const d1 = guard.evaluate({
			fix: { lat: 45.44072, lon: 25.55, accuracy: 15, timestampMs: t0 + 5_000, stationary: true },
			peers: [peerAtAnchor],
			nowMs: t0 + 5_000,
		});
		expect(d1.held).toBe(true);
		expect(d1.reason).toBe("heldByGroup");
		expect(d1.lat).toBeCloseTo(45.44, 6);

		// Another peer agrees at the new location while peer-1 is still at anchor -> released with peersAgree!
		const d2 = guard.evaluate({
			fix: { lat: 45.44072, lon: 25.55, accuracy: 15, timestampMs: t0 + 10_000, stationary: true },
			peers: [
				peerAtAnchor,
				{
					memberId: "peer-2",
					lat: 45.4407,
					lon: 25.55,
					accuracy: 8,
					updatedAtMs: t0 + 9_000,
				},
			],
			nowMs: t0 + 10_000,
		});
		expect(d2.held).toBe(false);
		expect(d2.reason).toBe("peersAgree");
	});
});

describe("GpsPaceCoaster", () => {
	it("suppresses off-trail under degraded canopy GPS, classifies cooperative fixes, and coasts forward smoothly up to 180s", () => {
		const coaster = new GpsPaceCoaster(sampleTrack, { isCycling: false });
		const t0 = 1_700_000_000_000;

		const s1 = coaster.ingestFix({
			lat: sampleTrack[2].lat,
			lon: sampleTrack[2].lon,
			accuracy: 8,
			matchedAlongM: 100,
			crossTrackM: 4,
			isPaused: false,
			paceFactor: 1.0,
			nowMs: t0,
		});
		expect(s1.signalState).toBe("good");
		expect(s1.suppressOffTrail).toBe(false);
		expect(s1.effectiveAlongM).toBeCloseTo(100, 1);

		// Cooperative fix classification
		const sCoop = coaster.ingestFix({
			lat: sampleTrack[2].lat,
			lon: sampleTrack[2].lon,
			accuracy: 10,
			matchedAlongM: 105,
			crossTrackM: 3,
			fusedSource: "cooperative",
			isPaused: false,
			paceFactor: 1.0,
			nowMs: t0 + 4_000,
		});
		expect(sCoop.signalState).toBe("cooperative");
		expect(sCoop.suppressOffTrail).toBe(false);

		// Degraded 65m accuracy 55m off trail -> canopy mode suppresses off-trail!
		const s2 = coaster.ingestFix({
			lat: sampleTrack[3].lat,
			lon: 25.5507,
			accuracy: 65,
			matchedAlongM: 150,
			crossTrackM: 55,
			isPaused: false,
			paceFactor: 1.0,
			nowMs: t0 + 35_000,
		});
		expect(s2.signalState).toBe("degraded");
		expect(s2.suppressOffTrail).toBe(true);
		expect(s2.effectiveAlongM).toBeGreaterThanOrEqual(140);

		// <6s since last fix -> does not coast yet
		expect(coaster.tickCoasting(t0 + 39_000, 1.0, false)).toBeNull();

		// Paused -> does not coast
		expect(coaster.tickCoasting(t0 + 42_000, 1.0, true)).toBeNull();

		// Unpaused 15s later (t0 + 57_000 is 22s since s2 at t0 + 35_000, 15s unpaused) -> 1Hz coasting advances along the trail
		const coast = coaster.tickCoasting(t0 + 57_000, 1.0, false);
		expect(coast).not.toBeNull();
		expect(coast!.signalState).toBe("coasting");
		expect(coast!.effectiveAlongM).toBeGreaterThan(s2.effectiveAlongM + 10);

		// >180s without any fix -> stops coasting autonomously
		expect(coaster.tickCoasting(t0 + 35_000 + 185_000, 1.0, false)).toBeNull();

		// Good fix returning slightly behind coasted position (within accuracy) does not jump backward
		const sReconcile = coaster.ingestFix({
			lat: sampleTrack[3].lat,
			lon: sampleTrack[3].lon,
			accuracy: 15,
			matchedAlongM: coast!.effectiveAlongM - 8,
			crossTrackM: 3,
			isPaused: false,
			paceFactor: 1.0,
			nowMs: t0 + 60_000,
		});
		expect(sReconcile.signalState).toBe("good");
		expect(sReconcile.effectiveAlongM).toBeGreaterThanOrEqual(coast!.effectiveAlongM);
	});

	it("XDUP-21: shares computeOffTrailEntryThreshold with RouteMapMatcher (no 95m uncapped canopy divergence)", () => {
		expect(computeOffTrailEntryThreshold(10)).toBe(35);
		expect(computeOffTrailEntryThreshold(30)).toBeCloseTo(66, 5);
		expect(computeOffTrailEntryThreshold(100)).toBe(140);

		const coaster = new GpsPaceCoaster(sampleTrack, { isCycling: false });
		const t0 = 1_700_000_000_000;

		// At accuracy 30m, shared threshold is max(35, min(140, 2.2 * 30)) = 66m.
		// A fix 80m off-trail (> 66m) must NOT suppress off-trail and must NOT coast!
		const beyond30 = coaster.ingestFix({
			lat: sampleTrack[3].lat,
			lon: 25.551,
			accuracy: 30,
			matchedAlongM: 150,
			crossTrackM: 80,
			isPaused: false,
			paceFactor: 1.0,
			nowMs: t0,
		});
		expect(beyond30.suppressOffTrail).toBe(false);
		expect(coaster.tickCoasting(t0 + 20_000, 1.0, false)).toBeNull();

		// At accuracy 100m, shared threshold is capped at 140m (not 220m).
		// A fix 160m off-trail (> 140m) must NOT suppress off-trail and must NOT coast!
		const beyondCap = coaster.ingestFix({
			lat: sampleTrack[4].lat,
			lon: 25.552,
			accuracy: 100,
			matchedAlongM: 200,
			crossTrackM: 160,
			isPaused: false,
			paceFactor: 1.0,
			nowMs: t0 + 30_000,
		});
		expect(beyondCap.suppressOffTrail).toBe(false);
		expect(coaster.tickCoasting(t0 + 50_000, 1.0, false)).toBeNull();

		// At accuracy 50m, shared threshold is 110m: 95m off-trail suppresses off-trail and allows coasting.
		const withinCanopy = coaster.ingestFix({
			lat: sampleTrack[5].lat,
			lon: 25.5512,
			accuracy: 50,
			matchedAlongM: 250,
			crossTrackM: 95,
			isPaused: false,
			paceFactor: 1.0,
			nowMs: t0 + 60_000,
		});
		expect(withinCanopy.suppressOffTrail).toBe(true);
		const coast = coaster.tickCoasting(t0 + 80_000, 1.0, false);
		expect(coast).not.toBeNull();
		expect(coast!.signalState).toBe("coasting");
	});
});
