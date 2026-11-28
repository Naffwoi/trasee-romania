import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import { UPLOAD_BODY_LIMIT, uploadBodyLimit } from "./lib/server/upload_body_limit.js";

const WEB_ROOT = path.resolve(import.meta.dirname, "..");
const SERVER_JS_PATH = path.join(WEB_ROOT, "server.js");
const UPLOAD_BODY_LIMIT_JS_PATH = path.join(WEB_ROOT, "src/lib/server/upload_body_limit.js");

describe("server.js boot wrapper and uploadBodyLimit", () => {
	afterEach(() => {
		vi.restoreAllMocks();
	});

	it("parses web/server.js and upload_body_limit.js cleanly with node --check", () => {
		expect(() =>
			execFileSync(process.execPath, ["--check", SERVER_JS_PATH], { stdio: "pipe" }),
		).not.toThrow();
		expect(() =>
			execFileSync(process.execPath, ["--check", UPLOAD_BODY_LIMIT_JS_PATH], { stdio: "pipe" }),
		).not.toThrow();
	});

	it("wires BODY_SIZE_LIMIT via uploadBodyLimit before importing ./build/index.js", () => {
		const src = fs.readFileSync(SERVER_JS_PATH, "utf8");

		expect(src).toMatch(
			/import\s*\{\s*uploadBodyLimit\s*\}\s*from\s*['"]\.\/src\/lib\/server\/upload_body_limit\.js['"]/,
		);
		expect(src).toContain("process.env.BODY_SIZE_LIMIT");
		expect(src).toMatch(/uploadBodyLimit\s*\(\s*process\.env\.BODY_SIZE_LIMIT\s*\)/);
		expect(src).toMatch(/await\s+import\s*\(\s*['"]\.\/build\/index\.js['"]\s*\)/);

		const limitAssignIdx = src.indexOf("process.env.BODY_SIZE_LIMIT");
		const buildImportIdx = src.indexOf("./build/index.js");
		expect(limitAssignIdx).toBeGreaterThan(-1);
		expect(buildImportIdx).toBeGreaterThan(limitAssignIdx);
	});

	it("defaults UPLOAD_BODY_LIMIT to 2 GiB and parses valid size strings", () => {
		expect(UPLOAD_BODY_LIMIT).toBe(2 * 1024 * 1024 * 1024);

		expect(uploadBodyLimit(undefined)).toBe(UPLOAD_BODY_LIMIT);
		expect(uploadBodyLimit("")).toBe(UPLOAD_BODY_LIMIT);
		expect(uploadBodyLimit("Infinity")).toBe(Infinity);

		expect(uploadBodyLimit("1")).toBe(1);
		expect(uploadBodyLimit("1048576")).toBe(1048576);
		expect(uploadBodyLimit("512K")).toBe(512 * 1024);
		expect(uploadBodyLimit("512k")).toBe(512 * 1024);
		expect(uploadBodyLimit("64M")).toBe(64 * 1024 ** 2);
		expect(uploadBodyLimit("64m")).toBe(64 * 1024 ** 2);
		expect(uploadBodyLimit("2G")).toBe(UPLOAD_BODY_LIMIT);
		expect(uploadBodyLimit("4g")).toBe(4 * 1024 ** 3);
	});

	it("falls back to UPLOAD_BODY_LIMIT and logs a warning for invalid values", () => {
		const warnSpy = vi.spyOn(console, "warn").mockImplementation(() => {});

		const invalidInputs = [
			"0",
			"-1",
			"-10M",
			"abc",
			"1.5",
			"NaN",
			"100T",
			"99999999999999999G",
		];

		for (const input of invalidInputs) {
			expect(uploadBodyLimit(input), `expected fallback for ${JSON.stringify(input)}`).toBe(
				UPLOAD_BODY_LIMIT,
			);
		}

		expect(warnSpy).toHaveBeenCalledTimes(invalidInputs.length);
	});
});
