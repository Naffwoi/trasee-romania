import { describe, expect, it } from "vitest";
import { computeDirectRescueRoute, computeOffTrailReroute } from "./off_trail_router";
import type { NavTrackPoint } from "./types";

function buildEastWestTrail(baseLat: number, baseLon: number, count = 20, stepLon = 0.0005): NavTrackPoint[] {
	const pts: NavTrackPoint[] = [];
	let dist = 0;
	for (let i = 0; i < count; i++) {
		const lon = baseLon + i * stepLon;
		if (i > 0) {
			dist += 39.0; // approximate spacing for track distanceM
		}
		pts.push({
			lat: baseLat,
			lon,
			ele: 1200 + i * 2,
			distanceM: dist,
			gradePct: 5,
		});
	}
	return pts;
}

describe("WEB-15 off_trail_router post-smoothing metrics, ETA, bearing, and instructions", () => {
	const baseLat = 45.4;
	const baseLon = 25.4;
	const trail = buildEastWestTrail(baseLat, baseLon);

	// Terrain with a steep cliff pillar between lat 45.4004 and 45.4010 around lon 25.4005..25.4015
	const cliffSampler = (lat: number, lon: number): number => {
		if (lat > 45.4004 && lat < 45.401 && lon > 25.4005 && lon < 25.4015) {
			return 1800; // 600m sudden cliff
		}
		return 1200 + (lat - baseLat) * 5000;
	};

	const gentleSampler = (lat: number, _lon: number): number => 1200 + (lat - baseLat) * 4000;

	it("computeOffTrailReroute produces consistent metrics, bearing, and localized trail instructions (en & ro)", () => {
		const resEn = computeOffTrailReroute({
			userLat: baseLat + 0.0015,
			userLon: baseLon + 0.001,
			trailPoints: trail,
			lastAlongTrackM: 0,
			sampler: gentleSampler,
			mode: "min-climb",
			locale: "en",
		});
		expect(resEn).not.toBeNull();
		expect(resEn!.points.length).toBeGreaterThanOrEqual(2);
		expect(resEn!.distanceM).toBeGreaterThan(100);
		expect(resEn!.estimatedSeconds).toBeGreaterThan(0);
		expect(resEn!.avoidedSteepHazard).toBe(false);
		expect(resEn!.instruction).toMatch(/^Head [A-Z]{1,2} \(\d+ m to trail\)$/);
		expect(resEn!.slopeAdvice).toMatch(/^(Gentle slope|Climb \+\d+ m) · max (slope )?\d+°$/);

		const resRo = computeOffTrailReroute({
			userLat: baseLat + 0.0015,
			userLon: baseLon + 0.001,
			trailPoints: trail,
			lastAlongTrackM: 0,
			sampler: gentleSampler,
			mode: "min-climb",
			locale: "ro",
		});
		expect(resRo).not.toBeNull();
		expect(resRo!.distanceM).toBeCloseTo(resEn!.distanceM, 9);
		expect(resRo!.estimatedSeconds).toBeCloseTo(resEn!.estimatedSeconds, 9);
		expect(resRo!.ascentM).toBeCloseTo(resEn!.ascentM, 9);
		expect(resRo!.descentM).toBeCloseTo(resEn!.descentM, 9);
		expect(resRo!.maxSlopeDeg).toBeCloseTo(resEn!.maxSlopeDeg, 9);
		expect(resRo!.initialBearingDeg).toBeCloseTo(resEn!.initialBearingDeg, 9);
		expect(resRo!.instruction).toMatch(/^Urmează direcția [A-Z]{1,2} \(\d+ m până la potecă\)$/);
		expect(resRo!.slopeAdvice).toMatch(/^(Pantă ușoară|Urcare \+\d+ m) · (pantă )?max \d+°$/);
	});

	it("computeOffTrailReroute sets avoidedSteepHazard and hazard instructions when detouring around a cliff", () => {
		const resEn = computeOffTrailReroute({
			userLat: baseLat + 0.0015,
			userLon: baseLon + 0.001,
			trailPoints: trail,
			lastAlongTrackM: 0,
			sampler: cliffSampler,
			mode: "min-climb",
			locale: "en",
		});
		expect(resEn).not.toBeNull();
		expect(resEn!.avoidedSteepHazard).toBe(true);
		expect(resEn!.instruction).toMatch(/^Contour around steep slope heading [A-Z]{1,2} \(\d+ m to trail\)$/);
		expect(resEn!.slopeAdvice).toMatch(/^Steep hazard avoided · \+\d+ m climb · max slope \d+°$/);

		const resRo = computeOffTrailReroute({
			userLat: baseLat + 0.0015,
			userLon: baseLon + 0.001,
			trailPoints: trail,
			lastAlongTrackM: 0,
			sampler: cliffSampler,
			mode: "min-climb",
			locale: "ro",
		});
		expect(resRo!.avoidedSteepHazard).toBe(true);
		expect(resRo!.instruction).toMatch(/^Ocolește panta abruptă spre [A-Z]{1,2} \(\d+ m până la potecă\)$/);
		expect(resRo!.slopeAdvice).toMatch(/^Evită zona abruptă · urcare \+\d+ m · pantă max \d+°$/);
	});

	it("computeDirectRescueRoute produces consistent metrics, endpoint elevation overrides, and localized SOS instructions", () => {
		const resRo = computeDirectRescueRoute({
			fromLat: baseLat + 0.0015,
			fromLon: baseLon + 0.001,
			fromEle: 1210,
			targetLat: baseLat,
			targetLon: baseLon + 0.001,
			targetEle: 1250,
			sampler: gentleSampler,
			mode: "min-climb",
			locale: "ro",
		});
		expect(resRo.points.length).toBeGreaterThanOrEqual(2);
		expect(resRo.points[0].ele).toBe(1210);
		expect(resRo.points[resRo.points.length - 1].ele).toBe(1250);
		expect(resRo.targetEleM).toBe(1250);
		expect(resRo.ascentM).toBeGreaterThan(10);
		expect(resRo.avoidedSteepHazard).toBe(false);
		expect(resRo.instruction).toMatch(/^Mergi spre [A-Z]{1,2} \(\d+ m până la SOS\)$/);
		expect(resRo.slopeAdvice).toMatch(/^Urcare \+\d+ m · pantă max \d+°$/);

		const resEn = computeDirectRescueRoute({
			fromLat: baseLat + 0.0015,
			fromLon: baseLon + 0.001,
			fromEle: 1210,
			targetLat: baseLat,
			targetLon: baseLon + 0.001,
			targetEle: 1250,
			sampler: gentleSampler,
			mode: "min-climb",
			locale: "en",
		});
		expect(resEn.distanceM).toBeCloseTo(resRo.distanceM, 9);
		expect(resEn.estimatedSeconds).toBeCloseTo(resRo.estimatedSeconds, 9);
		expect(resEn.ascentM).toBeCloseTo(resRo.ascentM, 9);
		expect(resEn.descentM).toBeCloseTo(resRo.descentM, 9);
		expect(resEn.maxSlopeDeg).toBeCloseTo(resRo.maxSlopeDeg, 9);
		expect(resEn.initialBearingDeg).toBeCloseTo(resRo.initialBearingDeg, 9);
		expect(resEn.instruction).toMatch(/^Head [A-Z]{1,2} \(\d+ m to SOS\)$/);
		expect(resEn.slopeAdvice).toMatch(/^Climb \+\d+ m · max slope \d+°$/);

		const cliffResRo = computeDirectRescueRoute({
			fromLat: baseLat + 0.0015,
			fromLon: baseLon + 0.001,
			targetLat: baseLat,
			targetLon: baseLon + 0.001,
			sampler: cliffSampler,
			mode: "min-climb",
			locale: "ro",
		});
		expect(cliffResRo.avoidedSteepHazard).toBe(true);
		expect(cliffResRo.instruction).toMatch(/^Ocolește panta abruptă spre [A-Z]{1,2} \(\d+ m până la SOS\)$/);
		expect(cliffResRo.slopeAdvice).toMatch(/^Evită zona abruptă · urcare \+\d+ m · pantă max \d+°$/);
	});
});
