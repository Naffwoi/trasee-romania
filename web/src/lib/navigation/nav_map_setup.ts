import type { SalvamontPoint } from "#lib/emergency/salvamont_resolver.ts";
import {
	clearHeartbeat,
	fetchLiveGroup,
	fetchTrailLiveSummary,
	getSavedGroupSession,
	getVotedReportsMap,
	joinLiveGroup,
	normalizeGroupCode,
	subscribeWebPushIfSupported,
} from "#lib/live/live_client.ts";
import {
	registerTerrainIntelProtocols,
	setTerrainShadeSunVector,
} from "#lib/map/terrain_intel_protocol.ts";
import type { Trail } from "#lib/models/trail.ts";
import type { DemTileGrid } from "#lib/navigation/dem_tile_grid.ts";
import { bearingDegrees, getSunPosition } from "#lib/navigation/index.ts";
import type { NavGpsController } from "#lib/navigation/nav_gps_controller.ts";
import type { NavLiveController } from "#lib/navigation/nav_live_controller.ts";
import type { NavMapController } from "#lib/navigation/nav_map_controller.ts";
import {
	buildBasePoints,
	loadPersistedNavSession,
	persistNavSession,
	type NavPageState,
} from "#lib/navigation/nav_session_util.ts";
import { fetchGPX } from "#lib/util/file_util.ts";
import {
	absolutizeStyleTransform,
	baseMapStyles,
} from "#lib/vendor/maplibre-layer-manager/layers.ts";
import { LayerManager } from "#lib/vendor/maplibre-layer-manager/maplibre-layer-manager.ts";
import { SalvamontLayer } from "#lib/vendor/maplibre-layer-manager/salvamont-layer.ts";
import { StyleSwitcherControl } from "#lib/vendor/maplibre-style-switcher/style-switcher-control.ts";
import { AccuracyLayer } from "#lib/vendor/maplibre-user-location/accuracy-layer.ts";
import { CompassSensor } from "#lib/vendor/maplibre-user-location/compass-sensor.ts";
import { LocationPuckMarker } from "#lib/vendor/maplibre-user-location/location-puck-marker.ts";
import * as M from "maplibre-gl";

export interface NavMapMountOptions {
	container: HTMLDivElement;
	trail: Trail;
	nav: NavPageState;
	tilesets?: Array<{ name: string; url: string }>;
	demTileGrid: DemTileGrid;
	mapController: NavMapController;
	getLocaleCode: () => string;
	getLatestFix: () => { lat: number; lon: number } | null;
	getResolveHeadingDeg: () => number | null;
	onRouteToSalvamont: (point: SalvamontPoint) => Promise<void>;
	onSyncNavGeoJson: () => void;
	onSyncLiveOverlays: () => void;
}

