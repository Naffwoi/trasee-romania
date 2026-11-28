import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const { mockMeiliInstances, MockMeilisearch } = vi.hoisted(() => {
    const instances: Array<{ host: string; apiKey: string; search: ReturnType<typeof vi.fn> }> = [];
    const Ctor = vi.fn(function (this: any, opts: { host: string; apiKey: string }): any {
        const search = vi.fn(async (): Promise<{ hits: any[] }> => ({ hits: [] }));
        const instance = {
            host: opts.host,
            apiKey: opts.apiKey,
            search,
            index: vi.fn(() => ({ search })),
        };
        instances.push(instance);
        return instance;
    });
    return { mockMeiliInstances: instances, MockMeilisearch: Ctor };
});

vi.mock("$app/env/private", () => ({
    MEILI_URL: "http://127.0.0.1:7700",
}));

vi.mock("$app/env/public", () => ({
    PUBLIC_MAP_MAX_POLYLINES: "8",
}));

vi.mock("meilisearch", () => ({
    Meilisearch: MockMeilisearch,
}));

import {
    buildTile,
    getPublicIndex,
    resetClusterTilesCacheForTests,
    tileBbox,
} from "./cluster_tiles";

function makeMs(pages: Array<{ hits: any[] }>) {
    const search = vi.fn(async (_q: string, opts: { offset?: number; limit?: number }) => {
        const pageIndex = Math.floor((opts.offset ?? 0) / (opts.limit ?? 1000));
        return pages[pageIndex] ?? { hits: [] };
    });
    return {
        index: vi.fn(() => ({ search })),
        search,
    };
}

