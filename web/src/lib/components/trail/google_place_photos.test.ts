import { render } from "svelte/server";
import { describe, expect, it } from "vitest";
import GooglePlacePhotos from "./google_place_photos.svelte";

describe("GooglePlacePhotos", () => {
	it("renders Google Maps badge, photographer attribution links, rating, and proxyUrl", () => {
		const html = render(GooglePlacePhotos, {
			props: {
				trailId: "vf_casa_zmeului_vadu_crisului",
				googlePlaceId: "ChIJyV6mATaFSEcRXZsS1JZGsBI",
				initialData: {
					configured: true,
					googleMapsUri: "https://maps.google.com/?cid=101",
					rating: 4.9,
					userRatingCount: 156,
					photos: [
						{
							name: "places/ChIJyV6mATaFSEcRXZsS1JZGsBI/photos/p1",
							widthPx: 1600,
							heightPx: 1200,
							authorName: "Ion Popescu",
							authorUri: "https://maps.google.com/maps/contrib/111",
							googleMapsUri: "https://maps.google.com/?cid=101",
							rating: 4.9,
							userRatingCount: 156,
							proxyUrl:
								"/api/v1/trails/vf_casa_zmeului_vadu_crisului/google-photos/media?name=places%2FChIJyV6mATaFSEcRXZsS1JZGsBI%2Fphotos%2Fp1&maxWidthPx=1200",
						},
						{
							name: "places/ChIJyV6mATaFSEcRXZsS1JZGsBI/photos/p2",
							widthPx: 1200,
							heightPx: 900,
							authorName: "Unsafe Author",
							authorUri: "javascript:alert(1)",
							proxyUrl:
								"/api/v1/trails/vf_casa_zmeului_vadu_crisului/google-photos/media?name=places%2FChIJyV6mATaFSEcRXZsS1JZGsBI%2Fphotos%2Fp2&maxWidthPx=1200",
						},
					],
				},
			},
		}).body.replace(/<!--.*?-->/g, "");

		expect(html).toContain("Google Maps");
		expect(html).toContain("4.9");
		expect(html).toContain("(156)");
		expect(html).toContain("https://maps.google.com/?cid=101");
		expect(html).toContain("Ion Popescu");
		expect(html).toContain("https://maps.google.com/maps/contrib/111");
		expect(html).toContain(
			"/api/v1/trails/vf_casa_zmeului_vadu_crisului/google-photos/media?name=places%2FChIJyV6mATaFSEcRXZsS1JZGsBI%2Fphotos%2Fp1&amp;maxWidthPx=1200",
		);
		expect(html).toContain("Unsafe Author");
		expect(html).not.toContain("javascript:alert(1)");
	});

	it("renders nothing when unconfigured or photos list is empty", () => {
		const html = render(GooglePlacePhotos, {
			props: {
				trailId: "trail_1",
				googlePlaceId: "ChIJ123",
				initialData: { configured: false, photos: [] },
			},
		}).body.replace(/<!--.*?-->/g, "");

		expect(html.trim()).toBe("");
	});
});
