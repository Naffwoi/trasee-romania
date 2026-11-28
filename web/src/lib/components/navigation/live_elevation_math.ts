import type { GroupMemberDto, TrailReportDto } from "#lib/live/live_client.ts";
import type { NavTrackPoint } from "#lib/navigation/index.ts";

export interface ChartReportPin {
	id: string;
	x: number;
	y: number;
	emoji: string;
	label: string;
	color: string;
}

export interface ChartGroupPin {
	memberId: string;
	x: number;
	y: number;
	initials: string;
	label: string;
	color: string;
}

export interface ChartOverlayState {
	markerOverlay: { x: number; y: number; visible: boolean };
	reportPinsOverlay: ChartReportPin[];
	groupPinsOverlay: ChartGroupPin[];
	rescueTargetOverlay: { x: number; y: number; visible: boolean };
}

export function formatDuration(seconds?: number | null): string {
	if (seconds == null || !Number.isFinite(seconds) || seconds < 0) {
		return "-";
	}
	const totalMinutes = Math.round(seconds / 60);
	if (totalMinutes < 1) {
		return "< 1 min";
	}
	if (totalMinutes < 60) {
		return `${totalMinutes} min`;
	}
	const h = Math.floor(totalMinutes / 60);
	const m = totalMinutes % 60;
	return m === 0 ? `${h} h` : `${h} h ${m.toString().padStart(2, "0")} min`;
}

export function colorForGrade(_gradePct: number): string {
	return "#1F5A4E";
}

export function interpolateElevationAt(pts: NavTrackPoint[], distM: number): number {
	if (pts.length === 0) return 0;
	if (distM <= pts[0].distanceM) return pts[0].ele;
	const last = pts[pts.length - 1];
	if (distM >= last.distanceM) return last.ele;
	for (let i = 1; i < pts.length; i++) {
		const a = pts[i - 1];
		const b = pts[i];
		if (b.distanceM >= distM) {
			const span = b.distanceM - a.distanceM;
			const t = span > 1e-6 ? (distM - a.distanceM) / span : 0;
			return a.ele + (b.ele - a.ele) * t;
		}
	}
	return last.ele;
}

export function sliceWindow(
	pts: NavTrackPoint[],
	startM: number,
	endM: number,
): Array<{ distM: number; ele: number; gradePct: number }> {
	if (pts.length === 0 || endM <= startM) return [];
	const out: Array<{ distM: number; ele: number; gradePct: number }> = [];
	for (let i = 1; i < pts.length; i++) {
		const a = pts[i - 1];
		const b = pts[i];
		if (b.distanceM < startM || a.distanceM > endM) continue;
		const segLen = b.distanceM - a.distanceM;
		const cStart = Math.max(startM, a.distanceM);
		const cEnd = Math.min(endM, b.distanceM);
		if (cEnd <= cStart && segLen > 1e-6) continue;
		const t0 = segLen > 1e-6 ? (cStart - a.distanceM) / segLen : 0;
		const t1 = segLen > 1e-6 ? (cEnd - a.distanceM) / segLen : 1;
		const e0 = a.ele + (b.ele - a.ele) * t0;
		const e1 = a.ele + (b.ele - a.ele) * t1;
		if (out.length === 0) {
			out.push({ distM: cStart, ele: e0, gradePct: b.gradePct });
		}
		out.push({ distM: cEnd, ele: e1, gradePct: b.gradePct });
	}
	return out;
}

export function createReportDistanceResolver() {
	let cachedReportPtsRef: NavTrackPoint[] | null = null;
	let cachedReportRev = false;
	const reportDistanceCache = new Map<string, number | null>();

	return (
		report: TrailReportDto,
		pts: NavTrackPoint[],
		isRev: boolean,
		totalDist: number,
	): number | null => {
		if (pts !== cachedReportPtsRef || isRev !== cachedReportRev) {
			cachedReportPtsRef = pts;
			cachedReportRev = isRev;
			reportDistanceCache.clear();
		}
		const cacheKey = `${report.id}:${report.lat.toFixed(5)},${report.lon.toFixed(5)}`;
		if (reportDistanceCache.has(cacheKey)) {
			return reportDistanceCache.get(cacheKey) ?? null;
		}

		let resolved: number | null = null;
		if (pts.length >= 2 && Number.isFinite(report.lat) && Number.isFinite(report.lon)) {
			let bestDistSq = Infinity;
			let bestIdx = -1;
			const cosLat = Math.cos((report.lat * Math.PI) / 180);
			for (let i = 0; i < pts.length; i++) {
				const dy = (pts[i].lat - report.lat) * 111132;
				const dx = (pts[i].lon - report.lon) * 111132 * cosLat;
				const d2 = dx * dx + dy * dy;
				if (d2 < bestDistSq) {
					bestDistSq = d2;
					bestIdx = i;
				}
			}
			if (bestIdx >= 0 && bestDistSq <= 300 * 300) {
				resolved = pts[bestIdx].distanceM;
			}
		}
		if (
			resolved === null &&
			Number.isFinite(report.alongTrackM) &&
			report.alongTrackM > 0 &&
			totalDist > 0
		) {
			const d = isRev ? totalDist - report.alongTrackM : report.alongTrackM;
			resolved = Math.max(0, Math.min(totalDist, d));
		}
		reportDistanceCache.set(cacheKey, resolved);
		return resolved;
	};
}

export function resolveGroupMemberDistanceAlong(
	member: GroupMemberDto,
	pts: NavTrackPoint[],
	isRev: boolean,
	totalDist: number,
): number | null {
	if (
		member.alongTrackM !== null &&
		member.alongTrackM !== undefined &&
		Number.isFinite(member.alongTrackM) &&
		member.alongTrackM >= 0 &&
		totalDist > 0
	) {
		const d = isRev ? totalDist - member.alongTrackM : member.alongTrackM;
		return Math.max(0, Math.min(totalDist, d));
	}
	if (
		pts.length >= 2 &&
		Number.isFinite(member.lat) &&
		Number.isFinite(member.lon) &&
		(member.lat !== 0 || member.lon !== 0)
	) {
		let bestDistSq = Infinity;
		let bestIdx = -1;
		const cosLat = Math.cos((member.lat * Math.PI) / 180);
		for (let i = 0; i < pts.length; i++) {
			const dy = (pts[i].lat - member.lat) * 111132;
			const dx = (pts[i].lon - member.lon) * 111132 * cosLat;
			const d2 = dx * dx + dy * dy;
			if (d2 < bestDistSq) {
				bestDistSq = d2;
				bestIdx = i;
			}
		}
		if (bestIdx >= 0 && bestDistSq <= 300 * 300) {
			return pts[bestIdx].distanceM;
		}
	}
	return null;
}

export function safeMemberColor(colorHex: string | undefined): string {
	const cleaned = (colorHex ?? "").trim();
	return /^#[0-9a-fA-F]{3,8}$/.test(cleaned) ? cleaned : "#142420";
}
