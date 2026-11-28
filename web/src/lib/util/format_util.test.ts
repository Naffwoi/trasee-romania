import { describe, expect, it } from "vitest";
import {
    formatClock24h,
    formatDistance,
    formatElevation,
    formatHTMLAsText,
    formatHTMLAsTextPreview,
    formatTimeHHMM,
} from "./format_util";

describe("Romanian distance, elevation, duration, and clock formatters", () => {
    it("formats metric distances with comma decimal and space thousands", () => {
        expect(formatDistance(undefined)).toBe("-");
        expect(formatDistance(640)).toBe("640 m");
        expect(formatDistance(9450)).toBe("9,5 km");
        expect(formatDistance(12400)).toBe("12,4 km");
        expect(formatDistance(10000)).toBe("10 km");
        expect(formatDistance(100400)).toBe("100 km");
        expect(formatDistance(1200400)).toBe("1 200 km");
    });

    it("formats elevations with space thousands", () => {
        expect(formatElevation(undefined)).toBe("-");
        expect(formatElevation(880)).toBe("880 m");
        expect(formatElevation(1420)).toBe("1 420 m");
        expect(formatElevation(2495)).toBe("2 495 m");
    });

    it("formats durations as H h MM, H h, or M min", () => {
        expect(formatTimeHHMM(undefined)).toBe("-");
        expect(formatTimeHHMM(0)).toBe("0 min");
        expect(formatTimeHHMM(45 * 60)).toBe("45 min");
        expect(formatTimeHHMM(2 * 3600 + 38 * 60)).toBe("2 h 38");
        expect(formatTimeHHMM(5 * 3600 + 42 * 60)).toBe("5 h 42");
        expect(formatTimeHHMM(4 * 3600)).toBe("4 h");
    });

    it("formats 24-hour clock strings", () => {
        expect(formatClock24h(new Date(2026, 6, 1, 7, 5))).toBe("07:05");
        expect(formatClock24h(new Date(2026, 6, 1, 19, 42))).toBe("19:42");
    });
});

describe("formatHTMLAsText", () => {
    it("returns an empty string for missing input", () => {
        expect(formatHTMLAsText()).toBe("");
        expect(formatHTMLAsText("")).toBe("");
    });

    it("strips inline markup but keeps the text", () => {
        expect(formatHTMLAsText("<p>a <strong>bold</strong> word</p>")).toBe(
            "a bold word",
        );
    });

    it("separates block elements by a blank line", () => {
        expect(formatHTMLAsText("<p>one</p><p>two</p>")).toBe("one\n\ntwo");
        expect(formatHTMLAsText("<ul><li>one</li><li>two</li></ul>")).toBe(
            "one\n\ntwo",
        );
    });

    it("turns line breaks into single newlines", () => {
        expect(formatHTMLAsText("one<br>two<br />three")).toBe(
            "one\ntwo\nthree",
        );
    });

    it("keeps torn markup out of the output", () => {
        // What `description.substring(0, 100)` used to produce (#1128)
        expect(formatHTMLAsText("<p>text <strong>bold and it")).toBe(
            "text bold and it",
        );
    });

    it("survives attribute values containing angle brackets", () => {
        expect(formatHTMLAsText('<a href="/x?a=1&b=2" title="a > b">link</a>')).toBe(
            "link",
        );
        expect(formatHTMLAsText('<p title="a > b">paragraph</p>')).toBe(
            "paragraph",
        );
    });

    it("ignores entire comments containing markup and angle brackets", () => {
        expect(
            formatHTMLAsText("before<!-- > hidden <b>comment</b> -->after"),
        ).toBe("beforeafter");
    });

    it("preserves literal angle brackets in text", () => {
        expect(formatHTMLAsText("2 < 3 and 5 > 4")).toBe("2 < 3 and 5 > 4");
    });

    it("drops script and style content", () => {
        expect(
            formatHTMLAsText("<p>keep</p><script>alert('x')</script>"),
        ).toBe("keep");
        expect(formatHTMLAsText("<style>p { color: red; }</style>keep")).toBe(
            "keep",
        );
    });

    it.each(["script", "style"])("drops unclosed %s content", (tag) => {
        expect(formatHTMLAsText(`<p>keep</p><${tag}>hidden`)).toBe("keep");
    });

    it("does not treat a self-closing script tag as closed HTML", () => {
        expect(formatHTMLAsText("keep<script/>hidden<p>also hidden</p>")).toBe(
            "keep",
        );
    });

    it("parses malformed markup without rebuilding tags by deletion", () => {
        expect(
            formatHTMLAsText("<scrip<script>removed</script>t>alert(123)</script>"),
        ).toBe("removedt>alert(123)");
    });

    it("decodes named and numeric entities", () => {
        expect(formatHTMLAsText("a &amp; b")).toBe("a & b");
        expect(formatHTMLAsText("&lt;p&gt;")).toBe("<p>");
        expect(formatHTMLAsText("&quot;q&quot; &#39;a&#39; &#x27;b&#x27;")).toBe(
            "\"q\" 'a' 'b'",
        );
        expect(formatHTMLAsText("caf&#233; &#x2014; open")).toBe("café — open");
    });

    it("decodes entities exactly once", () => {
        // The author wrote "&lt;p&gt;", which the editor stored as "&amp;lt;p&amp;gt;".
        // Decoding twice would turn that back into a tag and lose it.
        expect(formatHTMLAsText("<p>&amp;lt;p&amp;gt; stays</p>")).toBe(
            "&lt;p&gt; stays",
        );
    });

    it("leaves unknown entities alone", () => {
        expect(formatHTMLAsText("&unknownentity; &#xZZ;")).toBe(
            "&unknownentity; &#xZZ;",
        );
    });

    it("collapses redundant whitespace", () => {
        expect(formatHTMLAsText("<p>a</p><p></p><p></p><p>b</p>")).toBe(
            "a\n\nb",
        );
        expect(formatHTMLAsText("<p>  padded  </p>")).toBe("padded");
        expect(formatHTMLAsText("a    b")).toBe("a  b");
    });
});

describe("formatHTMLAsTextPreview", () => {
    it("reports untruncated text unchanged", () => {
        const result = formatHTMLAsTextPreview("<p>short</p>", 100);

        expect(result).toEqual({ text: "short", truncated: false });
    });

    it("truncates to the visible character count, not the HTML length", () => {
        // 30 characters of text behind far more than 30 characters of markup
        const html = `<p><strong><em>${"a".repeat(30)}</em></strong></p>`;
        const result = formatHTMLAsTextPreview(html, 10);

        expect(result).toEqual({ text: "a".repeat(10), truncated: true });
    });

    it("counts code points so the cutoff never splits an astral character", () => {
        const result = formatHTMLAsTextPreview("<p>🏔️🏔️🏔️</p>", 2);

        expect(result.truncated).toBe(true);
        expect(Array.from(result.text)).toHaveLength(2);
        expect(result.text).toBe("🏔️");
    });

    it("treats a boundary-length description as untruncated", () => {
        const result = formatHTMLAsTextPreview(`<p>${"a".repeat(100)}</p>`, 100);

        expect(result.truncated).toBe(false);
    });

    it("handles missing descriptions", () => {
        expect(formatHTMLAsTextPreview(undefined, 100)).toEqual({
            text: "",
            truncated: false,
        });
    });
});
