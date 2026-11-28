export const WATCH_POLL_INTERVAL_MS = 30_000;
const STALE_THRESHOLD_MIN = 5;
const HEX_COLOR_RE = /^#[0-9a-fA-F]{3,8}$/;
const DEFAULT_MEMBER_COLOR = "#142420";
const DEFAULT_MEMBER_NAME = "Drumeț";

export interface WatchMemberDto {
	displayName: string;
	colorHex: string;
	lat: number;
	lon: number;
	updatedAt: string;
	inNavigation: boolean;
	offTrail: boolean;
	stationary: boolean;
}

export interface WatchPayloadDto {
	trailId?: string;
	trailName?: string;
	expiresAt: string;
	etaAt?: string;
	extendedMinutes?: number;
	statusBanner?: string;
	members: WatchMemberDto[];
}

export type WatchFetchResult =
	| { ok: true; data: WatchPayloadDto }
	| { ok: false; status: number; kind: "not_found" | "rate_limited" | "error" };

export function buildWatchApiUrl(token: string): string {
	return `/api/v1/live/watch/${encodeURIComponent(token.trim())}`;
}

export function parseWatchPayload(raw: unknown): WatchPayloadDto | null {
	if (!raw || typeof raw !== "object") return null;
	const obj = raw as Record<string, unknown>;
	if (!Array.isArray(obj.members)) return null;

	const members: WatchMemberDto[] = [];
	for (const entry of obj.members) {
		if (!entry || typeof entry !== "object") continue;
		const item = entry as Record<string, unknown>;
		const lat = Number(item.lat);
		const lon = Number(item.lon);
		if (!Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180) {
			continue;
		}
		// (0,0) is the "no fix yet" placeholder of members who never sent a position.
		if (lat === 0 && lon === 0) continue;
		const rawName = typeof item.displayName === "string" ? item.displayName.trim() : "";
		const rawColor = typeof item.colorHex === "string" ? item.colorHex.trim() : "";
		members.push({
			displayName: rawName || DEFAULT_MEMBER_NAME,
			colorHex: HEX_COLOR_RE.test(rawColor) ? rawColor : DEFAULT_MEMBER_COLOR,
			lat,
			lon,
			updatedAt: typeof item.updatedAt === "string" ? item.updatedAt : "",
			inNavigation: Boolean(item.inNavigation),
			offTrail: Boolean(item.offTrail),
			stationary: Boolean(item.stationary),
		});
	}

	const result: WatchPayloadDto = {
		expiresAt: typeof obj.expiresAt === "string" ? obj.expiresAt : "",
		members,
	};
	if (typeof obj.trailId === "string" && obj.trailId.trim()) {
		result.trailId = obj.trailId.trim();
	}
	if (typeof obj.trailName === "string" && obj.trailName.trim()) {
		result.trailName = obj.trailName.trim();
	}
	const rawEta = obj.eta_at ?? obj.etaAt;
	if (typeof rawEta === "string" && rawEta.trim()) {
		result.etaAt = rawEta.trim();
	}
	const rawExtended = obj.extendedMinutes ?? obj.extended_minutes;
	if (typeof rawExtended === "number" && Number.isFinite(rawExtended) && rawExtended > 0) {
		result.extendedMinutes = Math.round(rawExtended);
	}
	const rawBanner = obj.statusBanner ?? obj.status_banner;
	if (typeof rawBanner === "string" && rawBanner.trim()) {
		result.statusBanner = rawBanner.trim();
	}
	return result;
}

export async function fetchWatchSnapshot(
	token: string,
	fetchImpl: typeof fetch = fetch,
	signal?: AbortSignal,
): Promise<WatchFetchResult> {
	const cleaned = token.trim();
	if (!cleaned) {
		return { ok: false, status: 404, kind: "not_found" };
	}
	try {
		const res = await fetchImpl(buildWatchApiUrl(cleaned), {
			method: "GET",
			cache: "no-store",
			credentials: "omit",
			headers: { Accept: "application/json" },
			signal,
		});
		if (res.status === 404) {
			return { ok: false, status: 404, kind: "not_found" };
		}
		if (res.status === 429) {
			return { ok: false, status: 429, kind: "rate_limited" };
		}
		if (!res.ok) {
			return { ok: false, status: res.status, kind: "error" };
		}
		const json = await res.json();
		const parsed = parseWatchPayload(json);
		if (!parsed) {
			return { ok: false, status: res.status, kind: "error" };
		}
		return { ok: true, data: parsed };
	} catch {
		return { ok: false, status: 0, kind: "error" };
	}
}

export function computeMembersBounds(
	members: readonly WatchMemberDto[],
): [[number, number], [number, number]] | null {
	let minLat = Number.POSITIVE_INFINITY;
	let maxLat = Number.NEGATIVE_INFINITY;
	let minLon = Number.POSITIVE_INFINITY;
	let maxLon = Number.NEGATIVE_INFINITY;
	let count = 0;

	for (const m of members) {
		if (!Number.isFinite(m.lat) || !Number.isFinite(m.lon)) continue;
		if (m.lat < minLat) minLat = m.lat;
		if (m.lat > maxLat) maxLat = m.lat;
		if (m.lon < minLon) minLon = m.lon;
		if (m.lon > maxLon) maxLon = m.lon;
		count++;
	}

	if (count === 0) return null;
	return [
		[minLon, minLat],
		[maxLon, maxLat],
	];
}

export function formatWatchUpdatedAge(
	updatedAtIso: string,
	nowMs: number = Date.now(),
): { minutes: number; isStale: boolean } {
	const parsedMs = Date.parse(updatedAtIso);
	if (!Number.isFinite(parsedMs)) {
		return { minutes: 0, isStale: true };
	}
	const diffMin = Math.max(0, Math.floor((nowMs - parsedMs) / 60_000));
	return {
		minutes: diffMin,
		isStale: diffMin >= STALE_THRESHOLD_MIN,
	};
}

export interface VisibilityAwarePollerOptions {
	intervalMs?: number;
	onTick: () => void | Promise<void>;
	getVisibilityState: () => DocumentVisibilityState;
	addVisibilityListener: (cb: () => void) => () => void;
}

export function createVisibilityAwarePoller(opts: VisibilityAwarePollerOptions): {
	start: () => void;
	stop: () => void;
} {
	const intervalMs = opts.intervalMs ?? WATCH_POLL_INTERVAL_MS;
	let timer: ReturnType<typeof setInterval> | null = null;
	let removeListener: (() => void) | null = null;
	let running = false;

	const clearTimer = () => {
		if (timer !== null) {
			clearInterval(timer);
			timer = null;
		}
	};

	const startTimerIfVisible = () => {
		clearTimer();
		if (!running) return;
		if (opts.getVisibilityState() !== "visible") return;
		void opts.onTick();
		timer = setInterval(() => {
			if (!running || opts.getVisibilityState() !== "visible") {
				clearTimer();
				return;
			}
			void opts.onTick();
		}, intervalMs);
	};

	const handleVisibilityChange = () => {
		if (!running) return;
		if (opts.getVisibilityState() === "visible") {
			startTimerIfVisible();
		} else {
			clearTimer();
		}
	};

	return {
		start() {
			if (running) return;
			running = true;
			removeListener = opts.addVisibilityListener(handleVisibilityChange);
			startTimerIfVisible();
		},
		stop() {
			running = false;
			clearTimer();
			if (removeListener) {
				removeListener();
				removeListener = null;
			}
		},
	};
}
