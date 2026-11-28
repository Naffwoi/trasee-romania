import { get, writable } from "svelte/store";

export type ModerationTargetType = "trail" | "summit_log" | "list" | "comment";

export const MODERATION_REASONS = [
    "inappropriate",
    "dangerous_info",
    "privacy",
    "spam",
    "harassment",
] as const;

export type ModerationReason = (typeof MODERATION_REASONS)[number];

export interface ReportResult {
    ok: boolean;
    rateLimited: boolean;
    status: number;
}

export const blockedActorIds = writable<Set<string>>(new Set());
export const hiddenTargets = writable<Set<string>>(new Set());

export function moderationTargetKey(targetType: ModerationTargetType, targetId: string): string {
    return `${targetType}:${targetId}`;
}

export function resetModerationState(): void {
    blockedActorIds.set(new Set());
    hiddenTargets.set(new Set());
}

export async function loadBlockedAuthors(
    fetchImpl: typeof fetch = fetch,
): Promise<string[]> {
    try {
        const res = await fetchImpl("/api/v1/moderation/blocks", { method: "GET" });
        if (!res.ok) return [];
        const data = (await res.json()) as { blocked_actor_ids?: unknown };
        const ids = Array.isArray(data?.blocked_actor_ids)
            ? data.blocked_actor_ids.filter((id): id is string => typeof id === "string" && id.trim().length > 0)
            : [];
        blockedActorIds.update((prev) => new Set([...prev, ...ids]));
        return ids;
    } catch {
        return [];
    }
}

export async function reportContent(
    input: {
        targetType: ModerationTargetType;
        targetId: string;
        reason: ModerationReason;
        note?: string;
    },
    fetchImpl: typeof fetch = fetch,
): Promise<ReportResult> {
    const targetId = input.targetId.trim();
    if (!targetId) {
        return { ok: false, rateLimited: false, status: 400 };
    }

    const body: Record<string, string> = {
        target_type: input.targetType,
        target_id: targetId,
        reason: input.reason,
    };
    const trimmedNote = input.note?.trim();
    if (trimmedNote) {
        body.note = trimmedNote;
    }

    try {
        const res = await fetchImpl("/api/v1/moderation/reports", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(body),
        });
        if (res.ok) {
            hiddenTargets.update((prev) => {
                const next = new Set(prev);
                next.add(moderationTargetKey(input.targetType, targetId));
                return next;
            });
            return { ok: true, rateLimited: false, status: res.status };
        }
        return {
            ok: false,
            rateLimited: res.status === 429,
            status: res.status,
        };
    } catch {
        return { ok: false, rateLimited: false, status: 0 };
    }
}

export async function blockAuthor(
    actorId: string,
    fetchImpl: typeof fetch = fetch,
): Promise<boolean> {
    const trimmed = actorId.trim();
    if (!trimmed) return false;

    const alreadyBlocked = get(blockedActorIds).has(trimmed);
    if (!alreadyBlocked) {
        blockedActorIds.update((prev) => {
            const next = new Set(prev);
            next.add(trimmed);
            return next;
        });
    }

    try {
        const res = await fetchImpl("/api/v1/moderation/blocks", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ blocked: trimmed }),
        });
        if (res.ok) {
            return true;
        }
    } catch {
        // Fall through to rollback.
    }

    if (!alreadyBlocked) {
        blockedActorIds.update((prev) => {
            const next = new Set(prev);
            next.delete(trimmed);
            return next;
        });
    }
    return false;
}

export async function unblockAuthor(
    actorId: string,
    fetchImpl: typeof fetch = fetch,
): Promise<boolean> {
    const trimmed = actorId.trim();
    if (!trimmed) return false;

    const hadBefore = get(blockedActorIds).has(trimmed);
    if (hadBefore) {
        blockedActorIds.update((prev) => {
            const next = new Set(prev);
            next.delete(trimmed);
            return next;
        });
    }

    try {
        const res = await fetchImpl(
            `/api/v1/moderation/blocks/${encodeURIComponent(trimmed)}`,
            { method: "DELETE" },
        );
        if (res.ok) {
            return true;
        }
    } catch {
        // Fall through to rollback.
    }

    if (hadBefore) {
        blockedActorIds.update((prev) => {
            const next = new Set(prev);
            next.add(trimmed);
            return next;
        });
    }
    return false;
}
