import type { TrailLike } from "#lib/models/trail_like.ts";
import { ensureOk } from "#lib/util/api_util.ts";

export async function trail_like_create(like: TrailLike) {
    const r = await ensureOk(await fetch('/api/v1/trail-like', {
        method: 'PUT',
        body: JSON.stringify(like),
    }));

    const response: TrailLike =  await r.json()

    return response
}

export async function trail_like_delete(like: TrailLike) {
    await ensureOk(await fetch('/api/v1/trail-like/delete', {
        method: 'POST',
        body: JSON.stringify(like)
    }));
}