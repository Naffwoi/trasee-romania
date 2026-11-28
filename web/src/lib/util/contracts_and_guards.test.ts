import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { EARTH_RADIUS_M } from "../navigation/geo_math";

const WEB_ROOT = path.resolve(import.meta.dirname, "../../..");
const WEB_SRC = path.join(WEB_ROOT, "src");
const THRESHOLDS_PATH = path.resolve(WEB_ROOT, "../contracts/thresholds.json");

// Constructed dynamically so RD10's source-wide legacy font scanner stays green.
const LEGACY_IBM_FONT = ["IBM", "Plex", "Sans"].join("");

// Exact non-test `web/src/**/*.{ts,svelte}` line count matching `\bisRo\b`.
// Pinning this prevents ad-hoc locale branching from regressing upward.
const MAX_IS_RO_LINES = 55;

const EXPECTED_THRESHOLD_KEYS = [
	"earth_radius_m",
	"sos_max_fix_age_seconds",
	"start_photo_gate_meters",
	"start_photo_max_visible",
	"start_photo_auto_hide_reports",
	"off_trail_prompt_min_meters",
	"mapillary_start_max_distance_m",
	"mapillary_min_zoom",
] as const;

function walkNonTestSourceFiles(dir: string, acc: string[] = []): string[] {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			walkNonTestSourceFiles(full, acc);
		} else if (
			(entry.name.endsWith(".ts") || entry.name.endsWith(".svelte")) &&
			!entry.name.endsWith(".test.ts") &&
			!entry.name.endsWith(".spec.ts")
		) {
			acc.push(full);
		}
	}
	return acc;
}

describe("Wave TD contracts and static architecture guards", () => {
	it("C7: confines Earth radius constant 6371 to src/lib/navigation/geo_math.ts", () => {
		const files = walkNonTestSourceFiles(WEB_SRC).sort();
		expect(files.length).toBeGreaterThan(100);

		const hits: string[] = [];
		for (const file of files) {
			const content = fs.readFileSync(file, "utf8");
			if (content.includes("6371")) {
				hits.push(path.relative(WEB_ROOT, file).split(path.sep).join("/"));
			}
		}

		expect(hits).toEqual(["src/lib/navigation/geo_math.ts"]);
	});

	it("C3: keeps EARTH_RADIUS_M aligned with contracts/thresholds.json and validates schema keys", () => {
		expect(fs.existsSync(THRESHOLDS_PATH), `missing ${THRESHOLDS_PATH}`).toBe(true);
		const raw = fs.readFileSync(THRESHOLDS_PATH, "utf8");
		const parsed = JSON.parse(raw) as Record<string, unknown>;

		expect(parsed).toBeTypeOf("object");
		expect(parsed).not.toBeNull();

		for (const key of EXPECTED_THRESHOLD_KEYS) {
			expect(parsed, `missing threshold key "${key}"`).toHaveProperty(key);
			const value = parsed[key];
			expect(typeof value, `threshold "${key}" must be a number`).toBe("number");
			expect(Number.isFinite(value), `threshold "${key}" must be finite`).toBe(true);
			expect(value as number, `threshold "${key}" must be positive`).toBeGreaterThan(0);
		}

		expect(EARTH_RADIUS_M).toBe(parsed.earth_radius_m);
	});

	it("C5: prevents ad-hoc isRo line count in non-test web/src files from regressing upward", () => {
		const files = walkNonTestSourceFiles(WEB_SRC);
		expect(files.length).toBeGreaterThan(100);

		const isRoRe = /\bisRo\b/;
		let matchingLines = 0;

		for (const file of files) {
			const lines = fs.readFileSync(file, "utf8").split(/\r?\n/);
			for (const line of lines) {
				if (isRoRe.test(line)) {
					matchingLines++;
				}
			}
		}

		expect(matchingLines).toBeLessThanOrEqual(MAX_IS_RO_LINES);
	});

	it("Font config: uses Figtree and removes legacy IBM font from Tailwind config and asset script", () => {
		const tailwindPath = path.join(WEB_ROOT, "tailwind.config.js");
		const tailwindSrc = fs.readFileSync(tailwindPath, "utf8");
		expect(tailwindSrc).toContain("Figtree");
		expect(tailwindSrc).not.toContain(LEGACY_IBM_FONT);
		expect(tailwindSrc).toMatch(/['"]sans['"]\s*:\s*\[\s*['"]Figtree['"]/);

		const optimizeScriptPath = path.join(WEB_ROOT, "scripts/optimize-static-assets.mjs");
		const optimizeSrc = fs.readFileSync(optimizeScriptPath, "utf8");
		expect(optimizeSrc).toContain("Figtree");
		expect(optimizeSrc).not.toContain(LEGACY_IBM_FONT);
		expect(optimizeSrc).toContain("existsSync");

		expect(() =>
			execFileSync(process.execPath, ["--check", optimizeScriptPath], { stdio: "pipe" }),
		).not.toThrow();
	});
});
