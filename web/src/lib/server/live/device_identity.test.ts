import { describe, expect, it, vi } from "vitest";

vi.mock("$app/env/private", () => ({
	POCKETBASE_PROXY_SECRET: "test-secret",
}));
vi.mock("$app/env/public", () => ({
	PUBLIC_POCKETBASE_URL: "http://pocketbase.internal:8090",
}));
vi.mock("#lib/server/http.ts", () => ({
	proxyJsonResponse: vi.fn(),
}));

import { GROUP_CODE_RE, isValidGroupCode } from "./device_identity.ts";

describe("device_identity group code validation", () => {
	it("accepts 6-char and 8-char unambiguous group codes and rejects 7-char or invalid codes", () => {
		expect(GROUP_CODE_RE.source).toBe("^[A-HJ-NP-Z2-9]{6}([A-HJ-NP-Z2-9]{2})?$");

		// Valid 6-char codes
		expect(isValidGroupCode("K7M9P2")).toBe(true);
		expect(isValidGroupCode("ABCDEF")).toBe(true);
		expect(isValidGroupCode("234567")).toBe(true);

		// Valid 8-char codes
		expect(isValidGroupCode("K7M9P2Q4")).toBe(true);
		expect(isValidGroupCode("ABCDEFGH")).toBe(true);
		expect(isValidGroupCode("23456789")).toBe(true);

		// Reject 7-char, too short, and too long
		expect(isValidGroupCode("K7M9P2Q")).toBe(false);
		expect(isValidGroupCode("ABCDEFG")).toBe(false);
		expect(isValidGroupCode("K7M9P")).toBe(false);
		expect(isValidGroupCode("K7M9P2Q4R")).toBe(false);

		// Reject ambiguous/invalid chars (0, 1, I, O, lowercase, symbols, non-strings)
		for (const bad of [
			"AB0234",
			"AB1234",
			"ABI234",
			"ABO234",
			"K7M9P20Q",
			"K7M9P21Q",
			"K7M9P2IQ",
			"K7M9P2OQ",
			"k7m9p2",
			"k7m9p2q4",
			"K7M9P2-Q",
			"K7M9_2",
			"",
			null,
			undefined,
			123456,
		]) {
			expect(isValidGroupCode(bad)).toBe(false);
		}
	});
});
