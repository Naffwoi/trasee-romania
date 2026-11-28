import { refreshAll } from "$app/navigation";
import { Settings } from "#lib/models/settings.ts";
import { APIError, ensureOk } from "#lib/util/api_util.ts";

export async function settings_for_user(userId: string): Promise<Settings> {
    const r = await ensureOk(
        await fetch(`/api/v1/user/${userId}?expand=settings_via_user`),
    );
    const user = await r.json();
    // settings.user has a unique index, so PocketBase expands the
    // back-relation as a single record. A backend that predates the index
    // returns a list instead, e.g. while web is upgraded before the database.
    const expanded: Settings | Settings[] | undefined = user.expand?.settings_via_user;
    const settings = Array.isArray(expanded)
        ? (expanded.length === 1 ? expanded[0] : undefined)
        : expanded;
    if (!settings?.id || settings.user !== userId) {
        throw new APIError(404, 'Settings not found', undefined);
    }
    return settings;
}

export async function settings_update(settings: Settings) {
    const r = await ensureOk(
        await fetch('/api/v1/settings/' + settings.id, {
            method: 'POST',
            body: JSON.stringify(settings),
        }),
    );

    await refreshAll()
    return await r.json();
}
