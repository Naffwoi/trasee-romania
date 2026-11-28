import { describe, expect, it } from "vitest";
import type { SalvamontPoint } from "#lib/emergency/salvamont_resolver.ts";
import type { NavTrackPoint } from "#lib/navigation/index.ts";
import {
	createSalvamontProjectionCache,
	shouldSkipElevationRedraw,
	type ElevationRenderSnapshot,
} from "./live_elevation_helpers";

function makeTrack(count = 50): NavTrackPoint[] {
	const pts: NavTrackPoint[] = [];
	for (let i = 0; i < count; i++) {
		pts.push({
			lat: 45.4 + i * 0.0005,
			lon: 25.5,
			ele: 1000 + i * 10,
			distanceM: i * 55,
			gradePct: 5,
		});
	}
	return pts;
}

function makeAnchor(id: string, lat: number, lon: number): SalvamontPoint {
	return {
		id,
		name: `Refuge ${id}`,
		kind: "refuge",
		permanence: "shelter_unmanned",
		massif: "Bucegi",
		countyCode: "PH",
		serviceId: "ph",
		osmIds: [],
		source: "ansmr_curated",
		lat,
		lon,
		ele: 1500,
	};
}

const EMPTY_REPORTS: ElevationRenderSnapshot["reports"] = [];
const EMPTY_GROUP: ElevationRenderSnapshot["groupMembers"] = [];

function makeSnapshot(
	overrides: Partial<ElevationRenderSnapshot> = {},
): ElevationRenderSnapshot {
	return {
		canvas: null,
		points: [],
		rescueActive: false,
		reroute: null,
		reports: EMPTY_REPORTS,
		groupMembers: EMPTY_GROUP,
		solarForecast: null,
		reversed: false,
		zoom: "2km",
		width: 340,
		height: 120,
		dpr: 2,
		isDark: false,
		expanded: true,
		alongM: 100,
		curEle: 1200,
		distSpan: 2000,
		plotW: 288,
		...overrides,
	};
}

describe("live_elevation_helpers (WEB-07)", () => {
	it("caches Salvamont projections when track and anchors references are unchanged", () => {
		const track = makeTrack(40);
		let latReads = 0;
		const nearAnchor = makeAnchor("near", track[10].lat + 0.0001, track[10].lon);
		const farAnchor = makeAnchor("far", 46.5, 26.5);
		const trackedAnchor: SalvamontPoint = {
			...nearAnchor,
			get lat() {
				latReads++;
				return nearAnchor.lat;
			},
		};
		const anchors = [trackedAnchor, farAnchor];

		const cache = createSalvamontProjectionCache();
		const first = cache.getProjected(track, anchors);
		expect(first).toHaveLength(1);
		expect(first[0].id).toBe("near");
		expect(first[0].distanceM).toBe(track[10].distanceM);
		expect(first[0].ele).toBe(track[10].ele);
		const readsAfterFirst = latReads;
		expect(readsAfterFirst).toBeGreaterThan(0);

		const second = cache.getProjected(track, anchors);
		expect(second).toBe(first);
		expect(latReads).toBe(readsAfterFirst);

		// Replacing track invalidates cache and recomputes
		const track2 = [...track];
		const third = cache.getProjected(track2, anchors);
		expect(third).not.toBe(first);
		expect(latReads).toBeGreaterThan(readsAfterFirst);
	});

	it("skips redundant redraws when alongTrackMeters moves less than visual threshold", () => {
		const pts = makeTrack(40);
		const prev = makeSnapshot({ points: pts, alongM: 100, distSpan: 2000, plotW: 288 });
		// 2000m / 288px = 6.94 m/px -> half pixel = 3.47m
		expect(shouldSkipElevationRedraw(prev, makeSnapshot({ points: pts, alongM: 101.2 }))).toBe(
			true,
		);
		expect(shouldSkipElevationRedraw(prev, makeSnapshot({ points: pts, alongM: 104.5 }))).toBe(
			false,
		);
	});

	it("redraws when theme, zoom, dimensions, or track inputs change", () => {
		const pts = makeTrack(40);
		const prev = makeSnapshot({ points: pts, alongM: 100 });
		expect(shouldSkipElevationRedraw(null, prev)).toBe(false);
		expect(shouldSkipElevationRedraw(prev, makeSnapshot({ points: pts, alongM: 100, isDark: true }))).toBe(false);
		expect(shouldSkipElevationRedraw(prev, makeSnapshot({ points: pts, alongM: 100, zoom: "full" }))).toBe(false);
		expect(shouldSkipElevationRedraw(prev, makeSnapshot({ points: pts, alongM: 100, width: 400 }))).toBe(false);
		expect(shouldSkipElevationRedraw(prev, makeSnapshot({ points: [...pts], alongM: 100 }))).toBe(false);
	});
});
