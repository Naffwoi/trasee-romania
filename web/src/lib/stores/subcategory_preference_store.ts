import { browser } from "$app/env";
import type { UserSubcategoryPreference } from "#lib/models/subcategory_preference.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import { writable, type Writable } from "svelte/store";

export const subcategoryPreferences: Writable<UserSubcategoryPreference[]> =
    writable([]);

export async function subcategory_preferences_index(
    f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch,
) {
    const r = await ensureOk(await f("/api/v1/user-subcategory-preference", {
        method: "GET",
    }));

    const response = (await r.json()) as UserSubcategoryPreference[];
    if (browser) {
        subcategoryPreferences.set(response);
    }

    return response;
}

export async function subcategory_preferences_save(
    preference: Pick<UserSubcategoryPreference, "subcategory" | "visible">,
) {
    const r = await ensureOk(await fetch("/api/v1/user-subcategory-preference", {
        method: "PUT",
        body: JSON.stringify(preference),
    }));

    const response = (await r.json()) as UserSubcategoryPreference;
    subcategoryPreferences.update((preferences) => [
        ...preferences.filter((item) => item.id !== response.id),
        response,
    ]);

    return response;
}

export async function subcategory_preferences_reorder(
    category: string,
    subcategories: string[],
) {
    const r = await ensureOk(await fetch("/api/v1/user-subcategory-preference/reorder", {
        method: "POST",
        body: JSON.stringify({ category, subcategories }),
    }));

    return await r.json();
}
