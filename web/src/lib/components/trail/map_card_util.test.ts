import { describe, expect, it, vi } from "vitest";
import { Trail } from "#lib/models/trail.ts";
import { rankBestTrails, trailSubtitleLine } from "./map_card_util.ts";

vi.mock("$app/navigation", () => ({
	goto: vi.fn(),
}));

vi.mock("$app/state", () => ({
	page: { data: { settings: { unit: "metric" } } },
}));

vi.mock("#lib/stores/trail_like_store.ts", () => ({
	trail_like_create: vi.fn(),
	trail_like_delete: vi.fn(),
}));

vi.mock("#lib/stores/toast_store.svelte.ts", () => ({
	show_toast: vi.fn(),
}));

function makeTrail(overrides: Partial<Trail> & { id: string; name: string }): Trail {
	const trail = new Trail(overrides.name, {
		id: overrides.id,
		location: overrides.location,
		distance: overrides.distance,
		description: overrides.description,
		photos: overrides.photos,
		thumbnail: overrides.thumbnail,
		lat: overrides.lat,
		lon: overrides.lon,
	});
	if (overrides.like_count !== undefined) trail.like_count = overrides.like_count;
	if (overrides.polyline !== undefined) trail.polyline = overrides.polyline;
	if (overrides.train_accessible !== undefined) trail.train_accessible = overrides.train_accessible;
	if (overrides.rail_station_name !== undefined) trail.rail_station_name = overrides.rail_station_name;
	return trail;
}

describe("rankBestTrails", () => {
	it("ranks trails with real photos strictly ahead of photo-less or placeholder trails", () => {
		const noPhotoHighLikes = makeTrail({
			id: "no-photo",
			name: "Oameni și sare",
			like_count: 15,
			photos: [],
			description: "Descriere",
			distance: 10000,
		});
		const placeholderPhoto = makeTrail({
			id: "placeholder",
			name: "Traseu placeholder",
			like_count: 20,
			photos: ["wanderer_route_placeholder_123.png"],
			description: "Descriere",
			distance: 9000,
		});
		const realPhotoLowLikes = makeTrail({
			id: "real-low",
			name: "Jepii Mici",
			like_count: 1,
			photos: ["jepii.jpg"],
			description: "",
			distance: 0,
		});
		const realPhotoHighLikes = makeTrail({
			id: "real-high",
			name: "Bușteni – Cabana Omu",
			like_count: 8,
			photos: ["omu.jpg"],
			description: "Clasicul traseu spre Omu",
			distance: 14000,
		});

		const ranked = rankBestTrails([
			noPhotoHighLikes,
			placeholderPhoto,
			realPhotoLowLikes,
			realPhotoHighLikes,
		]);

		expect(ranked.map((t) => t.id)).toEqual([
			"real-high",
			"real-low",
			"placeholder",
			"no-photo",
		]);
	});

	it("breaks ties within the same photo tier by likes, then description + distance, then original order", () => {
		const a = makeTrail({
			id: "a",
			name: "A",
			like_count: 3,
			photos: ["a.jpg"],
			description: "",
			distance: 5000,
		});
		const b = makeTrail({
			id: "b",
			name: "B",
			like_count: 3,
			photos: ["b.jpg"],
			description: "Are descriere",
			distance: 5000,
		});
		const c = makeTrail({
			id: "c",
			name: "C",
			like_count: 3,
			photos: ["c.jpg"],
			description: "Tot cu descriere",
			distance: 6000,
		});
		const input = [a, b, c];

		const ranked = rankBestTrails(input);
		expect(ranked.map((t) => t.id)).toEqual(["b", "c", "a"]);
		// Does not mutate input
		expect(input.map((t) => t.id)).toEqual(["a", "b", "c"]);
	});
});

describe("trailSubtitleLine", () => {
	const t = (key: string, opts?: { values?: Record<string, string | number> }) =>
		key === "map-start-from-place" ? `Start ${opts?.values?.place}` : key;

	it("formats likes, resolved massif, and rail station (Bucegi instead of Bușteni)", () => {
		const trail = makeTrail({
			id: "t1",
			name: "Bușteni – Cabana Omu",
			location: "Bușteni",
			lat: 45.4458,
			lon: 25.4563,
			like_count: 4,
			train_accessible: true,
			rail_station_name: "Bușteni",
		});
		expect(trailSubtitleLine(trail, t)).toBe("♥ 4 · Bucegi · Start Bușteni");
	});

	it("falls back to cleaned location when trail has no coordinates", () => {
		const trail = makeTrail({
			id: "t2",
			name: "Traseu local",
			location: "Munții Apuseni",
			like_count: 0,
		});
		expect(trailSubtitleLine(trail, t)).toBe("Apuseni");
	});
});
