import type { RequestEvent } from "@sveltejs/kit";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { authCache, setAuthLocalsMetadata } from "#lib/server/auth_cache.ts";
import { GET } from "./+server";
import { DELETE } from "./[id]/+server";
import { POST as revokeOthers } from "./revoke-others/+server";

function makeDeviceEvent(options: {
    path?: string;
    method?: string;
    params?: Record<string, string>;
    pbToken?: string;
    userId?: string;
    deviceSessionId?: string;
    fetch?: ReturnType<typeof vi.fn<typeof fetch>>;
} = {}) {
    const request = new Request(`http://localhost${options.path ?? "/api/v1/account/devices"}`, {
        method: options.method ?? "GET",
    });
    const fetchMock = options.fetch ?? vi.fn<typeof fetch>();
    const locals: Record<string, unknown> = {
        user: options.userId ? { id: options.userId } : null,
        pb: {
            baseURL: "http://pb.internal",
            authStore: {
                token: options.pbToken ?? "",
                record: options.userId ? { id: options.userId } : null,
            },
        },
    };
    if (options.deviceSessionId) {
        setAuthLocalsMetadata(locals, { deviceSessionId: options.deviceSessionId });
    }
    return {
        event: {
            request,
            params: options.params ?? {},
            locals,
            getClientAddress: () => "192.0.2.20",
            fetch: fetchMock,
        } as unknown as RequestEvent,
        fetchMock,
    };
}

describe("/api/v1/account/devices routes", () => {
    beforeEach(() => {
        authCache.clear();
    });

    it("GET forwards caller PB token and X-Device-Session-Id when set", async () => {
        const devices = [
            {
                id: "sess-1",
                name: "iPhone",
                platform: "ios",
                created: "2026-11-19T00:00:00Z",
                last_used_at: "2026-11-19T12:00:00Z",
                current: true,
            },
        ];
        const fetchMock = vi.fn<typeof fetch>(async () => Response.json(devices, { status: 200 }));
        const { event } = makeDeviceEvent({
            pbToken: "pb-jwt",
            userId: "u1",
            deviceSessionId: "sess-1",
            fetch: fetchMock,
        });

        const res = await GET(event);

        expect(res.status).toBe(200);
        expect(await res.json()).toEqual(devices);
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe("http://pb.internal/account/devices");
        expect(init?.method).toBe("GET");
        const sentHeaders = new Headers(init?.headers);
        expect(sentHeaders.get("Authorization")).toBe("Bearer pb-jwt");
        expect(sentHeaders.get("X-Device-Session-Id")).toBe("sess-1");
    });

    it("GET omits X-Device-Session-Id when called from a browser cookie session", async () => {
        const fetchMock = vi.fn<typeof fetch>(async () => Response.json([], { status: 200 }));
        const { event } = makeDeviceEvent({
            pbToken: "pb-jwt",
            userId: "u1",
            fetch: fetchMock,
        });

        const res = await GET(event);

        expect(res.status).toBe(200);
        const [, init] = fetchMock.mock.calls[0];
        expect(new Headers(init?.headers).get("X-Device-Session-Id")).toBeNull();
    });

    it("DELETE [id] forwards DELETE (including 'current'), passes X-Device-Session-Id, and invalidates authCache", async () => {
        const invalidateSpy = vi.spyOn(authCache, "invalidateUser");
        const fetchMock = vi.fn<typeof fetch>(async () => new Response(null, { status: 204 }));
        const { event } = makeDeviceEvent({
            path: "/api/v1/account/devices/current",
            method: "DELETE",
            params: { id: "current" },
            pbToken: "pb-jwt",
            userId: "u1",
            deviceSessionId: "sess-cur",
            fetch: fetchMock,
        });

        const res = await DELETE(event);

        expect(res.status).toBe(204);
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe("http://pb.internal/account/devices/current");
        expect(init?.method).toBe("DELETE");
        const sentHeaders = new Headers(init?.headers);
        expect(sentHeaders.get("Authorization")).toBe("Bearer pb-jwt");
        expect(sentHeaders.get("X-Device-Session-Id")).toBe("sess-cur");
        expect(invalidateSpy).toHaveBeenCalledWith("u1");
        invalidateSpy.mockRestore();
    });

    it("POST revoke-others forwards POST with X-Device-Session-Id and invalidates authCache", async () => {
        const invalidateSpy = vi.spyOn(authCache, "invalidateUser");
        const fetchMock = vi.fn<typeof fetch>(async () => new Response(null, { status: 204 }));
        const { event } = makeDeviceEvent({
            path: "/api/v1/account/devices/revoke-others",
            method: "POST",
            pbToken: "pb-jwt",
            userId: "u1",
            deviceSessionId: "sess-cur",
            fetch: fetchMock,
        });

        const res = await revokeOthers(event);

        expect(res.status).toBe(204);
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe("http://pb.internal/account/devices/revoke-others");
        expect(init?.method).toBe("POST");
        expect(new Headers(init?.headers).get("X-Device-Session-Id")).toBe("sess-cur");
        expect(invalidateSpy).toHaveBeenCalledWith("u1");
        invalidateSpy.mockRestore();
    });

    it("returns 401 envelope when unauthenticated on GET, DELETE, or revoke-others", async () => {
        const { event } = makeDeviceEvent({ params: { id: "sess-1" } });
        for (const fn of [GET, DELETE, revokeOthers]) {
            const res = await fn(event);
            expect(res.status).toBe(401);
            expect(await res.json()).toEqual({
                code: "unauthorized",
                message: "Unauthorized",
            });
        }
    });
});
