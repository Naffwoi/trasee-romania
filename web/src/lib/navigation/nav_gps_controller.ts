import type { Trail } from "#lib/models/trail.ts";
import type { DemTileGrid } from "#lib/navigation/dem_tile_grid.ts";
import type { BreadcrumbBuffer } from "#lib/navigation/breadcrumb_buffer.ts";
import {
	computeValhallaAccessRoute,
	EtaCalculator,
	FAR_PREVIEW_THRESHOLD_METERS,
	findCoLocatedPeerIds,
	fuseCooperativeGps,
	GpsPaceCoaster,
	haversineMeters,
	NavTerrainClient,
	reverseTrackPoints,
	RouteMapMatcher,
	synthesizeTrailManeuvers,
	type NavTrackPoint,
	type ObstaclePolygon,
	type OffTrailMode,
	type OfflinePeakFinder,
} from "#lib/navigation/index.ts";
import type { NavLiveController } from "#lib/navigation/nav_live_controller.ts";
import { buildPeerObservations } from "#lib/navigation/nav_live_stream.ts";
import type { NavMapController } from "#lib/navigation/nav_map_controller.ts";
import { createRerouteCoordinator } from "#lib/navigation/nav_reroute_helper.ts";
import {
	persistNavSession,
	type NavFixInput,
	type NavPageState,
} from "#lib/navigation/nav_session_util.ts";
import { registerNavTestHook, unregisterNavTestHook } from "#lib/navigation/nav_test_hook.ts";
import { PwaPowerGovernor } from "#lib/navigation/pwa_power_governor.ts";
import * as workerUrls from "#lib/util/maplibre_worker.ts";
import type { AccuracyLayer } from "#lib/vendor/maplibre-user-location/accuracy-layer.ts";
import { normalizeHeading } from "#lib/vendor/maplibre-user-location/heading-math.ts";
import type { LocationPuckMarker } from "#lib/vendor/maplibre-user-location/location-puck-marker.ts";

export interface NavGpsControllerDeps {
	browser: boolean;
	nav: NavPageState;
	getTrail: () => Trail;
	getTrailWaypoints: () => Array<{ lat: number; lon: number; name?: string }>;
	getIsCycling: () => boolean;
	getLocaleCode: () => string;
	getMyActiveSos: () => NavPageState["liveSosAlerts"][number] | null;
	getMapController: () => NavMapController;
	getLiveController: () => NavLiveController;
	getBreadcrumbBuffer: () => BreadcrumbBuffer;
	getDemTileGrid: () => DemTileGrid;
	getPeakFinder: () => OfflinePeakFinder;
	getLocationPuck: () => LocationPuckMarker | null;
	getAccuracyLayer: () => AccuracyLayer | null;
	getCachedBasePoints: () => NavTrackPoint[];
	syncNavGeoJson: () => void;
}

