import type { RequestEvent } from "@sveltejs/kit";
import { describe, expect, it, vi } from "vitest";
import { GET } from "./+server";

describe("GET /api/v1/plugin-system/plugins", () => {
    it("passes event.fetch to pb.send('/plugins', ...)", async () => {
        const customFetch = vi.fn();
        const send = vi.fn(async () => ({ plugins: [] }));
        const event = {
            fetch: customFetch,
            locals: {
                pb: { send },
            },
        } as unknown as RequestEvent;

        const res = await GET(event);
        expect(res.status).toBe(200);
        expect(await res.json()).toEqual({ plugins: [] });
        expect(send).toHaveBeenCalledWith("/plugins", {
            method: "GET",
            fetch: customFetch,
        });
    });
});
