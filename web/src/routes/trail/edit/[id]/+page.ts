import {
    Trail,
    defaultTrailDuplicateOptions,
    hasDuplicatePhotos,
    normalizeTrailDuplicateOptions,
    type TrailDuplicateOptions,
} from "#lib/models/trail.ts";
import { categories_index } from "#lib/stores/category_store.ts";
import { category_preferences_index } from "#lib/stores/category_preference_store.ts";
import { lists_index } from "#lib/stores/list_store.ts";
import { subcategory_preferences_index } from "#lib/stores/subcategory_preference_store.ts";
import { subcategories_index } from "#lib/stores/subcategory_store.ts";
import { trails_show } from "#lib/stores/trail_store.ts";
import { currentUser } from "#lib/stores/user_store.ts";
import { designSelectableCategories } from "#lib/util/category_util.ts";
import { error, type Load } from "@sveltejs/kit";
import { get } from "svelte/store";
import { locale } from "svelte-i18n";

export const load: Load = async ({ params, fetch, url }) => {
    const user = get(currentUser)

    if (!params.id) {
        return error(400, "Bad Request")
    }

    let duplicateSourceTrail: Trail | undefined;
    let duplicateOptions: TrailDuplicateOptions | undefined;
    const trailPromise: Promise<Trail | undefined> =
        params.id === "new"
            ? url.searchParams.has("orig")
                ? (() => {
                      duplicateOptions = duplicateOptionsFromURL(url);
                      const originalId = url.searchParams.get("orig")!;
                      return trails_show(
                          originalId,
                          undefined,
                          undefined,
                          true,
                          fetch,
                          Boolean(duplicateOptions?.summitLogs),
                      );
                  })()
                : Promise.resolve(undefined)
            : trails_show(
                  params.id,
                  undefined,
                  url.searchParams.get("share") ?? undefined,
                  true,
                  fetch,
              );

    const [categories, categoryPreferences, , , lists, loadedTrail] = await Promise.all([
        categories_index(fetch),
        category_preferences_index(fetch),
        subcategories_index(fetch),
        subcategory_preferences_index(fetch),
        lists_index({ q: "", author: user?.actor ?? "" }, 1, -1, fetch),
        trailPromise,
    ]);

    let trail: Trail;
    if (params.id === "new") {
        // duplicate trail
        if (loadedTrail && duplicateOptions) {
            if (hasDuplicatePhotos(duplicateOptions)) {
                duplicateSourceTrail = loadedTrail;
            }
            trail = Trail.from(loadedTrail, user?.actor, duplicateOptions);
        } else {
            const defaultCategory =
                designSelectableCategories(
                    categories,
                    categoryPreferences,
                    get(locale),
                )[0] ?? categories[0];

            trail = defaultCategory
                ? new Trail("", { category: defaultCategory })
                : new Trail("");
        }
    } else {
        trail = loadedTrail!;
    }

    return {
        trail: trail,
        duplicateSourceTrail,
        duplicateOptions,
        lists: lists,
        categories: categories,
        categoryPreferences: categoryPreferences,
    }
};

function duplicateOptionsFromURL(url: URL): TrailDuplicateOptions {
    return normalizeTrailDuplicateOptions({
        waypoints: copyOption(
            url,
            "copyWaypoints",
            defaultTrailDuplicateOptions.waypoints,
        ),
        summitLogs: copyOption(
            url,
            "copySummitLogs",
            defaultTrailDuplicateOptions.summitLogs,
        ),
        trailPhotos: copyOption(
            url,
            "copyTrailPhotos",
            defaultTrailDuplicateOptions.trailPhotos,
        ),
        waypointPhotos: copyOption(
            url,
            "copyWaypointPhotos",
            defaultTrailDuplicateOptions.waypointPhotos,
        ),
        summitLogPhotos: copyOption(
            url,
            "copySummitLogPhotos",
            defaultTrailDuplicateOptions.summitLogPhotos,
        ),
    });
}

function copyOption(url: URL, name: string, fallback: boolean) {
    const value = url.searchParams.get(name);
    if (value === null) {
        return fallback;
    }

    return value === "true";
}
