import { describe, expect, it, vi } from "vitest";
import type { FeedItem } from "#lib/models/feed.ts";
import { feed_index } from "./feed_store";

function makeFeedItem(id: string, type: FeedItem["type"]): FeedItem {
    return {
        id,
        actor: "actor1",
        item: `item-${id}`,
        type,
        expand: {
            item: {} as FeedItem["expand"]["item"],
        },
        created: "2026-11-20 10:00:00.000Z",
    };
}

describe("feed_index", () => {
    it("filters out summit_log items while preserving trails and lists", async () => {
        const trail = makeFeedItem("1", "trail");
        const summitLog = makeFeedItem("2", "summit_log");
        const list = makeFeedItem("3", "list");

        const mockedFetch = vi.fn(async () =>
            Response.json({
                page: 1,
                perPage: 10,
                totalItems: 3,
                totalPages: 1,
                items: [trail, summitLog, list],
            }),
        );

        const result = await feed_index(1, 10, mockedFetch);

        expect(result.items).toEqual([trail, list]);
        expect(result.page).toBe(1);
        expect(result.perPage).toBe(10);
    });

    it("filters summit_log items on subsequent pages when merging into module state", async () => {
        const trail1 = makeFeedItem("p1-t", "trail");
        const log1 = makeFeedItem("p1-l", "summit_log");
        const trail2 = makeFeedItem("p2-t", "trail");
        const log2 = makeFeedItem("p2-l", "summit_log");
        const list2 = makeFeedItem("p2-list", "list");

        const fetchPage1 = vi.fn(async () =>
            Response.json({
                page: 1,
                perPage: 2,
                totalItems: 5,
                totalPages: 2,
                items: [trail1, log1],
            }),
        );
        const fetchPage2 = vi.fn(async () =>
            Response.json({
                page: 2,
                perPage: 2,
                totalItems: 5,
                totalPages: 2,
                items: [trail2, log2, list2],
            }),
        );

        const page1 = await feed_index(1, 2, fetchPage1);
        expect(page1.items).toEqual([trail1]);

        const page2 = await feed_index(2, 2, fetchPage2);
        expect(page2.items).toEqual([trail1, trail2, list2]);
    });
});