export function createNavGpsController(deps: NavGpsControllerDeps) {
	const { nav } = deps;
	let terrainClient: NavTerrainClient | null = null;
	let powerGovernor: PwaPowerGovernor | null = null;
	let matcher: RouteMapMatcher | null = null;
	let etaCalc: EtaCalculator | null = null;
	let coaster: GpsPaceCoaster | null = null;
	let customDemSampler: ((lat: number, lon: number) => number | null) | null = null;
	let customObstacles: ObstaclePolygon[] | null = null;
	let coLocatedPeerIds = new Set<string>();
	let watchId: number | null = null;
	let rejoinTimer: ReturnType<typeof setTimeout> | null = null;
	let lastRealFixMs: number | null = null;
	let currentWatchHighAccuracy = true;
	let latestFix: {
		lat: number;
		lon: number;
		accuracy: number;
		altitude: number | null;
		heading: number | null;
		speed: number | null;
	} | null = null;
	let userManuallyToggledReverse = false;

	function activeSampler(lat: number, lon: number): number | null {
		if (customDemSampler) return customDemSampler(lat, lon);
		return terrainClient?.sampleElevationSync(lat, lon) ?? null;
	}

	const rerouteCoord = createRerouteCoordinator({
		nav,
		getIsCycling: deps.getIsCycling,
		getLocaleCode: deps.getLocaleCode,
		getTerrainClient: () => terrainClient,
		getEtaCalculator: () => etaCalc,
		getLastRealFixMs: () => lastRealFixMs,
		getCustomObstacles: () => customObstacles,
		getMapController: deps.getMapController,
		activeSampler,
		syncNavGeoJson: deps.syncNavGeoJson,
	});

	function resolveHeadingDeg(): number | null {
		if (nav.deviceHeading !== null && Number.isFinite(nav.deviceHeading)) {
			return nav.deviceHeading;
		}
		if (
			latestFix &&
			latestFix.speed !== null &&
			latestFix.speed >= 0.8 &&
			latestFix.heading !== null &&
			Number.isFinite(latestFix.heading)
		) {
			return normalizeHeading(latestFix.heading);
		}
		return null;
	}

	function persist() {
		persistNavSession(deps.browser, deps.getTrail().id, {
			reversed: nav.reversed,
			paused: nav.paused,
			offTrailMode: nav.offTrailMode,
		});
	}

	function rebuildRouteEngines(
		base: NavTrackPoint[],
		nextReversed: boolean,
		options: { resetProgress?: boolean } = {},
	) {
		const ordered = nextReversed ? reverseTrackPoints(base) : base;
		nav.activePoints = ordered;
		nav.reversed = nextReversed;
		deps.getMapController().markRouteDirty();
		void terrainClient?.setTrack(ordered, false);
		if (ordered.length > 0) {
			const isCycling = deps.getIsCycling();
			matcher = new RouteMapMatcher(ordered);
			etaCalc = new EtaCalculator(ordered, { isCycling });
			coaster = new GpsPaceCoaster(ordered, { isCycling });
			nav.maneuvers = synthesizeTrailManeuvers(ordered, {
				locale: deps.getLocaleCode(),
				waypoints: deps.getTrailWaypoints(),
			}).maneuvers;
			if (options.resetProgress !== false) {
				nav.alongTrackMeters = 0;
				nav.reroute = null;
				nav.matchResult = null;
				rerouteCoord.reset();
				nav.isFarPreview = false;
				nav.farFromTrailDistanceM = null;
				nav.accessRouteActive = false;
				nav.accessRoutePoints = null;
				nav.signalState = "good";
				nav.etaSnapshot = etaCalc.compute(0, Date.now(), null);
			}
		} else {
			matcher = null;
			etaCalc = null;
			coaster = null;
			nav.maneuvers = [];
			nav.etaSnapshot = null;
		}
		deps.getMapController().syncStartEndMarkers(ordered);
		deps.syncNavGeoJson();
	}

	function runCoastingTick(nowMs = Date.now()) {
		if (!nav.hasFix || lastRealFixMs === null || nowMs - lastRealFixMs < 6_000) return;

		const peerObs = buildPeerObservations(nav.groupSession, nowMs);
		const tethered = fuseCooperativeGps(null, peerObs, coLocatedPeerIds, nowMs);
		if (tethered && matcher && etaCalc && nav.activePoints.length > 0) {
			nav.signalState = "cooperative";
			nav.effectiveAccuracyM = tethered.accuracy;
			nav.liveUserPos = { lat: tethered.lat, lon: tethered.lon };
			deps.getLocationPuck()?.setPosition(tethered.lon, tethered.lat);
			deps.getAccuracyLayer()?.update(tethered.lon, tethered.lat, tethered.accuracy);

			const matched = matcher.update({
				lat: tethered.lat,
				lon: tethered.lon,
				accuracy: tethered.accuracy,
			});
			nav.matchResult = matched;
			nav.alongTrackMeters = matched.alongTrackMeters;
			nav.userEle = activeSampler(tethered.lat, tethered.lon) ?? matched.matchedEle;
			nav.etaSnapshot = etaCalc.compute(nav.alongTrackMeters, nowMs, null);
			deps.syncNavGeoJson();
			return;
		}

		const coastSnap = coaster?.tickCoasting(
			nowMs,
			etaCalc?.getPaceFactor() ?? 1,
			nav.paused,
		);
		if (coastSnap) {
			nav.signalState = "coasting";
			nav.alongTrackMeters = coastSnap.effectiveAlongM;
			nav.userEle = coastSnap.ele;
			nav.reroute = null;
			deps.getLocationPuck()?.setPosition(coastSnap.lon, coastSnap.lat);
			if (etaCalc) {
				nav.etaSnapshot = etaCalc.compute(coastSnap.effectiveAlongM, nowMs, null);
			}
			deps.syncNavGeoJson();
		}
	}

	function rebindGeolocationWatch(highAccuracy: boolean) {
		if (typeof navigator === "undefined" || !navigator.geolocation) return;
		currentWatchHighAccuracy = highAccuracy;
		if (watchId !== null) {
			navigator.geolocation.clearWatch(watchId);
			watchId = null;
		}
		try {
			watchId = navigator.geolocation.watchPosition(
				(pos) => {
					handleGpsFix({
						lat: pos.coords.latitude,
						lon: pos.coords.longitude,
						accuracy: pos.coords.accuracy,
						altitude: pos.coords.altitude,
						heading: pos.coords.heading,
						speed: pos.coords.speed,
						timestampMs: pos.timestamp || Date.now(),
					});
				},
				() => {},
				highAccuracy
					? { enableHighAccuracy: true, maximumAge: 2000, timeout: 15000 }
					: { enableHighAccuracy: false, maximumAge: 30000, timeout: 30000 },
			);
		} catch {
			// Ignore geolocation availability errors
		}
	}

	function handleGpsFix(raw: NavFixInput) {
		if (!Number.isFinite(raw.lat) || !Number.isFinite(raw.lon)) return;
		const wasFirstFix = !nav.hasFix;
		const accuracy =
			raw.accuracy !== undefined && raw.accuracy !== null && Number.isFinite(raw.accuracy)
				? raw.accuracy
				: 10;
		const altitude =
			raw.altitude !== undefined && raw.altitude !== null && Number.isFinite(raw.altitude)
				? raw.altitude
				: raw.ele !== undefined && raw.ele !== null && Number.isFinite(raw.ele)
					? raw.ele
					: null;
		const heading =
			raw.heading !== undefined && raw.heading !== null && Number.isFinite(raw.heading)
				? raw.heading
				: null;
		const speed =
			raw.speed !== undefined && raw.speed !== null && Number.isFinite(raw.speed)
				? raw.speed
				: null;
		const nowMs = raw.timestampMs ?? Date.now();

		if (wasFirstFix && !userManuallyToggledReverse && nav.activePoints.length >= 2) {
			const firstPt = nav.activePoints[0];
			const lastPt = nav.activePoints[nav.activePoints.length - 1];
			const distStart = haversineMeters(raw.lat, raw.lon, firstPt.lat, firstPt.lon);
			const distEnd = haversineMeters(raw.lat, raw.lon, lastPt.lat, lastPt.lon);
			if (distEnd <= 150 && distStart > 300) {
				rebuildRouteEngines(deps.getCachedBasePoints(), !nav.reversed);
				persist();
			}
		}

		nav.hasFix = true;
		lastRealFixMs = nowMs;

		const peerObs = buildPeerObservations(nav.groupSession, nowMs);
		coLocatedPeerIds = findCoLocatedPeerIds(
			{ lat: raw.lat, lon: raw.lon, accuracy },
			peerObs,
			nowMs,
		);
		const fused = fuseCooperativeGps(
			{
				lat: raw.lat,
				lon: raw.lon,
				accuracy,
				ele: altitude,
				heading,
				speed,
				timestampMs: nowMs,
			},
			peerObs,
			coLocatedPeerIds,
			nowMs,
		) ?? {
			lat: raw.lat,
			lon: raw.lon,
			accuracy,
			source: "self" as const,
			fusedPeerCount: 0,
		};

		const effLat = fused.lat;
		const effLon = fused.lon;
		const effAcc = fused.accuracy;
		nav.effectiveAccuracyM = effAcc;
		latestFix = { lat: effLat, lon: effLon, accuracy: effAcc, altitude, heading, speed };
		nav.liveUserPos = { lat: effLat, lon: effLon };

		if (powerGovernor) {
			const pSnap = powerGovernor.ingestFix({
				lat: effLat,
				lon: effLon,
				speed,
				nowMs,
				hasActiveSos: Boolean(deps.getMyActiveSos() || nav.activeRescueSosId),
			});
			if (pSnap.highAccuracyGps !== currentWatchHighAccuracy) {
				rebindGeolocationWatch(pSnap.highAccuracyGps);
			}
		}

		const locationPuck = deps.getLocationPuck();
		locationPuck?.setPosition(effLon, effLat);
		deps.getAccuracyLayer()?.update(effLon, effLat, effAcc);
		const effHeading = resolveHeadingDeg();
		locationPuck?.setHeading(
			effHeading,
			nav.compassAccuracy ?? (effHeading !== null ? 20 : null),
		);

		if (!nav.paused) {
			deps.getBreadcrumbBuffer().append(effLon, effLat);
		}

		if (matcher && etaCalc && coaster && nav.activePoints.length > 0) {
			const wasOffTrail = (nav.matchResult?.isOffTrail ?? false) && !nav.isFarPreview;
			const matched = matcher.update({
				lat: effLat,
				lon: effLon,
				accuracy: effAcc,
				heading,
				speed,
			});
			nav.matchResult = matched;

			const coasterRes = coaster.ingestFix({
				lat: effLat,
				lon: effLon,
				accuracy: effAcc,
				matchedAlongM: matched.alongTrackMeters,
				crossTrackM: matched.crossTrackMeters,
				isPaused: nav.paused,
				paceFactor: etaCalc.getPaceFactor(),
				fusedSource: fused.source,
				nowMs,
			});

			nav.signalState = coasterRes.signalState;
			nav.alongTrackMeters = coasterRes.effectiveAlongM;
			if (coasterRes.suppressOffTrail) {
				locationPuck?.setPosition(coasterRes.lon, coasterRes.lat);
			}
			nav.userEle =
				altitude !== null
					? altitude
					: (activeSampler(effLat, effLon) ?? coasterRes.ele ?? matched.matchedEle);

			if (!nav.paused && (!matched.isOffTrail || coasterRes.suppressOffTrail)) {
				etaCalc.recordProgress(nav.alongTrackMeters, nowMs);
			}

			if (matched.crossTrackMeters > FAR_PREVIEW_THRESHOLD_METERS) {
				nav.isFarPreview = true;
				nav.farFromTrailDistanceM = matched.crossTrackMeters;
				nav.reroute = null;
				rerouteCoord.reset();
				nav.justRejoined = false;
			} else if (coasterRes.suppressOffTrail) {
				nav.isFarPreview = false;
				nav.farFromTrailDistanceM = null;
				nav.accessRouteActive = false;
				nav.accessRoutePoints = null;
				nav.reroute = null;
				rerouteCoord.reset();
			} else if (matched.isOffTrail) {
				nav.isFarPreview = false;
				nav.farFromTrailDistanceM = null;
				nav.accessRouteActive = false;
				nav.accessRoutePoints = null;
				rerouteCoord.recompute({ lat: effLat, lon: effLon, altitude }, matched);
				nav.justRejoined = false;
			} else {
				nav.isFarPreview = false;
				nav.farFromTrailDistanceM = null;
				nav.accessRouteActive = false;
				nav.accessRoutePoints = null;
				if (wasOffTrail || nav.reroute !== null) {
					nav.reroute = null;
					rerouteCoord.reset();
					nav.justRejoined = true;
					if (rejoinTimer) clearTimeout(rejoinTimer);
					rejoinTimer = setTimeout(() => {
						nav.justRejoined = false;
					}, 3500);
				}
			}

			const offTrailExtra = nav.reroute
				? {
						distanceM: nav.reroute.distanceM,
						durationSec: nav.reroute.estimatedSeconds,
						ascentM: nav.reroute.ascentM,
						rejoinAlongTrackM: nav.reroute.rejoinAlongTrackM,
					}
				: null;
			nav.etaSnapshot = etaCalc.compute(nav.alongTrackMeters, nowMs, offTrailExtra);
		}

		const live = deps.getLiveController();
		live.getStreamHandle()?.updateCoords(effLat, effLon);
		if (wasFirstFix) {
			void live.triggerHeartbeatNow(true);
			void live.triggerGroupPingIfDue(true);
		} else {
			void live.triggerGroupPingIfDue(false);
		}

		live.syncActiveSosAfterFix({ lat: raw.lat, lon: raw.lon }, altitude, deps.getMyActiveSos());
		deps.syncNavGeoJson();

		if (nav.isFollowing) {
			const mc = deps.getMapController();
			mc.updateFollowCamera({
				isFollowing: true,
				is3D: nav.is3D,
				sheetExpanded: nav.sheetExpanded,
				latestFix,
				activePoints: nav.activePoints,
				heading: resolveHeadingDeg(),
				duration: mc.hasCentered() ? 280 : 0,
			});
			mc.markCentered();
		}
	}

	function handleCompassReading(headingDeg: number, accuracyDeg: number | null) {
		nav.deviceHeading = normalizeHeading(headingDeg);
		nav.compassAccuracy = accuracyDeg;
		deps.getLocationPuck()?.setHeading(nav.deviceHeading, nav.compassAccuracy);
		const mc = deps.getMapController();
		const map = mc.getMap();
		if (nav.isFollowing && map) {
			mc.runProgrammaticCamera(() => {
				map.jumpTo({ bearing: nav.deviceHeading! });
			});
		}
	}

	return {
		init() {
			terrainClient = new NavTerrainClient({
				workerUrl: (workerUrls as { navTerrainWorkerUrl?: string }).navTerrainWorkerUrl,
			});
			powerGovernor = new PwaPowerGovernor();
		},
		getTerrainClient: () => terrainClient,
		getPowerGovernor: () => powerGovernor,
		getEtaCalculator: () => etaCalc,
		getLatestFix: () => latestFix,
		getCurrentWatchHighAccuracy: () => currentWatchHighAccuracy,
		setCoLocatedPeerIds: (ids: Set<string>) => (coLocatedPeerIds = ids),
		activeSampler,
		resolveHeadingDeg,
		rebuildRouteEngines,
		runCoastingTick,
		rebindGeolocationWatch,
		handleGpsFix,
		handleCompassReading,
		handleOffTrailModeChange(mode: OffTrailMode) {
			if (nav.offTrailMode === mode) return;
			nav.offTrailMode = mode;
			persist();
			if (latestFix && nav.matchResult?.isOffTrail && !nav.isFarPreview) {
				rerouteCoord.recompute(latestFix, nav.matchResult, true);
			}
			if (nav.activeRescueSosId) {
				const targetSos = nav.liveSosAlerts.find((s) => s.id === nav.activeRescueSosId);
				if (targetSos) {
					void deps.getLiveController().computeRescueRouteToSos(targetSos).then((r) => {
						nav.activeRescueRoute = r;
						deps.syncNavGeoJson();
					});
				}
			}
			deps.syncNavGeoJson();
		},
		handleReverseDirection() {
			userManuallyToggledReverse = true;
			rebuildRouteEngines(deps.getCachedBasePoints(), !nav.reversed);
			persist();
			if (latestFix) {
				if (matcher && etaCalc && coaster) {
					const matched = matcher.update({
						lat: latestFix.lat,
						lon: latestFix.lon,
						accuracy: latestFix.accuracy,
						heading: latestFix.heading,
						speed: latestFix.speed,
					});
					nav.matchResult = matched;
					const coasterRes = coaster.ingestFix({
						lat: latestFix.lat,
						lon: latestFix.lon,
						accuracy: latestFix.accuracy,
						matchedAlongM: matched.alongTrackMeters,
						crossTrackM: matched.crossTrackMeters,
						isPaused: nav.paused,
						paceFactor: etaCalc.getPaceFactor(),
						nowMs: lastRealFixMs ?? Date.now(),
					});
					nav.signalState = coasterRes.signalState;
					nav.alongTrackMeters = coasterRes.effectiveAlongM;
					if (matched.crossTrackMeters > FAR_PREVIEW_THRESHOLD_METERS) {
						nav.isFarPreview = true;
						nav.farFromTrailDistanceM = matched.crossTrackMeters;
						nav.reroute = null;
					} else if (!coasterRes.suppressOffTrail && matched.isOffTrail) {
						rerouteCoord.recompute(latestFix, matched, true);
					}
					const offTrailExtra = nav.reroute
						? {
								distanceM: nav.reroute.distanceM,
								durationSec: nav.reroute.estimatedSeconds,
								ascentM: nav.reroute.ascentM,
								rejoinAlongTrackM: nav.reroute.rejoinAlongTrackM,
							}
						: null;
					nav.etaSnapshot = etaCalc.compute(
						matched.alongTrackMeters,
						Date.now(),
						offTrailExtra,
					);
				}
				deps.syncNavGeoJson();
			}
		},
		async handleRequestAccessRoute() {
			if (nav.accessRouteActive) {
				nav.accessRouteActive = false;
				nav.accessRoutePoints = null;
				deps.syncNavGeoJson();
				return;
			}
			if (!latestFix || nav.activePoints.length === 0) return;
			const startPt = nav.activePoints[0];
			const pts = await computeValhallaAccessRoute(
				latestFix.lat,
				latestFix.lon,
				startPt.lat,
				startPt.lon,
				deps.getIsCycling(),
				undefined,
				activeSampler,
			);
			if (pts && pts.length >= 2) {
				nav.accessRoutePoints = pts;
				nav.accessRouteActive = true;
				deps.syncNavGeoJson();
			}
		},
		registerTestHook() {
			registerNavTestHook({
				nav,
				demTileGrid: deps.getDemTileGrid(),
				peakFinder: deps.getPeakFinder(),
				mapController: deps.getMapController(),
				getLiveController: deps.getLiveController,
				getTerrainClient: () => terrainClient,
				getLatestFix: () => latestFix,
				activeSampler,
				setCustomDemSampler: (s) => (customDemSampler = s),
				setCustomObstacles: (o) => (customObstacles = o),
				recomputeRerouteForFix: rerouteCoord.recompute,
				handleGpsFix,
				runCoastingTick,
				handleCompassReading,
				syncNavGeoJson: deps.syncNavGeoJson,
			});
		},
		destroy() {
			terrainClient?.destroy();
			terrainClient = null;
			powerGovernor = null;
			if (watchId !== null && typeof navigator !== "undefined" && navigator.geolocation) {
				navigator.geolocation.clearWatch(watchId);
				watchId = null;
			}
			if (rejoinTimer) {
				clearTimeout(rejoinTimer);
				rejoinTimer = null;
			}
			unregisterNavTestHook();
		},
	};
}

export type NavGpsController = ReturnType<typeof createNavGpsController>;
