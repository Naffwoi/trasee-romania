import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it, vi } from "vitest";
import en from "../lib/i18n/locales/en.json";
import ro from "../lib/i18n/locales/ro.json";

vi.mock("$app/env/public", () => ({
	PUBLIC_PRIVATE_INSTANCE: "true",
}));
vi.mock("$app/env", () => ({
	browser: false,
	dev: false,
}));

import { isRouteProtected } from "#lib/util/authorization_util.ts";
import { load as loadComunitate } from "./comunitate/+page.ts";

const ROUTES_DIR = resolve(import.meta.dirname);
const BANNED_SAFETY_RE = /satelit|overdue|întârziere automată|avalanș/i;
const BANNED_TRAIL_COUNT_RE = /1\s*[.,]?\s*200\+?\s*trasee/i;

function readRouteFile(relPath: string): string {
	return readFileSync(resolve(ROUTES_DIR, relPath), "utf8");
}

function siteEntries(locale: Record<string, unknown>): Array<[string, string]> {
	return Object.entries(locale).filter(
		(entry): entry is [string, string] =>
			entry[0].startsWith("site-") && typeof entry[1] === "string",
	);
}

describe("RD9 public route authorization", () => {
	it("allows public access to /comunitate, /aplicatia, /siguranta, and /api/v1/community/reels", () => {
		expect(isRouteProtected(new URL("https://hiiko.ro/comunitate"))).toBe(false);
		expect(isRouteProtected(new URL("https://hiiko.ro/aplicatia"))).toBe(false);
		expect(isRouteProtected(new URL("https://hiiko.ro/siguranta"))).toBe(false);
		expect(isRouteProtected(new URL("https://hiiko.ro/api/v1/community/reels"))).toBe(false);
		expect(
			isRouteProtected(new URL("https://hiiko.ro/api/v1/community/reels?tab=country&limit=18")),
		).toBe(false);
		expect(isRouteProtected(new URL("https://hiiko.ro/settings"))).toBe(true);
	});
});

describe("RD9 site honesty copy checks", () => {
	it("contains zero banned claims across site-* keys in ro.json and en.json", () => {
		for (const [lang, locale] of [
			["ro.json", ro as Record<string, unknown>],
			["en.json", en as Record<string, unknown>],
		] as const) {
			const entries = siteEntries(locale);
			expect(entries.length, `${lang} should define site-* keys`).toBeGreaterThan(20);
			for (const [key, value] of entries) {
				expect(value, `${lang} key "${key}" matched banned safety regex`).not.toMatch(
					BANNED_SAFETY_RE,
				);
				expect(value, `${lang} key "${key}" matched fake trail count regex`).not.toMatch(
					BANNED_TRAIL_COUNT_RE,
				);
			}
		}
	});

	it.each([
		"aplicatia/+page.svelte",
		"siguranta/+page.svelte",
		"comunitate/+page.svelte",
		"+page.svelte",
	])("contains zero banned claims in routes/%s", (relPath) => {
		const src = readRouteFile(relPath);
		expect(src).not.toMatch(BANNED_SAFETY_RE);
		expect(src).not.toMatch(BANNED_TRAIL_COUNT_RE);
	});

	it("siguranta/+page.svelte includes Salvamont official link, phone 0725 826 668, and site-salvamont-* keys", () => {
		const src = readRouteFile("siguranta/+page.svelte");
		expect(src).toContain("https://www.salvamontromania.ro/");
		expect(src).toContain("0725 826 668");
		expect(src).toContain("tel:0725826668");
		expect(src).toContain("tel:112");
		expect(src).toContain("site-salvamont-heading");
		expect(src).toContain("site-salvamont-interventions-value");
		expect(src).toContain("site-salvamont-interventions-label");
		expect(src).toContain("site-salvamont-rescued-value");
		expect(src).toContain("site-salvamont-rescued-label");
		expect(src).toContain("site-salvamont-source-label");
	});
});

describe("RD9 /comunitate loader", () => {
	it("fetches /api/v1/community/reels?tab=country&limit=18 and parses response", async () => {
		const sampleItem = {
			id: "log1:0",
			summitLogId: "log1",
			trailId: "trail1",
			trailName: "Vârful Omu",
			location: "Bucegi",
			photoUrl: "/api/v1/files/summit_logs/log1/photo.jpg",
			photoIndex: 0,
			photoCount: 1,
			polyline: "",
			showStart: false,
			activityType: "hike",
			authorId: "actor1",
			authorName: "Ioana",
			authorHandle: "ioana",
			authorAvatar: "",
			created: "2026-11-26T10:00:00Z",
			distanceM: 12400,
			elevationGainM: 890,
			durationS: 16200,
			text: "Vreme senină pe creastă.",
			likeCount: 7,
			likedByMe: false,
			commentCount: 2,
		};
		const fetchMock = vi.fn<typeof fetch>(async () =>
			Response.json({
				items: [sampleItem],
				nextCursor: "cursor-2",
				hasMore: true,
			}),
		);

		const result = await loadComunitate({ fetch: fetchMock } as never);

		expect(fetchMock).toHaveBeenCalledWith("/api/v1/community/reels?tab=country&limit=18", {
			headers: { Accept: "application/json" },
		});
		expect(result).toEqual({
			items: [sampleItem],
			nextCursor: "cursor-2",
			hasMore: true,
			loadError: false,
		});
	});

	it("returns graceful empty fallback on non-OK response or exception", async () => {
		const fetch500 = vi.fn<typeof fetch>(async () => new Response("server error", { status: 500 }));
		const res500 = await loadComunitate({ fetch: fetch500 } as never);
		expect(res500).toEqual({
			items: [],
			nextCursor: "",
			hasMore: false,
			loadError: true,
		});

		const fetchThrow = vi.fn<typeof fetch>(async () => {
			throw new Error("network down");
		});
		const resThrow = await loadComunitate({ fetch: fetchThrow } as never);
		expect(resThrow).toEqual({
			items: [],
			nextCursor: "",
			hasMore: false,
			loadError: true,
		});
	});
});

describe("RD9 auth pages 360px responsiveness", () => {
	it.each(["login/+page.svelte", "register/+page.svelte"])(
		"removes fixed w-[28rem] and w-80 widths in routes/%s",
		(relPath) => {
			const src = readRouteFile(relPath);
			expect(src).not.toContain("w-[28rem]");
			expect(src).not.toMatch(/\bw-80\b/);
		},
	);
});
