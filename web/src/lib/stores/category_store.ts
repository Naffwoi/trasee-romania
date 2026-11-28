import type { Category } from "#lib/models/category.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import { type ListResult } from "pocketbase";
import { writable, type Writable } from "svelte/store";

export const categories: Writable<Category[]> = writable([])

export async function categories_index(f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch) {
    const r = await ensureOk(await f('/api/v1/category?perPage=-1&sort=name', {
        method: 'GET',
    }));

    const response: ListResult<Category> = await r.json();

    categories.set(response.items);

    return response.items as Category[];
}
