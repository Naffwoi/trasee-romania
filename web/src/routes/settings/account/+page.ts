import { api_tokens_index } from "#lib/stores/api_token_store.ts";
import { type Load } from "@sveltejs/kit";

export interface AccountProfile {
    id: string;
    email: string;
    verified: boolean;
    display_name: string;
    phone: string;
    city: string;
    language: string;
    experience_level: string;
    avatar_url: string;
    created: string;
}

export interface EmergencyContact {
    name: string;
    phone: string;
    relation: string;
    medical_notes: string;
}

export interface ConsentRecord {
    document: string;
    version: string;
    accepted_at: string;
}

export interface ConnectedDevice {
    id: string;
    name: string;
    platform: string;
    created: string;
    last_used_at: string;
    current: boolean;
}

export interface LoadSectionResult<T> {
    data: T | null;
    error: boolean;
}

async function safeGetJson<T>(
    fetchFn: typeof fetch,
    path: string,
): Promise<LoadSectionResult<T>> {
    try {
        const res = await fetchFn(path);
        if (res.status === 404) {
            return { data: null, error: false };
        }
        if (!res.ok) {
            return { data: null, error: true };
        }
        return { data: (await res.json()) as T, error: false };
    } catch {
        return { data: null, error: true };
    }
}

export const load: Load = async ({ fetch }) => {
    const [apiTokens, accountResult, emergencyResult, consentsResult, devicesResult] =
        await Promise.all([
            api_tokens_index(fetch),
            safeGetJson<AccountProfile>(fetch, "/api/v1/account"),
            safeGetJson<EmergencyContact>(fetch, "/api/v1/account/emergency"),
            safeGetJson<ConsentRecord[]>(fetch, "/api/v1/account/consents"),
            safeGetJson<ConnectedDevice[]>(fetch, "/api/v1/account/devices"),
        ]);

    return {
        apiTokens,
        account: accountResult.data,
        accountError: accountResult.error,
        emergency: emergencyResult.data,
        emergencyError: emergencyResult.error || consentsResult.error,
        consents: Array.isArray(consentsResult.data) ? consentsResult.data : [],
        consentsError: consentsResult.error,
        devices: Array.isArray(devicesResult.data) ? devicesResult.data : [],
        devicesError: devicesResult.error,
    };
};
