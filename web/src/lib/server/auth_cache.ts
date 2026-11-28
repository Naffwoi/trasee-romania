import { createHash } from "node:crypto";
import type { RequestEvent } from "@sveltejs/kit";
import type { Settings } from "#lib/models/settings.ts";
import { errorJson } from "#lib/server/api_error_envelope.ts";
import { backendBaseUrl, resolveAuthHeader, toProxiedJsonResponse } from "#lib/server/backend_proxy.ts";
import { clientAddress, settleOnAbort } from "#lib/server/http.ts";

export interface AuthCacheEntry {
    pbToken: string;
    record: Record<string, any>;
    settings?: Settings;
    actorId?: string;
    missingConsents: string[];
    deviceSessionId?: string;
    meilisearchToken?: string;
}

export interface NegativeAuthEntry {
    reason: string;
}

export interface AuthCacheOptions {
    maxEntries?: number;
    ttlMs?: number;
    negativeTtlMs?: number;
    now?: () => number;
}

type StoredValue =
    | { kind: "positive"; expiresAt: number; userId: string; entry: AuthCacheEntry }
    | { kind: "negative"; expiresAt: number; negative: NegativeAuthEntry };

const DEFAULT_MAX_ENTRIES = 5_000;
const DEFAULT_TTL_MS = 60_000;
const DEFAULT_NEGATIVE_TTL_MS = 10_000;

export function hashAuthCredential(credential: string): string {
    return createHash("sha256").update(credential).digest("hex");
}

function cloneEntry(entry: AuthCacheEntry): AuthCacheEntry {
    return {
        pbToken: entry.pbToken,
        record: { ...entry.record },
        settings: entry.settings ? { ...entry.settings } : undefined,
        actorId: entry.actorId,
        missingConsents: [...entry.missingConsents],
        ...(entry.deviceSessionId !== undefined
            ? { deviceSessionId: entry.deviceSessionId }
            : {}),
        ...(entry.meilisearchToken !== undefined
            ? { meilisearchToken: entry.meilisearchToken }
            : {}),
    };
}

export class AuthCache {
    private readonly maxEntries: number;
    private readonly ttlMs: number;
    private readonly negativeTtlMs: number;
    private readonly now: () => number;
    private readonly entries = new Map<string, StoredValue>();
    private readonly userKeys = new Map<string, Set<string>>();

    constructor(options: AuthCacheOptions = {}) {
        this.maxEntries = Math.max(1, options.maxEntries ?? DEFAULT_MAX_ENTRIES);
        this.ttlMs = options.ttlMs ?? DEFAULT_TTL_MS;
        this.negativeTtlMs = options.negativeTtlMs ?? DEFAULT_NEGATIVE_TTL_MS;
        this.now = options.now ?? Date.now;
    }

    get(key: string): AuthCacheEntry | undefined {
        const stored = this.entries.get(key);
        if (!stored) {
            return undefined;
        }
        if (this.now() >= stored.expiresAt) {
            this.removeKey(key, stored);
            return undefined;
        }
        if (stored.kind !== "positive") {
            return undefined;
        }
        // Refresh LRU recency
        this.entries.delete(key);
        this.entries.set(key, stored);
        return cloneEntry(stored.entry);
    }

    getNegative(key: string): NegativeAuthEntry | undefined {
        const stored = this.entries.get(key);
        if (!stored) {
            return undefined;
        }
        if (this.now() >= stored.expiresAt) {
            this.removeKey(key, stored);
            return undefined;
        }
        if (stored.kind !== "negative") {
            return undefined;
        }
        this.entries.delete(key);
        this.entries.set(key, stored);
        return { reason: stored.negative.reason };
    }

    set(key: string, entry: AuthCacheEntry): void {
        const existing = this.entries.get(key);
        if (existing) {
            this.removeKey(key, existing);
        }
        const userId = String(entry.record?.id ?? "");
        const stored: StoredValue = {
            kind: "positive",
            expiresAt: this.now() + this.ttlMs,
            userId,
            entry: cloneEntry(entry),
        };
        this.entries.set(key, stored);
        if (userId) {
            let keys = this.userKeys.get(userId);
            if (!keys) {
                keys = new Set();
                this.userKeys.set(userId, keys);
            }
            keys.add(key);
        }
        this.evictIfNeeded();
    }

    /** Stores a lazily fetched search token on a live entry, keeping its expiry. */
    setMeilisearchToken(key: string, token: string): void {
        const stored = this.entries.get(key);
        if (stored?.kind === "positive" && this.now() < stored.expiresAt) {
            stored.entry.meilisearchToken = token;
        }
    }

