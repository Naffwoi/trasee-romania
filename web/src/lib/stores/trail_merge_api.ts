import type { MergeSettings } from "#lib/components/trail/trail_merge_modal.svelte";
import { ensureOk } from "#lib/util/api_util.ts";

export interface TrailMergeSuggestCandidate {
    trailId: string;
    score: number;
    reason: string;
    warnings: string[];
    selectable: boolean;
}

export interface TrailMergeSuggestResponse {
    targetTrailId: string;
    reason: string;
    warnings: string[];
    candidates: TrailMergeSuggestCandidate[];
}

export interface TrailMergeSuggestGroup {
    groupId: string;
    trailIds: string[];
    targetTrailId: string;
    reason: string;
    score: number;
    indirect: boolean;
}

export interface TrailMergeSuggestGroupsResponse {
    groups: TrailMergeSuggestGroup[];
}

export async function trail_merge_suggest_manual(trailIds: string[]) {
    const response = await ensureOk(await fetch("/api/v1/trail-merge/suggest", {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            mode: "manual-selection",
            trailIds,
        }),
    }));

    return await response.json() as TrailMergeSuggestResponse;
}

export async function trail_merge_suggest_auto(sourceTrailId: string) {
    const response = await ensureOk(await fetch("/api/v1/trail-merge/suggest", {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            mode: "auto-discovery",
            sourceTrailId,
        }),
    }));

    return await response.json() as TrailMergeSuggestResponse;
}

export async function trail_merge_suggest_groups() {
    const response = await ensureOk(await fetch("/api/v1/trail-merge/suggest", {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            mode: "maintenance-groups",
        }),
    }));

    return await response.json() as TrailMergeSuggestGroupsResponse;
}

export async function trail_merge(sourceTrailId: string, targetTrailId: string, settings: MergeSettings) {
    const response = await ensureOk(await fetch("/api/v1/trail-merge", {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            sourceTrailId,
            targetTrailId,
            settings,
        }),
    }));

    return await response.json();
}
