import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";

const WEB_ROOT = path.resolve(import.meta.dirname, "../..");
const THEME_CSS_PATH = path.join(WEB_ROOT, "src/css/theme.css");
const APP_CSS_PATH = path.join(WEB_ROOT, "src/css/app.css");

type Rgb = [number, number, number];

function extractBlock(css: string, selectorRegex: RegExp): string {
	const match = selectorRegex.exec(css);
	if (!match) {
		throw new Error(`Missing CSS block matching ${selectorRegex}`);
	}
	const openIdx = css.indexOf("{", match.index);
	if (openIdx === -1) {
		throw new Error(`Malformed CSS block matching ${selectorRegex}`);
	}
	let depth = 0;
	for (let i = openIdx; i < css.length; i++) {
		if (css[i] === "{") depth++;
		else if (css[i] === "}") {
			depth--;
			if (depth === 0) {
				return css.slice(openIdx + 1, i);
			}
		}
	}
	throw new Error(`Unclosed CSS block matching ${selectorRegex}`);
}

function parseCustomProps(blockBody: string): Record<string, string> {
	const props: Record<string, string> = {};
	const declRegex = /(--[a-zA-Z0-9-]+)\s*:\s*([^;]+);/g;
	for (const match of blockBody.matchAll(declRegex)) {
		props[match[1]] = match[2].trim();
	}
	return props;
}

function parseRgbTriplet(raw: string | undefined, tokenName: string): Rgb {
	expect(raw, `expected ${tokenName} to be defined`).toBeDefined();
	const parts = raw!.split(",").map((p) => Number(p.trim()));
	expect(parts.length, `${tokenName} must be an R, G, B triplet`).toBe(3);
	for (const channel of parts) {
		expect(Number.isInteger(channel) && channel >= 0 && channel <= 255).toBe(true);
	}
	return [parts[0], parts[1], parts[2]];
}

function parseHexColor(hex: string): Rgb {
	const clean = hex.replace(/^#/, "");
	if (clean.length === 3 || clean.length === 4) {
		return [
			Number.parseInt(clean[0] + clean[0], 16),
			Number.parseInt(clean[1] + clean[1], 16),
			Number.parseInt(clean[2] + clean[2], 16),
		];
	}
	if (clean.length === 6 || clean.length === 8) {
		return [
			Number.parseInt(clean.slice(0, 2), 16),
			Number.parseInt(clean.slice(2, 4), 16),
			Number.parseInt(clean.slice(4, 6), 16),
		];
	}
	throw new Error(`Unsupported hex color: ${hex}`);
}

function relativeLuminance([r, g, b]: Rgb): number {
	const toLinear = (c: number) => {
		const s = c / 255;
		return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
	};
	return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b);
}

function wcagContrast(a: Rgb, b: Rgb): number {
	const l1 = relativeLuminance(a);
	const l2 = relativeLuminance(b);
	const lighter = Math.max(l1, l2);
	const darker = Math.min(l1, l2);
	return (lighter + 0.05) / (darker + 0.05);
}

function rgbHueAndSaturations([r, g, b]: Rgb): {
	hue: number;
	hslSat: number;
	hsvSat: number;
} {
	const rn = r / 255;
	const gn = g / 255;
	const bn = b / 255;
	const max = Math.max(rn, gn, bn);
	const min = Math.min(rn, gn, bn);
	const delta = max - min;

	let hue = 0;
	if (delta > 0) {
		if (max === rn) {
			hue = 60 * (((gn - bn) / delta) % 6);
		} else if (max === gn) {
			hue = 60 * ((bn - rn) / delta + 2);
		} else {
			hue = 60 * ((rn - gn) / delta + 4);
		}
		if (hue < 0) hue += 360;
	}

	const lightness = (max + min) / 2;
	const hslSat = delta === 0 ? 0 : delta / (1 - Math.abs(2 * lightness - 1));
	const hsvSat = max === 0 ? 0 : delta / max;

	return { hue, hslSat, hsvSat };
}

