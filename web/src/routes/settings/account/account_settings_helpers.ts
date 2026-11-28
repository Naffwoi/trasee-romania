import { fetchLegalVersion } from "#lib/util/consent_util.ts";

export const REAUTH_DELETE_LOGIN_URL = "/login?r=/settings/account";

export function initialAccountLanguage(
    account: { language?: string | null } | null | undefined,
): string {
    const lang = (account?.language ?? "").trim();
    return lang === "ro" || lang === "en" ? lang : "";
}

export function buildProfilePatchPayload(input: {
    displayName: string;
    phone: string;
    city: string;
    language: string;
    experienceLevel: string;
}): Record<string, string> {
    const payload: Record<string, string> = {
        display_name: input.displayName.trim(),
        phone: input.phone.trim(),
        city: input.city.trim(),
    };
    if (input.language === "ro" || input.language === "en") {
        payload.language = input.language;
    }
    if (
        input.experienceLevel === "" ||
        input.experienceLevel === "beginner" ||
        input.experienceLevel === "intermediate" ||
        input.experienceLevel === "advanced"
    ) {
        payload.experience_level = input.experienceLevel;
    }
    return payload;
}

export function buildEmergencyPayload(input: {
    name: string;
    phone: string;
    relation: string;
    medicalNotes: string;
    hasEmergencyConsent: boolean;
}): Record<string, string> {
    const payload: Record<string, string> = {
        name: input.name.trim(),
        phone: input.phone.trim(),
        relation: input.relation.trim(),
    };
    if (input.hasEmergencyConsent) {
        payload.medical_notes = input.medicalNotes.trim();
    }
    return payload;
}

function readErrorCode(body: unknown): string | null {
    if (body !== null && typeof body === "object") {
        const obj = body as { error?: unknown; code?: unknown };
        if (typeof obj.error === "string") {
            return obj.error;
        }
        if (typeof obj.code === "string") {
            return obj.code;
        }
    }
    return null;
}

export function isDeleteReauthRequired(status: number, body: unknown): boolean {
    return status === 403 && readErrorCode(body) === "reauth_required";
}

export function resolveDeleteAccountErrorKey(
    status: number,
    body: unknown,
    hadPassword: boolean,
): string {
    const errorCode = readErrorCode(body);
    if (status === 403 && errorCode === "reauth_required") {
        return "account-delete-reauth-required";
    }
    if ((status === 400 && errorCode === "invalid_password") || status === 403) {
        return hadPassword
            ? "account-delete-wrong-password"
            : "account-delete-password-required";
    }
    if (status === 429) {
        return "account-delete-rate-limited";
    }
    return "account-delete-failed";
}

export async function reauthenticateForDelete(deps: {
    logout: () => Promise<unknown>;
    clearUser: () => void;
    navigate: (url: string) => void;
}): Promise<void> {
    try {
        await deps.logout();
    } catch {
        // Proceed to login even if logout fails (e.g. expired session).
    }
    deps.clearUser();
    deps.navigate(REAUTH_DELETE_LOGIN_URL);
}

export async function recordEmergencyDataConsent(
    fetchFn: typeof fetch = fetch,
): Promise<Response> {
    const version = await fetchLegalVersion(fetchFn, "privacy");
    const postOnce = (ver: string) =>
        fetchFn("/api/v1/account/consents", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
                document: "emergency_data",
                version: ver,
            }),
        });

    const initial = await postOnce(version);
    if (initial.status !== 409) {
        return initial;
    }

    try {
        const cloned = initial.clone();
        const body = (await cloned.json()) as {
            error?: unknown;
            expected_version?: unknown;
        };
        if (body?.error === "version_mismatch") {
            let freshVersion = await fetchLegalVersion(fetchFn, "privacy");
            if (
                typeof body.expected_version === "string" &&
                body.expected_version.trim().length > 0 &&
                freshVersion === version
            ) {
                freshVersion = body.expected_version.trim();
            }
            return postOnce(freshVersion);
        }
    } catch {
        // Non-JSON response body.
    }
    return initial;
}

export function formatDevicePlatform(platform: string | null | undefined): string {
    const normalized = (platform ?? "").trim().toLowerCase();
    if (normalized === "ios") return "iOS";
    if (normalized === "android") return "Android";
    if (normalized === "web") return "Web";
    return (platform ?? "").trim() || "App";
}

export function formatDeviceLastUsed(
    isoDate: string | null | undefined,
    localeCode?: string | null,
): string {
    if (!isoDate) {
        return "-";
    }
    const parsed = new Date(isoDate);
    if (Number.isNaN(parsed.getTime())) {
        return isoDate;
    }
    return parsed.toLocaleDateString(localeCode || undefined, {
        day: "2-digit",
        month: "short",
        year: "numeric",
        hour: "2-digit",
        minute: "2-digit",
    });
}

export async function revokeConnectedDevice(
    id: string,
    fetchFn: typeof fetch = fetch,
): Promise<Response> {
    return fetchFn(`/api/v1/account/devices/${encodeURIComponent(id)}`, {
        method: "DELETE",
    });
}

export async function revokeOtherConnectedDevices(
    fetchFn: typeof fetch = fetch,
): Promise<Response> {
    return fetchFn("/api/v1/account/devices/revoke-others", {
        method: "POST",
    });
}
