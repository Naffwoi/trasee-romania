import { isLegalPlaceholder } from "#lib/util/consent_util.ts";
import { describe, expect, it, vi } from "vitest";
import { load } from "./+page";

describe("/privacy +page.ts load", () => {
    it("returns empty fallback title (no hardcoded language string) when backend fails", async () => {
        const fetchMock = vi.fn<typeof fetch>(async () => new Response(null, { status: 500 }));
        const result = (await load({ fetch: fetchMock } as any)) as any;

        expect(result.legal.document).toBe("privacy");
        expect(result.legal.title).toBe("");
        expect(isLegalPlaceholder(result.legal.body_md)).toBe(true);
    });

    it("returns backend title and body when /api/v1/legal/privacy succeeds", async () => {
        const fetchMock = vi.fn<typeof fetch>(async () =>
            Response.json(
                {
                    document: "privacy",
                    version: "1.2",
                    title: "Privacy Policy",
                    body_md: "# Real privacy text",
                },
                { status: 200 },
            ),
        );
        const result = (await load({ fetch: fetchMock } as any)) as any;

        expect(result.legal).toEqual({
            document: "privacy",
            version: "1.2",
            title: "Privacy Policy",
            body_md: "# Real privacy text",
        });
    });
});
