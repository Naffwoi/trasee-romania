import type { GsmSignalRecommendation } from "#lib/emergency/gsm_viewshed.ts";
import { setTerrainShadeSunVector } from "#lib/map/terrain_intel_protocol.ts";
import {
	extractMapLibreObstacles,
	type DirectRescueRouteResult,
	type NavMatchResult,
	type NavTrackPoint,
	type ObstaclePolygon,
	type OffTrailPoint,
	type OffTrailRerouteResult,
} from "#lib/navigation/index.ts";
import type { BreadcrumbBuffer } from "#lib/navigation/breadcrumb_buffer.ts";
import {
	EMPTY_FC,
	LAYER_ACCESS_CASING,
	LAYER_ACCESS_LINE,
	LAYER_BREADCRUMB,
	LAYER_GSM_LOS,
	LAYER_OFFTRAIL_CASING,
	LAYER_OFFTRAIL_LINE,
	LAYER_REJOIN_POINT,
	LAYER_RESCUE_CASING,
	LAYER_RESCUE_LINE,
	LAYER_UPCOMING,
	LAYER_UPCOMING_CASING,
	LAYER_WALKED,
	SRC_ACCESS,
	SRC_BREADCRUMB,
	SRC_GSM_LOS,
	SRC_OFFTRAIL,
	SRC_REJOIN,
	SRC_RESCUE,
	SRC_ROUTE,
} from "#lib/navigation/nav_session_util.ts";
import { getSunPosition } from "#lib/navigation/sun_calc.ts";
import type { FeatureCollection } from "geojson";
import * as M from "maplibre-gl";

function makeEndpointDot(bgColor: string): HTMLDivElement {
	const el = document.createElement("div");
	el.style.cssText = `width:14px;height:14px;border-radius:9999px;background:${bgColor};border:2.5px solid #ffffff;box-shadow:0 2px 6px rgba(0,0,0,0.35);pointer-events:none;`;
	return el;
}

export interface NavMapSyncState {
	activePoints: NavTrackPoint[];
	alongTrackMeters: number;
	reroute: OffTrailRerouteResult | null;
	accessRoutePoints: OffTrailPoint[] | null;
	accessRouteActive: boolean;
	activeRescueRoute: DirectRescueRouteResult | null;
	activeSignalTarget: GsmSignalRecommendation | null;
	liveUserPos: { lat: number; lon: number } | null;
}

