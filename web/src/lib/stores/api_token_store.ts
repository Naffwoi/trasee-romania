import { get } from "svelte/store";
import { currentUser } from "./user_store";
import type { APIToken } from "#lib/models/api_token.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import type { ListResult } from "pocketbase";

export async function api_tokens_index(f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch) {
    const r = await ensureOk(
        await f(`/api/v1/api-token`, {
            method: 'GET',
        }),
    );

    const fetchedTokens: ListResult<APIToken> = await r.json();

    return fetchedTokens;
}

export async function api_tokens_create(apiToken: APIToken) {
    const user = get(currentUser)
    if (!user) {
        throw Error("Unauthenticated")
    }

    apiToken.user = user.id

    const r = await ensureOk(
        await fetch('/api/v1/api-token', {
            method: 'PUT',
            body: JSON.stringify(apiToken),
        }),
    );

    const model: APIToken & { rawToken: string } = await r.json();

    return model;
}

export async function api_tokens_delete(token: APIToken) {
    const r = await ensureOk(
        await fetch('/api/v1/api-token/' + token.id, {
            method: 'DELETE',
        }),
    );

    return await r.json();
}
