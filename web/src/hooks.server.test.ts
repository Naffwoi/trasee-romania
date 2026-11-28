import { createServer, type Server, type IncomingHttpHeaders } from "node:http";
import type { AddressInfo } from "node:net";
import type { RequestEvent } from "@sveltejs/kit";
import type { Handle } from "@sveltejs/kit/hooks";
import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";

const publicEnv = vi.hoisted(() => ({ PUBLIC_POCKETBASE_URL: "", PUBLIC_PRIVATE_INSTANCE: "true", PUBLIC_DISABLE_SIGNUP: undefined }));
vi.mock("$app/env/public", () => publicEnv);
vi.mock("$app/env/private", () => ({ MEILI_URL: "http://127.0.0.1:7700", ORIGIN: undefined }));
vi.mock("svelte-i18n", () => ({ locale: { set: vi.fn() } }));
// Isolate the auth hook from sequence's framework-owned request context.
vi.mock("@sveltejs/kit/hooks", () => ({ sequence: (...handlers: Handle[]) => handlers[3] }));

import { handle } from "./hooks.server";
import { authCache, getDeviceSessionId } from "#lib/server/auth_cache.ts";

// Tests swap request-scoped functions on the event.
type TestEvent = { -readonly [K in keyof RequestEvent]: RequestEvent[K] };

