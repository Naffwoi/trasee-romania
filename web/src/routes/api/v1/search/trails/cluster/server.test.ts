import type { RequestEvent } from "@sveltejs/kit";
import { MeilisearchApiError } from "meilisearch";
import Supercluster from "supercluster";
import { describe, expect, it, vi } from "vitest";
import { POST } from "./+server";

const bounds = { northEast: { lat: 49, lng: 11 }, southWest: { lat: 45, lng: 5 } };
const hits = [
    { id: "first", _geo: { lat: 47, lng: 7 }, bounding_box_diagonal: 100 },
    { id: "second", _geo: { lat: 47, lng: 8 }, bounding_box_diagonal: 200 },
];

function setup() {
    const multiSearch = vi.fn(async (_body: any) => ({ results: [
        { hits, estimatedTotalHits: 2 },
    ] }));
    const event = {
        request: new Request("http://localhost/api/v1/search/trails/cluster", {
            method: "POST",
            body: JSON.stringify({ ...bounds, zoom: 14, q: "Bern", filterText: "public = true AND category_id = 'hiking' AND _geoRadius(47, 8, 25000)" }),
        }),
        locals: {
            user: { id: "user1" },
            ms: { multiSearch },
            pb: { filter: vi.fn(() => ""), collection: vi.fn(() => ({ getFullList: async () => [{ category: "hidden", visible: false }] })) },
        },
    } as unknown as RequestEvent;
    return { event, multiSearch };
}

describe("native map search", () => {
    it("fetches only viewport markers with the same text and access constraints", async () => {
        const { event, multiSearch } = setup();
        const result = await (await POST(event)).json();
        expect(multiSearch).toHaveBeenCalledOnce();
        const { queries } = multiSearch.mock.calls[0][0];
        expect(queries).toHaveLength(1);
        for (const query of queries) {
            expect(query.q).toBe("Bern");
            expect(query.filter).toContain("public = true AND category_id = 'hiking' AND _geoRadius(47, 8, 25000)");
            expect(query.filter).toContain("(category_id IS NULL OR category_id NOT IN ['hidden'])");
        }
        expect(queries[0].filter).toContain("max_lat >= 45 AND min_lat <= 49 AND max_lon >= 5 AND min_lon <= 11");
        expect(queries[0].limit).toBe(10000);
        expect(result.totalHits).toBe(2);
        expect(result.features.map((feature: any) => feature.properties.id).sort()).toEqual(["first", "second"]);
    });

    it("gives every cluster the bounding box of its trails via map/reduce without calling getLeaves", async () => {
        const getLeavesSpy = vi.spyOn(Supercluster.prototype, "getLeaves");
        const multiSearch = vi.fn(async (_body: any) => ({ results: [
            { hits: [
                { id: "a", _geo: { lat: 47.0, lng: 7.0 }, bounding_box_diagonal: 10 },
                { id: "b", _geo: { lat: 47.2, lng: 7.6 }, bounding_box_diagonal: 10 },
                { id: "c", _geo: { lat: 46.9, lng: 7.3 }, bounding_box_diagonal: 10 },
            ], estimatedTotalHits: 3 },
        ] }));
        const event = {
            request: new Request("http://localhost/api/v1/search/trails/cluster", {
                method: "POST",
                body: JSON.stringify({ ...bounds, zoom: 5, q: "" }),
            }),
            locals: {
                user: { id: "user1" },
                ms: { multiSearch },
                pb: { filter: vi.fn(() => ""), collection: vi.fn(() => ({ getFullList: async () => [] })) },
            },
        } as unknown as RequestEvent;
        try {
            const result = await (await POST(event)).json();
            const cluster = result.features.find((f: any) => f.properties.cluster === true);
            expect(cluster).toBeDefined();
            expect(cluster.properties.bbox_w).toBeCloseTo(7.0);
            expect(cluster.properties.bbox_e).toBeCloseTo(7.6);
            expect(cluster.properties.bbox_s).toBeCloseTo(46.9);
            expect(cluster.properties.bbox_n).toBeCloseTo(47.2);
            expect(getLeavesSpy).not.toHaveBeenCalled();
        } finally {
            getLeavesSpy.mockRestore();
        }
    });

    it("returns 400 with {message: 'invalid_json'} on malformed JSON body", async () => {
        const event = {
            request: new Request("http://localhost/api/v1/search/trails/cluster", {
                method: "POST",
                body: "{broken",
            }),
            locals: {
                ms: { multiSearch: vi.fn() },
                pb: { filter: vi.fn(() => ""), collection: vi.fn(() => ({ getFullList: async () => [] })) },
            },
        } as unknown as RequestEvent;

        const res = await POST(event);
        expect(res.status).toBe(400);
        expect(await res.json()).toEqual({ message: "invalid_json" });
    });

    it("returns 400 with {message} shape when required bounds/zoom parameters are missing", async () => {
        const event = {
            request: new Request("http://localhost/api/v1/search/trails/cluster", {
                method: "POST",
                body: JSON.stringify({ q: "" }),
            }),
            locals: {
                ms: { multiSearch: vi.fn() },
                pb: { filter: vi.fn(() => ""), collection: vi.fn(() => ({ getFullList: async () => [] })) },
            },
        } as unknown as RequestEvent;

        const res = await POST(event);
        expect(res.status).toBe(400);
        const body = await res.json();
        expect(typeof body.message).toBe("string");
        expect(body.message.length).toBeGreaterThan(0);
    });

    it.each([
        ["invalid_search_filter", "Invalid filter expression"],
        ["invalid_search_sort", "Invalid sort attribute"],
    ])("returns 400 with {message} on Meilisearch %s error", async (code, message) => {
        const apiError = new MeilisearchApiError(
            new Response(null, { status: 400, statusText: "Bad Request" }),
            {
                message,
                code,
                type: "invalid_request",
                link: `https://docs.meilisearch.com/errors#${code}`,
            },
        );
        const multiSearch = vi.fn(async () => {
            throw apiError;
        });
        const event = {
            request: new Request("http://localhost/api/v1/search/trails/cluster", {
                method: "POST",
                body: JSON.stringify({ ...bounds, zoom: 10, q: "" }),
            }),
            locals: {
                user: null,
                ms: { multiSearch },
                pb: { filter: vi.fn(() => ""), collection: vi.fn(() => ({ getFullList: async () => [] })) },
            },
        } as unknown as RequestEvent;

        const res = await POST(event);
        expect(res.status).toBe(400);
        expect(await res.json()).toEqual({ message });
    });
});
