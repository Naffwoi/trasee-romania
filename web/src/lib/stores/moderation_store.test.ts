import { get } from "svelte/store";
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
    blockAuthor,
    blockedActorIds,
    hiddenTargets,
    moderationTargetKey,
    reportContent,
    resetModerationState,
    unblockAuthor,
} from "./moderation_store";

describe("moderation_store", () => {
    beforeEach(() => {
        resetModerationState();
    });

    it("reportContent posts to /api/v1/moderation/reports and hides target on success", async () => {
        const fetchMock = vi.fn(async () =>
            Response.json({ id: "rep-1", open_report_count: 1, hidden: false }, { status: 201 }),
        );

        const res = await reportContent(
            { targetType: "comment", targetId: "c-1", reason: "spam", note: "Ads" },
            fetchMock,
        );

        expect(res).toEqual({ ok: true, rateLimited: false, status: 201 });
        expect(get(hiddenTargets).has(moderationTargetKey("comment", "c-1"))).toBe(true);
        expect(fetchMock).toHaveBeenCalledWith(
            "/api/v1/moderation/reports",
            expect.objectContaining({
                method: "POST",
                body: JSON.stringify({
                    target_type: "comment",
                    target_id: "c-1",
                    reason: "spam",
                    note: "Ads",
                }),
            }),
        );
    });

    it("reportContent surfaces 429 rate limit without hiding target", async () => {
        const fetchMock = vi.fn(async () =>
            Response.json({ code: "rate_limited" }, { status: 429 }),
        );

        const res = await reportContent(
            { targetType: "trail", targetId: "t-1", reason: "inappropriate" },
            fetchMock,
        );

        expect(res).toEqual({ ok: false, rateLimited: true, status: 429 });
        expect(get(hiddenTargets).has(moderationTargetKey("trail", "t-1"))).toBe(false);
    });

    it("blockAuthor optimistically adds author before fetch resolves and rolls back on failure", async () => {
        let seenOptimistically = false;
        const fetchOk = vi.fn(async () => {
            seenOptimistically = get(blockedActorIds).has("actor-troll");
            return Response.json({ id: "blk-1", blocked: "actor-troll" }, { status: 201 });
        });

        expect(await blockAuthor("actor-troll", fetchOk)).toBe(true);
        expect(seenOptimistically).toBe(true);
        expect(get(blockedActorIds).has("actor-troll")).toBe(true);

        const fetchFail = vi.fn(async () => Response.json({ message: "boom" }, { status: 500 }));
        expect(await blockAuthor("actor-other", fetchFail)).toBe(false);
        expect(get(blockedActorIds).has("actor-other")).toBe(false);
    });

    it("unblockAuthor removes author and sends DELETE", async () => {
        blockedActorIds.set(new Set(["actor-troll"]));
        const fetchDel = vi.fn(async () => Response.json({ acknowledged: true }, { status: 200 }));

        expect(await unblockAuthor("actor-troll", fetchDel)).toBe(true);
        expect(get(blockedActorIds).has("actor-troll")).toBe(false);
        expect(fetchDel).toHaveBeenCalledWith(
            "/api/v1/moderation/blocks/actor-troll",
            expect.objectContaining({ method: "DELETE" }),
        );
    });
});
