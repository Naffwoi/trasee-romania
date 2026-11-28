import type { TrailLinkShare } from "#lib/models/trail_link_share.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import { type ListResult } from "pocketbase";
import { writable, type Writable } from "svelte/store";

export const linkShares: Writable<TrailLinkShare[]> = writable([])


export async function trail_link_share_index(trail?: string, f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch) {
    let filter = ""
    filter += `trail='${trail}'`

    const r = await ensureOk(await f('/api/v1/trail-link-share?' + new URLSearchParams({
        filter: filter,
        expand: "actor"
    }), {
        method: 'GET',
    }));

    const response: ListResult<TrailLinkShare> = await r.json();

    linkShares.set(response.items);

    return response.items;

}

export async function trail_link_share_create(share: TrailLinkShare) {
    await ensureOk(await fetch('/api/v1/trail-link-share', {
        method: 'PUT',
        body: JSON.stringify(share),
    }));
}

export async function trail_link_share_delete(share: TrailLinkShare) {
    await ensureOk(await fetch('/api/v1/trail-link-share/' + share.id, {
        method: 'DELETE',
    }));
}