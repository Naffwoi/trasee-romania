import type { RequestEvent } from "@sveltejs/kit";
import { MeilisearchApiError } from "meilisearch";
import { describe, expect, it, vi } from "vitest";
import { POST } from "./+server";

type SearchMock = ReturnType<typeof vi.fn<(q?: string, options?: any) => Promise<any>>>;

function makeEvent({
    index = "trails",
    query = "",
    body = JSON.stringify({ q: "", options: {} }),
    searchImpl = vi.fn(async (_q?: string, _options?: any) => ({ hits: [] })),
}: {
    index?: string;
    query?: string;
    body?: string;
    searchImpl?: SearchMock;
} = {}) {
    const url = new URL(`http://localhost/api/v1/search/${index}${query}`);
    const event = {
        params: { index },
        url,
        request: new Request(url, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body,
        }),
        locals: {
            user: null,
            ms: {
                index: vi.fn(() => ({ search: searchImpl })),
            },
            pb: {
                filter: vi.fn(() => ""),
                collection: vi.fn(() => ({ getFullList: async () => [] })),
            },
        },
    } as unknown as RequestEvent;
    return { event, searchImpl };
}

describe("POST /api/v1/search/[index]", () => {
    it("drops description from attributesToRetrieve and hits when map=1 on trails index", async () => {
        const searchImpl: SearchMock = vi.fn(async (_q?: string, _options?: any) => ({
            hits: [
                {
                    id: "t1",
                    name: "Bucegi",
                    description: "Very long trail description",
                    polyline: "encoded_poly",
                },
            ],
            estimatedTotalHits: 1,
        }));
        const { event } = makeEvent({
            index: "trails",
            query: "?map=1",
            body: JSON.stringify({
                q: "",
                options: {
                    attributesToRetrieve: ["id", "name", "description", "polyline"],
                },
            }),
            searchImpl,
        });

        const res = await POST(event);
        expect(res.status).toBe(200);

        const calledOptions = searchImpl.mock.calls[0][1];
        expect(calledOptions.attributesToRetrieve).not.toContain("description");
        expect(calledOptions.attributesToRetrieve).toContain("polyline");

        const payload = await res.json();
        expect(payload.hits).toEqual([
            {
                id: "t1",
                name: "Bucegi",
                polyline: "encoded_poly",
            },
        ]);
    });

    it("excludes description via defaultTrailSearchAttributes when map=1 omits attributesToRetrieve", async () => {
        const searchImpl: SearchMock = vi.fn(async (_q?: string, _options?: any) => ({ hits: [] }));
        const { event } = makeEvent({
            index: "trails",
            query: "?map=1",
            body: JSON.stringify({ q: "fagaras", options: {} }),
            searchImpl,
        });

        const res = await POST(event);
        expect(res.status).toBe(200);

        const calledOptions = searchImpl.mock.calls[0][1];
        expect(Array.isArray(calledOptions.attributesToRetrieve)).toBe(true);
        expect(calledOptions.attributesToRetrieve).not.toContain("description");
        expect(calledOptions.attributesToRetrieve).toContain("polyline");
    });

    it("keeps description when map=1 is not set", async () => {
        const searchImpl: SearchMock = vi.fn(async (_q?: string, _options?: any) => ({
            hits: [{ id: "t1", name: "Bucegi", description: "Keep me" }],
        }));
        const { event } = makeEvent({
            index: "trails",
            body: JSON.stringify({
                q: "",
                options: { attributesToRetrieve: ["id", "name", "description"] },
            }),
            searchImpl,
        });

        const res = await POST(event);
        expect(res.status).toBe(200);
        const calledOptions = searchImpl.mock.calls[0][1];
        expect(calledOptions.attributesToRetrieve).toContain("description");
        const payload = await res.json();
        expect(payload.hits[0].description).toBe("Keep me");
    });

    it.each([
        ["invalid_search_filter", "Attribute `foo` is not filterable"],
        ["invalid_search_sort", "Attribute `bar` is not sortable"],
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
        const searchImpl: SearchMock = vi.fn(async (_q?: string, _options?: any) => {
            throw apiError;
        });
        const { event } = makeEvent({ index: "trails", searchImpl });

        const res = await POST(event);
        expect(res.status).toBe(400);
        const body = await res.json();
        expect(body).toEqual({ message });
    });

    it("returns 400 with {message: 'invalid_json'} on malformed JSON body", async () => {
        const { event } = makeEvent({ body: "{not valid json" });

        const res = await POST(event);
        expect(res.status).toBe(400);
        expect(await res.json()).toEqual({ message: "invalid_json" });
    });

    it("returns 500 with {message} shape on unexpected errors", async () => {
        const searchImpl: SearchMock = vi.fn(async (_q?: string, _options?: any) => {
            throw new Error("meili down");
        });
        const { event } = makeEvent({ searchImpl });

        const res = await POST(event);
        expect(res.status).toBe(500);
        expect(await res.json()).toEqual({ message: "meili down" });
    });
});
