import type { Actor } from "#lib/models/activitypub/actor.ts";
import type { Follow } from "#lib/models/follow.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import { type ListResult } from "pocketbase";

let follows: Actor[] = [];

export async function follows_index(page: number = 1, perPage: number = 10, f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch) {

    const r = await ensureOk(await f(`/api/v1/follow?` + new URLSearchParams({
        page: page.toString(),
        perPage: perPage.toString(),
    }), {
        method: 'GET',
    }));

    const fetchedFollows: ListResult<Actor> = await r.json();

    const result = page > 1 ? [...follows, ...fetchedFollows.items] : fetchedFollows.items

    follows = result;

    return { ...fetchedFollows, items: result };
}

export async function follows_a_b(a: string, b: string, f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch) {
    const r = await ensureOk(await f('/api/v1/follow?' + new URLSearchParams({
        filter: `follower='${a}'&&followee='${b}'`,
    }), {
        method: 'GET',
    }));

    const response: ListResult<Follow> = await r.json();

    return response.items.at(0) ?? null;
}

export async function follows_create(followee: string) {
    await ensureOk(await fetch('/api/v1/follow', {
        method: 'PUT',
        body: JSON.stringify({ followee }),
    }));
}

export async function follows_delete(follow: Follow) {
    await ensureOk(await fetch('/api/v1/follow/' + follow.id, {
        method: 'DELETE',
    }));
}