export function mountNavMapInstance(opts: NavMapMountOptions): {
	locationPuck: LocationPuckMarker;
	accuracyLayer: AccuracyLayer;
	resizeObserver: ResizeObserver | null;
} {
	const { nav, trail, mapController } = opts;
	for (const tileset of opts.tilesets ?? []) {
		baseMapStyles[tileset.name] = tileset.url;
	}

	let initialStyle: string | M.StyleSpecification = baseMapStyles["hiiko"] ?? "/styles/hiiko.json";
	try {
		const rawState = localStorage.getItem("hiiko-ro-map-state-v3");
		if (rawState) {
			const parsedState = JSON.parse(rawState) as { base?: string };
			if (parsedState?.base && parsedState.base in baseMapStyles) {
				initialStyle = baseMapStyles[parsedState.base];
			}
		}
	} catch {
		// Keep default hiiko style when storage is restricted
	}

	const initialCoord: [number, number] =
		nav.activePoints.length > 0
			? [nav.activePoints[0].lon, nav.activePoints[0].lat]
			: [trail.lon ?? 25.0, trail.lat ?? 45.9];
	const initialBearing =
		nav.activePoints.length >= 2
			? bearingDegrees(
					nav.activePoints[0].lat,
					nav.activePoints[0].lon,
					nav.activePoints[1].lat,
					nav.activePoints[1].lon,
				)
			: 0;

	const map = new M.Map({
		container: opts.container,
		center: initialCoord,
		zoom: 16.2,
		pitch: nav.is3D ? 50 : 0,
		bearing: initialBearing,
		attributionControl: false,
	});
	map.setStyle(initialStyle, { transformStyle: absolutizeStyleTransform });
	mapController.setMap(map);

	registerTerrainIntelProtocols(opts.demTileGrid);
	const getUserContext = () =>
		nav.liveUserPos
			? {
					lat: nav.liveUserPos.lat,
					lon: nav.liveUserPos.lon,
					ele: nav.userEle,
					mode: "user_gps" as const,
				}
			: nav.activePoints[0]
				? {
						lat: nav.activePoints[0].lat,
						lon: nav.activePoints[0].lon,
						ele: nav.activePoints[0].ele,
						mode: "trail" as const,
					}
				: null;

	const navLayerManager = new LayerManager(map, {
		salvamontOptions: {
			getUserContext,
			onRouteToPoint: opts.onRouteToSalvamont,
			locale: opts.getLocaleCode(),
		},
	});
	nav.activeOverlays = {
		avalancheSlope: Boolean(navLayerManager.state.overlays.avalancheSlope),
		solarShadows: Boolean(navLayerManager.state.overlays.solarShadows),
	};
	map.addControl(
		new StyleSwitcherControl({
			styles: baseMapStyles,
			onchange: (nextState) => {
				if (nextState.base !== navLayerManager.state.base) {
					mapController.setStyleReady(false);
				}
				nav.activeOverlays = {
					avalancheSlope: Boolean(nextState.overlays.avalancheSlope),
					solarShadows: Boolean(nextState.overlays.solarShadows),
				};
				if (nextState.overlays.solarShadows) {
					const center = map.getCenter();
					const sun = getSunPosition(
						nav.simulatedTimeMs ?? Date.now(),
						center.lat,
						center.lng,
					);
					setTerrainShadeSunVector(sun.azimuthDeg, sun.altitudeDeg);
				}
				navLayerManager.update(JSON.parse(JSON.stringify(nextState)));
			},
			state: JSON.parse(JSON.stringify(navLayerManager.state)),
		}),
		"top-right",
	);

	const locationPuck = new LocationPuckMarker();
	locationPuck.attach(map);
	const accuracyLayer = new AccuracyLayer();
	accuracyLayer.attach(map);

	let navSalvamontLayer: SalvamontLayer | null = null;
	const onStyleReady = () => {
		mapController.setStyleReady(true);
		navLayerManager.syncActiveOverlays({ skipSalvamont: true });
		if (navLayerManager.state.overlays.salvamont) {
			if (!navSalvamontLayer) {
				navSalvamontLayer = new SalvamontLayer(map, {
					getUserContext,
					onRouteToPoint: opts.onRouteToSalvamont,
					locale: opts.getLocaleCode(),
				});
			} else {
				navSalvamontLayer.ensureImagesLoaded();
			}
			navLayerManager.addLayer("salvamont", navSalvamontLayer);
		}
		mapController.resetLayerCachesForStyleReload();
		mapController.ensureBaseNavSourcesAndLayers(nav.activePoints);
		opts.onSyncNavGeoJson();
		mapController.syncStartEndMarkers(nav.activePoints);
		opts.onSyncLiveOverlays();
	};

	map.on("style.load", onStyleReady);
	map.on("styledata", () => {
		if (map.isStyleLoaded()) onStyleReady();
	});
	map.on("load", () => {
		map.resize();
		onStyleReady();
		mapController.updateFollowCamera({
			isFollowing: nav.isFollowing,
			is3D: nav.is3D,
			sheetExpanded: nav.sheetExpanded,
			latestFix: opts.getLatestFix(),
			activePoints: nav.activePoints,
			heading: opts.getResolveHeadingDeg(),
			forceZoom: true,
			duration: 0,
		});
	});
	map.on("dragstart", (e) => {
		if (!mapController.isProgrammatic() && e.originalEvent) {
			nav.isFollowing = false;
		}
	});

	let resizeObserver: ResizeObserver | null = null;
	if (typeof ResizeObserver !== "undefined") {
		resizeObserver = new ResizeObserver(() => map.resize());
		resizeObserver.observe(opts.container);
	}

	return { locationPuck, accuracyLayer, resizeObserver };
}

