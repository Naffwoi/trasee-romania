import { describe, expect, it, vi } from "vitest";
import { APIError } from "#lib/util/api_util.ts";
import { categories_index } from "./category_store";
import { category_preferences_index } from "./category_preference_store";
import { feed_index } from "./feed_store";
import { follows_index } from "./follow_store";
import { list_share_index } from "./list_share_store";
import { lists_index, lists_show } from "./list_store";
import { notifications_index } from "./notification_store";
import { plugin_instances_index } from "./plugin_instance_store";
import { plugins_index } from "./plugin_store";
import { profile_show } from "./profile_store";
import { searchTrails, searchLists, searchLocations } from "./search_store";
import { subcategories_index } from "./subcategory_store";
import { subcategory_preferences_index } from "./subcategory_preference_store";
import { summit_logs_index } from "./summit_log_store";
import { tags_index } from "./tag_store";
import { trail_link_share_index } from "./trail_link_share_store";
import { trail_share_index } from "./trail_share_store";
import { trails_recommend, trails_search_bounds, trails_show } from "./trail_store";

function html502Fetch() {
    return vi.fn(
        async () =>
            new Response("<html><body>502 Bad Gateway</body></html>", {
                status: 502,
                statusText: "Bad Gateway",
                headers: { "Content-Type": "text/html" },
            }),
    );
}

function jsonErrorFetch(status: number, body: Record<string, unknown>) {
    return vi.fn(async () => Response.json(body, { status }));
}

describe("WEB-13 store error handling via ensureOk", () => {
    const emptyFilter = {
        q: "",
        category: [],
        subcategory: [],
        tags: [],
        difficulty: [],
        distanceMin: 0,
        distanceMax: 100000,
        distanceLimit: 100000,
        elevationGainMin: 0,
        elevationGainMax: 10000,
        elevationGainLimit: 10000,
        elevationLossMin: 0,
        elevationLossMax: 10000,
        elevationLossLimit: 10000,
        sort: "created",
        sortOrder: "-",
        near: {},
    } as any;

    const storeCalls: Array<[string, (f: typeof fetch) => Promise<unknown>]> = [
        ["categories_index", (f) => categories_index(f)],
        ["category_preferences_index", (f) => category_preferences_index(f)],
        ["subcategories_index", (f) => subcategories_index(f)],
        ["subcategory_preferences_index", (f) => subcategory_preferences_index(f)],
        ["feed_index", (f) => feed_index(1, 10, f)],
        ["follows_index", (f) => follows_index(1, 10, f)],
        ["list_share_index", (f) => list_share_index("list1", f)],
        ["lists_index", (f) => lists_index(undefined, 1, 5, f)],
        ["lists_show", (f) => lists_show("list1", undefined, f)],
        ["notifications_index", (f) => notifications_index({ recipient: "u1" }, 1, 10, f)],
        ["plugin_instances_index", (f) => plugin_instances_index(f)],
        ["plugins_index", (f) => plugins_index(f)],
        ["profile_show", (f) => profile_show("alice", f)],
        ["searchTrails", (f) => searchTrails("bucegi", {}, f)],
        ["searchLists", (f) => searchLists("bucegi", {}, f)],
        ["searchLocations", (f) => searchLocations("Sinaia", 5, f)],
        ["summit_logs_index", (f) => summit_logs_index(undefined, undefined, f)],
        ["tags_index", (f) => tags_index("alpine", f)],
        ["trail_link_share_index", (f) => trail_link_share_index("t1", f)],
        ["trail_share_index", (f) => trail_share_index({ trail: "t1" }, f)],
        ["trails_recommend", (f) => trails_recommend(5, f)],
        ["trails_search_bounds", (f) => trails_search_bounds(emptyFilter, f)],
        ["trails_show", (f) => trails_show("t1", undefined, undefined, false, f)],
    ];

    it.each(storeCalls)(
        "%s throws APIError (not SyntaxError) on non-JSON HTML 502 error page",
        async (_name, callStore) => {
            const f = html502Fetch();
            await expect(callStore(f)).rejects.toBeInstanceOf(APIError);
            await expect(callStore(f)).rejects.toMatchObject({
                status: 502,
                message: "Bad Gateway",
            });
        },
    );

    it("preserves status, message, and detail from JSON error responses", async () => {
        const f = jsonErrorFetch(403, { message: "forbidden", detail: { reason: "private" } });
        await expect(trails_show("t1", undefined, undefined, false, f)).rejects.toMatchObject({
            status: 403,
            message: "forbidden",
            detail: { reason: "private" },
        });
    });

    it("preserves legacy PocketBase `data` field as APIError.detail when `detail` is absent", async () => {
        const f = jsonErrorFetch(400, { message: "validation_failed", data: { name: { code: "required" } } });
        await expect(lists_show("list1", undefined, f)).rejects.toMatchObject({
            status: 400,
            message: "validation_failed",
            detail: { name: { code: "required" } },
        });
        await expect(trails_show("t1", undefined, undefined, false, f)).rejects.toMatchObject({
            status: 400,
            message: "validation_failed",
            detail: { name: { code: "required" } },
        });
    });
});
