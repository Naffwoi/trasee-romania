import { browser } from "$app/env";
import type { UserCategoryPreference } from "#lib/models/category_preference.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import { writable, type Writable } from "svelte/store";

export const categoryPreferences: Writable<UserCategoryPreference[]> = writable(
    [],
);

export async function category_preferences_index(
    f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch,
) {
    const r = await ensureOk(await f("/api/v1/user-category-preference", {
        method: "GET",
    }));

    const response = (await r.json()) as UserCategoryPreference[];
    if (browser) {
        categoryPreferences.set(response);
    }

    return response;
}

export async function category_preferences_save(
    preference: Pick<UserCategoryPreference, "category" | "visible">,
) {
    const r = await ensureOk(await fetch("/api/v1/user-category-preference", {
        method: "PUT",
        body: JSON.stringify(preference),
    }));

    const response = (await r.json()) as UserCategoryPreference;
    categoryPreferences.update((preferences) => [
        ...preferences.filter((item) => item.id !== response.id),
        response,
    ]);

    return response;
}

export async function category_preferences_reorder(categories: string[]) {
    const r = await ensureOk(await fetch("/api/v1/user-category-preference/reorder", {
        method: "POST",
        body: JSON.stringify({ categories }),
    }));

    return await r.json();
}