    setNegative(key: string, reason = "unauthorized"): void {
        const existing = this.entries.get(key);
        if (existing) {
            this.removeKey(key, existing);
        }
        this.entries.set(key, {
            kind: "negative",
            expiresAt: this.now() + this.negativeTtlMs,
            negative: { reason },
        });
        this.evictIfNeeded();
    }

    invalidateKey(key: string): void {
        const existing = this.entries.get(key);
        if (existing) {
            this.removeKey(key, existing);
        }
    }

    invalidateUser(userId: string): void {
        if (!userId) {
            return;
        }
        const keys = this.userKeys.get(userId);
        if (!keys) {
            return;
        }
        this.userKeys.delete(userId);
        for (const key of keys) {
            this.entries.delete(key);
        }
    }

    clear(): void {
        this.entries.clear();
        this.userKeys.clear();
    }

    get size(): number {
        return this.entries.size;
    }

    private removeKey(key: string, stored: StoredValue): void {
        this.entries.delete(key);
        if (stored.kind === "positive" && stored.userId) {
            const keys = this.userKeys.get(stored.userId);
            if (keys) {
                keys.delete(key);
                if (keys.size === 0) {
                    this.userKeys.delete(stored.userId);
                }
            }
        }
    }

    private evictIfNeeded(): void {
        while (this.entries.size > this.maxEntries) {
            const oldestKey = this.entries.keys().next().value;
            if (oldestKey === undefined) {
                break;
            }
            const oldestVal = this.entries.get(oldestKey);
            if (oldestVal) {
                this.removeKey(oldestKey, oldestVal);
            } else {
                this.entries.delete(oldestKey);
            }
        }
    }
}

export const authCache = new AuthCache();

interface ExtendedLocals {
    deviceSessionId?: string;
    missingConsents?: string[];
}

export function setAuthLocalsMetadata(
    locals: unknown,
    meta: { deviceSessionId?: string; missingConsents?: string[] },
): void {
    if (!locals || typeof locals !== "object") {
        return;
    }
    const target = locals as ExtendedLocals;
    if (meta.deviceSessionId !== undefined) {
        target.deviceSessionId = meta.deviceSessionId;
    }
    if (meta.missingConsents !== undefined) {
        target.missingConsents = [...meta.missingConsents];
    }
}

export function getDeviceSessionId(locals: unknown): string | undefined {
    if (!locals || typeof locals !== "object") {
        return undefined;
    }
    const val = (locals as ExtendedLocals).deviceSessionId;
    return typeof val === "string" && val.trim().length > 0 ? val.trim() : undefined;
}

const DEVICE_PROXY_TIMEOUT_MS = 30_000;

export async function proxyDeviceAccountRequest(
    event: RequestEvent,
    backendPath: string,
    method: "GET" | "POST" | "DELETE",
    opts?: { invalidateOnSuccess?: boolean },
): Promise<Response> {
    const authHeader = resolveAuthHeader(event);
    if (!authHeader) {
        return errorJson(401, "unauthorized", "Unauthorized");
    }

    const headers: Record<string, string> = {
        Authorization: authHeader,
        Accept: "application/json",
    };

    const address = clientAddress(event);
    if (address) {
        headers["X-Real-IP"] = address;
    }

    const deviceSessionId = getDeviceSessionId(event.locals);
    if (deviceSessionId) {
        headers["X-Device-Session-Id"] = deviceSessionId;
    }

    let body: string | undefined;
    if (method === "POST") {
        const raw = await event.request.text();
        if (raw.length > 0) {
            try {
                JSON.parse(raw);
            } catch {
                return errorJson(400, "bad_request", "invalid_json");
            }
            body = raw;
            headers["Content-Type"] = "application/json";
        }
    }

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), DEVICE_PROXY_TIMEOUT_MS);
    let backendRes: Response;
    try {
        backendRes = await settleOnAbort(
            event.fetch(`${backendBaseUrl(event)}${backendPath}`, {
                method,
                headers,
                body,
                signal: controller.signal,
            }),
            controller.signal,
        );
    } catch {
        if (controller.signal.aborted) {
            return errorJson(504, "backend_timeout", "backend_timeout");
        }
        return errorJson(503, "backend_unavailable", "backend_unavailable");
    } finally {
        clearTimeout(timeout);
    }

    if (opts?.invalidateOnSuccess && backendRes.ok) {
        const userId =
            event.locals?.user?.id ?? event.locals?.pb?.authStore?.record?.id;
        if (typeof userId === "string" && userId.length > 0) {
            authCache.invalidateUser(userId);
        }
    }

    return toProxiedJsonResponse(backendRes);
}

