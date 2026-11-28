import type { GsmSignalRecommendation } from "#lib/emergency/gsm_viewshed.ts";
import type { SalvamontPoint } from "#lib/emergency/salvamont_resolver.ts";
import type {
	GroupSessionDto,
	ReportVoteType,
	SosAlertDto,
	TrailReportDto,
} from "#lib/live/live_client.ts";
import GPX from "#lib/models/gpx/gpx.ts";
import type { Trail } from "#lib/models/trail.ts";
import {
	extractRawTrackPoints,
	haversineMeters,
	parseGpxXmlFastToPackedTrack,
	unpackTrackPoints,
	type DirectRescueRouteResult,
	type EtaSnapshot,
	type GpsSignalState,
	type HorizonPanorama,
	type NavManeuver,
	type NavMatchResult,
	type NavTrackPoint,
	type OffTrailMode,
	type OffTrailPoint,
	type OffTrailRerouteResult,
	type OfflinePeakFinder,
} from "#lib/navigation/index.ts";
import { isReportVisibleOnMap, type GroupMemberDto } from "#lib/live/live_client.ts";
import type { DemTileGrid } from "#lib/navigation/dem_tile_grid.ts";
import type { NavMapController } from "#lib/navigation/nav_map_controller.ts";
import type { CompassSensor } from "#lib/vendor/maplibre-user-location/compass-sensor.ts";
import { decodePolyline } from "#lib/util/polyline_util.ts";
import type { FeatureCollection } from "geojson";

export interface NavFixInput {
	lat: number;
	lon: number;
	accuracy?: number | null;
	ele?: number | null;
	altitude?: number | null;
	heading?: number | null;
	speed?: number | null;
	timestampMs?: number;
}

export interface PersistedNavSession {
	active_nav_trail_id: string;
	reversed: boolean;
	paused: boolean;
	offTrailMode?: OffTrailMode;
}

export interface NavPageState {
	activePoints: NavTrackPoint[];
	reversed: boolean;
	paused: boolean;
	offTrailMode: OffTrailMode;
	reroute: OffTrailRerouteResult | null;
	matchResult: NavMatchResult | null;
	alongTrackMeters: number;
	etaSnapshot: EtaSnapshot | null;
	maneuvers: NavManeuver[];
	deviceHeading: number | null;
	compassAccuracy: number | null;
	userEle: number | null;
	hasFix: boolean;
	justRejoined: boolean;
	isFollowing: boolean;
	is3D: boolean;
	sheetExpanded: boolean;
	signalState: GpsSignalState;
	effectiveAccuracyM: number | null;
	isFarPreview: boolean;
	farFromTrailDistanceM: number | null;
	accessRouteActive: boolean;
	accessRoutePoints: OffTrailPoint[] | null;
	activeHikersCount: number | null;
	liveReports: TrailReportDto[];
	liveSosAlerts: SosAlertDto[];
	liveUserPos: { lat: number; lon: number } | null;
	reportSheetOpen: boolean;
	sosModalOpen: boolean;
	groupSheetOpen: boolean;
	groupSession: GroupSessionDto | null;
	groupBusy: boolean;
	savedGroupName: string;
	liveBusy: boolean;
	sosBusy: boolean;
	votedReportMap: Record<string, ReportVoteType>;
	snoozedReportIds: Record<string, boolean>;
	activeRescueSosId: string | null;
	activeRescueRoute: DirectRescueRouteResult | null;
	activeSalvamontTarget: SalvamontPoint | null;
	activeSignalTarget: GsmSignalRecommendation | null;
	peakFinderOpen: boolean;
	simulatedTimeMs: number | null;
	demEpoch: number;
	activeOverlays: { avalancheSlope: boolean; solarShadows: boolean };
	currentPanorama: HorizonPanorama | null;
	pushSubscribed: boolean;
	pushSupported: boolean;
}

