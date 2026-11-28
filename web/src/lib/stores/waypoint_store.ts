import { Waypoint } from "#lib/models/waypoint.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import { get, writable, type Writable } from "svelte/store";
import { currentUser } from "./user_store";
import type { AuthRecord } from "pocketbase";

export const waypoint: Writable<Waypoint> = writable(new Waypoint(0, 0));

export async function waypoints_create(waypoint: Waypoint, f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch, user?: AuthRecord) {
    user ??= get(currentUser)
    if (!user) {
        throw Error("Unauthenticated")
    }

    waypoint.author = user.actor

    let r = await ensureOk(await f('/api/v1/waypoint', {
        method: 'PUT',
        body: JSON.stringify(waypoint),
    }));


    if (waypoint._photos && waypoint._photos.length) {
        let model: Waypoint = await r.json();

        const formData = new FormData()

        for (const photo of waypoint._photos) {
            formData.append("photos", photo)
        }

        r = await ensureOk(await fetch(`/api/v1/waypoint/${model.id!}/file`, {
            method: 'POST',
            body: formData,
        }));
    }

    return await r.json();

}

export async function waypoints_update(oldWaypoint: Waypoint, newWaypoint: Waypoint) {
    const user = get(currentUser)
    if (!user) {
        throw Error("Unauthenticated")
    }
    newWaypoint.author = user.id

    let r = await ensureOk(await fetch('/api/v1/waypoint/' + newWaypoint.id, {
        method: 'POST',
        body: JSON.stringify(newWaypoint),
    }));

    const formData = new FormData()

    for (const photo of newWaypoint._photos ?? []) {
        formData.append("photos", photo)
    }

    const deletedPhotos = oldWaypoint.photos.filter(oldPhoto => !newWaypoint.photos.find(newPhoto => newPhoto === oldPhoto));

    for (const deletedPhoto of deletedPhotos) {
        formData.append("photos-", deletedPhoto.replace(/^.*[\\/]/, ''));
    }

    if ([...formData.keys()].length === 0) {
        return await r.json();
    }

    r = await ensureOk(await fetch(`/api/v1/waypoint/${newWaypoint.id!}/file`, {
        method: 'POST',
        body: formData,
    }));

    return await r.json();

}

export async function waypoints_delete(waypoint: Waypoint) {
    const r = await ensureOk(await fetch('/api/v1/waypoint/' + waypoint.id, {
        method: 'DELETE',
    }));

    return await r.json();

}