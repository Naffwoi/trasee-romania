import rawMassifs from "#lib/data/ro_massifs_v1.json" with { type: "json" };
import { haversineMeters } from "#lib/navigation/geo_math.ts";
import { cleanMassifLabel } from "#lib/util/photo_credit_util.ts";
import { decodePolyline } from "#lib/util/polyline_util.ts";

export const K_MAX_MASSIF_ANCHOR_DISTANCE_M = 15_000;

export interface MassifAnchor {
	peak: string;
	lat: number;
	lon: number;
	ele?: number;
}

export interface Massif {
	id: string;
	name: string;
	anchors: MassifAnchor[];
}

export interface TrailMassifInput {
	name?: string | null;
	location?: string | null;
	lat?: number | null;
	lon?: number | null;
	_geo?: { lat?: number | null; lng?: number | null; lon?: number | null } | null;
	polyline?: string | null;
	hover_polyline?: string | null;
	min_lat?: number | null;
	max_lat?: number | null;
	min_lon?: number | null;
	max_lon?: number | null;
	max_ele?: number | null;
	expand?: {
		gpx?: {
			trk?: Array<{
				trkseg?: Array<{
					trkpt?: Array<{
						$?: { lat?: number; lon?: number };
						lat?: number;
						lon?: number;
					}>;
				}>;
			}>;
		} | null;
	} | null;
}

export const RO_MASSIFS: readonly Massif[] = (rawMassifs as { massifs: Massif[] }).massifs;

const KNOWN_MASSIF_NAMES_LOWER = new Set(
	RO_MASSIFS.map((m) => m.name.trim().toLowerCase()),
);

const KNOWN_PEAK_LABELS_LOWER = new Set(
	RO_MASSIFS.flatMap((m) =>
		m.anchors.flatMap((a) => {
			const full = a.peak.trim().toLowerCase();
			const stripped = full
				.replace(/^(?:v[âa]rful|vf\.?)\s+/i, "")
				.replace(/\s*\([^)]*\)\s*$/g, "")
				.trim();
			return stripped && stripped !== full ? [full, stripped] : [full];
		}),
	),
);

const KNOWN_SHELTER_LABELS_LOWER = new Set([
	"babele",
	"sfinxul",
	"piatra arsă",
	"piatra arsa",
]);

const PEAK_PREFIX_RE = /^(?:vf\.?|v[âa]rful|culmea|creasta|piscul|muntele)\s+\S/i;
const PLACE_AT_PREFIX_RE =
	/^(?:cabana|cab\.?|refugiul?|șaua|saua|curmătura|curmatura|lacul|tăul|taul|cascada|cheile|pasul|poiana|peștera|pestera|stâna|stana)\s+\S/i;

function isValidCoord(lat: unknown, lon: unknown): boolean {
	return (
		typeof lat === "number" &&
		typeof lon === "number" &&
		Number.isFinite(lat) &&
		Number.isFinite(lon) &&
		lat >= -90 &&
		lat <= 90 &&
		lon >= -180 &&
		lon <= 180 &&
		!(lat === 0 && lon === 0)
	);
}

function toValidCoord(lat: unknown, lon: unknown): { lat: number; lon: number } | null {
	if (!isValidCoord(lat, lon)) return null;
	return { lat: lat as number, lon: lon as number };
}

/**
 * Picks the Romanian mountain massif whose nearest anchor lies within `maxDistanceM`
 * (default 15 000 m) of `(lat, lon)`, or `null` when outside every massif radius.
 */
export function massifFor(
	lat: number,
	lon: number,
	maxDistanceM: number = K_MAX_MASSIF_ANCHOR_DISTANCE_M,
): Massif | null {
	if (!isValidCoord(lat, lon) || !Number.isFinite(maxDistanceM) || maxDistanceM < 0) {
		return null;
	}

	let nearest: Massif | null = null;
	let bestDistanceM = maxDistanceM;
	let found = false;

	for (const massif of RO_MASSIFS) {
		for (const anchor of massif.anchors) {
			const distM = haversineMeters(lat, lon, anchor.lat, anchor.lon);
			if (!Number.isFinite(distM) || distM > maxDistanceM) continue;
			if (!found || distM < bestDistanceM) {
				bestDistanceM = distM;
				nearest = massif;
				found = true;
			}
		}
	}

	return nearest;
}

function decodePolylineLatLon(encoded: string | null | undefined): Array<{ lat: number; lon: number }> {
	if (typeof encoded !== "string" || !encoded.trim()) return [];
	try {
		return decodePolyline(encoded, 5)
			.map(([lon, lat]) => ({ lat, lon }))
			.filter((pt) => isValidCoord(pt.lat, pt.lon));
	} catch {
		return [];
	}
}

function extractGpxLatLon(trail: TrailMassifInput | null | undefined): Array<{ lat: number; lon: number }> {
	const tracks = trail?.expand?.gpx?.trk;
	if (!Array.isArray(tracks)) return [];
	const points: Array<{ lat: number; lon: number }> = [];
	for (const trk of tracks) {
		for (const seg of trk?.trkseg ?? []) {
			for (const pt of seg?.trkpt ?? []) {
				const valid = toValidCoord(pt?.$?.lat ?? pt?.lat, pt?.$?.lon ?? pt?.lon);
				if (valid) {
					points.push(valid);
				}
			}
		}
	}
	return points;
}

