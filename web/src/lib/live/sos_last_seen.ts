import { _ } from "svelte-i18n";
import { get } from "svelte/store";

export interface SosLastSeenInfo {
	unit: "minutes" | "hours";
	n: number;
	/** True when the last sign of the hiker is older than one hour. */
	stale: boolean;
}

const HOUR_MS = 3_600_000;

/**
 * Describes how long ago the SOS owner last gave a live sign (RFC3339 `lastSeenAt`).
 * Alerts never expire, so rescuers rely on this to judge how fresh the position is.
 */
export function sosLastSeenInfo(
	lastSeenAt: string | null | undefined,
	nowMs: number = Date.now(),
): SosLastSeenInfo | null {
	if (!lastSeenAt) return null;
	const seenMs = Date.parse(lastSeenAt);
	if (!Number.isFinite(seenMs)) return null;
	const ageMs = Math.max(0, nowMs - seenMs);
	if (ageMs < HOUR_MS) {
		return { unit: "minutes", n: Math.floor(ageMs / 60_000), stale: false };
	}
	return { unit: "hours", n: Math.floor(ageMs / HOUR_MS), stale: ageMs > HOUR_MS };
}

/** Localised "No sign for {n} h" / "Last sign {n} min ago" text plus highlight flag. */
export function formatSosLastSeen(
	lastSeenAt: string | null | undefined,
	nowMs: number = Date.now(),
): { text: string; stale: boolean } | null {
	const info = sosLastSeenInfo(lastSeenAt, nowMs);
	if (!info) return null;
	const key = info.unit === "hours" ? "sos-no-sign-hours" : "sos-last-seen-minutes";
	const fallback =
		info.unit === "hours" ? `No sign for ${info.n} h` : `Last sign ${info.n} min ago`;
	try {
		const text = get(_)(key, { values: { n: info.n } });
		return { text: text && text !== key ? text : fallback, stale: info.stale };
	} catch {
		return { text: fallback, stale: info.stale };
	}
}