export function createInitialNavState(): NavPageState {
	return {
		activePoints: [],
		reversed: false,
		paused: false,
		offTrailMode: "min-climb",
		reroute: null,
		matchResult: null,
		alongTrackMeters: 0,
		etaSnapshot: null,
		maneuvers: [],
		deviceHeading: null,
		compassAccuracy: null,
		userEle: null,
		hasFix: false,
		justRejoined: false,
		isFollowing: true,
		is3D: true,
		sheetExpanded: false,
		signalState: "good",
		effectiveAccuracyM: null,
		isFarPreview: false,
		farFromTrailDistanceM: null,
		accessRouteActive: false,
		accessRoutePoints: null,
		activeHikersCount: null,
		liveReports: [],
		liveSosAlerts: [],
		liveUserPos: null,
		reportSheetOpen: false,
		sosModalOpen: false,
		groupSheetOpen: false,
		groupSession: null,
		groupBusy: false,
		savedGroupName: "",
		liveBusy: false,
		sosBusy: false,
		votedReportMap: {},
		snoozedReportIds: {},
		activeRescueSosId: null,
		activeRescueRoute: null,
		activeSalvamontTarget: null,
		activeSignalTarget: null,
		peakFinderOpen: false,
		simulatedTimeMs: null,
		demEpoch: 0,
		activeOverlays: { avalancheSlope: false, solarShadows: false },
		currentPanorama: null,
		pushSubscribed: false,
		pushSupported: false,
	};
}

export const STORAGE_KEY = "hiiko_active_nav_session";
export const EMPTY_FC: FeatureCollection = { type: "FeatureCollection", features: [] };

export const SRC_ROUTE = "nav-trail-route";
export const SRC_BREADCRUMB = "nav-breadcrumb";
export const SRC_OFFTRAIL = "nav-offtrail";
export const SRC_REJOIN = "nav-rejoin-point";
export const SRC_RESCUE = "nav-sos-rescue";
export const SRC_ACCESS = "nav-access-route";
export const SRC_GSM_LOS = "nav-gsm-los";

export const LAYER_WALKED = "nav-trail-walked";
export const LAYER_UPCOMING_CASING = "nav-trail-upcoming-casing";
export const LAYER_UPCOMING = "nav-trail-upcoming";
export const LAYER_BREADCRUMB = "nav-breadcrumb";
export const LAYER_OFFTRAIL_CASING = "nav-offtrail-casing";
export const LAYER_OFFTRAIL_LINE = "nav-offtrail-line";
export const LAYER_REJOIN_POINT = "nav-rejoin-point";
export const LAYER_RESCUE_CASING = "nav-sos-rescue-casing";
export const LAYER_RESCUE_LINE = "nav-sos-rescue-line";
export const LAYER_ACCESS_CASING = "nav-access-casing";
export const LAYER_ACCESS_LINE = "nav-access-line";
export const LAYER_GSM_LOS = "nav-gsm-los-line";

export function buildBasePoints(t: Trail): NavTrackPoint[] {
	if (t.expand?.gpx) {
		const pts = extractRawTrackPoints(t.expand.gpx);
		if (pts.length > 0) return pts;
	}
	if (t.expand?.gpx_data) {
		const fastPts = unpackTrackPoints(parseGpxXmlFastToPackedTrack(t.expand.gpx_data));
		if (fastPts.length > 0) return fastPts;
		try {
			const parsed = GPX.parse(t.expand.gpx_data);
			const pts = extractRawTrackPoints(parsed);
			if (pts.length > 0) return pts;
		} catch {
			// Fall back to polyline below if GPX XML cannot be parsed
		}
	}
	if (t.polyline) {
		const decoded = decodePolyline(t.polyline, 5);
		let dist = 0;
		return decoded.map(([lon, lat], i) => {
			if (i > 0) {
				dist += haversineMeters(decoded[i - 1][1], decoded[i - 1][0], lat, lon);
			}
			return { lat, lon, ele: 0, distanceM: dist, gradePct: 0 };
		});
	}
	return [];
}

export function persistNavSession(
	browser: boolean,
	trailId: string | undefined,
	state: Omit<PersistedNavSession, "active_nav_trail_id">,
): void {
	if (!browser || !trailId) return;
	try {
		const payload: PersistedNavSession = {
			active_nav_trail_id: trailId,
			reversed: state.reversed,
			paused: state.paused,
			offTrailMode: state.offTrailMode,
		};
		localStorage.setItem(STORAGE_KEY, JSON.stringify(payload));
		localStorage.setItem("active_nav_trail_id", trailId);
	} catch {
		// Storage may be unavailable in private browsing or restricted contexts
	}
}

