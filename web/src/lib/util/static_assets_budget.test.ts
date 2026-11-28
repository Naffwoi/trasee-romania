import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";

const WEB_ROOT = path.resolve(import.meta.dirname, "../../..");

describe("Phase 4 static font, CSS, and map style budgets", () => {
	it("replaces @fortawesome/fontawesome-free/css/all.min.css and raw-only TTF @font-face rules in app.css", () => {
		const css = fs.readFileSync(path.join(WEB_ROOT, "src/css/app.css"), "utf8");
		expect(css).not.toContain("fontawesome-free/css/all.min.css");
		expect(css).toContain("fontawesome-free/css/fontawesome.min.css");
		expect(css).toContain("fontawesome-free/css/solid.min.css");
		expect(css).toContain("fontawesome-free/css/regular.min.css");
		expect(css).toContain("font-display: swap");
		expect(css).toContain('format("woff2")');
		expect(css).not.toContain("IBMPlexSans");
	});

	it("eliminates all fa-brands classes from Svelte templates and exposes arm64 split APK primary button", () => {
		const navBar = fs.readFileSync(path.join(WEB_ROOT, "src/lib/components/nav_bar.svelte"), "utf8");
		const installPage = fs.readFileSync(path.join(WEB_ROOT, "src/routes/install/+page.svelte"), "utf8");
		expect(navBar).not.toContain("fa-brands");
		expect(installPage).not.toContain("fa-brands");
		expect(installPage).toContain("TraseeRomania-Android-arm64.apk");
		expect(installPage).toContain("TraseeRomania-Android.apk");
	});

	it("ships compressed Figtree WOFF2 fonts (<95 KB each), removes IBMPlexSans, and keeps minified valid ofm.json (<95 KB)", () => {
		const requiredFigtreeWoff2 = [
			"Figtree-Regular-latin.woff2",
			"Figtree-Regular-latin-ext.woff2",
			"Figtree-Medium-latin.woff2",
			"Figtree-Medium-latin-ext.woff2",
			"Figtree-SemiBold-latin.woff2",
			"Figtree-SemiBold-latin-ext.woff2",
			"Figtree-Bold-latin.woff2",
			"Figtree-Bold-latin-ext.woff2",
			"Figtree-ExtraBold-latin.woff2",
			"Figtree-ExtraBold-latin-ext.woff2",
		];
		for (const file of requiredFigtreeWoff2) {
			const full = path.join(WEB_ROOT, "static/fonts/Figtree", file);
			expect(fs.existsSync(full), `missing ${file}`).toBe(true);
			const stat = fs.statSync(full);
			const minBytes = file.endsWith("-latin-ext.woff2") ? 5_000 : 10_000;
			expect(stat.size, `${file} unexpectedly small`).toBeGreaterThan(minBytes);
			expect(stat.size, `${file} exceeds 95 KB budget`).toBeLessThan(95_000);
		}
		expect(fs.existsSync(path.join(WEB_ROOT, "static/fonts/IBMPlexSans"))).toBe(false);

		for (const styleName of ["ofm.json", "hiiko.json", "hiiko-dark.json"]) {
			const stylePath = path.join(WEB_ROOT, "static/styles", styleName);
			expect(fs.existsSync(stylePath), `missing ${styleName}`).toBe(true);
			const raw = fs.readFileSync(stylePath, "utf8");
			expect(Buffer.byteLength(raw, "utf8")).toBeLessThan(95_000);
			const parsed = JSON.parse(raw) as { version: number; layers: unknown[] };
			expect(parsed.version).toBe(8);
			expect(Array.isArray(parsed.layers)).toBe(true);
			expect(parsed.layers.length).toBeGreaterThan(20);
		}

		// VF1-3: hiiko light & dark styles must not keep OSM-Carto pink/orange/red/purple accents.
		const forbiddenColors = [
			"#e66e89",
			"#e892a2",
			"#dc2a67",
			"#c24e6b",
			"#f1bcc6",
			"#f5977a",
			"#f9b29c",
			"#fdb59e",
			"#fcd6a4",
			"#f3c380",
			"#cf6649",
			"#c84e2f",
			"#ff5555",
			"#660033",
			"#a37da1",
			"#845283",
			"military_red_hatch",
		];
		for (const hiikoStyle of ["hiiko.json", "hiiko-dark.json"]) {
			const raw = fs
				.readFileSync(path.join(WEB_ROOT, "static/styles", hiikoStyle), "utf8")
				.toLowerCase();
			for (const token of forbiddenColors) {
				expect(raw, `${hiikoStyle} must not contain ${token}`).not.toContain(token);
			}
		}
	});
});
