import { describe, expect, it } from "vitest";
import { normalizeSosDto } from "./live_client";
import { sosLastSeenInfo } from "./sos_last_seen";

const NOW = Date.parse("2026-11-19T12:00:00Z");
const ago = (ms: number) => new Date(NOW - ms).toISOString();

describe("sosLastSeenInfo", () => {
	it("returns null for missing or invalid stamps", () => {
		expect(sosLastSeenInfo(undefined, NOW)).toBeNull();
		expect(sosLastSeenInfo("", NOW)).toBeNull();
		expect(sosLastSeenInfo("nope", NOW)).toBeNull();
	});

	it("reports minutes under one hour, not highlighted", () => {
		expect(sosLastSeenInfo(ago(0), NOW)).toEqual({ unit: "minutes", n: 0, stale: false });
		expect(sosLastSeenInfo(ago(7 * 60_000), NOW)).toEqual({ unit: "minutes", n: 7, stale: false });
		expect(sosLastSeenInfo(ago(59 * 60_000 + 59_000), NOW)).toEqual({ unit: "minutes", n: 59, stale: false });
	});

	it("reports whole hours from one hour, highlighted only above one hour", () => {
		expect(sosLastSeenInfo(ago(3_600_000), NOW)).toEqual({ unit: "hours", n: 1, stale: false });
		expect(sosLastSeenInfo(ago(3_600_001), NOW)).toEqual({ unit: "hours", n: 1, stale: true });
		expect(sosLastSeenInfo(ago(5 * 3_600_000 + 1_000), NOW)).toEqual({ unit: "hours", n: 5, stale: true });
		expect(sosLastSeenInfo(ago(30 * 24 * 3_600_000), NOW)).toEqual({ unit: "hours", n: 720, stale: true });
	});

	it("clamps future stamps (clock skew) to zero minutes", () => {
		expect(sosLastSeenInfo(ago(-5 * 60_000), NOW)).toEqual({ unit: "minutes", n: 0, stale: false });
	});
});

describe("normalizeSosDto lastSeenAt", () => {
	it("keeps lastSeenAt and falls back to createdAt for older servers", () => {
		expect(normalizeSosDto({ id: "a", lastSeenAt: "2026-11-19T10:00:00Z", createdAt: "2026-11-19T09:00:00Z" })?.lastSeenAt).toBe("2026-11-19T10:00:00Z");
		expect(normalizeSosDto({ id: "b", createdAt: "2026-11-19T09:00:00Z" })?.lastSeenAt).toBe("2026-11-19T09:00:00Z");
	});
});
