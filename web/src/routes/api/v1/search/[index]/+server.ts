import { defaultTrailSearchAttributes } from "#lib/models/trail.ts";
import { meilisearchErrorResponse } from "#lib/server/backend_proxy.ts";
import { withTrailPreferenceMeiliFilter } from "#lib/server/category_preference_filter.ts";
import { withModerationMeiliFilter } from "#lib/server/moderation_filter.ts";
import type { RequestEvent } from "@sveltejs/kit";

const MAP_TRAIL_SEARCH_ATTRIBUTES = defaultTrailSearchAttributes.filter(
    (attr) => attr !== "description",
);

/**
 * @swagger
 * /api/v1/search/{index}:
 *   post:
 *     summary: Search Meilisearch index
 *     description: Performs a search on a specific Meilisearch index
 *     tags:
 *       - Search
 *     parameters:
 *       - in: path
 *         name: index
 *         required: true
 *         schema:
 *           type: string
 *     requestBody:
 *       required: true
 *       content:
 *         application/json:
 *           schema:
 *             type: object
 *             required:
 *               - q
 *             properties:
 *               q:
 *                 type: string
 *               options:
 *                 type: object
 *     responses:
 *       200:
 *         description: Meilisearch search results
 *         content:
 *           application/json:
 *             schema:
 *               type: object
 *       400:
 *         description: Bad Request
 *       500:
 *         description: Internal Server Error
 */
export async function POST(event: RequestEvent) {
    let data: any;
    try {
        data = await event.request.json();
    } catch {
        return Response.json({ message: "invalid_json" }, { status: 400 });
    }

    const isMapRequest =
        event.params.index === "trails" &&
        (event.url?.searchParams?.get("map") === "1" ||
            data?.map === 1 ||
            data?.map === true);

    try {
        if (event.params.index === "trails") {
            const prefFilter = await withTrailPreferenceMeiliFilter(
                event,
                data.options?.filter,
            );
            const options = {
                ...(data.options ?? {}),
                filter: await withModerationMeiliFilter(event, prefFilter),
            };
            if (isMapRequest) {
                const attrs = options.attributesToRetrieve;
                if (Array.isArray(attrs) && !attrs.includes("*")) {
                    options.attributesToRetrieve = attrs.filter(
                        (attr: unknown) => attr !== "description",
                    );
                } else {
                    options.attributesToRetrieve = [...MAP_TRAIL_SEARCH_ATTRIBUTES];
                }
            }
            data.options = options;
        }
        const r = await event.locals.ms
            .index(event.params.index as string)
            .search(data.q, data.options);
        if (isMapRequest && Array.isArray(r?.hits)) {
            for (const hit of r.hits as Array<Record<string, unknown>>) {
                if (hit && typeof hit === "object" && "description" in hit) {
                    delete hit.description;
                }
            }
        }
        return Response.json(r);
    } catch (e: unknown) {
        console.error(e);
        return meilisearchErrorResponse(e, "Search failed");
    }
}