/**
 * Resolves a trail's mountain massif name by checking:
 * 1. Trail midpoint (polyline middle point, bounding-box midpoint, or GPX midpoint)
 * 2. Trail start point (`lat`/`lon`, `_geo`, first polyline point, or first GPX point)
 * 3. Fallback to `cleanMassifLabel(trail.location)`
 */
export function resolveTrailMassifName(trail: TrailMassifInput | null | undefined): string {
	if (!trail) return "";

	const polylinePts = decodePolylineLatLon(trail.polyline);
	const activePolylinePts =
		polylinePts.length > 0 ? polylinePts : decodePolylineLatLon(trail.hover_polyline);
	const gpxPts = activePolylinePts.length === 0 ? extractGpxLatLon(trail) : [];

	// 1. Midpoint candidates
	if (activePolylinePts.length > 0) {
		const mid = activePolylinePts[Math.floor(activePolylinePts.length / 2)];
		const massif = massifFor(mid.lat, mid.lon);
		if (massif) return massif.name;
	}

	if (
		typeof trail.min_lat === "number" &&
		typeof trail.max_lat === "number" &&
		typeof trail.min_lon === "number" &&
		typeof trail.max_lon === "number"
	) {
		const midLat = (trail.min_lat + trail.max_lat) / 2;
		const midLon = (trail.min_lon + trail.max_lon) / 2;
		if (isValidCoord(midLat, midLon)) {
			const massif = massifFor(midLat, midLon);
			if (massif) return massif.name;
		}
	}

	if (gpxPts.length > 0) {
		const mid = gpxPts[Math.floor(gpxPts.length / 2)];
		const massif = massifFor(mid.lat, mid.lon);
		if (massif) return massif.name;
	}

	// 2. Start point candidates
	const startCandidates: Array<{ lat: unknown; lon: unknown }> = [
		{ lat: trail.lat, lon: trail.lon },
		{ lat: trail._geo?.lat, lon: trail._geo?.lng ?? trail._geo?.lon },
	];
	if (activePolylinePts.length > 0) {
		startCandidates.push(activePolylinePts[0]);
	}
	if (gpxPts.length > 0) {
		startCandidates.push(gpxPts[0]);
	}

	for (const candidate of startCandidates) {
		const valid = toValidCoord(candidate.lat, candidate.lon);
		if (valid) {
			const massif = massifFor(valid.lat, valid.lon);
			if (massif) return massif.name;
		}
	}

	// 3. Fallback to cleaned location
	return cleanMassifLabel(trail.location);
}

function classifyWeatherPoint(segment: string): { prep: "pe" | "la"; label: string } | null {
	const cleaned = segment.replace(/\s*\([^)]*\)\s*$/g, "").trim();
	if (!cleaned) return null;

	if (PEAK_PREFIX_RE.test(cleaned)) {
		return { prep: "pe", label: cleaned };
	}
	if (PLACE_AT_PREFIX_RE.test(cleaned)) {
		return { prep: "la", label: cleaned };
	}

	const lower = cleaned.toLowerCase();
	if (KNOWN_PEAK_LABELS_LOWER.has(lower)) {
		return { prep: "pe", label: cleaned };
	}
	if (KNOWN_SHELTER_LABELS_LOWER.has(lower)) {
		return { prep: "la", label: cleaned };
	}

	return null;
}

/**
 * Formats a location-accurate weather heading for high-mountain trails by inspecting
 * the trail destination (e.g. `"Cabana Omu"` -> `"Vremea la Cabana Omu"`,
 * `"Vf. Omu"` -> `"Vremea pe Vf. Omu"`), falling back to the resolved massif name
 * (`"Vremea în Bucegi"`) and never emitting a valley town at high mountain elevation.
 */
export function resolveWeatherPointLabel(
	trail: TrailMassifInput | null | undefined,
	massifLabel?: string | null,
	locale: "ro" | "en" = "ro",
): string {
	const isEn = locale === "en";
	const rawName = typeof trail?.name === "string" ? trail.name.trim() : "";

	if (rawName) {
		const segments = rawName
			.split(/\s+[–—-]\s+|[–—]/)
			.map((s) => s.trim())
			.filter(Boolean);

		// Prefer the destination (last segment), then fall back to earlier segments
		// when the route name puts the town last (e.g. "Cabana Omu – Bușteni").
		const orderedSegments =
			segments.length > 1
				? [segments[segments.length - 1], ...segments.slice(0, -1)]
				: segments;

		for (const seg of orderedSegments) {
			const matched = classifyWeatherPoint(seg);
			if (matched) {
				if (isEn) {
					return matched.prep === "pe"
						? `Weather on ${matched.label}`
						: `Weather at ${matched.label}`;
				}
				return matched.prep === "pe"
					? `Vremea pe ${matched.label}`
					: `Vremea la ${matched.label}`;
			}
		}
	}

	const resolvedMassif = cleanMassifLabel(massifLabel ?? resolveTrailMassifName(trail));
	const isKnownMassif = KNOWN_MASSIF_NAMES_LOWER.has(resolvedMassif.toLowerCase());
	const isHighMountain = (trail?.max_ele ?? 0) >= 1400;

	if (resolvedMassif && (isKnownMassif || !isHighMountain)) {
		return isEn ? `Weather in ${resolvedMassif}` : `Vremea în ${resolvedMassif}`;
	}

	return isEn ? "Mountain weather" : "Vremea pe traseu";
}
