import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";

const WEB_ROOT = path.resolve(import.meta.dirname, "../../..");
const WEB_SRC = path.join(WEB_ROOT, "src");
const LOCALES_DIR = path.join(WEB_SRC, "lib/i18n/locales");

const URL_RE = /https?:\/\/\S+/gi;
const LEGACY_BRAND_LOCALE_RE = /\b(wanderer\w*|culmi|urmea)\b/i;
const WRONG_CASE_HIIKO_RE = /\bHiiko\b|\bHIIKO\b/;
const LEGACY_TITLE_BRAND_RE = /(?:wanderer\s*\||\|\s*wanderer\b|\|\s*Trasee\s+Rom[aâ]nia)/i;

function walkFiles(dir: string, predicate: (filePath: string) => boolean, acc: string[] = []): string[] {
	if (!fs.existsSync(dir)) return acc;
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			walkFiles(full, predicate, acc);
		} else if (predicate(full)) {
			acc.push(full);
		}
	}
	return acc;
}

function stripUrls(input: string): string {
	return input.replace(URL_RE, "");
}

describe("RD10 Web brand rollout & IBMPlexSans removal", () => {
	it("cleans all 15 locale JSON files of legacy brand names and wrong-case hiiko", () => {
		const files = fs
			.readdirSync(LOCALES_DIR)
			.filter((name) => name.endsWith(".json"))
			.sort();

		expect(files.length).toBe(15);

		const violations: string[] = [];
		for (const file of files) {
			const raw = fs.readFileSync(path.join(LOCALES_DIR, file), "utf8");
			const parsed = JSON.parse(raw) as Record<string, unknown>;

			for (const [key, value] of Object.entries(parsed)) {
				if (typeof value !== "string") continue;
				const nonUrlText = stripUrls(value);
				if (LEGACY_BRAND_LOCALE_RE.test(nonUrlText)) {
					violations.push(`${file}:${key} contains legacy brand -> ${JSON.stringify(value)}`);
				}
				if (WRONG_CASE_HIIKO_RE.test(nonUrlText)) {
					violations.push(`${file}:${key} contains non-lowercase hiiko -> ${JSON.stringify(value)}`);
				}
			}
		}

		expect(violations).toEqual([]);
	});

	it("updates web/src/app.html metadata to hiiko with forest theme-color and OG tags", () => {
		const html = fs.readFileSync(path.join(WEB_SRC, "app.html"), "utf8");

		expect(html).toMatch(/<meta\s+name="apple-mobile-web-app-title"\s+content="hiiko"\s*\/?>/);
		expect(html).toMatch(/<meta\s+name="theme-color"\s+content="#1F5A4E"\s*\/?>/i);
		expect(html).toMatch(/<meta\s+property="og:site_name"\s+content="hiiko"\s*\/?>/);
		expect(html).toMatch(/<meta\s+property="og:image"\s+content="\/og-hiiko\.png"\s*\/?>/);

		expect(html).not.toMatch(/Trasee\s+RO|Trasee\s+Rom[aâ]nia|\bWanderer\b|\bCulmi\b|\bUrmea\b/i);
	});

	it("updates web/static/manifest.json to hiiko branding and dark-forest palette", () => {
		const raw = fs.readFileSync(path.join(WEB_ROOT, "static/manifest.json"), "utf8");
		const manifest = JSON.parse(raw) as Record<string, unknown>;

		expect(manifest.name).toBe("hiiko");
		expect(manifest.short_name).toBe("hiiko");
		expect(manifest.theme_color).toBe("#1F5A4E");
		expect(manifest.background_color).toBe("#0F1A17");
	});

	it("ships hiiko wordmark SVG and OG preview image in web/static", () => {
		const wordmarkPath = path.join(WEB_ROOT, "static/brand/hiiko_wordmark.svg");
		const ogImagePath = path.join(WEB_ROOT, "static/og-hiiko.png");

		expect(fs.existsSync(wordmarkPath), "missing static/brand/hiiko_wordmark.svg").toBe(true);
		expect(fs.existsSync(ogImagePath), "missing static/og-hiiko.png").toBe(true);
		expect(fs.statSync(wordmarkPath).size).toBeGreaterThan(100);
		expect(fs.statSync(ogImagePath).size).toBeGreaterThan(1_000);
	});

	it("removes legacy brand suffixes and visible strings from Svelte routes and components", () => {
		const svelteFiles = [
			...walkFiles(path.join(WEB_SRC, "routes"), (p) => p.endsWith(".svelte")),
			...walkFiles(path.join(WEB_SRC, "lib/components"), (p) => p.endsWith(".svelte")),
		];

		expect(svelteFiles.length).toBeGreaterThan(20);

		const violations: string[] = [];
		for (const file of svelteFiles) {
			const rel = path.relative(WEB_ROOT, file);
			const content = fs.readFileSync(file, "utf8");
			const nonUrl = stripUrls(content);
			if (LEGACY_TITLE_BRAND_RE.test(nonUrl)) {
				violations.push(`${rel} contains legacy title suffix`);
			}
		}
		expect(violations).toEqual([]);

		const layoutSrc = fs.readFileSync(path.join(WEB_SRC, "routes/+layout.svelte"), "utf8");
		expect(layoutSrc).toContain("accessing hiiko");
		expect(layoutSrc).not.toContain("accessing wanderer");

		const verifySrc = fs.readFileSync(
			path.join(WEB_SRC, "routes/auth/confirm-verification/[token]/+page.svelte"),
			"utf8",
		);
		expect(verifySrc).toContain("Enjoy using hiiko");
		expect(verifySrc).not.toContain("Enjoy using wanderer");

		const installSrc = fs.readFileSync(path.join(WEB_SRC, "routes/install/+page.svelte"), "utf8");
		expect(installSrc).toContain('<MetaTags title="Instalează hiiko pe iPhone & Android" />');
		expect(installSrc).toContain('alt="hiiko"');
		expect(installSrc).not.toContain("Trasee România");
		// GitHub release asset filenames must stay intact
		expect(installSrc).toContain("TraseeRomania-Android-arm64.apk");
		expect(installSrc).toContain("TraseeRomania-Android.apk");
		expect(installSrc).toContain("TraseeRomania-iOS-unsigned.ipa");
	});

	it("eliminates IBMPlexSans from web/src and web/static and uses Figtree for PDF and map rendering", () => {
		const allowedSelfRefs = new Set([
			path.resolve(WEB_SRC, "lib/i18n/brand_rollout_rd10.test.ts"),
			path.resolve(WEB_SRC, "lib/util/static_assets_budget.test.ts"),
		]);

		const allSrcFiles = walkFiles(WEB_SRC, () => true);
		const ibmHits: string[] = [];
		for (const file of allSrcFiles) {
			if (allowedSelfRefs.has(path.resolve(file))) continue;
			const content = fs.readFileSync(file, "utf8");
			if (content.includes("IBMPlexSans")) {
				ibmHits.push(path.relative(WEB_ROOT, file));
			}
		}

		expect(ibmHits).toEqual([]);
		expect(fs.existsSync(path.join(WEB_ROOT, "static/fonts/IBMPlexSans"))).toBe(false);

		expect(fs.existsSync(path.join(WEB_SRC, "lib/assets/fonts/Figtree-Regular-normal.js"))).toBe(
			true,
		);
		expect(fs.existsSync(path.join(WEB_SRC, "lib/assets/fonts/Figtree-SemiBold-bold.js"))).toBe(
			true,
		);
		expect(
			fs.existsSync(path.join(WEB_SRC, "lib/assets/fonts/IBMPlexSans-Regular-normal.js")),
		).toBe(false);
		expect(
			fs.existsSync(path.join(WEB_SRC, "lib/assets/fonts/IBMPlexSans-SemiBold-bold.js")),
		).toBe(false);

		const salvamontSrc = fs.readFileSync(
			path.join(WEB_SRC, "lib/vendor/maplibre-layer-manager/salvamont-layer.ts"),
			"utf8",
		);
		expect(salvamontSrc).toContain("font-family:Figtree,system-ui,sans-serif");
		expect(salvamontSrc).toContain("#142420");
		expect(salvamontSrc).not.toContain("#242734");
	});
});
