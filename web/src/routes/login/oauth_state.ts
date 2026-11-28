import {
    buildPostLoginRedirect,
    sanitizeNextPath,
    type LegalDocName,
} from "#lib/util/consent_util.ts";
import type { AuthProviderInfo } from "pocketbase";

export const OAUTH_PROVIDER_STORAGE_KEY = "provider";

export interface StoredOAuthProvider extends AuthProviderInfo {
    next: string;
}

export type LoadedOAuthProviderResult =
    | {
          ok: true;
          provider: AuthProviderInfo;
          next: string;
      }
    | {
          ok: false;
          error: "missing_provider" | "mismacthed_provider";
          errorDescription: string;
      };

export function saveOAuthProviderState(
    storage: Pick<Storage, "setItem">,
    provider: AuthProviderInfo,
    returnTo: string | null | undefined,
): StoredOAuthProvider {
    const payload: StoredOAuthProvider = {
        ...provider,
        next: sanitizeNextPath(returnTo),
    };
    storage.setItem(OAUTH_PROVIDER_STORAGE_KEY, JSON.stringify(payload));
    return payload;
}

export function loadOAuthProviderState(
    storage: Pick<Storage, "getItem" | "removeItem">,
    oauthState: string,
): LoadedOAuthProviderResult {
    const providerData = storage.getItem(OAUTH_PROVIDER_STORAGE_KEY);
    if (!providerData) {
        return {
            ok: false,
            error: "missing_provider",
            errorDescription: "No OAuth provider was specified in local storage.",
        };
    }

    let parsed: Partial<StoredOAuthProvider> & Record<string, unknown>;
    try {
        const value: unknown = JSON.parse(providerData);
        if (value === null || typeof value !== "object" || Array.isArray(value)) {
            return {
                ok: false,
                error: "missing_provider",
                errorDescription: "No OAuth provider was specified in local storage.",
            };
        }
        parsed = value as Partial<StoredOAuthProvider> & Record<string, unknown>;
    } catch {
        return {
            ok: false,
            error: "missing_provider",
            errorDescription: "No OAuth provider was specified in local storage.",
        };
    }

    if (parsed.state !== oauthState) {
        return {
            ok: false,
            error: "mismacthed_provider",
            errorDescription:
                "OAuth provider does not match the one defined in local storage.",
        };
    }

    storage.removeItem(OAUTH_PROVIDER_STORAGE_KEY);

    const next = sanitizeNextPath(typeof parsed.next === "string" ? parsed.next : null);
    return {
        ok: true,
        provider: parsed as AuthProviderInfo,
        next,
    };
}

export function resolveOAuthPostLoginRedirect(
    consentRequired: LegalDocName[],
    next: string | null | undefined,
): string {
    return buildPostLoginRedirect(consentRequired, sanitizeNextPath(next));
}
