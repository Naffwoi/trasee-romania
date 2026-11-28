import { type Tag } from "#lib/models/tag.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import { normalizeTagName } from "#lib/util/tag_name.ts";
import PocketBase, { type ListResult } from "pocketbase";
import { writable, type Writable } from "svelte/store";

let tags: Writable<Tag[]> = writable([]);
const filterBuilder = new PocketBase();


export async function tags_index(name: string, f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch) {
    const r = await ensureOk(await f('/api/v1/tag?' + new URLSearchParams({
        filter: filterBuilder.filter("name ~ {:name}", { name }),
    }), {
        method: 'GET',
    }));

    const response: ListResult<Tag> = await r.json();

    tags.set(response.items);

    return response;

}

export async function tags_create(tag: Tag) {
    const name = normalizeTagName(tag.name);
    const lookup = await ensureOk(await fetch('/api/v1/tag/lookup', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ name }),
    }));

    const existing: { items: Tag[] } = await lookup.json();
    if (existing.items.length) {
        return existing.items[0];
    }

    const r = await ensureOk(await fetch('/api/v1/tag', {
        method: 'PUT',
        body: JSON.stringify({ ...tag, name }),
    }));

    return await r.json();

}
