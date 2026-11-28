import { codeForHttpStatus, errorJson } from "#lib/server/api_error_envelope.ts";
import { meilisearchErrorResponse } from "#lib/server/backend_proxy.ts";
import { buildTile } from "#lib/server/cluster_tiles.ts";
import type { RequestEvent } from "@sveltejs/kit";
import { createHash } from "node:crypto";

const CACHE_CONTROL = "public, max-age=300, s-maxage=900, stale-while-revalidate=3600";
const MAX_TILE_ZOOM = 17;

function parseTileInt(raw: string | undefined): number | null {
    if (raw === undefined || !/^\d+$/.test(raw)) {
        return null;
    }
    const n = Number(raw);
    return Number.isSafeInteger(n) ? n : null;
}

function stripWeakPrefix(tag: string): string {
    return tag.startsWith("W/") ? tag.slice(2) : tag;
}

function matchesIfNoneMatch(header: string | null, etag: string): boolean {
    if (!header) {
        return false;
    }
    const target = stripWeakPrefix(etag);
    for (const part of header.split(",")) {
        const candidate = part.trim();
        if (!candidate) continue;
        if (candidate === "*") return true;
        if (stripWeakPrefix(candidate) === target) return true;
    }
    return false;
}

export async function GET(event: RequestEvent) {
    const z = parseTileInt(event.params.z);
    const x = parseTileInt(event.params.x);
    const y = parseTileInt(event.params.y);

    if (z === null || z < 0 || z > MAX_TILE_ZOOM) {
        return errorJson(400, "bad_request", "Invalid tile coordinates");
    }
    const maxCoord = 2 ** z;
    if (x === null || x < 0 || x >= maxCoord || y === null || y < 0 || y >= maxCoord) {
        return errorJson(400, "bad_request", "Invalid tile coordinates");
    }

    try {
        const collection = await buildTile(z, x, y, event);
        const body = JSON.stringify(collection);
        const sha1 = createHash("sha1").update(body).digest("hex");
        const etag = `W/"${sha1}"`;

        if (matchesIfNoneMatch(event.request.headers.get("if-none-match"), etag)) {
            return new Response(null, {
                status: 304,
                headers: {
                    ETag: etag,
                    "Cache-Control": CACHE_CONTROL,
                },
            });
        }

        return new Response(body, {
            status: 200,
            headers: {
                "Content-Type": "application/json; charset=utf-8",
                ETag: etag,
                "Cache-Control": CACHE_CONTROL,
            },
        });
    } catch (e: unknown) {
        const fallback = meilisearchErrorResponse(e, "Unable to build cluster tile");
        let message = "Unable to build cluster tile";
        try {
            const payload = await fallback.json();
            if (typeof payload?.message === "string" && payload.message.length > 0) {
                message = payload.message;
            }
        } catch {
            // Keep default message.
        }
        return errorJson(fallback.status, codeForHttpStatus(fallback.status), message);
    }
}
