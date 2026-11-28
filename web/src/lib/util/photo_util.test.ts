import { describe, expect, it } from "vitest";
import { isPlaceholderPhotoName } from "./photo_util";
import { isValidTrailDate } from "./format_util";

describe("photo placeholder & zero-date guards", () => {
    it("rejects Go zero dates and accepts modern trail dates", () => {
        expect(isValidTrailDate(null)).toBe(false);
        expect(isValidTrailDate("")).toBe(false);
        expect(isValidTrailDate("0001-01-01 00:00:00.000Z")).toBe(false);
        expect(isValidTrailDate("1970-01-01T00:00:00Z")).toBe(false);
        expect(isValidTrailDate("2026-11-17T18:10:48Z")).toBe(true);
    });

    it("detects route placeholder names (no real photo)", () => {
        expect(isPlaceholderPhotoName(null)).toBe(true);
        expect(isPlaceholderPhotoName("")).toBe(true);
        expect(isPlaceholderPhotoName("wanderer_route_placeholder_xyz.svg")).toBe(true);
        expect(isPlaceholderPhotoName("real_summit_photo.jpg")).toBe(false);
    });
});
