import { describe, expect, it } from "vitest";
import { icons } from "#lib/util/icon_util.ts";
import { WaypointCreateSchema, WaypointUpdateSchema } from "./waypoint_schema";

describe("WaypointCreateSchema & WaypointUpdateSchema (WEB-11)", () => {
	const baseCreate = {
		lat: 45.4,
		lon: 25.5,
		author: "123456789012345",
	};

	it("accepts every existing FontAwesome icon slug from icon_util.ts", () => {
		for (const slug of icons) {
			const createRes = WaypointCreateSchema.safeParse({ ...baseCreate, icon: slug });
			expect(createRes.success, `create failed for slug: ${slug}`).toBe(true);
			const updateRes = WaypointUpdateSchema.safeParse({ icon: slug });
			expect(updateRes.success, `update failed for slug: ${slug}`).toBe(true);
		}
	});

	it("rejects empty, uppercase, overly long, or injection-like icon slugs", () => {
		for (const bad of [
			"",
			"Mountain",
			"mountain_sun",
			'circle" onclick="alert(1)',
			"a".repeat(65),
			"-circle",
			"circle-",
			"a--b",
		]) {
			expect(WaypointCreateSchema.safeParse({ ...baseCreate, icon: bad }).success).toBe(false);
			expect(WaypointUpdateSchema.safeParse({ icon: bad }).success).toBe(false);
		}
	});

	it("allows omitted icon on create and update", () => {
		expect(WaypointCreateSchema.safeParse(baseCreate).success).toBe(true);
		const updateRes = WaypointUpdateSchema.safeParse({ name: "Hut" });
		expect(updateRes.success).toBe(true);
	});
});
