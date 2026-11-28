import { describe, expect, it } from "vitest";
import { buildMapillaryFieldPhotosOverlaySpec } from "./dynamic_raster_overlays";
import { defaultMapState, overlays } from "#lib/vendor/maplibre-layer-manager/layers.ts";

describe("Mapillary field photos overlay (MPL-4)", () => {
	it("returns empty sources and layers when Mapillary token is blank", () => {
		for (const blank of ["", "   ", "\t\n"]) {
			const spec = buildMapillaryFieldPhotosOverlaySpec(blank);
			expect(spec.version).toBe(8);
			expect(spec.sources).toEqual({});
			expect(spec.layers).toEqual([]);
		}
	});

	it("builds mly1_public vector tile spec with minzoom 14 and #4A9183 sequence/image layers", () => {
		const spec = buildMapillaryFieldPhotosOverlaySpec("MLY|test_token_123");
		expect(spec.version).toBe(8);
		expect(spec.name).toBe("fieldPhotos");

		const src = spec.sources.mapillaryFieldPhotos as {
			type: string;
			tiles: string[];
			minzoom: number;
			maxzoom: number;
			attribution: string;
		};
		expect(src).toBeDefined();
		expect(src.type).toBe("vector");
		expect(src.minzoom).toBe(14);
		expect(src.tiles[0]).toContain("tiles.mapillary.com/maps/vtp/mly1_public/2/{z}/{x}/{y}");
		expect(src.tiles[0]).toContain("access_token=MLY%7Ctest_token_123");
		expect(src.attribution).toContain("Mapillary");

		const seqLayer = spec.layers.find((l) => l.type === "line") as
			| {
					id: string;
					type: string;
					source: string;
					"source-layer": string;
					minzoom: number;
					paint: Record<string, unknown>;
			  }
			| undefined;
		expect(seqLayer).toBeDefined();
		expect(seqLayer?.source).toBe("mapillaryFieldPhotos");
		expect(seqLayer?.["source-layer"]).toBe("sequence");
		expect(seqLayer?.minzoom).toBe(14);
		expect(seqLayer?.paint["line-color"]).toBe("#4A9183");

		const imgLayer = spec.layers.find((l) => l.type === "circle") as
			| {
					id: string;
					type: string;
					source: string;
					"source-layer": string;
					minzoom: number;
					paint: Record<string, unknown>;
			  }
			| undefined;
		expect(imgLayer).toBeDefined();
		expect(imgLayer?.source).toBe("mapillaryFieldPhotos");
		expect(imgLayer?.["source-layer"]).toBe("image");
		expect(imgLayer?.minzoom).toBe(14);
		expect(imgLayer?.paint["circle-color"]).toBe("#4A9183");
	});

	it("registers fieldPhotos in overlays and defaults it to false in defaultMapState", () => {
		expect(overlays.fieldPhotos).toBeDefined();
		expect(defaultMapState.overlays.fieldPhotos).toBe(false);
	});
});
