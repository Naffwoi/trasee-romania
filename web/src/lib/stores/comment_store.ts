import { Comment } from "#lib/models/comment.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import { type ListResult } from "pocketbase";
import { get, writable, type Writable } from "svelte/store";
import { currentUser } from "./user_store";

export const comments: Writable<Comment[]> = writable([])

export async function comments_index(trailId: string) {
    const r = await ensureOk(await fetch(`/api/v1/trail/${trailId}/comment?` + new URLSearchParams({
        expand: "author",
        sort: "-created",
    }), {
        method: 'GET',
    }));

    const fetchedComments: ListResult<Comment> = await r.json();

    comments.set(fetchedComments.items);

    return fetchedComments.items;
}

export async function comments_create(comment: Comment) {
    const user = get(currentUser)
    if (!user) {
        throw Error("Unauthenticated")
    }

    comment.author = user.actor

    const r = await ensureOk(await fetch('/api/v1/comment?' + new URLSearchParams({
        expand: "author",
    }), {
        method: 'PUT',
        body: JSON.stringify(comment),
    }));

    const model: Comment = await r.json();

    return model;
}

export async function comments_update(comment: Comment) {
    const r = await ensureOk(await fetch('/api/v1/comment/' + comment.id, {
        method: 'POST',
        body: JSON.stringify(comment),
    }));

    const model: Comment = await r.json();

    return model;
}

export async function comments_delete(comment: Comment) {
    await ensureOk(await fetch('/api/v1/comment/' + comment.id, {
        method: 'DELETE',
    }));
}