export function clearPersistedNavSession(browser: boolean): void {
	if (!browser) return;
	try {
		localStorage.removeItem(STORAGE_KEY);
		localStorage.removeItem("active_nav_trail_id");
	} catch {
		// Ignore storage restrictions
	}
}

export function loadPersistedNavSession(
	browser: boolean,
	trailId: string | undefined,
): PersistedNavSession | null {
	if (!browser || !trailId) return null;
	try {
		const raw = localStorage.getItem(STORAGE_KEY);
		if (!raw) return null;
		const parsed = JSON.parse(raw) as Partial<PersistedNavSession>;
		if (parsed.active_nav_trail_id !== trailId) return null;
		return {
			active_nav_trail_id: parsed.active_nav_trail_id,
			reversed: Boolean(parsed.reversed),
			paused: Boolean(parsed.paused),
			offTrailMode:
				parsed.offTrailMode === "shortest-safe" ? "shortest-safe" : "min-climb",
		};
	} catch {
		return null;
	}
}

export function computeManeuverState(
	maneuvers: NavManeuver[],
	activePoints: NavTrackPoint[],
	alongTrackMeters: number,
) {
	if (maneuvers.length === 0 || activePoints.length === 0) {
		return {
			current: null as NavManeuver | null,
			next: null as NavManeuver | null,
			distanceM: null as number | null,
		};
	}
	const totalDist = activePoints[activePoints.length - 1].distanceM;
	const distAt = (m: NavManeuver) => {
		const idx = Math.max(0, Math.min(activePoints.length - 1, m.begin_shape_index));
		return activePoints[idx].distanceM;
	};

	if (alongTrackMeters >= Math.max(0, totalDist - 15)) {
		return {
			current: maneuvers[maneuvers.length - 1],
			next: null,
			distanceM: 0,
		};
	}

	if (alongTrackMeters < 15 && maneuvers[0].type === 1 && maneuvers.length > 1) {
		return {
			current: maneuvers[0],
			next: maneuvers[1],
			distanceM: Math.max(0, distAt(maneuvers[1]) - alongTrackMeters),
		};
	}

	for (let i = 0; i < maneuvers.length; i++) {
		const m = maneuvers[i];
		const mDist = distAt(m);
		if (mDist > alongTrackMeters + 12) {
			return {
				current: m,
				next: maneuvers[i + 1] ?? null,
				distanceM: Math.max(0, mDist - alongTrackMeters),
			};
		}
	}

	return {
		current: maneuvers[maneuvers.length - 1],
		next: null,
		distanceM: Math.max(0, totalDist - alongTrackMeters),
	};
}

export function selectNearbySos(params: {
	alerts: NavPageState["liveSosAlerts"];
	urlSosId: string | null;
	activeRescueSosId: string | null;
	liveUserPos: { lat: number; lon: number } | null;
	trailId: string | undefined;
}): NavPageState["liveSosAlerts"][number] | null {
	const candidates = params.alerts.filter((s) => !s.isMine && s.status === "active");
	if (candidates.length === 0) return null;
	const filtered = candidates.filter((s) => {
		if (params.urlSosId && s.id === params.urlSosId) return true;
		if (s.amResponding || params.activeRescueSosId === s.id) return true;
		if (params.liveUserPos) {
			return (
				haversineMeters(params.liveUserPos.lat, params.liveUserPos.lon, s.lat, s.lon) <=
				5000
			);
		}
		return Boolean(params.trailId && s.trailId === params.trailId);
	});
	if (filtered.length === 0) return null;
	filtered.sort((a, b) => {
		if (params.activeRescueSosId) {
			if (a.id === params.activeRescueSosId) return -1;
			if (b.id === params.activeRescueSosId) return 1;
		}
		if (params.urlSosId) {
			if (a.id === params.urlSosId) return -1;
			if (b.id === params.urlSosId) return 1;
		}
		if (!params.liveUserPos) return 0;
		return (
			haversineMeters(params.liveUserPos.lat, params.liveUserPos.lon, a.lat, a.lon) -
			haversineMeters(params.liveUserPos.lat, params.liveUserPos.lon, b.lat, b.lon)
		);
	});
	return filtered[0];
}

