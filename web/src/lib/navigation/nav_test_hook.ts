import type { GroupSessionDto, SosAlertDto, TrailReportDto } from "#lib/live/live_client.ts";
import type { DemTileGrid } from "#lib/navigation/dem_tile_grid.ts";
import type {
	NavTerrainClient,
	ObstaclePolygon,
	OfflinePeakFinder,
	PeakEntryDto,
} from "#lib/navigation/index.ts";
import type { NavLiveController } from "#lib/navigation/nav_live_controller.ts";
import type { NavMapController } from "#lib/navigation/nav_map_controller.ts";
import type { NavFixInput, NavPageState } from "#lib/navigation/nav_session_util.ts";

export function registerNavTestHook(deps: {
	nav: NavPageState;
	demTileGrid: DemTileGrid;
	peakFinder: OfflinePeakFinder;
	mapController: NavMapController;
	getLiveController: () => NavLiveController;
	getTerrainClient: () => NavTerrainClient | null;
	getLatestFix: () => { lat: number; lon: number; altitude: number | null } | null;
	activeSampler: (lat: number, lon: number) => number | null;
	setCustomDemSampler: (s: ((lat: number, lon: number) => number | null) | null) => void;
	setCustomObstacles: (o: ObstaclePolygon[] | null) => void;
	recomputeRerouteForFix: (
		fix: { lat: number; lon: number; altitude: number | null },
		matched: NonNullable<NavPageState["matchResult"]>,
		force?: boolean,
	) => void;
	handleGpsFix: (fix: NavFixInput) => void;
	runCoastingTick: (nowMs?: number) => void;
	handleCompassReading: (headingDeg: number, accuracyDeg: number | null) => void;
	syncNavGeoJson: () => void;
}) {
	if (typeof window === "undefined") return;
	const { nav } = deps;
	(window as unknown as Record<string, unknown>).__hiikoNavTest = {
		getMap: () => deps.mapController.getMap(),
		pushFix: (fix: NavFixInput) => deps.handleGpsFix(fix),
		tickCoasting: (nowMs?: number) => deps.runCoastingTick(nowMs ?? Date.now()),
		setCompass: (headingDeg: number, accuracyDeg: number | null = 10) =>
			deps.handleCompassReading(headingDeg, accuracyDeg),
		setCustomObstacles: (obstacles: ObstaclePolygon[] | null) => {
			deps.setCustomObstacles(obstacles);
			const latestFix = deps.getLatestFix();
			if (latestFix && nav.matchResult?.isOffTrail && !nav.isFarPreview) {
				deps.recomputeRerouteForFix(latestFix, nav.matchResult, true);
			}
		},
		injectGroupSession: (session: GroupSessionDto | null) => {
			nav.groupSession = session;
			deps
				.getLiveController()
				.getStreamHandle()
				?.updateGroupCode(session?.code ?? null);
			deps.getLiveController().syncLiveMapOverlays();
		},
		setCustomDemSampler: (sampler: ((lat: number, lon: number) => number | null) | null) => {
			deps.setCustomDemSampler(sampler);
			deps.getTerrainClient()?.setCustomDemSampler(sampler);
			nav.demEpoch++;
			const latestFix = deps.getLatestFix();
			if (latestFix && nav.matchResult?.isOffTrail && !nav.isFarPreview) {
				deps.recomputeRerouteForFix(latestFix, nav.matchResult, true);
			}
			if (nav.activeRescueSosId) {
				const targetSos = nav.liveSosAlerts.find((s) => s.id === nav.activeRescueSosId);
				if (targetSos) {
					void deps
						.getLiveController()
						.computeRescueRouteToSos(targetSos)
						.then((r) => {
							nav.activeRescueRoute = r;
							deps.syncNavGeoJson();
						});
				}
			}
			deps.syncNavGeoJson();
		},
		setSimulatedTimeMs: (ms: number | null) => {
			nav.simulatedTimeMs = ms;
			if (nav.activeOverlays.solarShadows) {
				deps.mapController.refreshSolarShadowsRasterUrl(ms ?? Date.now());
			}
		},
		injectPeaks: (peaks: PeakEntryDto[]) => {
			deps.peakFinder.ingestPeaks(peaks);
			if (nav.peakFinderOpen) {
				const pos = nav.liveUserPos ?? {
					lat: nav.activePoints[0]?.lat ?? 45.44,
					lon: nav.activePoints[0]?.lon ?? 25.45,
				};
				const sharedDemSampler = {
					sampleElevation: (lat: number, lon: number) =>
						deps.activeSampler(lat, lon) ??
						deps.demTileGrid.sampleElevation(lat, lon),
				};
				nav.currentPanorama = deps.peakFinder.computePanorama(
					sharedDemSampler,
					pos.lat,
					pos.lon,
					nav.userEle,
				);
			}
		},
		injectLiveState: (payload: {
			activeHikers30m?: number;
			reports?: TrailReportDto[];
			sosAlerts?: SosAlertDto[];
		}) => {
			if (payload.activeHikers30m !== undefined) {
				nav.activeHikersCount = payload.activeHikers30m;
			}
			if (payload.reports) {
				nav.liveReports = payload.reports;
			}
			if (payload.sosAlerts) {
				deps.getLiveController().ingestSosListWithTone(payload.sosAlerts);
			}
		},
	};
}

export function unregisterNavTestHook() {
	if (typeof window !== "undefined") {
		delete (window as unknown as Record<string, unknown>).__hiikoNavTest;
	}
}
