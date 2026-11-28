import type { RequestEvent } from "@sveltejs/kit";
import { describe, expect, it, vi } from "vitest";
import { POST as REPORT_POST } from "./reports/+server";
import { GET as BLOCKS_GET, POST as BLOCKS_POST } from "./blocks/+server";
import { DELETE as BLOCK_DELETE } from "./blocks/[blockedId]/+server";

type FetchMock = ReturnType<typeof vi.fn<typeof fetch>>;

function mockFetch(impl?: (...args: Parameters<typeof fetch>) => Promise<Response>): FetchMock {
    return vi.fn<typeof fetch>(impl);
}

function makeEvent(options: {
    url?: string;
    method?: string;
    body?: string;
    params?: Record<string, string>;
    pbToken?: string;
    fetch?: FetchMock;
} = {}) {
    const headers: Record<string, string> = {};
    if (options.body !== undefined) {
        headers["Content-Type"] = "application/json";
    }
    const request = new Request(options.url ?? "http://localhost/api/v1/moderation/reports", {
        method: options.method ?? "GET",
        headers,
        body: options.body,
    });
    const fetchMock = options.fetch ?? mockFetch();
    return {
        event: {
            params: options.params ?? {},
            request,
            locals: {
                pb: {
                    baseURL: "http://pb.internal",
                    authStore: { token: options.pbToken ?? "" },
                },
            },
            fetch: fetchMock,
        } as unknown as RequestEvent,
        fetchMock,
    };
}

describe("/api/v1/moderation/*", () => {
    it("POST /reports returns 401 when unauthenticated", async () => {
        const { event, fetchMock } = makeEvent({
            method: "POST",
            body: JSON.stringify({ target_type: "comment", target_id: "c1", reason: "spam" }),
        });

        const res = await REPORT_POST(event);
        expect(res.status).toBe(401);
        expect(fetchMock).not.toHaveBeenCalled();
    });

    it("POST /reports forwards payload and preserves 201 and 429 responses", async () => {
        const fetchOk = mockFetch(async () =>
            Response.json({ id: "rep1", open_report_count: 1, hidden: false }, { status: 201 }),
        );
        const { event } = makeEvent({
            method: "POST",
            pbToken: "tok-1",
            body: JSON.stringify({ target_type: "comment", target_id: "c1", reason: "spam" }),
            fetch: fetchOk,
        });

        const res = await REPORT_POST(event);
        expect(res.status).toBe(201);
        expect(await res.json()).toEqual({ id: "rep1", open_report_count: 1, hidden: false });
        const [url, init] = fetchOk.mock.calls[0];
        expect(url).toBe("http://pb.internal/moderation/reports");
        expect(new Headers(init?.headers).get("Authorization")).toBe("Bearer tok-1");

        const fetchLimit = mockFetch(async () =>
            Response.json({ code: "rate_limited", message: "Daily report limit reached" }, { status: 429 }),
        );
        const limited = makeEvent({
            method: "POST",
            pbToken: "tok-1",
            body: JSON.stringify({ target_type: "comment", target_id: "c2", reason: "spam" }),
            fetch: fetchLimit,
        });
        const resLimit = await REPORT_POST(limited.event);
        expect(resLimit.status).toBe(429);
    });

    it("GET and POST /blocks proxy to /moderation/blocks with auth", async () => {
        const fetchGet = mockFetch(async () =>
            Response.json({ items: [], blocked_actor_ids: ["a1"] }, { status: 200 }),
        );
        const getCtx = makeEvent({
            url: "http://localhost/api/v1/moderation/blocks",
            method: "GET",
            pbToken: "tok-1",
            fetch: fetchGet,
        });
        const getRes = await BLOCKS_GET(getCtx.event);
        expect(getRes.status).toBe(200);
        expect(await getRes.json()).toEqual({ items: [], blocked_actor_ids: ["a1"] });

        const fetchPost = mockFetch(async () =>
            Response.json({ id: "blk1", blocked: "a2" }, { status: 201 }),
        );
        const postCtx = makeEvent({
            url: "http://localhost/api/v1/moderation/blocks",
            method: "POST",
            pbToken: "tok-1",
            body: JSON.stringify({ blocked: "a2" }),
            fetch: fetchPost,
        });
        const postRes = await BLOCKS_POST(postCtx.event);
        expect(postRes.status).toBe(201);
        expect(fetchPost.mock.calls[0][0]).toBe("http://pb.internal/moderation/blocks");
    });

    it("DELETE /blocks/[blockedId] rejects invalid id and forwards valid DELETE", async () => {
        const badCtx = makeEvent({
            url: "http://localhost/api/v1/moderation/blocks/bad/id",
            method: "DELETE",
            params: { blockedId: "../etc" },
            pbToken: "tok-1",
        });
        const badRes = await BLOCK_DELETE(badCtx.event);
        expect(badRes.status).toBe(400);

        const fetchDel = mockFetch(async () =>
            Response.json({ acknowledged: true }, { status: 200 }),
        );
        const okCtx = makeEvent({
            url: "http://localhost/api/v1/moderation/blocks/act123456789012",
            method: "DELETE",
            params: { blockedId: "act123456789012" },
            pbToken: "tok-1",
            fetch: fetchDel,
        });
        const okRes = await BLOCK_DELETE(okCtx.event);
        expect(okRes.status).toBe(200);
        expect(fetchDel.mock.calls[0][0]).toBe("http://pb.internal/moderation/blocks/act123456789012");
        expect(fetchDel.mock.calls[0][1]?.method).toBe("DELETE");
    });
});
