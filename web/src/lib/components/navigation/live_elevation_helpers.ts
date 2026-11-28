import type { SalvamontPoint } from "#lib/emergency/salvamont_resolver.ts";
import type { GroupMemberDto, TrailReportDto } from "#lib/live/live_client.ts";
import type {
	NavTrackPoint,
	OffTrailRerouteResult,
	TrailSolarForecast,
} from "#lib/navigation/index.ts";

export interface ProjectedSalvamontAnchor {
	id: string;
	distanceM: number;
	ele: number;
}

export interface SalvamontProjectionCache {
	getProjected(
		pts: readonly NavTrackPoint[],
		anchors: readonly SalvamontPoint[],
		maxDistanceM?: number,
	): readonly ProjectedSalvamontAnchor[];
	clear(): void;
}

export function projectSalvamontAnchorsToTrack(
	pts: readonly NavTrackPoint[],
	anchors: readonly SalvamontPoint[],
	maxDistanceM = 300,
): ProjectedSalvamontAnchor[] {
	if (pts.length < 2 || anchors.length === 0) return [];
	const maxDistSq = maxDistanceM * maxDistanceM;
	const projected: ProjectedSalvamontAnchor[] = [];
	for (const sp of anchors) {
		let bestDistSq = Infinity;
		let bestIdx = -1;
		const cosLat = Math.cos((sp.lat * Math.PI) / 180);
		for (let i = 0; i < pts.length; i++) {
			const dy = (pts[i].lat - sp.lat) * 111132;
			const dx = (pts[i].lon - sp.lon) * 111132 * cosLat;
			const d2 = dx * dx + dy * dy;
			if (d2 < bestDistSq) {
				bestDistSq = d2;
				bestIdx = i;
			}
		}
		if (bestIdx >= 0 && bestDistSq <= maxDistSq) {
			projected.push({
				id: sp.id,
				distanceM: pts[bestIdx].distanceM,
				ele: pts[bestIdx].ele,
			});
		}
	}
	return projected;
}

export function createSalvamontProjectionCache(): SalvamontProjectionCache {
	let lastPts: readonly NavTrackPoint[] | null = null;
	let lastAnchors: readonly SalvamontPoint[] | null = null;
	let lastMaxDistM = -1;
	let cached: ProjectedSalvamontAnchor[] = [];

	return {
		getProjected(pts, anchors, maxDistanceM = 300) {
			if (
				pts === lastPts &&
				anchors === lastAnchors &&
				maxDistanceM === lastMaxDistM
			) {
				return cached;
			}
			cached = projectSalvamontAnchorsToTrack(pts, anchors, maxDistanceM);
			lastPts = pts;
			lastAnchors = anchors;
			lastMaxDistM = maxDistanceM;
			return cached;
		},
		clear() {
			lastPts = null;
			lastAnchors = null;
			lastMaxDistM = -1;
			cached = [];
		},
	};
}

export interface ElevationRenderSnapshot {
	canvas: HTMLCanvasElement | null;
	points: readonly NavTrackPoint[];
	rescueActive: boolean;
	reroute: OffTrailRerouteResult | null;
	reports: readonly TrailReportDto[];
	groupMembers: readonly GroupMemberDto[];
	solarForecast: TrailSolarForecast | null;
	reversed: boolean;
	zoom: "2km" | "full";
	width: number;
	height: number;
	dpr: number;
	isDark: boolean;
	expanded: boolean;
	alongM: number;
	curEle: number;
	distSpan: number;
	plotW: number;
}

export function shouldSkipElevationRedraw(
	prev: ElevationRenderSnapshot | null,
	next: ElevationRenderSnapshot,
): boolean {
	if (!prev) return false;
	if (
		prev.canvas !== next.canvas ||
		prev.points !== next.points ||
		prev.rescueActive !== next.rescueActive ||
		prev.reroute !== next.reroute ||
		prev.reports !== next.reports ||
		prev.groupMembers !== next.groupMembers ||
		prev.solarForecast !== next.solarForecast ||
		prev.reversed !== next.reversed ||
		prev.zoom !== next.zoom ||
		prev.width !== next.width ||
		prev.height !== next.height ||
		prev.dpr !== next.dpr ||
		prev.isDark !== next.isDark ||
		prev.expanded !== next.expanded
	) {
		return false;
	}

	const metersPerPx = next.plotW > 0 ? next.distSpan / next.plotW : 1;
	const alongThresholdM = Math.max(0.5, metersPerPx * 0.5);
	if (Math.abs(next.alongM - prev.alongM) >= alongThresholdM) {
		return false;
	}

	const eleThresholdM = next.reroute !== null ? 0.5 : 1;
	if (Math.abs(next.curEle - prev.curEle) >= eleThresholdM) {
		return false;
	}

	return true;
}
