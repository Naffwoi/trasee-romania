import { backendBaseUrl, resolveAuthHeader } from "#lib/server/backend_proxy.ts";
import type { RequestEvent } from "@sveltejs/kit";

type MeiliFilter = string | string[] | undefined;

const SAFE_MEILI_ID_RE = /^[A-Za-z0-9_-]{1,128}$/;

function meiliFilterParts(filter: unknown): string[] {
    if (!filter) {
        return [];
    }
    if (typeof filter === "string") {
        return filter.trim() ? [filter] : [];
    }
    if (Array.isArray(filter)) {
        return filter.flatMap((item) => meiliFilterParts(item));
    }
    return [];
}

function isIdOnlyDetailQuery(parts: string[]) {
    return parts.length > 0 && parts.every((part) => /\bid\s+IN\b/i.test(part));
}

function quotedSafeIds(raw: unknown): string[] {
    if (!Array.isArray(raw)) return [];
    const out: string[] = [];
    for (const item of raw) {
        if (typeof item === "string" && SAFE_MEILI_ID_RE.test(item)) {
            out.push(`'${item}'`);
        }
    }
    return out;
}

export async function withModerationMeiliFilter(
    event: RequestEvent,
    filter: MeiliFilter,
): Promise<MeiliFilter> {
    const parts = meiliFilterParts(filter);
    if (isIdOnlyDetailQuery(parts)) {
        return parts.length ? parts : undefined;
    }

    const base = backendBaseUrl(event);
    if (!base || typeof event.fetch !== "function") {
        return parts.length ? parts : undefined;
    }

    try {
        const headers: Record<string, string> = { Accept: "application/json" };
        const auth = resolveAuthHeader(event);
        if (auth) {
            headers["Authorization"] = auth;
        }
        const res = await event.fetch(`${base}/moderation/hidden`, {
            method: "GET",
            headers,
        });
        if (!res.ok) {
            return parts.length ? parts : undefined;
        }
        const payload = (await res.json()) as {
            blocked_actor_ids?: unknown;
            hidden_trail_ids?: unknown;
        };

        const blocked = quotedSafeIds(payload?.blocked_actor_ids);
        const hiddenTrails = quotedSafeIds(payload?.hidden_trail_ids);

        const extra: string[] = [];
        if (blocked.length > 0) {
            extra.push(`(author IS NULL OR author NOT IN [${blocked.join(", ")}])`);
        }
        if (hiddenTrails.length > 0) {
            extra.push(`id NOT IN [${hiddenTrails.join(", ")}]`);
        }

        const nextParts = [...parts, ...extra];
        return nextParts.length ? nextParts : undefined;
    } catch {
        return parts.length ? parts : undefined;
    }
}
