import { addMessages, init, locale } from "svelte-i18n";
import { render } from "svelte/server";
import { describe, expect, it } from "vitest";
import en from "#lib/i18n/locales/en.json" with { type: "json" };
import ro from "#lib/i18n/locales/ro.json" with { type: "json" };
import TrailheadStreetPreview from "./trailhead_street_preview.svelte";

addMessages("ro", ro);
addMessages("en", en);
init({ fallbackLocale: "ro", initialLocale: "ro" });

describe("TrailheadStreetPreview attribution (S0-11)", () => {
	it("credits every photo source and creator shown, not just photos[0]", () => {
		locale.set("ro");
		const html = render(TrailheadStreetPreview, {
			props: {
				initialPhotos: [
					{
						id: "kv-1",
						provider: "kartaview",
						thumbUrl: "https://example.com/kv1.jpg",
						fullUrl: "https://example.com/kv1_full.jpg",
						heading: 90,
						capturedAt: "2025-08-01",
						distanceM: 25,
						attribution: "© KartaView contributors (CC BY-SA 4.0)",
						creator: "ion_popescu",
					},
					{
						id: "mly-2",
						provider: "mapillary",
						thumbUrl: "https://example.com/mly2.jpg",
						fullUrl: "https://example.com/mly2_full.jpg",
						heading: 180,
						capturedAt: "2025-09-10",
						distanceM: 40,
						attribution: "© Mapillary contributors (CC BY-SA 4.0)",
						creator: "ana_munte",
					},
				],
			},
		}).body.replace(/<!--.*?-->/g, "");

		expect(html).toContain("© KartaView contributors (CC BY-SA 4.0)");
		expect(html).toContain("ion_popescu");
		expect(html).toContain("© Mapillary contributors (CC BY-SA 4.0)");
		expect(html).toContain("ana_munte");
		expect(html).toContain('data-testid="street-preview-attribution"');
		expect(html).toContain('data-testid="view-trailhead-btn"');
		expect(html).toContain("Vezi locul de plecare");
	});

	it("renders hiker start photos before street photos with credit and report button (MPL-2)", () => {
		locale.set("ro");
		const html = render(TrailheadStreetPreview, {
			props: {
				trailId: "trail_fagaras_1",
				initialHikerPhotos: [
					{
						id: "sp_1",
						trail: "trail_fagaras_1",
						author: "u_1",
						author_name: "Mihai Radu",
						photo_url: "/api/v1/files/trail_start_photos/sp_1/start.jpg",
						thumb_url: "/api/v1/files/trail_start_photos/sp_1/start.jpg?thumb=300x300",
						created: "2026-06-15T08:30:00Z",
						status: "visible",
					},
				],
				initialPhotos: [
					{
						id: "mly-987654",
						provider: "mapillary",
						thumbUrl: "https://example.com/mly987654.jpg",
						fullUrl: "https://example.com/mly987654_full.jpg",
						heading: 120,
						capturedAt: "2025-07-02",
						distanceM: 18,
						attribution: "© Mapillary contributors (CC BY-SA 4.0)",
						creator: "alex_mly",
					},
				],
			},
		}).body.replace(/<!--.*?-->/g, "");

		const hikerIdx = html.indexOf("Poză de la Mihai Radu · 2026-06-15");
		const mapillaryIdx = html.indexOf("Poză de pe Mapillary · alex_mly · 2025-07-02");
		expect(hikerIdx).toBeGreaterThan(-1);
		expect(mapillaryIdx).toBeGreaterThan(hikerIdx);
		expect(html).toContain('data-testid="report-start-photo-btn"');
		expect(html).toContain("Raportează");
		expect(html).toContain('data-testid="view-trailhead-btn"');
	});

	it("renders Mapillary start metadata card with safe deep link when only mapillaryStart is present", () => {
		locale.set("ro");
		const html = render(TrailheadStreetPreview, {
			props: {
				trailId: "trail_bucegi_2",
				mapillaryStart: {
					image_id: "1234567890",
					lat: 45.41,
					lon: 25.49,
					captured_at: "2025-10-03",
					creator_username: "elena_trail",
				},
			},
		}).body.replace(/<!--.*?-->/g, "");

		expect(html).toContain('data-testid="view-trailhead-btn"');
		expect(html).toContain("Poză de pe Mapillary · elena_trail · 2025-10-03");
		expect(html).toContain("https://www.mapillary.com/app/?pKey=1234567890");
		expect(html).toContain("Deschide pe Mapillary");
	});
});