function collectAllColors(css: string): Array<{ source: string; rgb: Rgb }> {
	const stripped = css.replace(/\/\*[\s\S]*?\*\//g, "");
	const found: Array<{ source: string; rgb: Rgb }> = [];

	// Hex literals (#RGB, #RGBA, #RRGGBB, #RRGGBBAA)
	for (const match of stripped.matchAll(/#([0-9a-fA-F]{3,8})\b/g)) {
		const raw = match[0];
		const hexLen = match[1].length;
		if (hexLen === 3 || hexLen === 4 || hexLen === 6 || hexLen === 8) {
			found.push({ source: raw, rgb: parseHexColor(raw) });
		}
	}

	// Custom property RGB triplets (--foo: 31, 90, 78;)
	for (const match of stripped.matchAll(
		/(--[a-zA-Z0-9-]+)\s*:\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*;/g,
	)) {
		const r = Number(match[2]);
		const g = Number(match[3]);
		const b = Number(match[4]);
		if (r <= 255 && g <= 255 && b <= 255) {
			found.push({ source: `${match[1]}: ${r}, ${g}, ${b}`, rgb: [r, g, b] });
		}
	}

	// Direct rgb(...) / rgba(...) numeric literals
	for (const match of stripped.matchAll(
		/rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*[\d.]+)?\s*\)/g,
	)) {
		const r = Number(match[1]);
		const g = Number(match[2]);
		const b = Number(match[3]);
		if (r <= 255 && g <= 255 && b <= 255) {
			found.push({ source: match[0], rgb: [r, g, b] });
		}
	}

	return found;
}