describe("API token authentication", () => {
    let server: Server;
    let status: number;
    let message: string;
    let exchangeStatus: number;
    let exchangeMissingConsents: string[];
    let refreshTokenOverride: string | null;
    let refreshConsentHeader: string | null;
    let requests: { path: string; body: string; headers: IncomingHttpHeaders }[];
    const user = { id: "token-user", collectionName: "users", collectionId: "users" };
    const token = `header.${Buffer.from(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + 3600 })).toString("base64url")}.signature`;

    beforeAll(async () => {
        server = createServer(async (req, res) => {
            let body = "";
            for await (const chunk of req) body += chunk;
            requests.push({ path: req.url!, body, headers: req.headers });
            res.setHeader("content-type", "application/json");
            if (req.url === "/auth/token") {
                res.writeHead(status);
                res.end(JSON.stringify(status === 200 ? { token, record: user } : { status, message, data: {} }));
            } else if (req.url === "/auth/device-session/exchange") {
                res.writeHead(exchangeStatus);
                if (exchangeStatus === 200) {
                    res.end(
                        JSON.stringify({
                            token,
                            record: user,
                            session_id: "sess-123",
                            missing_consents: exchangeMissingConsents,
                        }),
                    );
                } else {
                    res.end(
                        JSON.stringify({
                            code: "session_revoked",
                            error: "session_revoked",
                            message: "Device session revoked",
                        }),
                    );
                }
            } else if (req.url === "/search/token") {
                res.end(JSON.stringify({ token: "search-token" }));
            } else if (req.url === "/api/collections/users/auth-refresh") {
                if (refreshConsentHeader) {
                    res.setHeader("X-Consent-Required", refreshConsentHeader);
                }
                res.end(JSON.stringify({ token: refreshTokenOverride ?? token, record: user }));
            } else if (req.url?.startsWith("/api/collections/settings/records")) {
                res.end(JSON.stringify({ items: [{ id: "settings", user: user.id }] }));
            } else if (req.method === "POST" && req.url === "/api/collections/users/records") {
                res.end(body);
            } else if (req.url?.startsWith("/api/collections/activitypub_actors/records")) {
                res.end(JSON.stringify({ items: [{ id: "actor", user: user.id }] }));
            } else {
                res.writeHead(500);
                res.end(JSON.stringify({ message: "Unexpected backend request" }));
            }
        });
        await new Promise<void>(resolve => server.listen(0, "127.0.0.1", resolve));
        publicEnv.PUBLIC_POCKETBASE_URL = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
    });

    afterAll(() => new Promise<void>((resolve, reject) => server.close(err => err ? reject(err) : resolve())));

    beforeEach(() => {
        authCache.clear();
        requests = [];
        status = 401;
        message = "Invalid or revoked API token.";
        exchangeStatus = 200;
        exchangeMissingConsents = [];
        refreshTokenOverride = null;
        refreshConsentHeader = null;
    });

    function request(path = "/api/v1/api-token", authenticated = false, authorization: string | undefined = "Bearer hiiko_key_bogus") {
        const url = new URL(path, "http://hiiko.example");
        const event = {
            url,
            request: new Request(url, { headers: authorization ? { Authorization: authorization } : {} }),
            route: { id: path },
            cookies: {
                get: vi.fn(() => `search-token|${authenticated ? user.id : "public"}|1|${Date.now() + 3_600_000}`),
                set: vi.fn(), delete: vi.fn(),
            },
            getClientAddress: () => "192.0.2.1",
            fetch,
            locals: {},
        } as unknown as TestEvent;
        const resolve = vi.fn(async () => new Response("resolved"));
        return { event, resolve };
    }

    it.each([
        ["/api/v1/api-token", "Invalid or revoked API token."],
        ["/api/v1/trail/upload", "Invalid or revoked API token."],
        ["/api/v1/category", "Invalid or revoked API token."],
        ["/api/v1/api-token", "Key has expired."],
    ])("returns JSON 401 for a rejected token at %s: %s", async (path, backendMessage) => {
        message = backendMessage;
        const { event, resolve } = request(path);
        const response = await handle({ event, resolve });

        expect(response.status).toBe(401);
        expect(response.headers.get("content-type")).toBe("application/json");
        expect(response.headers.get("www-authenticate")).toBe('Bearer error="invalid_token"');
        expect(await response.json()).toEqual({ code: "unauthorized", message: "invalid_token" });
        expect(resolve).not.toHaveBeenCalled();
        expect(requests).toEqual([expect.objectContaining({ path: "/auth/token", body: JSON.stringify({ api_token: "hiiko_key_bogus" }) })]);
        expect(event.locals.user).toBeUndefined();
        expect(event.cookies.set).not.toHaveBeenCalled();
    });

    it.each([
        [404, "The requested resource wasn't found."],
        [400, "Failed to read request data"],
    ])("preserves server errors for backend %i: %s", async (backendStatus, backendMessage) => {
        status = backendStatus;
        message = backendMessage;
        const { event, resolve } = request();
        await expect(handle({ event, resolve })).rejects.toMatchObject({ status: 500 });
        expect(resolve).not.toHaveBeenCalled();
    });

    it("accepts the Bearer prefix in any case", async () => {
        status = 200;
        const { event, resolve } = request("/api/v1/api-token", true, "BEARER hiiko_key_valid");
        await handle({ event, resolve });
        expect(requests[0]).toMatchObject({ path: "/auth/token", body: JSON.stringify({ api_token: "hiiko_key_valid" }) });
    });

    it("serves legal GETs without auth processing or Set-Cookie", async () => {
        status = 200;
        const { event, resolve } = request("/api/v1/legal/privacy", true, undefined);
        event.request.headers.set("cookie", "pb_auth=%7B%22token%22%3A%22x%22%7D");
        const cc = "public, max-age=300, stale-while-revalidate=600";
        resolve.mockResolvedValue(new Response("{}", { headers: { "Cache-Control": cc } }));
        const response = await handle({ event, resolve });
        expect(response.headers.get("set-cookie")).toBeNull();
        expect(response.headers.get("cache-control")).toBe(cc);
        expect(requests).toEqual([]);
        expect(event.cookies.set).not.toHaveBeenCalled();
    });

    it("keeps a valid token authenticated", async () => {
        status = 200;
        const { event, resolve } = request("/api/v1/api-token", true, "Bearer hiiko_key_valid");
        const response = await handle({ event, resolve });
        expect(response.status).toBe(200);
        expect(await response.text()).toBe("resolved");
        expect(resolve).toHaveBeenCalledOnce();
        expect(event.locals.user).toMatchObject({ id: user.id, actor: "actor" });
        expect(requests[0]).toMatchObject({ path: "/auth/token", body: JSON.stringify({ api_token: "hiiko_key_valid" }) });
    });

    it.each(["192.0.2.1", "2001:db8::1"])("forwards only the resolved address %s on every request", async (address) => {
        status = 200;
        const { event } = request("/api/v1/api-token", true, "Bearer hiiko_key_valid");
        event.getClientAddress = () => address;
        event.request.headers.set("X-Forwarded-For", "198.51.100.1");
        event.request.headers.set("X-Real-IP", "198.51.100.2");
        vi.mocked(event.cookies.get).mockReturnValue("");
        const callerFetch = vi.fn(fetch);
        await handle({ event, resolve: async () => {
            // Interleave another visitor before reusing the first visitor's client.
            const other = request("/api/v1/category", false, "");
            other.event.getClientAddress = () => "192.0.2.2";
            await handle({ ...other, resolve: async () => {
                await other.event.locals.pb.collection("settings").getList(1, 1);
                return new Response("resolved");
            } });
            await event.locals.pb.collection("settings").getList(1, 1, {
                headers: { "x-forwarded-for": "198.51.100.3", "X-Caller": "preserved" },
                fetch: callerFetch,
                cache: "no-store",
            });
            return new Response("resolved");
        } });

        expect(requests.map(({ path }) => path.split("?")[0])).toEqual([
            "/auth/token", "/search/token",
            "/api/collections/settings/records", "/api/collections/activitypub_actors/records",
            "/api/collections/settings/records", "/api/collections/settings/records",
        ]);
        expect(requests.map(({ headers }) => headers["x-real-ip"])).toEqual([
            address, address, address, address, "192.0.2.2", address,
        ]);
        expect(requests.every(({ headers }) => headers["x-forwarded-for"] === undefined)).toBe(true);
        expect(requests.at(-1)?.headers["x-caller"]).toBe("preserved");
        expect(callerFetch).toHaveBeenCalledWith(expect.any(String), expect.objectContaining({ cache: "no-store" }));
    });

    it("omits X-Real-IP when getClientAddress throws", async () => {
        status = 200;
        const { event, resolve } = request("/api/v1/api-token", true, "Bearer hiiko_key_valid");
        event.getClientAddress = () => {
            throw new Error("ADDRESS_HEADER was specified, but the incoming request does not include a x-forwarded-for header");
        };
        vi.mocked(event.cookies.get).mockReturnValue("");
        const response = await handle({ event, resolve });

        expect(response.status).toBe(200);
        expect(await response.text()).toBe("resolved");
        expect(resolve).toHaveBeenCalledOnce();
        expect(requests.every(({ headers }) => headers["x-real-ip"] === undefined && headers["x-forwarded-for"] === undefined)).toBe(true);

        const { options } = await event.locals.pb.beforeSend!("http://pb", {
            headers: { "Content-Type": "application/json", Authorization: token, "X-Forwarded-For": "198.51.100.1", "X-Real-IP": "198.51.100.9", "CF-Connecting-IP": "198.51.100.8" },
        });
        expect(options?.headers).toEqual({
            "Content-Type": "application/json", Authorization: token,
        });
    });

    it("keeps SDK-managed headers and JSON bodies intact when forwarding", async () => {
        status = 200;
        const { event } = request("/api/v1/user", true, "Bearer hiiko_key_valid");
        vi.mocked(event.cookies.get).mockReturnValue("");
        const record = { username: "Test", email: "test@test.de" };
        await handle({ event, resolve: async () => {
            await event.locals.pb.collection("users").create(record);
            return new Response("resolved");
        } });

        const created = requests.find(({ path }) => path === "/api/collections/users/records");
        expect(created?.body).toBe(JSON.stringify(record));
        expect(created?.headers).toMatchObject({
            "content-type": "application/json",
            "authorization": token,
            "accept-language": expect.any(String),
            "x-real-ip": "192.0.2.1",
        });

        // The SDK reads headers by plain-object key after beforeSend.
        const { options } = await event.locals.pb.beforeSend!("http://pb", {
            headers: { "Content-Type": "application/json", Authorization: token, "X-FORWARDED-FOR": "198.51.100.1", "x-real-ip": "198.51.100.7" },
        });
        expect(Object.getPrototypeOf(options?.headers)).toBe(Object.prototype);
        expect(options?.headers).toEqual({
            "Content-Type": "application/json", Authorization: token, "X-Real-IP": "192.0.2.1",
        });
    });

    it("answers 503 when the backend cannot be reached", async () => {
        const { event, resolve } = request();
        event.fetch = vi.fn().mockRejectedValue(new TypeError("fetch failed"));
        const response = await handle({ event, resolve });
        expect(response.status).toBe(503);
        expect(await response.json()).toEqual({
            code: "backend_unavailable",
            message: "backend_unavailable",
        });
        expect(resolve).not.toHaveBeenCalled();
        expect(requests).toEqual([]);
    });

    it("answers 503 when the backend fails to check the token", async () => {
        status = 500;
        message = "Backend unavailable";
        const { event, resolve } = request();
        expect((await handle({ event, resolve })).status).toBe(503);
        expect(resolve).not.toHaveBeenCalled();
        expect(event.locals.user).toBeUndefined();
    });

    it("answers the health probe without contacting PocketBase first", async () => {
        // The backend answers 500 to everything but the auth routes, like a
        // PocketBase that is down, and no search-token cookie is sent.
        const { event, resolve } = request("/api/v1/health", false, "Bearer hiiko_key_valid");
        event.cookies.get = vi.fn(() => undefined);
        const response = await handle({ event, resolve });
        expect(response.status).toBe(200);
        expect(resolve).toHaveBeenCalledOnce();
        expect(requests).toEqual([]);
        expect(event.locals.pb).toBeDefined();
    });

    it("keeps public requests without a token accessible", async () => {
        const { event, resolve } = request("/api/v1/category", false, "");
        expect((await handle({ event, resolve })).status).toBe(200);
        expect(requests).toEqual([]);
        expect(resolve).toHaveBeenCalledOnce();
    });

    it("skips authRefresh when authenticated via hiiko_key API token", async () => {
        status = 200;
        const { event, resolve } = request("/api/v1/api-token", true, "Bearer hiiko_key_valid");
        const response = await handle({ event, resolve });

        expect(response.status).toBe(200);
        expect(resolve).toHaveBeenCalledOnce();
        expect(event.locals.user).toMatchObject({ id: user.id, actor: "actor" });
        const paths = requests.map(({ path }) => path.split("?")[0]);
        expect(paths).toContain("/auth/token");
        expect(paths).not.toContain("/api/collections/users/auth-refresh");
    });

    it("still calls authRefresh for normal pb_auth cookie sessions", async () => {
        const { event, resolve } = request("/api/v1/api-token", true, "");
        event.request.headers.set(
            "cookie",
            `pb_auth=${encodeURIComponent(JSON.stringify({ token, record: user }))}`,
        );
        const response = await handle({ event, resolve });

        expect(response.status).toBe(200);
        expect(resolve).toHaveBeenCalledOnce();
        expect(event.locals.user).toMatchObject({ id: user.id, actor: "actor" });
        const paths = requests.map(({ path }) => path.split("?")[0]);
        expect(paths).toContain("/api/collections/users/auth-refresh");
        expect(paths).not.toContain("/auth/token");
    });

    it("preserves the query string when redirecting unauthenticated users to /login", async () => {
        const { event, resolve } = request("/consent?docs=privacy&next=%2Fsettings%2Faccount", false, "");
        let caught: unknown;
        try {
            await handle({ event, resolve });
        } catch (e) {
            caught = e;
        }

        expect(caught).toMatchObject({ status: 302 });
        const location = (caught as { location: string }).location;
        const parsed = new URL(location, "http://hiiko.example");
        expect(parsed.pathname).toBe("/login");
        expect(parsed.searchParams.get("r")).toBe("/consent?docs=privacy&next=%2Fsettings%2Faccount");
        expect(resolve).not.toHaveBeenCalled();
    });

    it("serves public cluster tile GETs without auth processing or Set-Cookie", async () => {
        const { event, resolve } = request("/api/v1/trails/clusters/11/1024/700", true, undefined);
        event.request.headers.set("cookie", "pb_auth=%7B%22token%22%3A%22x%22%7D");
        resolve.mockResolvedValue(
            new Response('{"type":"FeatureCollection","features":[]}', {
                headers: { "Cache-Control": "public, max-age=300" },
            }),
        );

        const response = await handle({ event, resolve });

        expect(response.status).toBe(200);
        expect(response.headers.get("set-cookie")).toBeNull();
        expect(requests).toEqual([]);
        expect(event.cookies.set).not.toHaveBeenCalled();
    });

    describe("device session token (Bearer wds_...)", () => {
        const wdsToken = "wds_0123456789abcdef0123456789abcdef0123456789a";

        it("exchanges once across 3 requests in 60s, calls 0 authRefresh, and forwards X-Device-Session-Id", async () => {
            exchangeStatus = 200;
            for (let i = 0; i < 3; i++) {
                const { event, resolve } = request("/api/v1/trail", false, `Bearer ${wdsToken}`);
                event.cookies.get = vi.fn(() => undefined);
                const response = await handle({
                    event,
                    resolve: async () => {
                        if (i === 2) {
                            await event.locals.pb.collection("settings").getList(1, 1, {
                                headers: { "x-device-session-id": "spoofed-id" },
                            });
                        }
                        return resolve();
                    },
                });
                expect(response.status).toBe(200);
                expect(response.headers.get("set-cookie")).toBeNull();
                expect(event.cookies.set).not.toHaveBeenCalled();
                expect(event.locals.user).toMatchObject({ id: user.id, actor: "actor" });
                expect(getDeviceSessionId(event.locals)).toBe("sess-123");
            }

            const paths = requests.map(({ path }) => path.split("?")[0]);
            expect(paths.filter((p) => p === "/auth/device-session/exchange")).toHaveLength(1);
            expect(paths).not.toContain("/api/collections/users/auth-refresh");
            // 1 exchange + 1 search/token + 1 settings + 1 actor on miss, + 1 explicit settings call on i===2
            expect(paths).toEqual([
                "/auth/device-session/exchange",
                "/search/token",
                "/api/collections/settings/records",
                "/api/collections/activitypub_actors/records",
                "/api/collections/settings/records",
            ]);
            expect(requests.at(-1)?.headers["x-device-session-id"]).toBe("sess-123");
        });

        it("returns 401 session_revoked envelope without redirect or Set-Cookie when wds_ is revoked", async () => {
            exchangeStatus = 401;
            const { event, resolve } = request("/api/v1/trail", false, `Bearer ${wdsToken}`);
            event.cookies.get = vi.fn(() => undefined);

            const response = await handle({ event, resolve });

            expect(response.status).toBe(401);
            expect(response.headers.get("set-cookie")).toBeNull();
            expect(await response.json()).toEqual({
                code: "session_revoked",
                message: "session_revoked",
            });
            expect(resolve).not.toHaveBeenCalled();

            // Negative cache serves immediate 401 without hitting backend again
            const second = request("/api/v1/trail", false, `Bearer ${wdsToken}`);
            second.event.cookies.get = vi.fn(() => undefined);
            const secondRes = await handle(second);
            expect(secondRes.status).toBe(401);
            expect(requests).toHaveLength(1);
        });

        it("supports Bearer wds_... on live_optional_actor (POST /api/v1/live/reports) using authCache", async () => {
            exchangeStatus = 200;
            for (let i = 0; i < 2; i++) {
                const url = new URL("/api/v1/live/reports", "http://hiiko.example");
                const event = {
                    url,
                    request: new Request(url, {
                        method: "POST",
                        headers: { Authorization: `Bearer ${wdsToken}` },
                    }),
                    route: { id: "/api/v1/live/reports" },
                    cookies: { get: vi.fn(() => undefined), set: vi.fn(), delete: vi.fn() },
                    getClientAddress: () => "192.0.2.1",
                    fetch,
                    locals: {},
                } as unknown as TestEvent;
                const resolve = vi.fn(async () => new Response("ok"));
                const res = await handle({ event, resolve });
                expect(res.status).toBe(200);
                expect(event.locals.user).toMatchObject({ id: user.id, actor: "actor" });
                expect(getDeviceSessionId(event.locals)).toBe("sess-123");
            }
            expect(
                requests.filter((r) => r.path === "/auth/device-session/exchange"),
            ).toHaveLength(1);
        });
    });

    describe("cookie path cache and Set-Cookie discipline", () => {
        it("makes 0 PB calls and emits no Set-Cookie on 2nd request within 60s; misses on changed/cleared cookie", async () => {
            const cookie1 = `pb_auth=${encodeURIComponent(JSON.stringify({ token, record: user }))}`;

            // 1st request: cache miss -> calls authRefresh + settings + actor
            const r1 = request("/api/v1/trail", true, "");
            r1.event.request.headers.set("cookie", cookie1);
            const res1 = await handle(r1);
            expect(res1.status).toBe(200);
            expect(res1.headers.get("set-cookie")).toBeNull();
            expect(requests).toHaveLength(3); // auth-refresh, settings, actor

            // 2nd request within 60s: cache hit -> 0 PB calls, no Set-Cookie
            requests = [];
            const r2 = request("/api/v1/trail", true, "");
            r2.event.request.headers.set("cookie", cookie1);
            const res2 = await handle(r2);
            expect(res2.status).toBe(200);
            expect(res2.headers.get("set-cookie")).toBeNull();
            expect(r2.event.locals.user).toMatchObject({ id: user.id, actor: "actor" });
            expect(requests).toEqual([]);

            // Changed cookie token -> cache miss
            const otherToken = `header.${Buffer.from(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + 7200, jti: "2" })).toString("base64url")}.sig2`;
            refreshTokenOverride = `header.${Buffer.from(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + 9000, jti: "3" })).toString("base64url")}.sig3`;
            const cookie2 = `pb_auth=${encodeURIComponent(JSON.stringify({ token: otherToken, record: user }))}`;
            const r3 = request("/api/v1/trail", true, "");
            r3.event.request.headers.set("cookie", cookie2);
            const res3 = await handle(r3);
            expect(res3.status).toBe(200);
            expect(requests.map((r) => r.path.split("?")[0])).toContain(
                "/api/collections/users/auth-refresh",
            );
            // Token rotated on authRefresh -> Set-Cookie emitted!
            expect(res3.headers.get("set-cookie")).toContain("pb_auth=");

            // Cleared cookie -> cache miss (anonymous, no Set-Cookie)
            requests = [];
            const r4 = request("/api/v1/category", false, "");
            const res4 = await handle(r4);
            expect(res4.status).toBe(200);
            expect(res4.headers.get("set-cookie")).toBeNull();
            expect(r4.event.locals.user).toBeNull();
        });
    });

    describe("consent redirect (P10 web)", () => {
        it("redirects signed-in page requests with missing consents to /consent?next=..., sparing exempt paths and /api/", async () => {
            refreshConsentHeader = "privacy,terms";
            const cookie = `pb_auth=${encodeURIComponent(JSON.stringify({ token, record: user }))}`;

            // Non-exempt page -> 302 to /consent?next=...
            const pageReq = request("/map?lat=45.5", true, "");
            pageReq.event.request.headers.set("cookie", cookie);
            await expect(handle(pageReq)).rejects.toMatchObject({
                status: 302,
                location: "/consent?next=%2Fmap%3Flat%3D45.5",
            });

            // Client-side navigation: request.url carries /__data.json, event.url
            // is already stripped by SvelteKit. `next` must be the page URL.
            const dataReq = request("/map?lat=45.5", true, "");
            const dataUrl = new URL("/map/__data.json?lat=45.5&x-sveltekit-invalidated=01", "http://hiiko.example");
            (dataReq.event as any).request = new Request(dataUrl, { headers: { cookie } });
            await expect(handle(dataReq)).rejects.toMatchObject({
                status: 302,
                location: "/consent?next=%2Fmap%3Flat%3D45.5",
            });

            // Exempt page paths -> allowed through (also exercises cache hit with missingConsents!)
            for (const exemptPath of [
                "/consent",
                "/privacy",
                "/terms",
                "/logout",
                "/settings/account",
            ]) {
                const exemptReq = request(exemptPath, true, "");
                exemptReq.event.request.headers.set("cookie", cookie);
                const res = await handle(exemptReq);
                expect(res.status).toBe(200);
            }

            // API request -> NOT redirected
            const apiReq = request("/api/v1/trail", true, "");
            apiReq.event.request.headers.set("cookie", cookie);
            const apiRes = await handle(apiReq);
            expect(apiRes.status).toBe(200);
        });
    });

    describe("static map assets cache headers", () => {
        it.each([
            "/styles/hiiko.json",
            "/sprites/hiiko/sprite.json",
            "/fonts/map/Noto%20Sans%20Regular/0-255.pbf",
        ])("sets Cache-Control on %s and skips PocketBase auth", async (assetPath) => {
            const { event, resolve } = request(assetPath, false, undefined);
            const response = await handle({ event, resolve });
            expect(response.status).toBe(200);
            expect(response.headers.get("cache-control")).toBe(
                "public, max-age=86400, stale-while-revalidate=604800",
            );
            expect(response.headers.get("set-cookie")).toBeNull();
            expect(requests).toEqual([]);
        });
    });
});