export function createNavMapController(breadcrumbBuffer: BreadcrumbBuffer) {
	let map: M.Map | null = null;
	let styleReady = false;
	let isProgrammaticMove = false;
	let hasCenteredOnUser = false;
	let breadcrumbForceSync = false;
	let routeSourceDirty = true;
	let lastPaintedProgressRatio = -1;
	let lastSyncedRerouteRef: OffTrailRerouteResult | null | undefined = undefined;
	let lastSyncedAccessRef: OffTrailPoint[] | null | undefined = undefined;
	let lastSyncedAccessActive: boolean | undefined = undefined;
	let lastSyncedRescueRef: DirectRescueRouteResult | null | undefined = undefined;
	let startMarker: M.Marker | null = null;
	let endMarker: M.Marker | null = null;

	function isStyleReady(): boolean {
		if (!map) return false;
		if (styleReady) return true;
		try {
			const hasStyle = typeof map.getStyle === "function" ? Boolean(map.getStyle()) : false;
			if (hasStyle && (map.isStyleLoaded() || map.loaded())) {
				styleReady = true;
				return true;
			}
			return false;
		} catch {
			return false;
		}
	}

	function buildFullRouteGeoJson(activePoints: NavTrackPoint[]): FeatureCollection {
		if (activePoints.length < 2) return EMPTY_FC;
		return {
			type: "FeatureCollection",
			features: [
				{
					type: "Feature",
					properties: {},
					geometry: {
						type: "LineString",
						coordinates: activePoints.map((p) => [p.lon, p.lat]),
					},
				},
			],
		};
	}

	function applyRouteProgressGradient(activePoints: NavTrackPoint[], alongTrackMeters: number) {
		if (!map || !isStyleReady() || activePoints.length < 2) return;
		const total = activePoints[activePoints.length - 1].distanceM;
		const ratio = total > 0 ? Math.max(0, Math.min(1, alongTrackMeters / total)) : 0;
		if (Math.abs(ratio - lastPaintedProgressRatio) < 0.0002) return;
		lastPaintedProgressRatio = ratio;

		if (ratio <= 0.0005) {
			map.setPaintProperty(LAYER_WALKED, "line-gradient", [
				"interpolate",
				["linear"],
				["line-progress"],
				0,
				"rgba(138,154,148,0)",
				1,
				"rgba(138,154,148,0)",
			]);
			map.setPaintProperty(LAYER_UPCOMING_CASING, "line-gradient", [
				"interpolate",
				["linear"],
				["line-progress"],
				0,
				"#ffffff",
				1,
				"#ffffff",
			]);
			map.setPaintProperty(LAYER_UPCOMING, "line-gradient", [
				"interpolate",
				["linear"],
				["line-progress"],
				0,
				"#1F5A4E",
				1,
				"#1F5A4E",
			]);
			return;
		}
		if (ratio >= 0.9995) {
			map.setPaintProperty(LAYER_WALKED, "line-gradient", [
				"interpolate",
				["linear"],
				["line-progress"],
				0,
				"#8A9A94",
				1,
				"#8A9A94",
			]);
			map.setPaintProperty(LAYER_UPCOMING_CASING, "line-gradient", [
				"interpolate",
				["linear"],
				["line-progress"],
				0,
				"rgba(255,255,255,0)",
				1,
				"rgba(255,255,255,0)",
			]);
			map.setPaintProperty(LAYER_UPCOMING, "line-gradient", [
				"interpolate",
				["linear"],
				["line-progress"],
				0,
				"rgba(31,90,78,0)",
				1,
				"rgba(31,90,78,0)",
			]);
			return;
		}
		map.setPaintProperty(LAYER_WALKED, "line-gradient", [
			"step",
			["line-progress"],
			"#8A9A94",
			ratio,
			"rgba(138,154,148,0)",
		]);
		map.setPaintProperty(LAYER_UPCOMING_CASING, "line-gradient", [
			"step",
			["line-progress"],
			"rgba(255,255,255,0)",
			ratio,
			"#ffffff",
		]);
		map.setPaintProperty(LAYER_UPCOMING, "line-gradient", [
			"step",
			["line-progress"],
			"rgba(31,90,78,0)",
			ratio,
			"#1F5A4E",
		]);
	}

	function ensureBaseNavSourcesAndLayers(activePoints: NavTrackPoint[]) {
		if (!map || !isStyleReady()) return;
		try {
			if (!map.getSource(SRC_ROUTE)) {
				map.addSource(SRC_ROUTE, {
					type: "geojson",
					data: buildFullRouteGeoJson(activePoints),
					lineMetrics: true,
				});
				routeSourceDirty = false;
				lastPaintedProgressRatio = -1;
			}
			for (const srcId of [
				SRC_BREADCRUMB,
				SRC_OFFTRAIL,
				SRC_REJOIN,
				SRC_RESCUE,
				SRC_ACCESS,
				SRC_GSM_LOS,
			]) {
				if (!map.getSource(srcId)) {
					map.addSource(srcId, { type: "geojson", data: EMPTY_FC });
				}
			}
			if (!map.getLayer(LAYER_GSM_LOS)) {
				map.addLayer({
					id: LAYER_GSM_LOS,
					type: "line",
					source: SRC_GSM_LOS,
					layout: { "line-cap": "round", "line-join": "round" },
					paint: { "line-color": "#4A9183", "line-width": 3, "line-dasharray": [2, 2] },
				});
			}
			if (!map.getLayer(LAYER_WALKED)) {
				map.addLayer({
					id: LAYER_WALKED,
					type: "line",
					source: SRC_ROUTE,
					layout: { "line-cap": "round", "line-join": "round" },
					paint: { "line-color": "#8A9A94", "line-width": 5 },
				});
			}
			if (!map.getLayer(LAYER_UPCOMING_CASING)) {
				map.addLayer({
					id: LAYER_UPCOMING_CASING,
					type: "line",
					source: SRC_ROUTE,
					layout: { "line-cap": "round", "line-join": "round" },
					paint: { "line-color": "#ffffff", "line-width": 9 },
				});
			}
			if (!map.getLayer(LAYER_UPCOMING)) {
				map.addLayer({
					id: LAYER_UPCOMING,
					type: "line",
					source: SRC_ROUTE,
					layout: { "line-cap": "round", "line-join": "round" },
					paint: { "line-color": "#1F5A4E", "line-width": 5 },
				});
			}
			if (!map.getLayer(LAYER_BREADCRUMB)) {
				map.addLayer({
					id: LAYER_BREADCRUMB,
					type: "line",
					source: SRC_BREADCRUMB,
					layout: { "line-cap": "round", "line-join": "round" },
					paint: { "line-color": "#4A9183", "line-width": 3 },
				});
			}
		} catch {
			// Transient style teardown; style.load will re-hydrate
		}
	}

	function syncLineOverlayLayer(
		srcId: string,
		casingId: string,
		lineId: string,
		pts: Array<{ lon: number; lat: number }> | null,
		paint: { color: string; width: number; casingWidth: number; dasharray: number[] },
		properties: Record<string, unknown> = {},
	) {
		if (!map) return;
		const src = map.getSource(srcId) as M.GeoJSONSource | undefined;
		if (pts && pts.length >= 2) {
			src?.setData({
				type: "FeatureCollection",
				features: [
					{
						type: "Feature",
						properties,
						geometry: { type: "LineString", coordinates: pts.map((p) => [p.lon, p.lat]) },
					},
				],
			});
			if (!map.getLayer(casingId)) {
				map.addLayer({
					id: casingId,
					type: "line",
					source: srcId,
					layout: { "line-cap": "round", "line-join": "round" },
					paint: { "line-color": "#ffffff", "line-width": paint.casingWidth },
				});
			}
			if (!map.getLayer(lineId)) {
				map.addLayer({
					id: lineId,
					type: "line",
					source: srcId,
					layout: { "line-cap": "round", "line-join": "round" },
					paint: {
						"line-color": paint.color,
						"line-width": paint.width,
						"line-dasharray": paint.dasharray,
					},
				});
			}
		} else {
			for (const id of [lineId, casingId]) {
				if (map.getLayer(id)) map.removeLayer(id);
			}
			src?.setData(EMPTY_FC);
		}
	}

	function syncOffTrailLayers(activeReroute: OffTrailRerouteResult | null) {
		if (!map || !isStyleReady() || activeReroute === lastSyncedRerouteRef) return;
		lastSyncedRerouteRef = activeReroute;
		try {
			const rejoinSrc = map.getSource(SRC_REJOIN) as M.GeoJSONSource | undefined;
			const activePts = activeReroute && activeReroute.points.length >= 2 ? activeReroute.points : null;
			syncLineOverlayLayer(
				SRC_OFFTRAIL,
				LAYER_OFFTRAIL_CASING,
				LAYER_OFFTRAIL_LINE,
				activePts,
				{ color: "#4A9183", width: 3.5, casingWidth: 6.5, dasharray: [2, 1.4] },
				activeReroute ? { mode: activeReroute.mode } : {},
			);
			if (activePts && activeReroute) {
				rejoinSrc?.setData({
					type: "FeatureCollection",
					features: [
						{
							type: "Feature",
							properties: {},
							geometry: {
								type: "Point",
								coordinates: [activeReroute.rejoinLon, activeReroute.rejoinLat],
							},
						},
					],
				});
				if (!map.getLayer(LAYER_REJOIN_POINT)) {
					map.addLayer({
						id: LAYER_REJOIN_POINT,
						type: "circle",
						source: SRC_REJOIN,
						paint: {
							"circle-radius": 6.5,
							"circle-color": "#1F5A4E",
							"circle-stroke-color": "#ffffff",
							"circle-stroke-width": 2.5,
						},
					});
				}
			} else {
				if (map.getLayer(LAYER_REJOIN_POINT)) map.removeLayer(LAYER_REJOIN_POINT);
				rejoinSrc?.setData(EMPTY_FC);
			}
		} catch {
			// Ignore during style swap
		}
	}

	function syncAccessRouteLayers(pts: OffTrailPoint[] | null, accessRouteActive: boolean) {
		if (!map || !isStyleReady()) return;
		if (pts === lastSyncedAccessRef && accessRouteActive === lastSyncedAccessActive) return;
		lastSyncedAccessRef = pts;
		lastSyncedAccessActive = accessRouteActive;
		try {
			syncLineOverlayLayer(
				SRC_ACCESS,
				LAYER_ACCESS_CASING,
				LAYER_ACCESS_LINE,
				accessRouteActive && pts && pts.length >= 2 ? pts : null,
				{ color: "#1F5A4E", width: 3.5, casingWidth: 6.5, dasharray: [2, 1.4] },
			);
		} catch {
			// Ignore during style swap
		}
	}

	function syncRescueLayers(rescue: DirectRescueRouteResult | null) {
		if (!map || !isStyleReady() || rescue === lastSyncedRescueRef) return;
		lastSyncedRescueRef = rescue;
		try {
			syncLineOverlayLayer(
				SRC_RESCUE,
				LAYER_RESCUE_CASING,
				LAYER_RESCUE_LINE,
				rescue && rescue.points.length >= 2 ? rescue.points : null,
				{ color: "#B62F24", width: 5.5, casingWidth: 9.5, dasharray: [2.2, 1.3] },
				rescue ? { mode: rescue.mode } : {},
			);
		} catch {
			// Ignore during style teardown
		}
	}

	return {
		getMap: () => map,
		setMap: (nextMap: M.Map | null) => (map = nextMap),
		setStyleReady: (ready: boolean) => (styleReady = ready),
		isProgrammatic: () => isProgrammaticMove,
		hasCentered: () => hasCenteredOnUser,
		markCentered: () => (hasCenteredOnUser = true),
		markRouteDirty() {
			routeSourceDirty = true;
			lastPaintedProgressRatio = -1;
		},
		resetLayerCachesForStyleReload() {
			routeSourceDirty = true;
			lastPaintedProgressRatio = -1;
			breadcrumbForceSync = true;
			lastSyncedRerouteRef = undefined;
			lastSyncedAccessRef = undefined;
			lastSyncedRescueRef = undefined;
		},
		refreshSolarShadowsRasterUrl(tsMs: number) {
			if (!map) return;
			const center = map.getCenter();
			const sun = getSunPosition(tsMs, center.lat, center.lng);
			const q = setTerrainShadeSunVector(sun.azimuthDeg, sun.altitudeDeg);
			const src = map.getSource("solarShadows") as
				| (M.RasterTileSource & { setTiles?: (t: string[]) => void })
				| undefined;
			src?.setTiles?.([`terrain-shade://{z}/{x}/{y}?${q}`]);
		},
		runProgrammaticCamera(fn: () => void) {
			isProgrammaticMove = true;
			try {
				fn();
			} finally {
				isProgrammaticMove = false;
			}
		},
		updateFollowCamera(params: {
			isFollowing: boolean;
			is3D: boolean;
			sheetExpanded: boolean;
			latestFix: { lat: number; lon: number } | null;
			activePoints: NavTrackPoint[];
			heading: number | null;
			forceZoom?: boolean;
			duration?: number;
		}) {
			if (!map || !params.isFollowing) return;
			const target = params.latestFix
				? ([params.latestFix.lon, params.latestFix.lat] as [number, number])
				: params.activePoints.length > 0
					? ([params.activePoints[0].lon, params.activePoints[0].lat] as [number, number])
					: null;
			if (!target) return;
			const zoom =
				params.forceZoom || !hasCenteredOnUser ? 16.2 : Math.max(15.2, map.getZoom());
			isProgrammaticMove = true;
			try {
				map.easeTo({
					center: target,
					zoom,
					pitch: params.is3D ? 50 : 0,
					bearing: params.heading ?? map.getBearing(),
					padding: {
						top: 112,
						left: 16,
						right: 16,
						bottom: params.sheetExpanded ? 250 : 112,
					},
					duration: params.duration ?? (hasCenteredOnUser ? 280 : 0),
				});
			} finally {
				isProgrammaticMove = false;
			}
		},
		syncStartEndMarkers(activePoints: NavTrackPoint[]) {
			startMarker?.remove();
			endMarker?.remove();
			startMarker = null;
			endMarker = null;
			if (!map || activePoints.length < 2) return;
			const first = activePoints[0];
			const last = activePoints[activePoints.length - 1];
			startMarker = new M.Marker({ element: makeEndpointDot("#1F5A4E"), anchor: "center" })
				.setLngLat([first.lon, first.lat])
				.addTo(map);
			endMarker = new M.Marker({ element: makeEndpointDot("#142420"), anchor: "center" })
				.setLngLat([last.lon, last.lat])
				.addTo(map);
		},
		ensureBaseNavSourcesAndLayers,
		syncNavGeoJson(state: NavMapSyncState) {
			if (!map || !isStyleReady()) return;
			ensureBaseNavSourcesAndLayers(state.activePoints);
			try {
				if (routeSourceDirty) {
					(map.getSource(SRC_ROUTE) as M.GeoJSONSource | undefined)?.setData(
						buildFullRouteGeoJson(state.activePoints),
					);
					routeSourceDirty = false;
					lastPaintedProgressRatio = -1;
				}
				applyRouteProgressGradient(state.activePoints, state.alongTrackMeters);

				const nowSyncMs = Date.now();
				if (breadcrumbBuffer.shouldSync(nowSyncMs, breadcrumbForceSync)) {
					breadcrumbForceSync = false;
					breadcrumbBuffer.markSynced(nowSyncMs);
					(map.getSource(SRC_BREADCRUMB) as M.GeoJSONSource | undefined)?.setData(
						breadcrumbBuffer.toFeatureCollection(),
					);
				}

				syncOffTrailLayers(state.reroute);
				syncAccessRouteLayers(state.accessRoutePoints, state.accessRouteActive);
				syncRescueLayers(state.activeRescueRoute);
				const losSrc = map.getSource(SRC_GSM_LOS) as M.GeoJSONSource | undefined;
				if (losSrc) {
					const origin = state.liveUserPos ?? state.activePoints[0] ?? null;
					if (state.activeSignalTarget && origin) {
						losSrc.setData({
							type: "FeatureCollection",
							features: [
								{
									type: "Feature",
									properties: {},
									geometry: {
										type: "LineString",
										coordinates: [
											[origin.lon, origin.lat],
											[
												state.activeSignalTarget.targetLon,
												state.activeSignalTarget.targetLat,
											],
										],
									},
								},
							],
						});
					} else {
						losSrc.setData(EMPTY_FC);
					}
				}
			} catch {
				// Ignore transient map teardown
			}
		},
		gatherCorridorObstacles(
			userLat: number,
			userLon: number,
			matched: NavMatchResult,
			customObstacles: ObstaclePolygon[] | null,
		) {
			const padDeg = 0.008;
			const bbox: [number, number, number, number] = [
				Math.min(userLon, matched.matchedLon) - padDeg,
				Math.min(userLat, matched.matchedLat) - padDeg,
				Math.max(userLon, matched.matchedLon) + padDeg,
				Math.max(userLat, matched.matchedLat) + padDeg,
			];
			const extracted = extractMapLibreObstacles(
				map as unknown as Parameters<typeof extractMapLibreObstacles>[0],
				bbox,
			);
			const obstacles = customObstacles
				? [...customObstacles, ...extracted.obstacles]
				: extracted.obstacles;
			return { obstacles, preferredPaths: extracted.preferredPaths };
		},
		destroy() {
			startMarker?.remove();
			endMarker?.remove();
			startMarker = null;
			endMarker = null;
		},
	};
}

export type NavMapController = ReturnType<typeof createNavMapController>;
