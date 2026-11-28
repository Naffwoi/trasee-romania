import type { Notification } from "#lib/models/notification.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import { type ListResult } from "pocketbase";

let notifications: Notification[] = [];

export async function notifications_index(data: { recipient: string, seen?: boolean }, page: number = 1, perPage: number = 10, f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch) {
    const r = await ensureOk(await f('/api/v1/notification?' + new URLSearchParams({
        filter: `recipient='${data.recipient}'` + (data.seen !== undefined ? `&&seen=${data.seen}` : ''),
        sort: '+seen,-created',
        expand: 'author',
        page: page.toString(),
        "perPage": perPage.toString()
    }), {
        method: 'GET',
    }));

    const fetchedNotifications: ListResult<Notification> = await r.json();

    const result = page > 1 ? [...notifications, ...fetchedNotifications.items] : fetchedNotifications.items

    notifications = result;

    return { ...fetchedNotifications, items: result };
}

export async function notifications_mark_as_seen(notification: Notification) {
    await ensureOk(await fetch('/api/v1/notification/' + notification.id, {
        method: 'POST',
        body: JSON.stringify({ seen: true }),
    }));
}
