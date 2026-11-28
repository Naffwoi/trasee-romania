import { goto } from "$app/navigation";
import type { Trail } from "#lib/models/trail.ts";
import { TrailLike } from "#lib/models/trail_like.ts";
import { trail_like_create, trail_like_delete } from "#lib/stores/trail_like_store.ts";
import { show_toast } from "#lib/stores/toast_store.svelte.ts";
import { getFileURL, isVideoURL } from "#lib/util/file_util.ts";
import { formatDistance, formatElevation, formatTimeHHMM, trailDisplayDuration } from "#lib/util/format_util.ts";
import { resolveTrailMassifName } from "#lib/util/massif_util.ts";
import { isPlaceholderPhotoName } from "#lib/util/photo_util.ts";

export function trailThumbnailInfo(trail: Trail): { url: string | null; isVideo: boolean } {
    const rawThumbName = trail.photos?.length
        ? (trail.photos.at(trail.thumbnail ?? 0) ?? trail.photos[0])
        : null;
    const hasRealPhoto = Boolean(rawThumbName && !isPlaceholderPhotoName(rawThumbName));
    if (!hasRealPhoto || !rawThumbName) return { url: null, isVideo: false };
    const url = getFileURL(trail, rawThumbName, "600x0");
    return { url, isVideo: isVideoURL(url) };
}

export function trailDetailHref(trail: Trail): string {
    const author = trail.author || trail.expand?.author?.preferred_username || "romania";
    return `/map/trail/@${author}${trail.domain ? `@${trail.domain}` : ""}/${trail.id}`;
}

export function trailDifficultyBadge(
    difficulty: Trail["difficulty"] | undefined,
    t: (key: string) => string,
): { label: string; classes: string } | null {
    if (!difficulty) return null;
    if (difficulty === "difficult") {
        return { label: t("difficult"), classes: "bg-danger-bg text-danger-text" };
    }
    if (difficulty === "moderate") {
        return { label: t("moderate"), classes: "bg-[#FDF3E3] text-[#8A5A12]" };
    }
    return { label: t("easy"), classes: "bg-mint text-forest" };
}

export function trailSubtitleLine(
    trail: Trail,
    t: (key: string, opts?: { values?: Record<string, string | number> }) => string,
    preferStationNote = false,
): string {
    const massif = resolveTrailMassifName(trail);
    const parts: string[] = [];
    if (trail.like_count > 0) {
        parts.push(`♥ ${trail.like_count}`);
    }
    if (massif) {
        parts.push(massif);
    }
    if (trail.train_accessible && trail.rail_station_name) {
        parts.push(
            preferStationNote
                ? t("map-start-from-station")
                : t("map-start-from-place", { values: { place: trail.rail_station_name } }),
        );
    } else if (trail.train_accessible && preferStationNote) {
        parts.push(t("map-start-from-station"));
    }
    return parts.join(" · ");
}

export function formatTrailMetricsRow(trail: Trail): string {
    const distance = formatDistance(trail.distance);
    const gain = formatElevation(trail.elevation_gain);
    const duration = formatTimeHHMM(trailDisplayDuration(trail));
    return `${distance}  ·  ↑${gain}  ·  ${duration}`;
}

/**
 * Ranks trails for the "Cele mai bune" sort: trails with a real non-placeholder
 * photo always rank ahead of photo-less trails; within each tier, higher
 * like_count comes first, then trails with non-empty description and distance > 0,
 * preserving the original server order on ties.
 */
export function rankBestTrails(trails: readonly Trail[]): Trail[] {
    return trails
        .map((trail, index) => ({
            trail,
            index,
            hasPhoto: trailThumbnailInfo(trail).url !== null ? 1 : 0,
            likes: Number.isFinite(trail.like_count) ? trail.like_count : 0,
            hasDetails:
                Boolean(trail.description?.trim()) && (trail.distance ?? 0) > 0
                    ? 1
                    : 0,
        }))
        .sort((a, b) => {
            if (b.hasPhoto !== a.hasPhoto) return b.hasPhoto - a.hasPhoto;
            if (b.likes !== a.likes) return b.likes - a.likes;
            if (b.hasDetails !== a.hasDetails) return b.hasDetails - a.hasDetails;
            return a.index - b.index;
        })
        .map((entry) => entry.trail);
}

export async function toggleTrailSave(params: {
    trail: Trail;
    userActor: string | undefined;
    currentPathWithSearch: string;
    existingLike: TrailLike | undefined;
    t: (key: string) => string;
}): Promise<TrailLike | undefined | null> {
    const { trail, userActor, currentPathWithSearch, existingLike, t } = params;
    if (!userActor || !trail.id) {
        await goto(`/login?r=${encodeURIComponent(currentPathWithSearch)}`);
        return null;
    }
    try {
        if (existingLike) {
            await trail_like_delete(existingLike);
            return undefined;
        }
        return await trail_like_create(new TrailLike(userActor, trail.id));
    } catch {
        show_toast({
            icon: "close",
            text: t("error-liking-trail"),
            type: "error",
        });
        return existingLike;
    }
}
