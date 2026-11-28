import type { FeedItem } from "#lib/models/feed.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import type { ListResult } from "pocketbase";

let feed: FeedItem[] = []


export async function feed_index(page: number, perPage: number = 10, f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch) {
    const r = await ensureOk(await f(`/api/v1/feed?` + new URLSearchParams({
        page: page.toString(),
        perPage: perPage.toString(),
        sort: '-created'
    }), {
        method: 'GET',
    }));

    const fetchedFeed: ListResult<FeedItem> = await r.json()
    const filteredItems = fetchedFeed.items.filter((item) => item.type !== "summit_log")

    const result = page > 1 ? [...feed, ...filteredItems] : filteredItems

    feed = result;

    return { ...fetchedFeed, items: result };

}
