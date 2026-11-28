import { MAP_MAX_POLYLINES } from "#lib/config/map.ts";
import { meilisearchErrorResponse } from "#lib/server/backend_proxy.ts";
import { withTrailPreferenceMeiliFilter } from "#lib/server/category_preference_filter.ts";
import { buildTrailSearchBoundsFilter } from "#lib/util/trail_search_util.ts";
import type { RequestEvent } from "@sveltejs/kit";
import Supercluster from "supercluster";

function isFiniteNumber(value: unknown): value is number {
    return typeof value === "number" && Number.isFinite(value);
}

function isValidLngLat(value: any): value is { lat: number; lng: number } {
    return isFiniteNumber(value?.lat) && isFiniteNumber(value?.lng);
}

interface ClusterBboxAccum {
    bbox_w: number;
    bbox_s: number;
    bbox_e: number;
    bbox_n: number;
}

export async function POST(event: RequestEvent) {
    let data: any;
    try {
        data = await event.request.json();
    } catch {
        return Response.json({ message: "invalid_json" }, { status: 400 });
    }

    const { southWest, northEast, zoom, filterText, q = "" } = data ?? {};

    if (!southWest || !northEast || zoom === undefined) {
        return Response.json(
            { message: "Missing required parameters: southWest, northEast, zoom" },
            { status: 400 },
        );
    }

    if (!isValidLngLat(southWest) || !isValidLngLat(northEast) || !isFiniteNumber(zoom)) {
        return Response.json(
            { message: "Invalid cluster bounds or zoom" },
            { status: 400 },
        );
    }

    try {
        const geoFilter = buildTrailSearchBoundsFilter({ northEast, southWest });
        const baseFilters = [geoFilter, filterText].filter(f => f && f !== "");
        const summaryQuery = {
            indexUid: "trails",
            q,
            filter: await withTrailPreferenceMeiliFilter(
                event,
                baseFilters,
            ),
            attributesToRetrieve: ["id", "_geo", "bounding_box_diagonal", "category_icon", "subcategory_id"],
            limit: 10000,
        };
        const response = await event.locals.ms.multiSearch({
            queries: [summaryQuery],
        });
        const hits = response.results[0].hits;
        const totalHits = response.results[0].estimatedTotalHits ?? response.results[0].totalHits;

        const clusteringMaxZoom = event.locals.settings?.behavior?.mapClusteringMaxZoom ?? 11;
        const forceClustering = zoom < clusteringMaxZoom;

        // Dynamic Threshold: Sort by diagonal and pick top N for polylines
        const sortedHits = [...hits].sort((a: any, b: any) => (b.bounding_box_diagonal ?? 0) - (a.bounding_box_diagonal ?? 0));

        const largeHits = forceClustering ? [] : sortedHits.slice(0, MAP_MAX_POLYLINES);
        const smallHits = forceClustering ? sortedHits : sortedHits.slice(MAP_MAX_POLYLINES);

        const smallFeatures: GeoJSON.Feature<GeoJSON.Point, any>[] = smallHits.map((h: any) => ({
            type: "Feature",
            properties: {
                id: h.id,
                bounding_box_diagonal: h.bounding_box_diagonal ?? 0,
                category_icon: h.category_icon ?? "",
                subcategory_id: h.subcategory_id ?? "",
                _lng: h._geo.lng,
                _lat: h._geo.lat,
            },
            geometry: {
                type: "Point",
                coordinates: [h._geo.lng, h._geo.lat],
            },
        }));

        const index = new Supercluster<any, ClusterBboxAccum>({
            radius: 40, // Less aggressive clustering
            maxZoom: 15,
            map: (props) => ({
                bbox_w: props._lng,
                bbox_s: props._lat,
                bbox_e: props._lng,
                bbox_n: props._lat,
            }),
            reduce: (accumulated, props) => {
                if (props.bbox_w < accumulated.bbox_w) accumulated.bbox_w = props.bbox_w;
                if (props.bbox_s < accumulated.bbox_s) accumulated.bbox_s = props.bbox_s;
                if (props.bbox_e > accumulated.bbox_e) accumulated.bbox_e = props.bbox_e;
                if (props.bbox_n > accumulated.bbox_n) accumulated.bbox_n = props.bbox_n;
            },
        });

        index.load(smallFeatures);

        const bbox: [number, number, number, number] = southWest.lng > northEast.lng
            ? [-180, southWest.lat, 180, northEast.lat]
            : [southWest.lng, southWest.lat, northEast.lng, northEast.lat];

        const clusters = index.getClusters(
            bbox,
            Math.floor(zoom),
        );

        function abbreviateCount(count: number): string {
            if (count >= 1000) {
                return (count / 1000).toFixed(1) + "k";
            }
            return count.toString();
        }

        const normalizedSmallFeatures = clusters.map((f: any) => {
            if (f.properties.cluster) {
                f.properties.point_count_abbreviated = abbreviateCount(f.properties.point_count);
            } else {
                delete f.properties._lng;
                delete f.properties._lat;
                f.properties.point_count = 1;
                f.properties.point_count_abbreviated = "1";
                f.properties.is_large = false;
            }
            return f;
        });

        // Step 3: Individual markers for large trails (NOT clustered)
        const largeFeatures: GeoJSON.Feature<GeoJSON.Point, any>[] = largeHits.map((h: any) => ({
            type: "Feature",
            properties: {
                id: h.id,
                cluster: false,
                is_large: true,
                point_count: 1,
                point_count_abbreviated: "1",
                bounding_box_diagonal: h.bounding_box_diagonal ?? 0,
                category_icon: h.category_icon ?? "",
                subcategory_id: h.subcategory_id ?? "",
            },
            geometry: {
                type: "Point",
                coordinates: [h._geo.lng, h._geo.lat], // Back to stable anchor point
            },
        }));

        return Response.json({
            type: "FeatureCollection",
            features: [...normalizedSmallFeatures, ...largeFeatures],
            totalHits,
        });
    } catch (e: unknown) {
        console.error("Clustering error:", e);
        return meilisearchErrorResponse(e, "Unable to cluster trails");
    }
}
