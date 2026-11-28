import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import {
	computeSmoothedGrades,
	EARTH_RADIUS_M,
	haversineMeters,
	smoothFivePoint,
} from "./geo_math";

interface DistanceVector {
	id: string;
	description: string;
	lat1: number;
	lon1: number;
	lat2: number;
	lon2: number;
	expectedMeters: number;
}

interface DistanceVectorFixture {
	earthRadiusMeters: number;
	toleranceMeters: number;
	vectors: DistanceVector[];
}

const fixturePath = path.resolve(
	import.meta.dirname,
	"../../../../fixtures/geo/distance_vectors.json",
);
const fixture = JSON.parse(fs.readFileSync(fixturePath, "utf8")) as DistanceVectorFixture;

describe("geo_math golden distance vectors", () => {
	it("loads 10 golden vectors matching EARTH_RADIUS_M = 6371000", () => {
		expect(fixture.earthRadiusMeters).toBe(EARTH_RADIUS_M);
		expect(fixture.vectors).toHaveLength(10);
	});

	for (const v of fixture.vectors) {
		it(`matches golden vector: ${v.id}`, () => {
			const actual = haversineMeters(v.lat1, v.lon1, v.lat2, v.lon2);
			expect(Math.abs(actual - v.expectedMeters)).toBeLessThanOrEqual(fixture.toleranceMeters);
			const reverse = haversineMeters(v.lat2, v.lon2, v.lat1, v.lon1);
			expect(Math.abs(reverse - actual)).toBeLessThanOrEqual(1e-6);
		});
	}

	it("smoothFivePoint and computeSmoothedGrades support 15m and 20m chords", () => {
		const raw = [100, 102, 104, 106, 108, 110];
		expect(smoothFivePoint(raw)).toEqual([100, 102, 104, 106, 108, 110]);

		const dists = [0, 10, 20, 30, 40, 50];
		const grades15 = computeSmoothedGrades(dists, raw);
		const grades20 = computeSmoothedGrades(dists, raw, {
			chordM: 20,
			minRunM: 1,
			clampPct: Infinity,
		});
		for (const g of grades15) {
			expect(g).toBeCloseTo(20, 6);
		}
		for (const g of grades20) {
			expect(g).toBeCloseTo(20, 6);
		}
	});
});
