import * as privateEnv from "$app/env/private";
import { MAP_MAX_POLYLINES } from "#lib/config/map.ts";
import { readOptionalPrivateEnv } from "#lib/server/optional_private_env.ts";
import { Meilisearch } from "meilisearch";
import Supercluster from "supercluster";

const INDEX_TTL_MS = 5 * 60 * 1000;
const INDEX_RETRY_MS = 30 * 1000;
const SEARCH_CLIENT_TTL_MS = 50 * 60 * 1000;
const PAGE_SIZE = 1000;
const DEFAULT_CLUSTERING_MAX_ZOOM = 11;
const MAX_MERCATOR_LAT = 85.0511287798066;
const TILE_QUERY_EPS_DEG = 1e-6;
const PUBLIC_TRAIL_ATTRIBUTES = [
    "id",
    "_geo",
    "bounding_box_diagonal",
    "category_icon",
    "subcategory_id",
];

interface ClusterBboxAccum {
    bbox_w: number;
    bbox_s: number;
    bbox_e: number;
    bbox_n: number;
}

export interface MeiliSearchLike {
    index(uid: string): {
        search(q: string, options?: Record<string, unknown>): Promise<{ hits: any[] }>;
    };
}

export interface PocketBaseSendLike {
    send(path: string, options?: Record<string, unknown>): Promise<any>;
}

export interface ClusterTilesContext {
    locals?: {
        ms?: MeiliSearchLike;
        pb?: PocketBaseSendLike;
    };
    ms?: MeiliSearchLike;
    pb?: PocketBaseSendLike;
    fetch?: typeof fetch;
    mapClusteringMaxZoom?: number;
    maxPolylines?: number;
}

export interface ClusterTileCollection {
    type: "FeatureCollection";
    features: GeoJSON.Feature<GeoJSON.Point, Record<string, any>>[];
}

let cachedIndex: Supercluster<any, ClusterBboxAccum> | null = null;
let cachedExpiresAt = 0;
let inFlightBuild: Promise<Supercluster<any, ClusterBboxAccum>> | null = null;

let cachedMsClient: MeiliSearchLike | null = null;
let cachedMsHost = "";
let cachedMsExpiresAt = 0;
let inFlightTokenPromise: Promise<MeiliSearchLike> | null = null;

/** Resets all in-memory index and Meilisearch client caches (for unit tests). */
export function resetClusterTilesCacheForTests(): void {
    cachedIndex = null;
    cachedExpiresAt = 0;
    inFlightBuild = null;
    cachedMsClient = null;
    cachedMsHost = "";
    cachedMsExpiresAt = 0;
    inFlightTokenPromise = null;
}

function tileYToLat(y: number, n: number): number {
    const mercY = Math.PI * (1 - (2 * y) / n);
    return (Math.atan(Math.sinh(mercY)) * 180) / Math.PI;
}

/**
 * Returns the exact Web Mercator tile bounding box `[west, south, east, north]` in WGS84 degrees.
 */
export function tileBbox(z: number, x: number, y: number): [number, number, number, number] {
    const n = 2 ** z;
    const west = (x / n) * 360 - 180;
    const east = ((x + 1) / n) * 360 - 180;
    const north = tileYToLat(y, n);
    const south = tileYToLat(y + 1, n);
    return [west, south, east, north];
}

function lngToMercatorX(lng: number): number {
    return lng / 360 + 0.5;
}

function latToMercatorY(lat: number): number {
    const clamped = Math.max(-MAX_MERCATOR_LAT, Math.min(MAX_MERCATOR_LAT, lat));
    const sin = Math.sin((clamped * Math.PI) / 180);
    const y = 0.5 - (0.25 * Math.log((1 + sin) / (1 - sin))) / Math.PI;
    return y < 0 ? 0 : y > 1 ? 1 : y;
}

function canonicalTile(lng: number, lat: number, z: number): [number, number] {
    const n = 2 ** z;
    const mx = lngToMercatorX(lng);
    const my = latToMercatorY(lat);
    const tx = Math.min(n - 1, Math.max(0, Math.floor(mx * n)));
    const ty = Math.min(n - 1, Math.max(0, Math.floor(my * n)));
    return [tx, ty];
}

function paddedQueryBbox(z: number, x: number, y: number): [number, number, number, number] {
    if (z === 0) {
        return [-180, -90, 180, 90];
    }
    const n = 2 ** z;
    const [west, south, east, north] = tileBbox(z, x, y);
    return [
        x === 0 ? -180 : Math.max(-180, west - TILE_QUERY_EPS_DEG),
        y === n - 1 ? -90 : Math.max(-90, south - TILE_QUERY_EPS_DEG),
        x === n - 1 ? 180 : Math.min(180, east + TILE_QUERY_EPS_DEG),
        y === 0 ? 90 : Math.min(90, north + TILE_QUERY_EPS_DEG),
    ];
}

