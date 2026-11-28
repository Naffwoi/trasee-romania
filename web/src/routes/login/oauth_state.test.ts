import type { AuthProviderInfo } from "pocketbase";
import { describe, expect, it } from "vitest";
import {
    OAUTH_PROVIDER_STORAGE_KEY,
    loadOAuthProviderState,
    resolveOAuthPostLoginRedirect,
    saveOAuthProviderState,
} from "./oauth_state";

function makeMemoryStorage(): Pick<Storage, "getItem" | "setItem" | "removeItem"> & {
    raw: Record<string, string>;
} {
    const raw: Record<string, string> = {};
    return {
        raw,
        getItem: (key: string) => (key in raw ? raw[key] : null),
        setItem: (key: string, value: string) => {
            raw[key] = value;
        },
        removeItem: (key: string) => {
            delete raw[key];
        },
    };
}

const sampleProvider: AuthProviderInfo = {
    name: "google",
    displayName: "Google",
    state: "state-token-123",
    codeVerifier: "verifier-abc",
    codeChallenge: "challenge-xyz",
    codeChallengeMethod: "S256",
    authURL: "https://accounts.google.com/o/oauth2/auth?state=state-token-123&redirect_uri=",
};

describe("login OAuth return-path state helpers", () => {
    it("carries r=/settings/account through OAuth state and restores it on redirect", () => {
        const storage = makeMemoryStorage();

        saveOAuthProviderState(storage, sampleProvider, "/settings/account");
        const loaded = loadOAuthProviderState(storage, "state-token-123");

        expect(loaded.ok).toBe(true);
        if (!loaded.ok) return;
        expect(loaded.provider.name).toBe("google");
        expect(loaded.provider.codeVerifier).toBe("verifier-abc");
        expect(loaded.next).toBe("/settings/account");
        expect(resolveOAuthPostLoginRedirect([], loaded.next)).toBe("/settings/account");
        expect(resolveOAuthPostLoginRedirect(["terms"], loaded.next)).toBe(
            "/consent?docs=terms&next=%2Fsettings%2Faccount",
        );
        // Consumed after matching redirect so stale return paths cannot leak
        expect(storage.getItem(OAUTH_PROVIDER_STORAGE_KEY)).toBeNull();
    });

    it("preserves query parameters in r through OAuth state", () => {
        const storage = makeMemoryStorage();

        saveOAuthProviderState(storage, sampleProvider, "/settings/account?tab=delete&confirm=1");
        const loaded = loadOAuthProviderState(storage, "state-token-123");

        expect(loaded.ok).toBe(true);
        if (!loaded.ok) return;
        expect(loaded.next).toBe("/settings/account?tab=delete&confirm=1");
        expect(resolveOAuthPostLoginRedirect([], loaded.next)).toBe(
            "/settings/account?tab=delete&confirm=1",
        );
    });

    it.each([
        "https://evil.com/phish",
        "//evil.com",
        "/.//evil.com",
        "/a/..//evil.com",
        "/%2e//evil.com",
        "/consent?docs=terms",
        "javascript:alert(1)",
    ])("sanitizes malicious r=%j both when saving and when restoring from storage", (malicious) => {
        const storage = makeMemoryStorage();

        saveOAuthProviderState(storage, sampleProvider, malicious);
        expect(JSON.parse(storage.raw[OAUTH_PROVIDER_STORAGE_KEY]).next).toBe("/");

        // Even if storage is tampered with directly before redirect callback:
        storage.setItem(
            OAUTH_PROVIDER_STORAGE_KEY,
            JSON.stringify({ ...sampleProvider, next: malicious }),
        );
        const loaded = loadOAuthProviderState(storage, "state-token-123");
        expect(loaded.ok).toBe(true);
        if (!loaded.ok) return;
        expect(loaded.next).toBe("/");
        expect(resolveOAuthPostLoginRedirect([], loaded.next)).toBe("/");
        expect(resolveOAuthPostLoginRedirect(["privacy"], loaded.next)).toBe(
            "/consent?docs=privacy",
        );
    });

    it("defaults to / when r is absent or legacy provider entry has no next field", () => {
        const storage = makeMemoryStorage();
        storage.setItem(OAUTH_PROVIDER_STORAGE_KEY, JSON.stringify(sampleProvider));

        const loaded = loadOAuthProviderState(storage, "state-token-123");
        expect(loaded.ok).toBe(true);
        if (!loaded.ok) return;
        expect(loaded.next).toBe("/");
        expect(resolveOAuthPostLoginRedirect([], loaded.next)).toBe("/");
    });

    it("rejects missing, malformed, or mismatched state entries", () => {
        const emptyStorage = makeMemoryStorage();
        expect(loadOAuthProviderState(emptyStorage, "state-token-123")).toMatchObject({
            ok: false,
            error: "missing_provider",
        });

        const malformedStorage = makeMemoryStorage();
        malformedStorage.setItem(OAUTH_PROVIDER_STORAGE_KEY, "{not-json");
        expect(loadOAuthProviderState(malformedStorage, "state-token-123")).toMatchObject({
            ok: false,
            error: "missing_provider",
        });

        const mismatchStorage = makeMemoryStorage();
        saveOAuthProviderState(mismatchStorage, sampleProvider, "/settings/account");
        expect(loadOAuthProviderState(mismatchStorage, "different-state")).toMatchObject({
            ok: false,
            error: "mismacthed_provider",
        });
    });
});
