import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import type { RequestEvent } from "@sveltejs/kit";
import type { Handle } from "@sveltejs/kit/hooks";
import { describe, expect, it, vi } from "vitest";
import { ClientResponseError } from "pocketbase";
import { z } from "zod";

vi.mock("$app/env/public", () => ({
    PUBLIC_POCKETBASE_URL: "http://127.0.0.1:1",
    PUBLIC_PRIVATE_INSTANCE: "true",
    PUBLIC_DISABLE_SIGNUP: undefined,
}));
vi.mock("$app/env/private", () => ({ MEILI_URL: "http://127.0.0.1:7700", ORIGIN: undefined }));
vi.mock("svelte-i18n", () => ({ locale: { set: vi.fn() } }));
vi.mock("@sveltejs/kit/hooks", () => ({
    sequence:
        (...handlers: Handle[]): Handle =>
        async ({ event, resolve }) => {
            const next = async (index: number, current: RequestEvent): Promise<Response> =>
                index === handlers.length
                    ? resolve(current)
                    : handlers[index]({
                          event: current,
                          resolve: (input) => next(index + 1, input),
                      });
            return next(0, event);
        },
}));

import { handle } from "./hooks.server";
import { apiErrorsAsJson } from "#lib/server/api_errors.ts";
import { handleError } from "#lib/util/api_util.ts";

const FIXTURES_DIR = path.resolve(import.meta.dirname, "../../contracts/fixtures");

function assertOrUpdateFixture(filename: string, actual: unknown) {
    const filePath = path.join(FIXTURES_DIR, filename);
    if (process.env.UPDATE_CONTRACT_FIXTURES === "1") {
        mkdirSync(FIXTURES_DIR, { recursive: true });
        writeFileSync(filePath, `${JSON.stringify(actual, null, 2)}\n`, "utf-8");
    }
    const recorded = JSON.parse(readFileSync(filePath, "utf-8"));
    expect(actual).toEqual(recorded);
}

describe("web error envelope contract fixtures", () => {
    it("records and verifies web_bad_request.json (zod)", async () => {
        const parsed = z.object({ name: z.string().min(1) }).safeParse({});
        expect(parsed.success).toBe(false);
        const res = handleError(!parsed.success ? parsed.error : null);
        expect(res.status).toBe(400);
        const body = await res.json();
        expect(body.code).toBe("bad_request");
        assertOrUpdateFixture("web_bad_request.json", body);
    });

    it("records and verifies web_not_found.json", async () => {
        const event = {
            url: new URL("http://hiiko.example/api/v1/nonexistent"),
            route: { id: null },
        } as unknown as RequestEvent;
        const res = await apiErrorsAsJson({
            event,
            resolve: vi.fn(async () => new Response("ok")),
        });
        expect(res.status).toBe(404);
        const body = await res.json();
        expect(body).toEqual({ code: "not_found", message: "not_found" });
        assertOrUpdateFixture("web_not_found.json", body);
    });

    it("records and verifies web_method_not_allowed.json while preserving Allow header", async () => {
        const event = {
            url: new URL("http://hiiko.example/api/v1/trail"),
            route: { id: "/api/v1/trail" },
        } as unknown as RequestEvent;
        const res = await apiErrorsAsJson({
            event,
            resolve: async () =>
                new Response("Method not allowed", {
                    status: 405,
                    headers: { Allow: "GET, POST" },
                }),
        });
        expect(res.status).toBe(405);
        expect(res.headers.get("allow")).toBe("GET, POST");
        const body = await res.json();
        expect(body).toEqual({
            code: "method_not_allowed",
            message: "method_not_allowed",
        });
        assertOrUpdateFixture("web_method_not_allowed.json", body);
    });

    it("records and verifies web_backend_unavailable.json", async () => {
        const url = new URL("http://hiiko.example/api/v1/trail");
        const event = {
            url,
            request: new Request(url, {
                headers: { Authorization: "Bearer hiiko_key_test" },
            }),
            route: { id: "/api/v1/trail" },
            cookies: { get: vi.fn(() => undefined), set: vi.fn(), delete: vi.fn() },
            getClientAddress: () => "192.0.2.1",
            fetch: vi.fn().mockRejectedValue(new TypeError("fetch failed")),
            locals: {},
        } as unknown as RequestEvent;
        const res = await handle({
            event,
            resolve: vi.fn(async () => new Response("ok")),
        });
        expect(res.status).toBe(503);
        const body = await res.json();
        expect(body).toEqual({
            code: "backend_unavailable",
            message: "backend_unavailable",
        });
        assertOrUpdateFixture("web_backend_unavailable.json", body);
    });

    it("records and verifies web_session_revoked.json", async () => {
        const url = new URL("http://hiiko.example/api/v1/trail");
        const event = {
            url,
            request: new Request(url, {
                headers: { Authorization: "Bearer wds_revoked_contract_fixture" },
            }),
            route: { id: "/api/v1/trail" },
            cookies: { get: vi.fn(() => undefined), set: vi.fn(), delete: vi.fn() },
            getClientAddress: () => "192.0.2.1",
            fetch: vi.fn(async () =>
                Response.json(
                    { code: "session_revoked", message: "Device session has been revoked" },
                    { status: 401 },
                ),
            ),
            locals: {},
        } as unknown as RequestEvent;
        const res = await handle({
            event,
            resolve: vi.fn(async () => new Response("ok")),
        });
        expect(res.status).toBe(401);
        const body = await res.json();
        expect(body).toEqual({ code: "session_revoked", message: "session_revoked" });
        assertOrUpdateFixture("web_session_revoked.json", body);
    });

    it("records and verifies web_consent_required.json (Go envelope passed through the proxy)", async () => {
        const goBody = {
            code: "consent_required",
            error: "consent_required",
            message: "Required legal consents missing",
            details: { missing: ["privacy", "terms"] },
        };
        const res = handleError(
            new ClientResponseError({ url: "http://pb/api/collections/trails/records", status: 403, data: goBody }),
        );
        expect(res.status).toBe(403);
        const body = await res.json();
        expect(body.code).toBe("consent_required");
        expect(body.details).toEqual({ missing: ["privacy", "terms"] });
        assertOrUpdateFixture("web_consent_required.json", body);
    });
});
