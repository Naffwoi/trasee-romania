import type { RequestEvent } from "@sveltejs/kit";
import { describe, expect, it, vi } from "vitest";
import { withModerationMeiliFilter } from "./moderation_filter";

describe("withModerationMeiliFilter", () => {
    it("appends author NOT IN and id NOT IN filters from /moderation/hidden", async () => {
        const fetchMock = vi.fn(async () =>
            Response.json({
                blocked_actor_ids: ["actor-bad"],
                hidden_trail_ids: ["trail-reported"],
            }),
        );
        const event = {
            request: new Request("http://localhost/api/v1/search/trails", { method: "POST" }),
            locals: {
                user: { id: "u1" },
                pb: {
                    baseURL: "http://pb.internal",
                    authStore: { token: "tok-1" },
                },
            },
            fetch: fetchMock,
        } as unknown as RequestEvent;

        const result = await withModerationMeiliFilter(event, ["public = true"]);
        expect(result).toEqual([
            "public = true",
            "(author IS NULL OR author NOT IN ['actor-bad'])",
            "id NOT IN ['trail-reported']",
        ]);
        expect(fetchMock).toHaveBeenCalledWith(
            "http://pb.internal/moderation/hidden",
            expect.objectContaining({
                method: "GET",
                headers: expect.objectContaining({ Authorization: "Bearer tok-1" }),
            }),
        );
    });

    it("fails open cleanly when backend is unreachable or returns empty lists", async () => {
        const fetchMock = vi.fn(async () => {
            throw new Error("network down");
        });
        const event = {
            request: new Request("http://localhost/api/v1/search/trails", { method: "POST" }),
            locals: {
                user: null,
                pb: {
                    baseURL: "http://pb.internal",
                    authStore: { token: "" },
                },
            },
            fetch: fetchMock,
        } as unknown as RequestEvent;

        const result = await withModerationMeiliFilter(event, ["public = true"]);
        expect(result).toEqual(["public = true"]);
    });
});
