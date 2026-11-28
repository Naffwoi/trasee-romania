import type { Trail } from "#lib/models/trail.ts";
import { categories_index } from "#lib/stores/category_store.ts";
import { subcategories_index } from "#lib/stores/subcategory_store.ts";
import { trails_recommend } from "#lib/stores/trail_store.ts";
import type { Load } from "@sveltejs/kit";

export const load: Load = async ({ fetch }) => {
    try {
        await Promise.all([
            categories_index(fetch),
            subcategories_index(fetch),
        ]);
        const trails: Trail[] = await trails_recommend(4, fetch);
        return { trails: trails ?? [] };
    } catch (e) {
        if (!(e instanceof Error) || e.message !== "Unauthorized") {
            console.error(e);
        }
    }
    return { trails: [] };
};
