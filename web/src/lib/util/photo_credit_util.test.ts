import { describe, expect, it } from "vitest";
import {
	cleanMassifLabel,
	isIllustrativeCredit,
	isPexelsCredit,
	isUnsplashCredit,
	resolveTrailHeaderPhotos,
	withUnsplashUtm,
} from "./photo_credit_util";

describe("photo_credit_util (P-8)", () => {
	describe("withUnsplashUtm", () => {
		it("appends utm_source=hiiko&utm_medium=referral on unsplash.com and subdomains", () => {
			const root = withUnsplashUtm("https://unsplash.com/@ionpopescu");
			expect(root).toBe(
				"https://unsplash.com/@ionpopescu?utm_source=hiiko&utm_medium=referral",
			);

			const sub = withUnsplashUtm("https://images.unsplash.com/photo-123?auto=format");
			expect(sub).toBe(
				"https://images.unsplash.com/photo-123?auto=format&utm_source=hiiko&utm_medium=referral",
			);
		});

		it("preserves non-Unsplash safe http(s) URLs untouched and rejects unsafe schemes", () => {
			expect(withUnsplashUtm("https://www.pexels.com/photo/123/")).toBe(
				"https://www.pexels.com/photo/123/",
			);
			expect(withUnsplashUtm("https://notunsplash.com/photo")).toBe(
				"https://notunsplash.com/photo",
			);
			expect(withUnsplashUtm("javascript:alert(1)")).toBeUndefined();
			expect(withUnsplashUtm("data:text/html,boom")).toBeUndefined();
			expect(withUnsplashUtm("")).toBeUndefined();
			expect(withUnsplashUtm(null)).toBeUndefined();
		});
	});

	describe("credit classifiers", () => {
		it("identifies illustrative credits and returns false for place or missing match", () => {
			expect(isIllustrativeCredit({ match: "illustrative" })).toBe(true);
			expect(isIllustrativeCredit({ match: " ILLUSTRATIVE " })).toBe(true);
			expect(isIllustrativeCredit({ match: "place" })).toBe(false);
			expect(isIllustrativeCredit({})).toBe(false);
			expect(isIllustrativeCredit(null)).toBe(false);
			expect(isIllustrativeCredit(undefined)).toBe(false);
		});

		it("identifies Unsplash and Pexels credits by source_name or host", () => {
			expect(isUnsplashCredit({ source_name: "Unsplash" })).toBe(true);
			expect(isUnsplashCredit({ source_url: "https://unsplash.com/photos/abc" })).toBe(true);
			expect(isUnsplashCredit({ image_url: "https://images.unsplash.com/photo-1" })).toBe(true);
			expect(isUnsplashCredit({ source_name: "Wikimedia Commons" })).toBe(false);

			expect(isPexelsCredit({ source_name: "Pexels" })).toBe(true);
			expect(isPexelsCredit({ source_url: "https://www.pexels.com/photo/42/" })).toBe(true);
			expect(isPexelsCredit({ author_url: "https://pexels.com/@ana" })).toBe(true);
			expect(isPexelsCredit({ source_name: "Unsplash" })).toBe(false);
		});
	});

	describe("cleanMassifLabel", () => {
		it("strips leading Munții / Muntii prefixes without duplicating them", () => {
			expect(cleanMassifLabel("Munții Făgăraș")).toBe("Făgăraș");
			expect(cleanMassifLabel("Munții Munții Bucegi")).toBe("Bucegi");
			expect(cleanMassifLabel("  muntii Apuseni  ")).toBe("Apuseni");
			expect(cleanMassifLabel("Piatra Craiului")).toBe("Piatra Craiului");
			expect(cleanMassifLabel("Munții ")).toBe("");
			expect(cleanMassifLabel("Munții")).toBe("");
			expect(cleanMassifLabel("")).toBe("");
			expect(cleanMassifLabel(undefined)).toBe("");
		});
	});

	describe("resolveTrailHeaderPhotos", () => {
		it("prepends uploaded photos and appends validated hotlink image_url entries", () => {
			const trail = {
				id: "tr_1",
				collectionId: "trails",
				photos: ["local_a.jpg"],
				photo_credits: [
					{
						author: "Jane",
						source_name: "Unsplash",
						hotlink_required: true,
						image_url: "https://images.unsplash.com/photo-1?w=1200",
					},
					{
						author: "Bad",
						hotlink_required: true,
						image_url: "javascript:alert(1)",
					},
					{
						author: "NonHotlink",
						hotlink_required: false,
						image_url: "https://example.com/ignored.jpg",
					},
				],
			};

			const urls = resolveTrailHeaderPhotos(trail, ["/fallback.svg"]);
			expect(urls).toEqual([
				"/api/v1/files/trails/tr_1/local_a.jpg?thumb=600x0",
				"https://images.unsplash.com/photo-1?w=1200",
			]);
		});

		it("returns hotlink photos even when trail.photos is empty, and fallback when both are empty", () => {
			const hotlinkOnly = {
				id: "tr_2",
				collectionId: "trails",
				photos: [],
				photo_credits: [
					{
						author: "Ana",
						hotlink_required: true,
						image_url: "https://images.unsplash.com/photo-2",
					},
				],
			};
			expect(resolveTrailHeaderPhotos(hotlinkOnly, ["/fallback.svg"])).toEqual([
				"https://images.unsplash.com/photo-2",
			]);

			expect(
				resolveTrailHeaderPhotos(
					{ id: "tr_3", collectionId: "trails", photos: [], photo_credits: [] },
					["/fallback.svg"],
				),
			).toEqual(["/fallback.svg"]);
		});
	});
});