describe("cluster_tiles", () => {
    beforeEach(() => {
        resetClusterTilesCacheForTests();
        mockMeiliInstances.length = 0;
        MockMeilisearch.mockClear();
        vi.useFakeTimers();
        vi.setSystemTime(new Date("2026-11-19T12:00:00Z"));
    });

    afterEach(() => {
        vi.useRealTimers();
    });

    describe("tileBbox", () => {
        it("computes exact Web Mercator bounds at z=0, z=7, and z=14", () => {
            const z0 = tileBbox(0, 0, 0);
            expect(z0[0]).toBe(-180);
            expect(z0[1]).toBeCloseTo(-85.0511287798066, 10);
            expect(z0[2]).toBe(180);
            expect(z0[3]).toBeCloseTo(85.0511287798066, 10);

            const z7 = tileBbox(7, 64, 44);
            expect(z7[0]).toBe(0);
            expect(z7[2]).toBeCloseTo(360 / 128, 12);
            const expectedN7 = (Math.atan(Math.sinh(Math.PI * (1 - (2 * 44) / 128))) * 180) / Math.PI;
            const expectedS7 = (Math.atan(Math.sinh(Math.PI * (1 - (2 * 45) / 128))) * 180) / Math.PI;
            expect(z7[3]).toBeCloseTo(expectedN7, 10);
            expect(z7[1]).toBeCloseTo(expectedS7, 10);

            const z14 = tileBbox(14, 8192, 5461);
            expect(z14[0]).toBe(0);
            expect(z14[2]).toBeCloseTo(360 / 16384, 12);
            expect(z14[3]).toBeGreaterThan(z14[1]);
        });
    });

    describe("boundary deduplication", () => {
        it("assigns a point on a tile corner/edge to exactly one tile", async () => {
            const ms = makeMs([
                {
                    hits: [
                        {
                            id: "origin",
                            _geo: { lat: 0, lng: 0 },
                            bounding_box_diagonal: 100,
                            category_icon: "hiking",
                            subcategory_id: "sub1",
                        },
                    ],
                },
            ]);
            const ctx = { locals: { ms } } as any;

            const tiles = await Promise.all([
                buildTile(1, 0, 0, ctx),
                buildTile(1, 1, 0, ctx),
                buildTile(1, 0, 1, ctx),
                buildTile(1, 1, 1, ctx),
            ]);

            const counts = tiles.map((t) => t.features.length);
            expect(counts.reduce((a, b) => a + b, 0)).toBe(1);
            // Canonical Mercator tile for (0, 0) at z=1 is (x=1, y=1) since mx=0.5, my=0.5
            expect(counts).toEqual([0, 0, 0, 1]);
        });

        it("assigns a point on an arbitrary z=14 tile edge to only one adjacent tile", async () => {
            const [westEdge, southEdge] = tileBbox(14, 8193, 5461);
            const midLat = (southEdge + tileBbox(14, 8193, 5461)[3]) / 2;
            const ms = makeMs([
                {
                    hits: [
                        {
                            id: "edge-pt",
                            _geo: { lat: midLat, lng: westEdge },
                            bounding_box_diagonal: 50,
                        },
                    ],
                },
            ]);
            const ctx = { locals: { ms } } as any;

            const left = await buildTile(14, 8192, 5461, ctx);
            const right = await buildTile(14, 8193, 5461, ctx);
            expect(left.features.length + right.features.length).toBe(1);
        });

        it("handles antimeridian boundary points at lng=-180 and lng=180", async () => {
            const ms = makeMs([
                {
                    hits: [
                        { id: "west-edge", _geo: { lat: 10, lng: -180 }, bounding_box_diagonal: 10 },
                        { id: "east-edge", _geo: { lat: 10, lng: 180 }, bounding_box_diagonal: 10 },
                    ],
                },
            ]);
            const ctx = { locals: { ms } } as any;

            const tWest = await buildTile(1, 0, 0, ctx);
            const tEast = await buildTile(1, 1, 0, ctx);
            expect(tWest.features.map((f: any) => f.properties.id)).toEqual(["west-edge"]);
            expect(tEast.features.map((f: any) => f.properties.id)).toEqual(["east-edge"]);
        });
    });

    describe("feature shape and is_large", () => {
        it("produces cluster and leaf properties matching POST /search/trails/cluster", async () => {
            const ms = makeMs([
                {
                    hits: [
                        {
                            id: "t1",
                            _geo: { lat: 47.0, lng: 7.0 },
                            bounding_box_diagonal: 10,
                            category_icon: "hike",
                            subcategory_id: "s1",
                        },
                        {
                            id: "t2",
                            _geo: { lat: 47.01, lng: 7.01 },
                            bounding_box_diagonal: 20,
                            category_icon: "hike",
                            subcategory_id: "s1",
                        },
                        {
                            id: "t3",
                            _geo: { lat: 47.02, lng: 7.02 },
                            bounding_box_diagonal: 30,
                            category_icon: "hike",
                            subcategory_id: "s1",
                        },
                        {
                            id: "solo",
                            _geo: { lat: -20.0, lng: -60.0 },
                            bounding_box_diagonal: 42,
                            category_icon: "bike",
                            subcategory_id: "s2",
                        },
                    ],
                },
            ]);
            const ctx = { locals: { ms } } as any;

            const tile = await buildTile(0, 0, 0, ctx);
            expect(tile.type).toBe("FeatureCollection");

            const cluster = tile.features.find((f: any) => f.properties.cluster === true);
            expect(cluster).toBeDefined();
            expect(cluster!.properties).toMatchObject({
                cluster: true,
                point_count: 3,
                point_count_abbreviated: "3",
            });
            expect(typeof cluster!.properties.cluster_id).toBe("number");
            expect(cluster!.properties.bbox_w).toBeCloseTo(7.0, 5);
            expect(cluster!.properties.bbox_s).toBeCloseTo(47.0, 5);
            expect(cluster!.properties.bbox_e).toBeCloseTo(7.02, 5);
            expect(cluster!.properties.bbox_n).toBeCloseTo(47.02, 5);

            const leaf = tile.features.find((f: any) => f.properties.id === "solo");
            expect(leaf).toBeDefined();
            expect(leaf!.properties).toEqual({
                id: "solo",
                cluster: false,
                point_count: 1,
                point_count_abbreviated: "1",
                is_large: false,
                bounding_box_diagonal: 42,
                category_icon: "bike",
                subcategory_id: "s2",
            });
            expect("_lng" in leaf!.properties).toBe(false);
            expect("_lat" in leaf!.properties).toBe(false);
        });

        it("marks top floor(MAP_MAX_POLYLINES / 4) single points is_large at z >= 11 and none below 11", async () => {
            // 4 well-separated points inside tile (11, 1024, 1024) which covers lng [0, 0.17578], lat [-0.17578, 0]
            const ms = makeMs([
                {
                    hits: [
                        { id: "p10", _geo: { lat: -0.02, lng: 0.02 }, bounding_box_diagonal: 10 },
                        { id: "p50", _geo: { lat: -0.05, lng: 0.05 }, bounding_box_diagonal: 50 },
                        { id: "p30", _geo: { lat: -0.08, lng: 0.08 }, bounding_box_diagonal: 30 },
                        { id: "p90", _geo: { lat: -0.12, lng: 0.12 }, bounding_box_diagonal: 90 },
                    ],
                },
            ]);
            const ctx = { locals: { ms } } as any;

            // PUBLIC_MAP_MAX_POLYLINES = "8" -> top 2 by diagonal
            const tile11 = await buildTile(11, 1024, 1024, ctx);
            const byId11 = Object.fromEntries(
                tile11.features.map((f: any) => [f.properties.id, f.properties.is_large]),
            );
            expect(byId11).toEqual({
                p90: true,
                p50: true,
                p30: false,
                p10: false,
            });

            // Below zoom 11 (tile (10, 512, 512) covers same area): all is_large must be false
            const tile10 = await buildTile(10, 512, 512, ctx);
            for (const f of tile10.features) {
                if (!f.properties.cluster) {
                    expect(f.properties.is_large).toBe(false);
                }
            }
        });
    });

    describe("pagination, single-flight caching, and token fallback", () => {
        it("paginates public trails 1000 per page with exact filter and attributes", async () => {
            const page0 = Array.from({ length: 1000 }, (_, i) => ({
                id: `trail-${i}`,
                _geo: { lat: (i % 60) - 30, lng: ((i * 7) % 160) - 80 },
                bounding_box_diagonal: i,
            }));
            const page1 = [
                {
                    id: "trail-1000",
                    _geo: { lat: 12.34, lng: 56.78 },
                    bounding_box_diagonal: 5,
                },
            ];
            const ms = makeMs([{ hits: page0 }, { hits: page1 }]);

            const idx = await getPublicIndex({ locals: { ms } } as any);
            expect(ms.search).toHaveBeenCalledTimes(2);
            expect(ms.search).toHaveBeenNthCalledWith(1, "", {
                filter: "public = true",
                attributesToRetrieve: [
                    "id",
                    "_geo",
                    "bounding_box_diagonal",
                    "category_icon",
                    "subcategory_id",
                ],
                limit: 1000,
                offset: 0,
            });
            expect(ms.search).toHaveBeenNthCalledWith(2, "", {
                filter: "public = true",
                attributesToRetrieve: [
                    "id",
                    "_geo",
                    "bounding_box_diagonal",
                    "category_icon",
                    "subcategory_id",
                ],
                limit: 1000,
                offset: 1000,
            });
            const all = idx.getClusters([-180, -85, 180, 85], 16);
            expect(all.length).toBeGreaterThan(0);
        });

        it("deduplicates concurrent rebuilds via single-flight and caches for 5 minutes", async () => {
            let resolveSearch!: (val: { hits: any[] }) => void;
            const search = vi.fn(
                () =>
                    new Promise<{ hits: any[] }>((resolve) => {
                        resolveSearch = resolve;
                    }),
            );
            const ms = { index: vi.fn(() => ({ search })) };
            const ctx = { locals: { ms } } as any;

            const p1 = getPublicIndex(ctx);
            const p2 = getPublicIndex(ctx);
            await Promise.resolve();
            expect(search).toHaveBeenCalledTimes(1);

            resolveSearch({
                hits: [{ id: "a", _geo: { lat: 1, lng: 1 }, bounding_box_diagonal: 1 }],
            });
            const [i1, i2] = await Promise.all([p1, p2]);
            expect(i1).toBe(i2);

            // Within 5 minutes: cached
            vi.advanceTimersByTime(4 * 60 * 1000 + 59 * 1000);
            await getPublicIndex(ctx);
            expect(search).toHaveBeenCalledTimes(1);

            // After 5 minutes: rebuilds
            vi.advanceTimersByTime(2 * 1000);
            const p3 = getPublicIndex(ctx);
            await Promise.resolve();
            expect(search).toHaveBeenCalledTimes(2);
            resolveSearch({
                hits: [{ id: "b", _geo: { lat: 2, lng: 2 }, bounding_box_diagonal: 2 }],
            });
            await p3;
        });

        it("serves the stale index when the rebuild after expiry fails, then recovers", async () => {
            const hit = (id: string) => ({ id, _geo: { lat: 1, lng: 1 }, bounding_box_diagonal: 1 });
            let fail = false;
            const search = vi.fn(async () => {
                if (fail) throw new Error("meili down");
                return { hits: [hit("a")] };
            });
            const ctx = { locals: { ms: { index: vi.fn(() => ({ search })) } } } as any;

            const first = await getPublicIndex(ctx);
            fail = true;
            vi.advanceTimersByTime(5 * 60 * 1000 + 1000);

            const stale = await getPublicIndex(ctx);
            expect(stale).toBe(first);
            await vi.advanceTimersByTimeAsync(0);
            expect(search).toHaveBeenCalledTimes(2);

            // A concurrent call must not start a second rebuild nor reject.
            expect(await getPublicIndex(ctx)).toBe(first);

            fail = false;
            vi.advanceTimersByTime(5 * 60 * 1000);
            expect(await getPublicIndex(ctx)).toBe(first);
            await vi.advanceTimersByTimeAsync(0);
            const fresh = await getPublicIndex(ctx);
            expect(fresh).not.toBe(first);
        });

        it("still rejects when there is no index at all and the build fails", async () => {
            const search = vi.fn(async () => {
                throw new Error("meili down");
            });
            const ctx = { locals: { ms: { index: vi.fn(() => ({ search })) } } } as any;
            await expect(getPublicIndex(ctx)).rejects.toThrow("meili down");
        });

        it("does not mutate cached Supercluster properties across repeated buildTile calls", async () => {
            const ms = makeMs([
                {
                    hits: [
                        { id: "p1", _geo: { lat: -0.02, lng: 0.02 }, bounding_box_diagonal: 90 },
                        { id: "p2", _geo: { lat: -0.05, lng: 0.05 }, bounding_box_diagonal: 10 },
                    ],
                },
            ]);
            const ctx = { locals: { ms } } as any;

            const first = await buildTile(11, 1024, 1024, ctx);
            const second = await buildTile(11, 1024, 1024, ctx);
            expect(first).toEqual(second);
            expect(first.features.find((f: any) => f.properties.id === "p1")?.properties.is_large).toBe(true);
            // Calling below maxZoom on the same cached index still sets is_large: false
            const zoomedOut = await buildTile(10, 512, 512, ctx);
            const p1ZoomedOut = zoomedOut.features.find((f: any) => f.properties.id === "p1");
            expect(p1ZoomedOut?.properties.is_large).toBe(false);
        });

        it("fetches /search/token via pb when event.locals.ms is undefined and refreshes on auth failure", async () => {
            const pbSend = vi
                .fn()
                .mockResolvedValueOnce({ token: "tok-1" })
                .mockResolvedValueOnce({ token: "tok-2" });
            const customFetch = vi.fn();
            const ctx = {
                locals: { pb: { send: pbSend } },
                fetch: customFetch,
            } as any;

            // First token fails with 401/invalid_api_key
            MockMeilisearch.mockImplementationOnce(function (this: any, opts: any) {
                const search = vi.fn().mockRejectedValueOnce(
                    Object.assign(new Error("Invalid API key"), {
                        cause: { code: "invalid_api_key" },
                        response: { status: 403 },
                    }),
                );
                const inst = { host: opts.host, apiKey: opts.apiKey, search, index: vi.fn(() => ({ search })) };
                mockMeiliInstances.push(inst);
                return inst;
            });
            // Second token succeeds
            MockMeilisearch.mockImplementationOnce(function (this: any, opts: any) {
                const search = vi.fn().mockResolvedValueOnce({
                    hits: [{ id: "pub-1", _geo: { lat: 45, lng: 25 }, bounding_box_diagonal: 10 }],
                });
                const inst = { host: opts.host, apiKey: opts.apiKey, search, index: vi.fn(() => ({ search })) };
                mockMeiliInstances.push(inst);
                return inst;
            });

            const tile = await buildTile(0, 0, 0, ctx);
            expect(pbSend).toHaveBeenCalledTimes(2);
            expect(pbSend).toHaveBeenNthCalledWith(1, "/search/token", {
                method: "GET",
                fetch: customFetch,
                requestKey: null,
            });
            expect(mockMeiliInstances[0].apiKey).toBe("tok-1");
            expect(mockMeiliInstances[1].apiKey).toBe("tok-2");
            expect(tile.features).toHaveLength(1);
            expect(tile.features[0].properties.id).toBe("pub-1");
        });
    });
});