function abbreviateCount(count: number): string {
    if (count >= 1000) {
        return (count / 1000).toFixed(1) + "k";
    }
    return count.toString();
}

function isMeiliAuthError(e: unknown): boolean {
    const err = e as {
        code?: unknown;
        httpStatus?: unknown;
        cause?: { code?: unknown };
        response?: { status?: unknown };
    } | null;
    const code =
        typeof err?.cause?.code === "string"
            ? err.cause.code
            : typeof err?.code === "string"
              ? err.code
              : null;
    if (code === "invalid_api_key" || code === "missing_authorization_header") {
        return true;
    }
    const status =
        typeof err?.response?.status === "number"
            ? err.response.status
            : typeof err?.httpStatus === "number"
              ? err.httpStatus
              : null;
    return status === 401 || status === 403;
}

async function getPublicSearchClient(
    ctx: ClusterTilesContext,
    forceRefresh = false,
): Promise<{ client: MeiliSearchLike; isManaged: boolean }> {
    const injected = ctx.ms ?? ctx.locals?.ms;
    if (injected) {
        return { client: injected, isManaged: false };
    }

    const host = readOptionalPrivateEnv(privateEnv, "MEILI_URL");
    if (!host) {
        throw new Error("Missing MEILI_URL");
    }

    if (forceRefresh) {
        cachedMsClient = null;
        cachedMsExpiresAt = 0;
    }

    if (cachedMsClient && cachedMsHost === host && Date.now() < cachedMsExpiresAt) {
        return { client: cachedMsClient, isManaged: true };
    }

    if (inFlightTokenPromise) {
        const client = await inFlightTokenPromise;
        return { client, isManaged: true };
    }

    const pb = ctx.pb ?? ctx.locals?.pb;
    if (!pb) {
        throw new Error("Missing PocketBase client for /search/token");
    }

    inFlightTokenPromise = (async () => {
        try {
            const res = await pb.send("/search/token", {
                method: "GET",
                ...(ctx.fetch ? { fetch: ctx.fetch } : {}),
                requestKey: null,
            });
            const token = typeof res?.token === "string" ? res.token : "";
            if (!token) {
                throw new Error("Missing public search token from /search/token");
            }
            const client = new Meilisearch({ host, apiKey: token }) as unknown as MeiliSearchLike;
            cachedMsClient = client;
            cachedMsHost = host;
            cachedMsExpiresAt = Date.now() + SEARCH_CLIENT_TTL_MS;
            return client;
        } finally {
            inFlightTokenPromise = null;
        }
    })();

    const client = await inFlightTokenPromise;
    return { client, isManaged: true };
}

async function fetchAllPublicTrails(ctx: ClusterTilesContext, forceTokenRefresh = false): Promise<any[]> {
    const { client, isManaged } = await getPublicSearchClient(ctx, forceTokenRefresh);
    const hits: any[] = [];
    let offset = 0;

    try {
        while (true) {
            const page = await client.index("trails").search("", {
                filter: "public = true",
                attributesToRetrieve: PUBLIC_TRAIL_ATTRIBUTES,
                limit: PAGE_SIZE,
                offset,
            });
            const pageHits = Array.isArray(page?.hits) ? page.hits : [];
            hits.push(...pageHits);
            if (pageHits.length < PAGE_SIZE) {
                break;
            }
            offset += PAGE_SIZE;
        }
        return hits;
    } catch (e) {
        if (isManaged && !forceTokenRefresh && isMeiliAuthError(e)) {
            return fetchAllPublicTrails(ctx, true);
        }
        throw e;
    }
}