describe("RD1-5 hiiko web tokens, contrast, and self-hosted Figtree", () => {
	it("sets hiiko forest/sage/ink tokens in .light with >= 4.5:1 contrast", () => {
		const themeCss = fs.readFileSync(THEME_CSS_PATH, "utf8");
		const lightProps = parseCustomProps(extractBlock(themeCss, /\.light\b/));

		const primary = parseRgbTriplet(lightProps["--primary"], ".light --primary");
		const primaryHover = parseRgbTriplet(lightProps["--primary-hover"], ".light --primary-hover");
		const background = parseRgbTriplet(lightProps["--background"], ".light --background");
		const backgroundInverse = parseRgbTriplet(
			lightProps["--background-inverse"],
			".light --background-inverse",
		);
		const content = parseRgbTriplet(lightProps["--content"], ".light --content");
		const contentInverse = parseRgbTriplet(
			lightProps["--content-inverse"],
			".light --content-inverse",
		);
		const inputBg = parseRgbTriplet(lightProps["--input-background"], ".light --input-background");
		const inputBorder = parseRgbTriplet(lightProps["--input-border"], ".light --input-border");
		const inputBorderFocus = parseRgbTriplet(
			lightProps["--input-border-focus"],
			".light --input-border-focus",
		);
		const inputRing = parseRgbTriplet(lightProps["--input-ring"], ".light --input-ring");
		const toggleActive = parseRgbTriplet(lightProps["--toggle-active"], ".light --toggle-active");
		const footerBg = parseRgbTriplet(
			lightProps["--footer-background"],
			".light --footer-background",
		);
		const separator = parseRgbTriplet(lightProps["--separator"], ".light --separator");

		expect(primary).toEqual([31, 90, 78]); // #1F5A4E forest
		expect(primaryHover).toEqual([23, 68, 59]);
		expect(background).toEqual([244, 246, 243]); // #F4F6F3 sage
		expect(backgroundInverse).toEqual([20, 36, 32]); // #142420 ink
		expect(content).toEqual([20, 36, 32]); // #142420 ink
		expect(contentInverse).toEqual([255, 255, 255]);
		expect(inputBg).toEqual([255, 255, 255]);
		expect(inputBorder).toEqual([213, 221, 216]);
		expect(inputBorderFocus).toEqual([31, 90, 78]);
		expect(inputRing).toEqual([74, 145, 131]);
		expect(toggleActive).toEqual([31, 90, 78]);
		expect(footerBg).toEqual([20, 36, 32]);
		expect(separator).toEqual([225, 231, 227]);

		expect(wcagContrast(primary, background)).toBeGreaterThanOrEqual(4.5);
		expect(wcagContrast(content, background)).toBeGreaterThanOrEqual(4.5);
	});

	it("fixes the .dark --primary contrast bug (#6FB3A4 vs #0F1A17 >= 4.5:1) and differs from .light", () => {
		const themeCss = fs.readFileSync(THEME_CSS_PATH, "utf8");
		const lightProps = parseCustomProps(extractBlock(themeCss, /\.light\b/));
		const darkProps = parseCustomProps(extractBlock(themeCss, /\.dark\b/));

		const lightPrimary = parseRgbTriplet(lightProps["--primary"], ".light --primary");
		const darkPrimary = parseRgbTriplet(darkProps["--primary"], ".dark --primary");
		const darkPrimaryHover = parseRgbTriplet(
			darkProps["--primary-hover"],
			".dark --primary-hover",
		);
		const darkBackground = parseRgbTriplet(darkProps["--background"], ".dark --background");
		const darkBackgroundInverse = parseRgbTriplet(
			darkProps["--background-inverse"],
			".dark --background-inverse",
		);
		const darkContent = parseRgbTriplet(darkProps["--content"], ".dark --content");
		const darkContentInverse = parseRgbTriplet(
			darkProps["--content-inverse"],
			".dark --content-inverse",
		);
		const darkInputBg = parseRgbTriplet(
			darkProps["--input-background"],
			".dark --input-background",
		);
		const darkInputBorder = parseRgbTriplet(darkProps["--input-border"], ".dark --input-border");
		const darkInputBorderFocus = parseRgbTriplet(
			darkProps["--input-border-focus"],
			".dark --input-border-focus",
		);
		const darkToggleActive = parseRgbTriplet(
			darkProps["--toggle-active"],
			".dark --toggle-active",
		);
		const darkMenuBg = parseRgbTriplet(darkProps["--menu-background"], ".dark --menu-background");
		const darkFooterBg = parseRgbTriplet(
			darkProps["--footer-background"],
			".dark --footer-background",
		);
		const darkSeparator = parseRgbTriplet(darkProps["--separator"], ".dark --separator");

		expect(darkPrimary).not.toEqual(lightPrimary);
		expect(darkPrimary).toEqual([111, 179, 164]); // #6FB3A4
		expect(darkPrimaryHover).toEqual([136, 194, 181]); // #88C2B5
		expect(darkBackground).toEqual([15, 26, 23]); // #0F1A17
		expect(darkBackgroundInverse).toEqual([244, 246, 243]);
		expect(darkContent).toEqual([242, 246, 244]); // #F2F6F4
		expect(darkContentInverse).toEqual([15, 26, 23]);
		expect(darkInputBg).toEqual([22, 35, 31]); // #16231F
		expect(darkInputBorder).toEqual([43, 62, 56]);
		expect(darkInputBorderFocus).toEqual([111, 179, 164]);
		expect(darkToggleActive).toEqual([111, 179, 164]);
		expect(darkMenuBg).toEqual([22, 35, 31]);
		expect(darkFooterBg).toEqual([15, 26, 23]);
		expect(darkSeparator).toEqual([43, 62, 56]);

		expect(wcagContrast(darkPrimary, darkBackground)).toBeGreaterThanOrEqual(4.5);
		expect(wcagContrast(darkContent, darkBackground)).toBeGreaterThanOrEqual(4.5);
		expect(wcagContrast(darkContent, darkMenuBg)).toBeGreaterThanOrEqual(4.5);
	});

	it("mirrors the full hiiko palette into @theme in app.css", () => {
		const appCss = fs.readFileSync(APP_CSS_PATH, "utf8");
		const themeProps = parseCustomProps(extractBlock(appCss, /@theme\b/));

		const expectedPalette: Record<string, string> = {
			"--color-forest": "#1f5a4e",
			"--color-ink": "#142420",
			"--color-cabinet": "#4a9183",
			"--color-sage": "#f4f6f3",
			"--color-mint": "#e3eee9",
			"--color-text-secondary": "#3e514b",
			"--color-text-muted": "#5e6f69",
			"--color-border": "#e1e7e3",
			"--color-border-strong": "#d5ddd8",
			"--color-sos": "#b62f24",
			"--color-record": "#e35a4c",
			"--color-danger-bg": "#f8e5e2",
			"--color-danger-text": "#8f2219",
		};

		for (const [token, expectedHex] of Object.entries(expectedPalette)) {
			expect(themeProps[token]?.toLowerCase(), `missing or wrong ${token} in @theme`).toBe(
				expectedHex,
			);
		}
	});

	it("contains zero gold/yellow colors (hue 35..60 deg with saturation > 0.3) in theme.css and app.css", () => {
		const themeCss = fs.readFileSync(THEME_CSS_PATH, "utf8");
		const appCss = fs.readFileSync(APP_CSS_PATH, "utf8");
		const allColors = [
			...collectAllColors(themeCss).map((c) => ({ ...c, file: "theme.css" })),
			...collectAllColors(appCss).map((c) => ({ ...c, file: "app.css" })),
		];

		expect(allColors.length).toBeGreaterThan(0);

		for (const entry of allColors) {
			const { hue, hslSat, hsvSat } = rgbHueAndSaturations(entry.rgb);
			const isGoldBand = hue >= 35 && hue <= 60 && (hslSat > 0.3 || hsvSat > 0.3);
			expect(
				isGoldBand,
				`Disallowed gold/yellow color in ${entry.file}: ${entry.source} (hue=${hue.toFixed(1)}, hslSat=${hslSat.toFixed(2)}, hsvSat=${hsvSat.toFixed(2)})`,
			).toBe(false);
		}
	});

	it("sets --font-sans to Figtree and backs every /fonts/Figtree/*.woff2 @font-face rule with valid WOFF2 files and font-display: swap", () => {
		const appCss = fs.readFileSync(APP_CSS_PATH, "utf8");
		const themeProps = parseCustomProps(extractBlock(appCss, /@theme\b/));

		expect(themeProps["--font-sans"]).toBeDefined();
		expect(themeProps["--font-sans"]!.startsWith('"Figtree"')).toBe(true);

		const fontFaceBlocks = [...appCss.matchAll(/@font-face\s*\{([\s\S]*?)\}/g)].map((m) => m[1]);
		const figtreeBlocks = fontFaceBlocks.filter((b) =>
			/font-family\s*:\s*["']Figtree["']/.test(b),
		);
		expect(figtreeBlocks.length).toBeGreaterThanOrEqual(10); // 5 weights x 2 subsets (latin-ext + latin)

		const coveredWeights = new Set<string>();
		let hasLatinExt = false;
		let hasLatin = false;

		for (const block of figtreeBlocks) {
			expect(block).toMatch(/font-display\s*:\s*swap\s*;/);
			const weightMatch = block.match(/font-weight\s*:\s*(\d{3})\s*;/);
			expect(weightMatch, "Figtree @font-face block missing numeric font-weight").not.toBeNull();
			coveredWeights.add(weightMatch![1]);

			if (/U\+0100-02BA/i.test(block)) hasLatinExt = true;
			if (/U\+0000-00FF/i.test(block)) hasLatin = true;
		}

		expect([...coveredWeights].sort()).toEqual(["400", "500", "600", "700", "800"]);
		expect(hasLatinExt, "missing latin-ext subset for Romanian diacritics").toBe(true);
		expect(hasLatin, "missing latin subset").toBe(true);

		const figtreeUrls = [
			...appCss.matchAll(/url\(\s*["']?(\/fonts\/Figtree\/[^"')+\s]+\.woff2)["']?\s*\)/g),
		].map((m) => m[1]);
		expect(figtreeUrls.length).toBeGreaterThanOrEqual(10);

		for (const relUrl of new Set(figtreeUrls)) {
			const diskPath = path.join(WEB_ROOT, "static", relUrl.replace(/^\//, ""));
			expect(fs.existsSync(diskPath), `missing font binary on disk: ${relUrl}`).toBe(true);
			const buf = fs.readFileSync(diskPath);
			expect(buf.byteLength, `empty font binary: ${relUrl}`).toBeGreaterThan(1000);
			expect(buf.subarray(0, 4).toString("ascii"), `invalid WOFF2 header: ${relUrl}`).toBe("wOF2");
		}
	});
});
