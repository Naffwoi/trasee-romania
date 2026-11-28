import { describe, expect, it } from "vitest";
import { BreadcrumbBuffer } from "./breadcrumb_buffer";

describe("BreadcrumbBuffer (WEB-08)", () => {
	it("filters points closer than minStepM and bounds total length via downsampling", () => {
		const buf = new BreadcrumbBuffer({ maxPoints: 20, minStepM: 5 });
		// First point always accepted
		expect(buf.append(25.5, 45.4)).toBe(true);
		// Point ~1m away is ignored
		expect(buf.append(25.5, 45.400009)).toBe(false);
		expect(buf.length).toBe(1);

		// Add 200 distinct points (~11m apart)
		for (let i = 1; i <= 200; i++) {
			expect(buf.append(25.5, 45.4 + i * 0.0001)).toBe(true);
			expect(buf.length).toBeLessThanOrEqual(20);
		}
		// Preserves start and exact latest point
		expect(buf.coordinates[0]).toEqual([25.5, 45.4]);
		expect(buf.coordinates[buf.length - 1]).toEqual([25.5, 45.4 + 200 * 0.0001]);
	});

	it("avoids setData churn on every single step while syncing promptly on first line, count, or interval", () => {
		const buf = new BreadcrumbBuffer({
			maxPoints: 100,
			minStepM: 5,
			syncMinIntervalMs: 2000,
			syncMinPoints: 3,
		});

		// 1 point -> cannot form a LineString yet
		buf.append(25.5, 45.4);
		expect(buf.shouldSync(1000)).toBe(false);

		// 2nd point -> sync immediately so trail line appears
		buf.append(25.5, 45.4001);
		expect(buf.shouldSync(1000)).toBe(true);
		buf.markSynced(1000);
		expect(buf.shouldSync(1000)).toBe(false);

		// 3rd point shortly after -> throttled
		buf.append(25.5, 45.4002);
		expect(buf.shouldSync(1500)).toBe(false);

		// 4th point shortly after -> still throttled (2 pending < 3)
		buf.append(25.5, 45.4003);
		expect(buf.shouldSync(1900)).toBe(false);

		// 5th point -> 3 pending >= syncMinPoints -> triggers sync
		buf.append(25.5, 45.4004);
		expect(buf.shouldSync(1950)).toBe(true);
		buf.markSynced(1950);

		// 6th point -> after interval elapsed (>= 2000ms) -> triggers sync
		buf.append(25.5, 45.4005);
		expect(buf.shouldSync(3950)).toBe(true);
		buf.markSynced(3950);

		const fc = buf.toFeatureCollection();
		expect(fc.features).toHaveLength(1);
		expect(fc.features[0].geometry.type).toBe("LineString");
	});

	it("continues syncing after hitting maxPoints cap (version-based, not length-based)", () => {
		const buf = new BreadcrumbBuffer({
			maxPoints: 8,
			minStepM: 5,
			syncMinIntervalMs: 1000,
			syncMinPoints: 1,
		});
		let syncs = 0;
		for (let i = 0; i < 30; i++) {
			buf.append(25.5, 45.4 + i * 0.0001);
			if (buf.shouldSync(i * 1000)) {
				buf.markSynced(i * 1000);
				syncs++;
			}
		}
		expect(buf.length).toBeLessThanOrEqual(8);
		expect(syncs).toBe(29);
	});
});
