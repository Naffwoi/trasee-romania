import type { RequestEvent } from "@sveltejs/kit";
import { describe, expect, it, vi } from "vitest";
import { POST } from "./+server";

function makeEvent(options: {
    body?: string;
    pbToken?: string;
    fetch?: ReturnType<typeof vi.fn<typeof fetch>>;
} = {}) {
    const headers: Record<string, string> = {};
    if (options.body !== undefined) {
        headers["Content-Type"] = "application/json";
    }
    const request = new Request("http://localhost/api/v1/auth/device-session", {
        method: "POST",
        headers,
        body: options.body,
    });
    const fetchMock = options.fetch ?? vi.fn<typeof fetch>();
    return {
        event: {
            request,
            locals: {
                pb: {
                    baseURL: "http://pb.internal",
                    authStore: { token: options.pbToken ?? "" },
                },
            },
            getClientAddress: () => "192.0.2.10",
            fetch: fetchMock,
        } as unknown as RequestEvent,
        fetchMock,
    };
}

describe("POST /api/v1/auth/device-session", () => {
    it("forwards body and caller PB token to Go /auth/device-session and returns 201", async () => {
        const created = {
            id: "sess00000000001",
            token: "wds_0123456789abcdef0123456789abcdef0123456789a",
            created: "2026-11-19T12:00:00Z",
        };
        const fetchMock = vi.fn<typeof fetch>(async () => Response.json(created, { status: 201 }));
        const payload = { name: "iPhone 16", platform: "ios" };
        const { event } = makeEvent({
            body: JSON.stringify(payload),
            pbToken: "pb-user-jwt",
            fetch: fetchMock,
        });

        const res = await POST(event);

        expect(res.status).toBe(201);
        expect(await res.json()).toEqual(created);
        expect(fetchMock).toHaveBeenCalledOnce();
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe("http://pb.internal/auth/device-session");
        expect(init?.method).toBe("POST");
        const sentHeaders = new Headers(init?.headers);
        expect(sentHeaders.get("Authorization")).toBe("Bearer pb-user-jwt");
        expect(sentHeaders.get("X-Real-IP")).toBe("192.0.2.10");
        expect(JSON.parse(String(init?.body))).toEqual(payload);
    });

    it("returns 401 envelope when unauthenticated", async () => {
        const { event, fetchMock } = makeEvent({
            body: JSON.stringify({ name: "Pixel", platform: "android" }),
        });

        const res = await POST(event);

        expect(res.status).toBe(401);
        expect(await res.json()).toEqual({
            code: "unauthorized",
            message: "Unauthorized",
        });
        expect(fetchMock).not.toHaveBeenCalled();
    });
});