export function selectNearbyPromptCandidate(params: {
	liveUserPos: { lat: number; lon: number } | null;
	reports: TrailReportDto[];
	votedReportMap: Record<string, ReportVoteType>;
	snoozedReportIds: Record<string, boolean>;
}): { report: TrailReportDto; distanceM: number } | null {
	if (!params.liveUserPos) return null;
	let best: { report: TrailReportDto; distanceM: number } | null = null;
	const nowMs = Date.now();
	for (const r of params.reports) {
		if (!isReportVisibleOnMap(r, nowMs)) continue;
		if (params.votedReportMap[r.id] || params.snoozedReportIds[r.id]) continue;
		const distM = haversineMeters(params.liveUserPos.lat, params.liveUserPos.lon, r.lat, r.lon);
		if (distM < 150 && (!best || distM < best.distanceM)) {
			best = { report: r, distanceM: distM };
		}
	}
	return best;
}

export function createNavViewActions(deps: {
	browser: boolean;
	nav: NavPageState;
	getTrailId: () => string | undefined;
	mapController: NavMapController;
	demTileGrid: DemTileGrid;
	peakFinder: OfflinePeakFinder;
	sharedDemSampler: Pick<DemTileGrid, "sampleElevation">;
	getCompassSensor: () => CompassSensor | null;
	getLatestFix: () => { lat: number; lon: number } | null;
	getResolveHeadingDeg: () => number | null;
	handleCompassReading: (headingDeg: number, accuracyDeg: number | null) => void;
	syncNavGeoJson: () => void;
}) {
	const { nav, mapController } = deps;
	return {
		focusGroupMember(member: GroupMemberDto) {
			const map = mapController.getMap();
			if (!map || !Number.isFinite(member.lat) || !Number.isFinite(member.lon)) return;
			nav.isFollowing = false;
			mapController.runProgrammaticCamera(() => {
				map.easeTo({
					center: [member.lon, member.lat],
					zoom: Math.max(15.8, map.getZoom()),
					duration: 380,
				});
			});
		},
		showSignalTarget(rec: GsmSignalRecommendation) {
			nav.activeSignalTarget = rec;
			deps.syncNavGeoJson();
			const map = mapController.getMap();
			if (map && rec.status === "climb_recommended") {
				map.easeTo({ center: [rec.targetLon, rec.targetLat], duration: 400 });
			}
		},
		togglePause() {
			nav.paused = !nav.paused;
			persistNavSession(deps.browser, deps.getTrailId(), {
				reversed: nav.reversed,
				paused: nav.paused,
				offTrailMode: nav.offTrailMode,
			});
		},
		recenter() {
			nav.isFollowing = true;
			void deps.getCompassSensor()?.requestPermissionFromGesture().then((granted) => {
				if (granted) {
					deps.getCompassSensor()?.start((reading) =>
						deps.handleCompassReading(reading.heading, reading.accuracy),
					);
				}
			});
			mapController.updateFollowCamera({
				isFollowing: true,
				is3D: nav.is3D,
				sheetExpanded: nav.sheetExpanded,
				latestFix: deps.getLatestFix(),
				activePoints: nav.activePoints,
				heading: deps.getResolveHeadingDeg(),
				forceZoom: true,
				duration: 350,
			});
		},
		togglePitch() {
			nav.is3D = !nav.is3D;
			const map = mapController.getMap();
			if (map) {
				mapController.runProgrammaticCamera(() => {
					map.easeTo({ pitch: nav.is3D ? 50 : 0, duration: 300 });
				});
			}
		},
		openPeakFinder() {
			const pos = nav.liveUserPos ?? {
				lat: nav.activePoints[0]?.lat ?? 45.44,
				lon: nav.activePoints[0]?.lon ?? 25.45,
			};
			nav.peakFinderOpen = true;
			nav.currentPanorama = deps.peakFinder.computePanorama(
				deps.sharedDemSampler,
				pos.lat,
				pos.lon,
				nav.userEle,
			);
			void Promise.all([
				deps.demTileGrid.prefetchRadius(pos.lat, pos.lon, 25_000, 36),
				deps.peakFinder.ensureLoaded(pos.lat, pos.lon),
			]).then(() => {
				nav.currentPanorama = deps.peakFinder.computePanorama(
					deps.sharedDemSampler,
					pos.lat,
					pos.lon,
					nav.userEle,
				);
			});
		},
	};
}