async function buildPublicIndex(ctx: ClusterTilesContext): Promise<Supercluster<any, ClusterBboxAccum>> {
    const hits = await fetchAllPublicTrails(ctx);

    const features: GeoJSON.Feature<GeoJSON.Point, any>[] = [];
    for (const h of hits) {
        const lat = h?._geo?.lat;
        const lng = h?._geo?.lng;
        if (typeof lat !== "number" || !Number.isFinite(lat) || typeof lng !== "number" || !Number.isFinite(lng)) {
            continue;
        }
        features.push({
            type: "Feature",
            properties: {
                id: h.id,
                bounding_box_diagonal: h.bounding_box_diagonal ?? 0,
                category_icon: h.category_icon ?? "",
                subcategory_id: h.subcategory_id ?? "",
                _lng: lng,
                _lat: lat,
            },
            geometry: {
                type: "Point",
                coordinates: [lng, lat],
            },
        });
    }

    const index = new Supercluster<any, ClusterBboxAccum>({
        radius: 40,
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
    index.load(features);
    return index;
}

/**
 * Returns the global public trail Supercluster index, cached in memory for 5 minutes
 * with single-flight rebuild deduplication.
 */
export async function getPublicIndex(
    ctx: ClusterTilesContext = {},
): Promise<Supercluster<any, ClusterBboxAccum>> {
    if (cachedIndex !== null && Date.now() < cachedExpiresAt) {
        return cachedIndex;
    }
    if (inFlightBuild === null) {
        inFlightBuild = (async () => {
            try {
                const index = await buildPublicIndex(ctx);
                cachedIndex = index;
                cachedExpiresAt = Date.now() + INDEX_TTL_MS;
                return index;
            } catch (e) {
                if (cachedIndex !== null) {
                    // Keep serving the stale index and retry after a short pause.
                    cachedExpiresAt = Date.now() + INDEX_RETRY_MS;
                }
                throw e;
            } finally {
                inFlightBuild = null;
            }
        })();
    }

    if (cachedIndex !== null) {
        // Stale-while-revalidate: answer with the old index, rebuild in background.
        inFlightBuild.catch((e) => {
            console.error("cluster tile index rebuild failed; serving stale index", e);
        });
        return cachedIndex;
    }
    return inFlightBuild;
}

function resolveClusteringMaxZoom(ctx?: ClusterTilesContext): number {
    if (typeof ctx?.mapClusteringMaxZoom === "number" && Number.isFinite(ctx.mapClusteringMaxZoom)) {
        return ctx.mapClusteringMaxZoom;
    }
    const envRaw =
        readOptionalPrivateEnv(privateEnv, "MAP_CLUSTERING_MAX_ZOOM") ||
        (typeof process !== "undefined" ? process.env.MAP_CLUSTERING_MAX_ZOOM ?? "" : "");
    if (envRaw !== "") {
        const parsed = Number(envRaw);
        if (Number.isFinite(parsed)) {
            return parsed;
        }
    }
    return DEFAULT_CLUSTERING_MAX_ZOOM;
}

/**
 * Queries the cached global public Supercluster index for tile `(z, x, y)`,
 * deduplicates boundary features canonically, and normalizes cluster/leaf properties.
 */
export async function buildTile(
    z: number,
    x: number,
    y: number,
    ctx: ClusterTilesContext = {},
): Promise<ClusterTileCollection> {
    const index = await getPublicIndex(ctx);
    const rawFeatures = index.getClusters(paddedQueryBbox(z, x, y), z);

    const features: GeoJSON.Feature<GeoJSON.Point, Record<string, any>>[] = [];
    for (const f of rawFeatures as any[]) {
        const coords = f?.geometry?.coordinates;
        if (!Array.isArray(coords) || coords.length < 2) {
            continue;
        }
        const [lng, lat] = coords;
        const [tx, ty] = canonicalTile(lng, lat, z);
        if (tx !== x || ty !== y) {
            continue;
        }

        if (f.properties?.cluster) {
            features.push({
                type: "Feature",
                ...(f.id !== undefined ? { id: f.id } : {}),
                properties: {
                    cluster: true,
                    cluster_id: f.properties.cluster_id,
                    point_count: f.properties.point_count,
                    point_count_abbreviated: abbreviateCount(f.properties.point_count),
                    bbox_w: f.properties.bbox_w,
                    bbox_s: f.properties.bbox_s,
                    bbox_e: f.properties.bbox_e,
                    bbox_n: f.properties.bbox_n,
                },
                geometry: {
                    type: "Point",
                    coordinates: [lng, lat],
                },
            });
        } else {
            features.push({
                type: "Feature",
                properties: {
                    id: f.properties.id,
                    cluster: false,
                    is_large: false,
                    point_count: 1,
                    point_count_abbreviated: "1",
                    bounding_box_diagonal: f.properties.bounding_box_diagonal ?? 0,
                    category_icon: f.properties.category_icon ?? "",
                    subcategory_id: f.properties.subcategory_id ?? "",
                },
                geometry: {
                    type: "Point",
                    coordinates: [lng, lat],
                },
            });
        }
    }

    const clusteringMaxZoom = resolveClusteringMaxZoom(ctx);
    const maxPolylines = ctx.maxPolylines ?? MAP_MAX_POLYLINES;
    const maxLarge = Math.max(0, Math.floor(maxPolylines / 4));
    if (z >= clusteringMaxZoom && maxLarge > 0) {
        const leafIndices: number[] = [];
        for (let i = 0; i < features.length; i++) {
            if (!features[i].properties.cluster) {
                leafIndices.push(i);
            }
        }
        leafIndices.sort((a, b) => {
            const diff =
                (features[b].properties.bounding_box_diagonal ?? 0) -
                (features[a].properties.bounding_box_diagonal ?? 0);
            if (diff !== 0) return diff;
            return String(features[a].properties.id ?? "").localeCompare(
                String(features[b].properties.id ?? ""),
            );
        });
        for (let i = 0; i < Math.min(maxLarge, leafIndices.length); i++) {
            features[leafIndices[i]].properties.is_large = true;
        }
    }

    return {
        type: "FeatureCollection",
        features,
    };
}
