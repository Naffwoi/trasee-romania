import { describe, expect, it } from "vitest";
import { encodePolyline } from "#lib/util/polyline_util.ts";
import {
	K_MAX_MASSIF_ANCHOR_DISTANCE_M,
	RO_MASSIFS,
	massifFor,
	resolveTrailMassifName,
	resolveWeatherPointLabel,
} from "./massif_util";

describe("massif_util", () => {
	it("loads all 32 Romanian massifs with valid anchors and 15 km cap", () => {
		expect(K_MAX_MASSIF_ANCHOR_DISTANCE_M).toBe(15_000);
		expect(RO_MASSIFS).toHaveLength(32);
		expect(massifFor(45.44572, 25.45628)?.id).toBe("bucegi");
		expect(massifFor(45.52453, 25.21453)?.id).toBe("piatra_craiului");
	});

	it("returns null when coordinates are > 15 km from any anchor or invalid", () => {
		// Cluj-Napoca city centre
		expect(massifFor(46.7712, 23.6236)).toBeNull();
		// Bucharest
		expect(massifFor(44.4268, 26.1025)).toBeNull();
		expect(massifFor(Number.NaN, 25.45628)).toBeNull();
		expect(massifFor(0, 0)).toBeNull();
	});

	it("resolves Bușteni–Omu with location='Bușteni' to 'Bucegi' via polyline midpoint", () => {
		const polyline = encodePolyline(
			[
				[45.4112, 25.5369], // Bușteni
				[45.435, 25.49], // Valea Cerbului midpoint
				[45.44572, 25.45628], // Cabana / Vf. Omu
			],
			5,
		);
		expect(
			resolveTrailMassifName({
				name: "Bușteni – Cabana Omu",
				location: "Bușteni",
				lat: 45.4112,
				lon: 25.5369,
				polyline,
			}),
		).toBe("Bucegi");
	});

	it("resolves Sinaia–Piatra Arsă to 'Bucegi' via bounding box or start point", () => {
		expect(
			resolveTrailMassifName({
				name: "Sinaia – Cabana Piatra Arsă",
				location: "Sinaia",
				min_lat: 45.35,
				max_lat: 45.409,
				min_lon: 25.48,
				max_lon: 25.55,
			}),
		).toBe("Bucegi");
	});

	it("resolves Zărnești–La Om to 'Piatra Craiului'", () => {
		const polyline = encodePolyline(
			[
				[45.559, 25.318], // Zărnești
				[45.535, 25.25], // Prăpăstiile / Curmătura
				[45.52453, 25.21453], // Vârful La Om
			],
			5,
		);
		expect(
			resolveTrailMassifName({
				name: "Zărnești – Vârful La Om",
				location: "Zărnești",
				polyline,
			}),
		).toBe("Piatra Craiului");
	});

	it("resolves massif from GPX track points and _geo search results", () => {
		expect(
			resolveTrailMassifName({
				name: "Ascensiune Peleaga",
				location: "Hunedoara",
				expand: {
					gpx: {
						trk: [
							{
								trkseg: [
									{
										trkpt: [
											{ $: { lat: 45.35, lon: 22.88 } },
											{ $: { lat: 45.36619, lon: 22.89389 } },
										],
									},
								],
							},
						],
					},
				},
			}),
		).toBe("Retezat");

		expect(
			resolveTrailMassifName({
				name: "Circuit Caraiman",
				location: "Bușteni",
				_geo: { lat: 45.41614, lng: 25.48789 },
			}),
		).toBe("Bucegi");
	});

	it("falls back to cleanMassifLabel(trail.location) when > 15 km from any massif anchor", () => {
		expect(
			resolveTrailMassifName({
				name: "Cheile Turenilor",
				location: "Munții Trascău",
				lat: 46.7712,
				lon: 23.6236,
			}),
		).toBe("Trascău");

		expect(
			resolveTrailMassifName({
				name: "Plimbare urbană",
				location: "Cluj-Napoca",
				lat: 46.7712,
				lon: 23.6236,
			}),
		).toBe("Cluj-Napoca");
	});

	describe("resolveWeatherPointLabel", () => {
		it("formats cabin/shelter destinations with 'la' and peaks with 'pe'", () => {
			expect(
				resolveWeatherPointLabel(
					{ name: "Bușteni – Cabana Omu", location: "Bușteni", max_ele: 2505 },
					"Bucegi",
				),
			).toBe("Vremea la Cabana Omu");

			expect(
				resolveWeatherPointLabel(
					{ name: "Bușteni - Vf. Omu", location: "Bușteni", max_ele: 2505 },
					"Bucegi",
				),
			).toBe("Vremea pe Vf. Omu");

			expect(
				resolveWeatherPointLabel(
					{ name: "Bușteni – Vârful Omu", location: "Bușteni", max_ele: 2505 },
					"Bucegi",
				),
			).toBe("Vremea pe Vârful Omu");

			expect(
				resolveWeatherPointLabel(
					{ name: "Sinaia – Cabana Piatra Arsă", location: "Sinaia", max_ele: 1950 },
					"Bucegi",
				),
			).toBe("Vremea la Cabana Piatra Arsă");

			expect(
				resolveWeatherPointLabel(
					{ name: "Zărnești – La Om", location: "Zărnești", max_ele: 2238 },
					"Piatra Craiului",
				),
			).toBe("Vremea pe La Om");
		});

		it("supports English headings and reversed town order", () => {
			expect(
				resolveWeatherPointLabel(
					{ name: "Cabana Omu – Bușteni", location: "Bușteni", max_ele: 2505 },
					"Bucegi",
					"en",
				),
			).toBe("Weather at Cabana Omu");

			expect(
				resolveWeatherPointLabel(
					{ name: "Bușteni – Vf. Omu (via Valea Cerbului)", location: "Bușteni", max_ele: 2505 },
					"Bucegi",
					"en",
				),
			).toBe("Weather on Vf. Omu");
		});

		it("falls back to massifLabel and never emits a valley town at high mountain elevation", () => {
			expect(
				resolveWeatherPointLabel(
					{ name: "Traseu pe platou", location: "Bușteni", max_ele: 2200 },
					"Bucegi",
				),
			).toBe("Vremea în Bucegi");

			expect(
				resolveWeatherPointLabel(
					{ name: "Traseu alpin", location: "Bușteni", max_ele: 2300 },
					"Bușteni",
				),
			).toBe("Vremea pe traseu");
		});
	});
});
