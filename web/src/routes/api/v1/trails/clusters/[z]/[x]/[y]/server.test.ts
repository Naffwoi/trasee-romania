import type { RequestEvent } from "@sveltejs/kit";
import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("$app/env/private", () => ({
    MEILI_URL: "http://127.0.0.1:7700",
}));

vi.mock("$app/env/public", () => ({
    PUBLIC_MAP_MAX_POLYLINES: "8",
}));

import { resetClusterTilesCacheForTests } from "#lib/server/cluster_tiles.ts";
import { GET } from "./+server";

function makeEvent(
    params: { z: string; x: string; y: string },
    opts?: {
        headers?: HeadersInit;
        hits?: any[];
        ms?: any;
        pb?: any;
    },
): RequestEvent {
    const hits = opts?.hits ?? [
        {
            id: "trail-1",
            _geo: { lat: 45.5, lng: 25.5 },
            bounding_box_diagonal: 120,
            category_icon: "hiking",
            subcategory_id: "sub1",
        },
    ];
    const search = vi.fn(async () => ({ hits }));
    const ms = opts && "ms" in opts ? opts.ms : { index: vi.fn(() => ({ search })) };
    const pb = opts?.pb ?? { send: vi.fn(async () => ({ token: "pub-token" })) };

    return {
        params,
        request: new Request(
            `http://localhost/api/v1/trails/clusters/${params.z}/${params.x}/${params.y}`,
            { method: "GET", headers: opts?.headers },
        ),
        locals: {
            ms,
            pb,
        },
        fetch: vi.fn(),
    } as unknown as RequestEvent;
}

describe("GET /api/v1/trails/clusters/[z]/[x]/[y]", () => {
    beforeEach(() => {
        resetClusterTilesCacheForTests();
    });

    it("returns 200 FeatureCollection with weak ETag, Cache-Control, and zero Set-Cookie headers", async () => {
        const event = makeEvent({ z: "0", x: "0", y: "0" });
        const res = await GET(event);

        expect(res.status).toBe(200);
        expect(res.headers.get("content-type")).toContain("application/json");
        expect(res.headers.get("etag")).toMatch(/^W\/"[0-9a-f]{40}"$/);
        expect(res.headers.get("cache-control")).toBe(
            "public, max-age=300, s-maxage=900, stale-while-revalidate=3600",
        );
        expect(res.headers.get("set-cookie")).toBeNull();

        const body = await res.json();
        expect(body.type).toBe("FeatureCollection");
        expect(body.features).toHaveLength(1);
        expect(body.features[0].properties).toMatchObject({
            id: "trail-1",
            cluster: false,
            point_count: 1,
            point_count_abbreviated: "1",
            is_large: false,
            bounding_box_diagonal: 120,
            category_icon: "hiking",
            subcategory_id: "sub1",
        });
    });

    it("returns 304 Not Modified when If-None-Match matches weak or strong ETag", async () => {
        const first = await GET(makeEvent({ z: "0", x: "0", y: "0" }));
        const etag = first.headers.get("etag")!;
        expect(etag).toMatch(/^W\/"[0-9a-f]{40}"$/);

        // Weak match
        const weakRes = await GET(
            makeEvent({ z: "0", x: "0", y: "0" }, { headers: { "if-none-match": etag } }),
        );
        expect(weakRes.status).toBe(304);
        expect(await weakRes.text()).toBe("");
        expect(weakRes.headers.get("etag")).toBe(etag);
        expect(weakRes.headers.get("cache-control")).toBe(
            "public, max-age=300, s-maxage=900, stale-while-revalidate=3600",
        );
        expect(weakRes.headers.get("set-cookie")).toBeNull();

        // Strong / exact hash match (without W/)
        const strongTag = etag.slice(2);
        const strongRes = await GET(
            makeEvent(
                { z: "0", x: "0", y: "0" },
                { headers: { "if-none-match": `W/"other", ${strongTag}` } },
            ),
        );
        expect(strongRes.status).toBe(304);
        expect(strongRes.headers.get("etag")).toBe(etag);
        expect(strongRes.headers.get("set-cookie")).toBeNull();

        // Stale ETag returns 200
        const missRes = await GET(
            makeEvent({ z: "0", x: "0", y: "0" }, { headers: { "if-none-match": 'W/"deadbeef"' } }),
        );
        expect(missRes.status).toBe(200);
    });

    it.each([
        { z: "-1", x: "0", y: "0" },
        { z: "18", x: "0", y: "0" },
        { z: "1.5", x: "0", y: "0" },
        { z: "abc", x: "0", y: "0" },
        { z: "0", x: "1", y: "0" },
        { z: "0", x: "0", y: "1" },
        { z: "2", x: "4", y: "0" },
        { z: "2", x: "0", y: "4" },
        { z: "2", x: "-1", y: "0" },
        { z: "2", x: "0", y: "-1" },
        { z: "2", x: "1.2", y: "0" },
        { z: "2", x: "0", y: "" },
    ])("returns 400 bad_request envelope for invalid coords z=$z x=$x y=$y", async (params) => {
        const res = await GET(makeEvent(params));
        expect(res.status).toBe(400);
        expect(res.headers.get("set-cookie")).toBeNull();
        expect(await res.json()).toEqual({
            code: "bad_request",
            message: "Invalid tile coordinates",
        });
    });

    it("returns error envelope without public Cache-Control or Set-Cookie when backend fails", async () => {
        const pb = { send: vi.fn().mockRejectedValue(new Error("pb down")) };
        const res = await GET(
            makeEvent({ z: "0", x: "0", y: "0" }, { ms: undefined, pb }),
        );
        expect(res.status).toBe(500);
        expect(res.headers.get("cache-control")).toBeNull();
        expect(res.headers.get("set-cookie")).toBeNull();
        const body = await res.json();
        expect(body.code).toBe("internal_error");
        expect(typeof body.message).toBe("string");
    });
});
