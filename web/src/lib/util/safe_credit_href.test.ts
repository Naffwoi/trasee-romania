import { describe, expect, it } from "vitest";
import { safeCreditHref } from "./safe_credit_href";

describe("safeCreditHref", () => {
    it("accepts valid http and https URLs", () => {
        expect(safeCreditHref("https://commons.wikimedia.org/wiki/File:X.jpg")).toBe(
            "https://commons.wikimedia.org/wiki/File:X.jpg",
        );
        expect(safeCreditHref("http://carpati.org/poze/123")).toBe(
            "http://carpati.org/poze/123",
        );
        expect(safeCreditHref("  https://example.ro/photo  ")).toBe(
            "https://example.ro/photo",
        );
    });

    it("rejects non-http(s) schemes, relative paths, empty and non-string values", () => {
        expect(safeCreditHref("javascript:alert(1)")).toBeUndefined();
        expect(safeCreditHref("JAVASCRIPT:alert(1)")).toBeUndefined();
        expect(safeCreditHref("data:text/html,<script>alert(1)</script>")).toBeUndefined();
        expect(safeCreditHref("tel:112")).toBeUndefined();
        expect(safeCreditHref("/relative/path")).toBeUndefined();
        expect(safeCreditHref("")).toBeUndefined();
        expect(safeCreditHref("   ")).toBeUndefined();
        expect(safeCreditHref(null)).toBeUndefined();
        expect(safeCreditHref(undefined)).toBeUndefined();
        expect(safeCreditHref(42)).toBeUndefined();
    });
});