export function mountNavRuntime(opts: {
	browser: boolean;
	trail: Trail;
	urlGroupParam: string | null;
	tilesets?: Array<{ name: string; url: string }>;
	mapContainer: HTMLDivElement | undefined;
	nav: NavPageState;
	demTileGrid: DemTileGrid;
	mapController: NavMapController;
	gpsController: NavGpsController;
	liveController: NavLiveController;
	getLocaleCode: () => string;
	setCachedBasePoints: (pts: ReturnType<typeof buildBasePoints>) => void;
	onMapHandlesReady: (h: {
		locationPuck: LocationPuckMarker;
		accuracyLayer: AccuracyLayer;
		compassSensor: CompassSensor;
	}) => void;
	syncNavGeoJson: () => void;
}) {
	const { nav, trail, gpsController, liveController, mapController } = opts;
	gpsController.init();
	const base = buildBasePoints(trail);
	opts.setCachedBasePoints(base);
	const restored = loadPersistedNavSession(opts.browser, trail.id);
	if (restored) {
		nav.paused = restored.paused;
		nav.offTrailMode = restored.offTrailMode ?? "min-climb";
	}
	gpsController.rebuildRouteEngines(base, restored?.reversed ?? false);
	persistNavSession(opts.browser, trail.id, {
		reversed: nav.reversed,
		paused: nav.paused,
		offTrailMode: nav.offTrailMode,
	});

	if (base.length > 0) {
		void gpsController.getTerrainClient()?.setTrack(nav.activePoints, true);
	}
	if (!trail.expand?.gpx && !trail.expand?.gpx_data && trail.gpx) {
		void fetchGPX(trail).then(async (xml) => {
			const tc = gpsController.getTerrainClient();
			if (!xml || !tc) return;
			const pts3d = await tc.parseGpxText(xml);
			if (pts3d.length >= 2) {
				opts.setCachedBasePoints(pts3d);
				gpsController.rebuildRouteEngines(pts3d, nav.reversed);
				mapController.markRouteDirty();
				await tc.setTrack(nav.activePoints, true);
				opts.syncNavGeoJson();
				mapController.syncStartEndMarkers(nav.activePoints);
			}
		});
	}

	let mapResizeObserver: ResizeObserver | null = null;
	let locationPuck: LocationPuckMarker | null = null;
	let accuracyLayer: AccuracyLayer | null = null;
	if (opts.mapContainer) {
		const mounted = mountNavMapInstance({
			container: opts.mapContainer,
			trail,
			nav,
			tilesets: opts.tilesets,
			demTileGrid: opts.demTileGrid,
			mapController,
			getLocaleCode: opts.getLocaleCode,
			getLatestFix: () => gpsController.getLatestFix(),
			getResolveHeadingDeg: () => gpsController.resolveHeadingDeg(),
			onRouteToSalvamont: liveController.handleRouteToSalvamont,
			onSyncNavGeoJson: opts.syncNavGeoJson,
			onSyncLiveOverlays: liveController.syncLiveMapOverlays,
		});
		locationPuck = mounted.locationPuck;
		accuracyLayer = mounted.accuracyLayer;
		mapResizeObserver = mounted.resizeObserver;
	}

	const compassSensor = new CompassSensor();
	compassSensor.start((r) => gpsController.handleCompassReading(r.heading, r.accuracy));
	if (locationPuck && accuracyLayer) {
		opts.onMapHandlesReady({ locationPuck, accuracyLayer, compassSensor });
	}

	let removeIosCompassGesture: (() => void) | null = null;
	if (
		typeof window !== "undefined" &&
		typeof DeviceOrientationEvent !== "undefined" &&
		typeof (DeviceOrientationEvent as unknown as { requestPermission?: () => Promise<string> })
			.requestPermission === "function"
	) {
		const onFirstGesture = () => {
			void compassSensor.requestPermissionFromGesture().then((granted) => {
				if (granted) {
					compassSensor.start((r) =>
						gpsController.handleCompassReading(r.heading, r.accuracy),
					);
				}
			});
		};
		window.addEventListener("click", onFirstGesture, { capture: true, once: true });
		removeIosCompassGesture = () =>
			window.removeEventListener("click", onFirstGesture, { capture: true });
	}

	gpsController.rebindGeolocationWatch(true);

	const handleDeviceMotion = (ev: DeviceMotionEvent) => {
		const pg = gpsController.getPowerGovernor();
		if (!pg || pg.currentState !== "stationary_cabana_sleep" || !ev.acceleration) return;
		if (
			pg.ingestLinearAcceleration(
				ev.acceleration.x,
				ev.acceleration.y,
				ev.acceleration.z,
				Date.now(),
			)
		) {
			gpsController.rebindGeolocationWatch(true);
		}
	};
	if (typeof window !== "undefined") {
		window.addEventListener("devicemotion", handleDeviceMotion, { passive: true });
	}

	let wakeLock: WakeLockSentinel | null = null;
	const acquireWakeLock = async () => {
		try {
			if (typeof navigator !== "undefined" && navigator.wakeLock?.request) {
				wakeLock = await navigator.wakeLock.request("screen");
			}
		} catch {
			// Screen wake lock is best-effort
		}
	};
	void acquireWakeLock();

	const savedGroup = getSavedGroupSession(trail.id);
	if (savedGroup?.displayName) nav.savedGroupName = savedGroup.displayName;
	const urlGroupCode = normalizeGroupCode(opts.urlGroupParam);
	const initialGroupCode = urlGroupCode ?? savedGroup?.code ?? null;

	const handleVisibilityChange = () => {
		if (typeof document === "undefined") return;
		if (document.visibilityState === "visible") {
			void acquireWakeLock();
			compassSensor.start((r) => gpsController.handleCompassReading(r.heading, r.accuracy));
			if (!liveController.getStreamHandle()) {
				liveController.openNavLiveStream(initialGroupCode);
			}
			void liveController.triggerHeartbeatNow(true);
		} else if (document.visibilityState === "hidden") {
			compassSensor.stop();
			liveController.closeStream();
			if (gpsController.getLatestFix()) void clearHeartbeat();
		}
	};
	const handlePageHide = () => {
		if (gpsController.getLatestFix()) void clearHeartbeat();
	};
	if (typeof document !== "undefined") {
		document.addEventListener("visibilitychange", handleVisibilityChange);
	}
	if (typeof window !== "undefined") {
		window.addEventListener("pagehide", handlePageHide);
	}

	nav.votedReportMap = getVotedReportsMap();
	if (
		typeof window !== "undefined" &&
		typeof navigator !== "undefined" &&
		"serviceWorker" in navigator &&
		"PushManager" in window &&
		"Notification" in window
	) {
		nav.pushSupported = true;
		if (Notification.permission === "granted") {
			void subscribeWebPushIfSupported(trail.lat ?? null, trail.lon ?? null, trail.id, {
				requestPermission: false,
			}).then((res) => {
				if (res === "subscribed") nav.pushSubscribed = true;
			});
		}
	}

	if (trail.id) {
		void fetchTrailLiveSummary(trail.id, {
			lat: trail.lat ?? null,
			lon: trail.lon ?? null,
		}).then((sum) => {
			if (!sum) return;
			if (nav.activeHikersCount === null) nav.activeHikersCount = sum.activeHikers30m;
			if (nav.liveReports.length === 0) nav.liveReports = sum.reports;
			if (nav.liveSosAlerts.length === 0) {
				liveController.ingestSosListWithTone(sum.sosAlerts);
			}
		});
	}

	const heartbeatTimer = setInterval(() => {
		if (typeof document === "undefined" || document.visibilityState === "visible") {
			void liveController.triggerHeartbeatNow(false);
		}
	}, 45_000);
	const coastingTimer = setInterval(() => {
		if (typeof document === "undefined" || document.visibilityState === "visible") {
			gpsController.runCoastingTick(Date.now());
		}
	}, 1_000);
	const groupPingTimer = setInterval(() => {
		if (typeof document === "undefined" || document.visibilityState === "visible") {
			void liveController.triggerGroupPingIfDue(false);
		}
	}, 6_000);

	liveController.openNavLiveStream(initialGroupCode);

	if (urlGroupCode) {
		void joinLiveGroup(urlGroupCode, {
			displayName: savedGroup?.displayName || "Drumeț",
			trailId: trail.id,
			inNavigation: true,
		}).then((joined) => {
			if (joined) {
				nav.groupSession = joined;
				liveController.getStreamHandle()?.updateGroupCode(joined.code);
			}
		});
	} else if (savedGroup?.code) {
		void fetchLiveGroup(savedGroup.code).then((fetched) => {
			if (fetched) {
				nav.groupSession = fetched;
				liveController.getStreamHandle()?.updateGroupCode(fetched.code);
			}
		});
	}

	gpsController.registerTestHook();

	return {
		timers: { heartbeatTimer, coastingTimer, groupPingTimer },
		cleanup: () => {
			mapResizeObserver?.disconnect();
			removeIosCompassGesture?.();
			if (typeof document !== "undefined") {
				document.removeEventListener("visibilitychange", handleVisibilityChange);
			}
			if (typeof window !== "undefined") {
				window.removeEventListener("pagehide", handlePageHide);
				window.removeEventListener("devicemotion", handleDeviceMotion);
			}
			void wakeLock?.release().catch(() => {});
		},
	};
}
