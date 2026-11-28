<script lang="ts">
    import { page } from "$app/state";
    import directionCaret from "#lib/assets/svgs/caret-right-solid.svg";
    import type { Trail } from "#lib/models/trail.ts";
    import { theme } from "#lib/stores/theme_store.ts";
    import { createPopupFromTrail, FontawesomeMarker } from "#lib/util/maplibre_util.ts";
    import { CaretLayer } from "#lib/vendor/maplibre-layer-manager/caret-layer.ts";
    import { absolutizeStyleTransform, baseMapStyles } from "#lib/vendor/maplibre-layer-manager/layers.ts";
    import { LayerManager, normalizeMapState } from "#lib/vendor/maplibre-layer-manager/maplibre-layer-manager.ts";
    import { TrailLayer } from "#lib/vendor/maplibre-layer-manager/trail-layer.ts";
    import type { UserLocationControl } from "#lib/vendor/maplibre-user-location/user-location-control.ts";
    import type { FeatureCollection, GeoJSON } from "geojson";
    import * as M from "maplibre-gl";
    import "maplibre-gl/dist/maplibre-gl.css";
    import "#lib/util/maplibre_worker.ts";
    import { _, locale } from "svelte-i18n";
    import { onDestroy, onMount, untrack } from "svelte";
    import { attachBaseMapControls, createDirectionCaretLoader } from "./maplibre/map_controls_setup";
    import {
        buildMapData, getBboxTupleFromGpxMap, hashStringToIndex,
        hasTrailDetails, hasTrailElevationData, TRAIL_COLORS,
    } from "./maplibre/map_data";
    import {
        addStartEndMarkersToTrailLayer, buildMapLocale, createHoverHighlightMarker,
        mountClusterLayerOnMap, mountPreviewLayerOnMap, resolveEpcThemeColors,
        shouldCloseClusterPopupOnMove, syncWaypointMarkersOnMap,
    } from "./maplibre/map_layers_helpers";
    import { createMapPresenceController, type MapPresenceController } from "./maplibre/map_presence";
    import type { MapWithElevationProps } from "./maplibre/map_props";
    import { syncSelectedPreviewRouteOnMap } from "./maplibre/selected_preview_controller";

    let {
        trails = [], serverClusters = undefined, waypoints = [], markers = $bindable([]),
        map = $bindable(), drawing = false, displayWaypoints = true, showElevation = true,
        showInfoPopup = false, showClusterPopups = true, showGrid = false, showStyleSwitcher = true,
        showFullscreen = false, showTerrain = false, enable3D = false, onToggle3D = undefined, controlLayout = "legacy",
        scalePosition = "top-left", fitBounds = "instant",
        elevationProfileContainer = undefined, mapOptions = undefined, activeTrail = $bindable(0),
        clusterTrails = false, onmarkerdragend, onsegmentdragend, onsegmentclick, onselect, onunselect,
        onfullscreen, onmoveend, onzoom, onclick, oncontextmenu, oninit, onlocationerror,
        autoGeolocateOnDrawing = false, buildPoiAnchorAction = undefined, selectedPreviewTrail = null,
        onTrailPinSelect = undefined, onMapBackgroundClick = undefined, mobileChrome = false,
        hideTrailRoute = false, fitPaddingBottom = 16, onElevationMove = undefined, onElevationSummary = undefined,
    }: MapWithElevationProps = $props();

    type ElevationProfileControlInstance = InstanceType<
        Awaited<ReturnType<typeof loadElevationProfileControlModule>>["ElevationProfileControl"]
    >;

    let mapContainer: HTMLDivElement;
    let epc: ElevationProfileControlInstance | undefined;
    let graticule: M.IControl | undefined;
    let graticuleRequested = false;
    let terrainControlAdded = false;
    let terrainLayerLoading = false;
    let terrain3DControl: { setActive: (active: boolean) => void } | undefined;
    let layerManager: LayerManager;
    let scale: { control: M.ScaleControl; position: M.ControlPosition } | undefined = $state.raw();
    $effect(() => {
        if (map && scale && controlLayout === "legacy" && scalePosition !== scale.position) {
            map.removeControl(scale.control);
            map.addControl(scale.control, scalePosition);
            scale.position = scalePosition;
        }
    });

    let elevationMarker: FontawesomeMarker;
    let draggingSegment: number | null = null;
    let hoveringTrail = false;
    let mapLoaded = $state(false);
    let terrainEnabled: boolean | null = null;
    let elevationProfileVisibilityPreference: boolean | null = null;
    let clusterPopup: M.Popup | null = null;
    let clusterPopupTrail: string | undefined;
    let clusterHighlight: M.Marker | undefined;

    $effect(() => {
        const popups = showClusterPopups;
        untrack(() => {
            clusterHighlight?.remove();
            if (!popups) { clusterPopup?.remove(); map?.off("mousemove", unHighlightClusterDistanceNotifier); }
        });
    });

    let mapData = $derived(buildMapData(trails, serverClusters, clusterTrails));
    let gpxDataMap = $derived(mapData[0]);
    let clusterData = $derived(mapData[1]);
    let previewData = $derived(mapData[2]);

    $effect(() => { mapData; if (map && mapLoaded) untrack(() => initMap(map?.loaded() ?? false)); });
    $effect(() => { adjustTrailFocus(activeTrail); });
    $effect(() => { toggleEpcTheme(); });
    $effect(() => {
        if (drawing && map && layerManager) untrack(() => startDrawing());
        else if (map && layerManager) untrack(() => stopDrawing());
    });
    $effect(() => {
        if (showGrid && map) {
            if (!graticule && !graticuleRequested) {
                graticuleRequested = true;
                void import("#lib/vendor/maplibre-graticule/maplibre-graticule.ts").then(({ default: MaplibreGraticule }) => {
                    if (!map || graticule) return;
                    graticule = new MaplibreGraticule({
                        minZoom: 0, maxZoom: 20, showLabels: true, labelType: "hdms",
                        labelSize: 10, labelColor: "#858585", longitudePosition: "top",
                        latitudePosition: "right", paint: { "line-opacity": 0.8, "line-color": "rgba(0,0,0,0.2)" },
                    });
                    if (showGrid) map.addControl(graticule);
                });
            } else if (graticule && !map.hasControl(graticule)) {
                map.addControl(graticule);
            }
        } else if (graticule && map && map.hasControl(graticule)) {
            map.removeControl(graticule);
        }
    });
    $effect(() => {
        const active3D = enable3D;
        terrain3DControl?.setActive(active3D);
        const ready = mapLoaded;
        if (!ready || !map || !layerManager) return;
        untrack(() => {
            if (active3D) {
                void ensureTerrainLayerAndControl(true);
            } else {
                if (map?.getTerrain()) map.setTerrain(null);
                if ((map?.getPitch() ?? 0) > 0) map?.easeTo({ pitch: 0, duration: 400 });
            }
        });
    });
    $effect(() => {
        waypoints; displayWaypoints;
        untrack(() => { syncWaypointMarkers(); refreshElevationProfile(); });
    });

    async function ensureTerrainLayerAndControl(activate3D: boolean) {
        if (!map || !layerManager) return;
        const configuredTerrain = page.data.settings?.terrain?.terrain;
        if (!configuredTerrain && activate3D && map.getSource("hillshadeSource")) {
            if (!map.getTerrain()) map.setTerrain({ source: "hillshadeSource", exaggeration: 1.3 });
            if (map.getPitch() < 30) map.easeTo({ pitch: 55, duration: 450 });
            return;
        }
        const terrainUrl = configuredTerrain || (activate3D ? "https://tiles.mapterhorn.com/tilejson.json" : "");
        if (!terrainUrl) return;
        if (!terrainLayerLoading && !layerManager.layers.terrain) {
            terrainLayerLoading = true;
            try {
                const { TerrainLayer } = await import("#lib/vendor/maplibre-layer-manager/terrain-layer.ts");
                if (!map || !layerManager) return;
                layerManager.addLayer("terrain", new TerrainLayer(terrainUrl, page.data.settings?.terrain?.hillshading));
                if (controlLayout === "legacy" && showTerrain && !terrainControlAdded) {
                    map.addControl(new M.TerrainControl({ source: "terrain" }));
                    terrainControlAdded = true;
                }
                syncHillshadingVisibility();
            } finally {
                terrainLayerLoading = false;
            }
        }
        if (activate3D && map.getSource("terrain")) {
            if (!map.getTerrain()) map.setTerrain({ source: "terrain", exaggeration: 1.3 });
            if (map.getPitch() < 30) map.easeTo({ pitch: 55, duration: 450 });
        }
    }

    function initMap(isLoaded: boolean) {
        if (!map || !layerManager) return;
        refreshElevationProfile();
        syncElevationProfileVisibility();
        trails.forEach((t) => { addTrailLayer(t, t.id!, 0, gpxDataMap[t.id!]); });
        Object.entries(layerManager.layers).forEach(([id, layer]) => {
            if (layer instanceof TrailLayer && !trails.some((t) => t.id === id)) {
                removeCaretLayer();
                removeTrailLayer(id);
            }
        });
        if (clusterTrails) { void addPreviewLayer(previewData); void addClusterLayer(clusterData); }
        if (!drawing && fitBounds !== "off") {
            const currentBboxes = Object.values(gpxDataMap).map((d) => d.bbox).filter((b) => b !== undefined);
            if (activeTrail !== null && trails[activeTrail] && isLoaded && gpxDataMap[trails[activeTrail].id!]) focusTrail(trails[activeTrail]);
            else if (currentBboxes.length > 0) fitToBounds();
        } else if (drawing && activeTrail !== null && isLoaded) {
            const activeId = trails[activeTrail]?.id;
            if (activeId && gpxDataMap[activeId]) addCaretLayer(gpxDataMap[activeId]);
        }
    }

    function syncHillshadingVisibility() {
        if (!map?.getLayer("hillshading")) { terrainEnabled = null; return; }
        const isTerrainEnabled = Boolean(map.getTerrain());
        if (isTerrainEnabled === terrainEnabled) return;
        map.setLayoutProperty("hillshading", "visibility", isTerrainEnabled ? "visible" : "none");
        terrainEnabled = isTerrainEnabled;
    }

    $effect(() => {
        if (!map || !mapLoaded || trails.length !== 1) return;
        const trailId = trails[0]?.id;
        if (!trailId) return;
        untrack(() => {
            if (hideTrailRoute) { removeCaretLayer(); removeTrailLayer(trailId); }
            else { addTrailLayer(trails[0], trailId, 0, gpxDataMap[trailId]); if (gpxDataMap[trailId]) addCaretLayer(gpxDataMap[trailId]); }
        });
    });

    let selectedRouteRequest = 0;
    const selectedPolylineCache = new Map<string, string>();
    let selectedTrailMarkers: M.Marker[] = [];
    function clearSelectedTrailMarkers() { for (const m of selectedTrailMarkers) m.remove(); selectedTrailMarkers = []; }

    $effect(() => {
        const preview = selectedPreviewTrail;
        const ready = mapLoaded;
        if (!ready || !map || !layerManager) return;
        untrack(() => {
            const request = ++selectedRouteRequest;
            void syncSelectedPreviewRouteOnMap({
                map: map!, layerManager, preview, selectedPolylineCache,
                isStale: () => request !== selectedRouteRequest || !map || !layerManager,
                onMarkers: (m) => { selectedTrailMarkers = m; }, clearMarkers: clearSelectedTrailMarkers,
            });
        });
    });

    export function refreshElevationProfile() {
        const activeId = activeTrail !== null ? trails[activeTrail]?.id : null;
        if (activeId && gpxDataMap[activeId]) {
            void epc?.setData(gpxDataMap[activeId]!, waypoints).then(() => { if (epc) onElevationSummary?.(epc.getSummary()); });
        }
    }

    function syncElevationProfileVisibility() {
        const active = activeTrail !== null ? trails[activeTrail] : undefined;
        if (showElevation && Object.keys(gpxDataMap).length && activeTrail !== null &&
            elevationProfileVisibilityPreference !== false && hasTrailElevationData(active, gpxDataMap)) {
            epc?.showProfile();
        } else {
            epc?.hideProfile();
        }
    }

    export function fitToBounds(bounds?: M.LngLatBoundsLike) {
        const activeId = activeTrail !== null ? trails[activeTrail]?.id : null;
        const boundsToFit = bounds ?? (activeId && gpxDataMap[activeId]
            ? (gpxDataMap[activeId].bbox as M.LngLatBoundsLike)
            : new M.LngLatBounds(getBboxTupleFromGpxMap(gpxDataMap)));
        if (!boundsToFit || !map) return;
        map.fitBounds(boundsToFit, {
            animate: fitBounds === "animate",
            padding: {
                top: mobileChrome ? 92 : 16, left: 36, right: 36,
                bottom: Math.max(16, fitPaddingBottom) + (epc?.isProfileShown && !elevationProfileContainer ? 205 : 0),
            },
        });
    }

    function removeTrailLayer(id: string) { layerManager.removeLayer(id); }

    function addTrailLayer(trail: Trail, id: string, index: number, geojson: GeoJSON.FeatureCollection | null | undefined) {
        if (!geojson || !map) return;
        const color = TRAIL_COLORS[clusterTrails ? hashStringToIndex(id ?? "", TRAIL_COLORS.length) : index % TRAIL_COLORS.length];
        layerManager.addLayer(id, new TrailLayer(id, geojson, color, {
            listeners: {
                onEnter: () => highlightTrail(id, trails[activeTrail ?? -1]?.id === id),
                onLeave: () => unHighlightTrail(id),
                onMouseUp: () => { activeTrail = trails.findIndex((t) => t.id === trail.id); },
                onMouseMove: moveCrosshairToCursorPosition,
                onMouseDown: (e) => handleDragStart(e, id),
            },
        }));
        if (!drawing && !clusterTrails) {
            addStartEndMarkersToTrailLayer({ map, layerManager, trail, id, geojson, showInfoPopup, clusterTrails });
        }
    }

    let clusterLayerRequest = 0;
    async function addClusterLayer(geojson: FeatureCollection) {
        if (!map || !map.style) return;
        const request = ++clusterLayerRequest;
        await mountClusterLayerOnMap({
            map, layerManager, geojson, subcategories: page.data.subcategories ?? [], trails,
            showClusterPopups, suppressUnclusteredZoom: Boolean(onTrailPinSelect), hasTrailPinSelect: Boolean(onTrailPinSelect),
            isStale: (target, style) => request !== clusterLayerRequest || map !== target || map.style !== style || !clusterTrails,
            onHighlight: (trail, lngLat) => highlightCluster(trail, lngLat),
            onUnhighlight: () => unHighlightCluster(),
        });
    }

    let previewLayerRequest = 0;
    async function addPreviewLayer(geojson: FeatureCollection) {
        if (!map || !map.style) return;
        const request = ++previewLayerRequest;
        await mountPreviewLayerOnMap({
            map, layerManager, geojson, subcategories: page.data.subcategories ?? [],
            showStartMarker: page.data.settings?.behavior?.showTrailStartMarker ?? false, trails, showClusterPopups,
            isStale: (target, style) => request !== previewLayerRequest || map !== target || map.style !== style || !clusterTrails,
            onHighlight: (trail, lngLat) => highlightCluster(trail, lngLat),
            onUnhighlight: () => unHighlightCluster(),
        });
    }

    function moveCrosshairToCursorPosition(e: M.MapMouseEvent) {
        epc?.moveCrosshair(e.lngLat.lat, e.lngLat.lng);
        elevationMarker.setLngLat(e.lngLat);
    }
    function moveElevationMarkerToCursorPosition(e: M.MapMouseEvent) { elevationMarker.setLngLat(e.lngLat); }

    function handleDragStart(e: M.MapMouseEvent, id: string) {
        if (!drawing || (e.originalEvent.target as HTMLElement | null)?.classList.contains("route-anchor")) return;
        e.preventDefault();
        const segmentId = map?.queryRenderedFeatures(e.point, { layers: [id] })?.at(0)?.properties.segmentId;
        if (segmentId !== null) draggingSegment = segmentId;
        map?.on("mousemove", moveElevationMarkerToCursorPosition);
        map?.once("mouseup", (e2) => handleDragEnd(e2, e));
    }

    function handleDragEnd(end: M.MapMouseEvent, start: M.MapMouseEvent) {
        map?.off("mousemove", moveElevationMarkerToCursorPosition);
        epc?.hideCrosshair();
        const dist = Math.hypot(end.originalEvent.x - start.originalEvent.x, end.originalEvent.y - start.originalEvent.y);
        if (dist < 0.5) onsegmentclick?.({ segment: draggingSegment!, event: end });
        else onsegmentdragend?.({ segment: draggingSegment!, event: end });
        draggingSegment = null;
    }

    function addCaretLayer(geojson: GeoJSON) {
        if (!map) return;
        if (map.getLayer("direction-carets")) removeCaretLayer();
        layerManager.addLayer("direction-carets", new CaretLayer({ type: "geojson", data: geojson }));
    }
    function removeCaretLayer() { layerManager?.removeLayer("direction-carets"); }

    export function highlightTrail(id: string, showElevationMarker = false) {
        if (!id) return;
        if (showElevationMarker) elevationMarker.setOpacity("1");
        map?.setPaintProperty(id, "line-width", 7);
        if (map?.getLayer(id)) hoveringTrail = true;
    }

    export function unHighlightTrail(id: string | undefined) {
        if (!id || draggingSegment !== null) return;
        elevationMarker.setOpacity("0");
        epc?.hideCrosshair();
        hoveringTrail = false;
        if (map?.getLayer(id)) map?.setPaintProperty(id, "line-width", 5);
    }

    export async function highlightCluster(trail: Trail, lnglat?: M.LngLatLike) {
        if (!map || !map.style || !hasTrailDetails(trail)) return;
        if (showClusterPopups && clusterPopup?.isOpen() && clusterPopupTrail === trail.id) return;
        clusterPopup?.remove();
        clusterHighlight?.remove();
        if (!lnglat && (!Number.isFinite(trail.lon) || !Number.isFinite(trail.lat))) return;
        const position = lnglat ?? ([trail.lon!, trail.lat!] as M.LngLatLike);
        if (!showClusterPopups) { clusterHighlight = createHoverHighlightMarker(position, map); return; }
        clusterPopup = createPopupFromTrail(trail);
        clusterPopupTrail = trail.id;
        clusterPopup.setLngLat(position).addTo(map);
        clusterPopup.on("close", () => unHighlightCluster(false));
        map.on("mousemove", unHighlightClusterDistanceNotifier);
    }

    function unHighlightClusterDistanceNotifier(e: M.MapMouseEvent) {
        if (!clusterPopup || !map) return;
        if (shouldCloseClusterPopupOnMove(map, clusterPopup, clusterPopupTrail, e)) {
            clusterPopup.remove();
            map.off("mousemove", unHighlightClusterDistanceNotifier);
        }
    }

    export async function unHighlightCluster(closePopup = true) {
        if (!map || !map.style) return;
        layerManager.removeLayer("cluster-highlight");
        clusterHighlight?.remove();
        if (closePopup) clusterPopup?.remove();
    }

    function adjustTrailFocus(active: number | null) {
        if (active !== null && trails[active] !== undefined) {
            if (!drawing && fitBounds !== "off" && Object.values(gpxDataMap).some((d) => d.bbox !== undefined)) {
                untrack(() => focusTrail(trails[active]));
            }
        } else if (active === null && trails.length) {
            untrack(() => unFocusTrail());
        }
    }

    function focusTrail(trail: Trail) {
        activeTrail = trails.findIndex((t) => t.id === trail.id);
        if (activeTrail < 0) { activeTrail = null; return; }
        onselect?.(trail);
        try {
            refreshElevationProfile();
            syncElevationProfileVisibility();
            syncWaypointMarkers();
            if (trail.id && gpxDataMap[trail.id]) addCaretLayer(gpxDataMap[trail.id]);
            fitToBounds();
        } catch (e) { console.warn(e); }
    }

    function unFocusTrail(trail?: Trail) {
        if (trail) { onunselect?.(trail); unHighlightTrail(trail.id!); }
        activeTrail = null;
        fitToBounds();
        if (showElevation) epc?.hideProfile();
        markers = syncWaypointMarkersOnMap({ map, markers, waypoints: [], displayWaypoints: false });
        removeCaretLayer();
    }

    function startDrawing() {
        if (!map) return;
        activeTrail ??= 0;
        map.getCanvas().style.cursor = "crosshair";
        if (trails[activeTrail]?.id) {
            const id = trails[activeTrail].id!;
            layerManager.layers[id]?.markers?.start?.remove();
            layerManager.layers[id]?.markers?.end?.remove();
        }
        if (autoGeolocateOnDrawing && page.data.settings?.behavior?.allowAutoGeolocate === true) geolocateControl?.trigger();
    }

    function stopDrawing() {
        if (!map) return;
        syncWaypointMarkers();
        map.getCanvas().style.cursor = "inherit";
        if (activeTrail !== null && trails[activeTrail] && !clusterTrails) {
            const activeId = trails[activeTrail].id;
            addStartEndMarkersToTrailLayer({
                map, layerManager, trail: trails[activeTrail], id: activeId,
                geojson: activeId ? gpxDataMap[activeId] : null, showInfoPopup, clusterTrails,
            });
        }
    }

    function syncWaypointMarkers() {
        markers = syncWaypointMarkersOnMap({ map, markers, waypoints, displayWaypoints, onmarkerdragend });
    }

    function toggleEpcTheme() {
        const targetHiiko = $theme === "dark" ? "hiiko Dark" : "hiiko";
        if (layerManager && (layerManager.state.base === "hiiko" || layerManager.state.base === "hiiko Dark") && layerManager.state.base !== targetHiiko) {
            layerManager.update({ ...layerManager.state, base: targetHiiko });
        }
        epc?.toggleTheme(resolveEpcThemeColors($theme === "dark"));
    }

    let geolocateControl: UserLocationControl | undefined;
    let presenceController: MapPresenceController | undefined;
    let containerResizeObserver: ResizeObserver | undefined;

    function resolveInitialBaseStyleKey(): string {
        try {
            const raw = localStorage.getItem("hiiko-ro-map-state-v3");
            if (raw) {
                const normalized = normalizeMapState(JSON.parse(raw));
                if (normalized.base in baseMapStyles) return normalized.base;
            }
        } catch {
            // Fall back to default hiiko style when localStorage is unavailable.
        }
        return $theme === "dark" ? "hiiko Dark" : "hiiko";
    }

    onMount(async () => {
        if (!mapContainer) return;
        for (const tileset of page.data.settings?.tilesets ?? []) baseMapStyles[tileset.name] = tileset.url;
        const mapLocale = buildMapLocale($locale);
        const initialBaseKey = resolveInitialBaseStyleKey();
        const { style: explicitStyle, ...restMapOptions } = mapOptions ?? {};
        const finalMapOptions: M.MapOptions = {
            container: mapContainer, center: [25.0, 45.9], zoom: 6.5, minZoom: 5,
            maxBounds: [[16.0, 39.5], [34.0, 52.5]] as [[number, number], [number, number]],
            ...(controlLayout === "canvas" ? { attributionControl: false } : {}),
            ...(mapLocale ? { locale: mapLocale } : {}), ...restMapOptions,
        };
        map = new M.Map(finalMapOptions);
        const initialStyle = explicitStyle ?? baseMapStyles[initialBaseKey] ?? baseMapStyles["hiiko"];
        if (initialStyle) {
            const resolvedInitial = typeof initialStyle === "string"
                ? initialStyle
                : absolutizeStyleTransform(undefined, initialStyle);
            map.setStyle(resolvedInitial, { transformStyle: absolutizeStyleTransform });
        }
        if (typeof ResizeObserver !== "undefined") {
            containerResizeObserver = new ResizeObserver(() => {
                map?.resize();
            });
            containerResizeObserver.observe(mapContainer);
        }
        layerManager = new LayerManager(map, {
            overpassActionFactory: buildPoiAnchorAction,
            salvamontOptions: {
                locale: $locale ?? "ro",
                getUserContext: () => {
                    const t = trails?.[0];
                    return t && t.lat !== undefined && t.lon !== undefined ? { lat: t.lat, lon: t.lon, mode: "trail" } : null;
                },
            },
        });
        if (initialBaseKey in baseMapStyles && layerManager.state.base !== initialBaseKey) {
            layerManager.state.base = initialBaseKey;
        }
        elevationMarker = new FontawesomeMarker(
            { id: "elevation-marker", icon: "fa-regular fa-circle", fontSize: "xs", width: 4, backgroundColor: "bg-primary", fontColor: "white" },
            {},
        );
        elevationMarker.setLngLat([0, 0]).addTo(map);
        elevationMarker.setOpacity("0");

        const ensureDirectionCaretImage = createDirectionCaretLoader(() => map, directionCaret);
        const interactive = finalMapOptions.interactive !== false;
        if (interactive) presenceController = createMapPresenceController(() => (trails.length === 1 ? (trails[0]?.id ?? "") : ""));
        const attached = attachBaseMapControls({
            map, layerManager, mobileChrome, showTerrain: showTerrain || enable3D, enable3D, onToggle3D,
            label3D: $_("map-3d", { default: "3D" }), showStyleSwitcher, showFullscreen,
            interactive, fitBounds, scalePosition, controlLayout, unit: page.data.settings?.unit ?? "metric",
            labels: {
                locateMe: $_("locate-me"), followNorthUp: $_("follow-north-up"), followHeadingUp: $_("follow-heading-up"),
                permissionDenied: $_("location-permission-denied"), insecureContext: $_("location-insecure-context"),
                toggleFullscreen: $_("toggle-fullscreen"),
            },
            onlocationerror, onPositionUpdate: (lat, lon) => presenceController?.onPositionUpdate(lat, lon), onfullscreen,
        });
        scale = { control: attached.scaleControl, position: controlLayout === "canvas" ? "bottom-left" : scalePosition };
        geolocateControl = attached.geolocateControl;
        terrain3DControl = attached.terrain3DControl;

        if (showElevation && !clusterTrails) {
            void loadElevationProfileControlModule().then(({ ElevationProfileControl }) => {
                if (!map) return;
                epc = new ElevationProfileControl({
                    visible: false, size: "195px", showButton: !elevationProfileContainer, paddingTop: 28, paddingBottom: 26,
                    ...resolveEpcThemeColors($theme === "dark"), backgroundColor: "bg-menu-background/95",
                    unit: page.data.settings?.unit ?? "metric", profileLineWidth: 2.5, displayDistanceGrid: true, tooltipDisplayDPlus: false,
                    zoom: false, container: elevationProfileContainer,
                    labels: {
                        after: $_("elevation-tooltip-after"), elevation: $_("elevation-tooltip-elevation"),
                        grade: $_("elevation-tooltip-grade"), speed: $_("elevation-tooltip-speed"), toggleButton: $_("toggle-elevation-profile"),
                    },
                    onEnter: () => elevationMarker.setOpacity("1"),
                    onLeave: () => { elevationMarker.setOpacity("0"); onElevationMove?.(null); },
                    onToggle: (visible) => { elevationProfileVisibilityPreference = visible; },
                    onMove: (data) => {
                        if (!hoveringTrail) elevationMarker.setLngLat(data.position as M.LngLatLike);
                        onElevationMove?.({ distance: data.distance, elevation: Number(data.position?.[2] ?? 0), dPlus: data.dPlus, gradePercent: data.gradePercent });
                    },
                });
                toggleEpcTheme();
                map.addControl(epc);
                refreshElevationProfile();
                syncElevationProfileVisibility();
            });
        }

        map.on("styledata", () => {
            if (enable3D || (showTerrain && controlLayout === "legacy" && page.data.settings?.terrain?.terrain)) {
                void ensureTerrainLayerAndControl(enable3D);
            }
        });
        map.on("style.load", () => {
            ensureDirectionCaretImage();
            if (enable3D) void ensureTerrainLayerAndControl(true);
            if (mapLoaded && clusterTrails) { void addClusterLayer(clusterData); void addPreviewLayer(previewData); }
        });
        map.on("render", syncHillshadingVisibility);
        map.on("moveend", (e) => onmoveend?.(e.target));
        map.on("zoom", (e) => onzoom?.(e.target));
        map.on("click", (e) => {
            if (onTrailPinSelect) {
                const pinLayers = ["unclustered-point"].filter((id) => map?.getLayer(id));
                const pinHits = pinLayers.length ? map!.queryRenderedFeatures(e.point, { layers: pinLayers }) : [];
                if (pinHits.length) {
                    const trail = trails.find((t) => t.id === pinHits[0]?.properties?.id);
                    if (trail) onTrailPinSelect(trail);
                    return;
                }
                const clusterLayers = ["clusters"].filter((id) => map?.getLayer(id));
                if (clusterLayers.length && map!.queryRenderedFeatures(e.point, { layers: clusterLayers }).length) return;
                onMapBackgroundClick?.();
            }
            if (!(hoveringTrail && drawing)) onclick?.(e);
        });
        map.on("click", ["unclustered-point", "preview", "preview-start-points"], (e) => {
            if (onTrailPinSelect || window.matchMedia("(hover: hover)").matches) return;
            const properties = e.features?.[0]?.properties;
            const trail = trails.find((t) => t.id === (properties?.trail ?? properties?.id));
            if (hasTrailDetails(trail)) highlightCluster(trail, e.lngLat);
        });
        map.on("contextmenu", (e) => oncontextmenu?.(e));
        map.on("load", () => {
            map?.resize();
            requestAnimationFrame(() => map?.resize());
            layerManager.init(true);
            initMap(true);
            oninit?.(map!);
            mapLoaded = true;
            ensureDirectionCaretImage();
        });
        syncWaypointMarkers();
    });

    onDestroy(() => {
        containerResizeObserver?.disconnect();
        containerResizeObserver = undefined;
        presenceController?.destroy();
        presenceController = undefined;
        ++clusterLayerRequest;
        ++previewLayerRequest;
        ++selectedRouteRequest;
        clearSelectedTrailMarkers();
        clusterHighlight?.remove();
        map?.remove();
    });

    function handleKeydown(e: KeyboardEvent) {
        const target = e.target as HTMLElement;
        if (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.isContentEditable) return;
        if (e.key === "m" && trails.length === 1) { removeCaretLayer(); removeTrailLayer(trails[0].id!); }
    }

    function handleKeyup(e: KeyboardEvent) {
        const target = e.target as HTMLElement;
        if (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.isContentEditable) return;
        if (e.key === "m" && trails.length === 1) {
            const trailId = trails[0].id!;
            addTrailLayer(trails[0], trailId, 0, gpxDataMap[trailId]);
            addCaretLayer(gpxDataMap[trailId]);
        } else if (e.key === "p" && showElevation) epc?.toggleProfile();
    }

    function loadElevationProfileControlModule() {
        return import("#lib/vendor/maplibre-elevation-profile/elevationprofile-control.ts");
    }
</script>

<svelte:window on:keydown={handleKeydown} on:keyup={handleKeyup} />
<div id="map" bind:this={mapContainer}></div>

<style lang="postcss">
    @reference "tailwindcss";
    @reference "../../../css/app.css";

    #map { width: 100%; height: 100%; }
    :global(.hiiko-style-switcher) { border: 0 !important; background: transparent !important; box-shadow: none !important; overflow: visible !important; }
    :global(.maplibregl-popup-content) { @apply bg-background rounded-md shadow-xl p-0 overflow-hidden pr-5; }
    :global(.maplibregl-popup-close-button) {
        top: 4px; right: 4px; line-height: 0; padding-bottom: 2.5px;
        @apply bg-menu-item-background-focus w-3 aspect-square rounded-full;
    }
    :global(.maplibregl-user-location-accuracy-circle, .maplibregl-user-location-dot) { pointer-events: none; }
</style>
