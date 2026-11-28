import { get } from "svelte/store";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { User } from "#lib/models/user.ts";
import { APIError } from "#lib/util/api_util.ts";
import { currentUser, login, oauth_login, users_update } from "./user_store";
import * as userStore from "./user_store";
import { getPb } from "#lib/pocketbase.ts";

vi.mock("#lib/pocketbase.ts", () => ({ getPb: vi.fn() }));

const user = {
    id: "user00000000001",
    username: "tester",
    avatar: "old-avatar.png",
} as User;

describe("users_update error responses", () => {
    beforeEach(() => {
        currentUser.set(user);
    });

    afterEach(() => {
        vi.unstubAllGlobals();
        currentUser.set(null);
    });

    it.each([
        [413, "<html>Request too large</html>"],
        [429, ""],
        [503, "null"],
        [403, "[]"],
    ])("preserves HTTP %s when the upload error body is not usable JSON", async (status, body) => {
        const fetchMock = vi.fn()
            .mockResolvedValueOnce(new Response(JSON.stringify(user)))
            .mockResolvedValueOnce(new Response(body, { status }));
        vi.stubGlobal("fetch", fetchMock);

        const error = await users_update(user, new File(["image"], "avatar.png"))
            .catch(error => error);

        expect(error).toBeInstanceOf(APIError);
        expect(error.status).toBe(status);
        expect(error.detail).toBeUndefined();
        expect(get(currentUser)).toEqual(user);
        expect(fetchMock).toHaveBeenCalledTimes(2);
    });

    it("preserves the status of a non-JSON error before the file request", async () => {
        const fetchMock = vi.fn().mockResolvedValue(new Response("Unavailable", { status: 503 }));
        vi.stubGlobal("fetch", fetchMock);

        const error = await users_update(user, new File(["image"], "avatar.png"))
            .catch(error => error);

        expect(error).toBeInstanceOf(APIError);
        expect(error.status).toBe(503);
        expect(fetchMock).toHaveBeenCalledTimes(1);
        expect(get(currentUser)).toEqual(user);
    });

    it("retains structured avatar validation parameters", async () => {
        const detail = {
            data: {
                avatar: {
                    code: "validation_file_size_limit",
                    params: { maxSize: 5242880 },
                },
            },
        };
        vi.stubGlobal("fetch", vi.fn()
            .mockResolvedValueOnce(new Response(JSON.stringify(user)))
            .mockResolvedValueOnce(new Response(JSON.stringify({ message: "Invalid image", detail }), { status: 400 })));

        const error = await users_update(user, new File(["image"], "avatar.png"))
            .catch(error => error);

        expect(error).toBeInstanceOf(APIError);
        expect(error.detail).toEqual(detail);
        expect(get(currentUser)).toEqual(user);
    });
});

describe("login and oauth_login consent surfacing & deprecated delete removal", () => {
    afterEach(() => {
        vi.unstubAllGlobals();
        vi.clearAllMocks();
    });

    it("login returns consentRequired parsed from X-Consent-Required header", async () => {
        const loadFromCookie = vi.fn();
        vi.mocked(getPb).mockReturnValue({ authStore: { loadFromCookie } } as any);
        vi.stubGlobal("document", { cookie: "pb_auth=abc" });
        vi.stubGlobal(
            "fetch",
            vi.fn().mockResolvedValue(
                new Response(JSON.stringify({ record: user }), {
                    status: 200,
                    headers: { "X-Consent-Required": "privacy,terms" },
                }),
            ),
        );

        const result = await login(user);

        expect(loadFromCookie).toHaveBeenCalledWith("pb_auth=abc");
        expect(result).toEqual({ consentRequired: ["privacy", "terms"] });
    });

    it("oauth_login returns consentRequired parsed from X-Consent-Required header", async () => {
        vi.stubGlobal(
            "fetch",
            vi.fn().mockResolvedValue(
                new Response(JSON.stringify({ record: user }), {
                    status: 200,
                    headers: { "X-Consent-Required": "terms" },
                }),
            ),
        );

        const result = await oauth_login({
            name: "google",
            code: "c1",
            codeVerifier: "v1",
        });

        expect(result).toEqual({ consentRequired: ["terms"] });
    });

    it("does not export legacy users_delete calling DELETE /api/v1/user/[id]", () => {
        expect("users_delete" in userStore).toBe(false);
    });
});
