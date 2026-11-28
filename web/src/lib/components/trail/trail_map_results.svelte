<script module lang="ts">
    export interface MapCamera { center: [number, number]; zoom: number; bearing: number; pitch: number }
</script>

<script lang="ts">
    import type { Snippet } from "svelte";
    import { onMount, tick } from "svelte";
    import type { FeatureCollection } from "geojson";
    import * as M from "maplibre-gl";
    import { _ } from "svelte-i18n";
    import type { Settings } from "#lib/models/settings.ts";
    import type { Trail, TrailBoundingBox, TrailFilter } from "#lib/models/trail.ts";
    import type { TrailSearchBounds } from "#lib/util/trail_search_util.ts";
    import type { SelectItem } from "../base/select.svelte";
    import MobileSelectedTrailCard from "../mobile_shell/mobile_selected_trail_card.svelte";
    import MobileTrailsSheet, { type SheetSnap } from "../mobile_shell/mobile_trails_sheet.svelte";
    import MapTrailPopup from "./map_trail_popup.svelte";
    import MapWithElevationMaplibre from "./map_with_elevation_maplibre.svelte";
    import MergeDialog from "./trail_merge_dialog.svelte";

    interface Props {
        expanded?: boolean;
        onenlarge?: () => void;
        trails: Trail[];
        mapTrails: Trail[];
        clusters?: FeatureCollection;
        loading: boolean;
        showMap?: boolean;
        display?: "cards" | "list" | "table";
        tableHeader?: SelectItem[];
        filter?: TrailFilter;
        onsort?: (sort: string) => void;
        onupdate?: (updatedTrails?: Trail[]) => void;
        active?: boolean;
        mapLoading?: boolean;
        areaDirty?: boolean;
        onsearcharea?: () => void;
        selectedTrail?: Trail | null;
        initialBounds?: TrailSearchBounds;
        initialCenter?: { lat: number; lon: number };
        initialCamera?: MapCamera;
        boundingBox: TrailBoundingBox;
        settings?: Settings;
        near: TrailFilter["near"];
        onviewport: (bounds: TrailSearchBounds, zoom: number, userInitiated?: boolean) => void;
        ongroup?: (trail: Trail) => void;
        moreResults: Snippet;
    }
    let {
        expanded = false,
        onenlarge: _onenlarge,
        trails,
        mapTrails,
        clusters,
        loading,
        showMap = $bindable(true),
        display: _display = "cards",
        tableHeader: _tableHeader = [],
        filter: _filter,
        onsort: _onsort,
        onupdate: _onupdate,
        active = true,
        mapLoading = false,
        areaDirty = false,
        onsearcharea,
        selectedTrail = $bindable(null),
        initialBounds,
        initialCenter,
        boundingBox,
        settings,
        near,
        onviewport,
        ongroup,
        moreResults,
        initialCamera,
    }: Props = $props();

    let root: HTMLDivElement;
    let mapElement = $state<HTMLDivElement>();
    let map: M.Map | undefined = $state();
    let mapWithElevation: MapWithElevationMaplibre | undefined = $state();
    let ready = false;
    let initialized = false;
    let terrain3dEnabled = $state(false);
    let sheetSnap = $state<SheetSnap>("peek");
    let popupCoords = $state<{ x: number; y: number } | null>(null);

    export function hoverTrail(trail?: Trail) {
        if (trail) mapWithElevation?.highlightCluster(trail);
        else mapWithElevation?.unHighlightCluster();
    }

    export function selectTrail(trail: Trail) {
        const enrichedFromMap = mapTrails.find((item) => item.id === trail.id);
        const enrichedFromList = trails.find((item) => item.id === trail.id);
        const merged = enrichedFromMap
            ? {
                  ...(enrichedFromList ?? {}),
                  ...enrichedFromMap,
                  name: enrichedFromMap.name || enrichedFromList?.name || trail.name,
              }
            : { ...trail, ...(enrichedFromList ?? {}) };
        selectedTrail = merged;
        sheetSnap = "peek";
        updatePopupPosition();
    }

    const selectedIndex = $derived(
        selectedTrail ? trails.findIndex((t) => t.id === selectedTrail?.id) : -1,
    );

    function updatePopupPosition() {
        if (!map || !mapElement || !selectedTrail) {
            popupCoords = null;
            return;
        }
        const lon = selectedTrail.lon;
        const lat = selectedTrail.lat;
        if (!Number.isFinite(lon) || !Number.isFinite(lat)) {
            popupCoords = null;
            return;
        }
        const pt = map.project([lon!, lat!]);
        const width = mapElement.clientWidth;
        const height = mapElement.clientHeight;
        const clampedX = Math.max(175, Math.min(Math.max(175, width - 175), pt.x));
        const clampedY = Math.max(330, Math.min(Math.max(330, height - 24), pt.y));
        popupCoords = { x: clampedX, y: clampedY };
    }

    $effect(() => {
        selectedTrail;
        updatePopupPosition();
    });

    let lastViewport: TrailSearchBounds | undefined;
    let hiddenArea: TrailSearchBounds | undefined;
    let cameraPositioned = false;
    let initializingViewport = false;
    let programmaticMove = false;
    let defaultCamera: MapCamera | undefined;
    let resumeRevision = 0;
    let locationRequest = 0;
    let pendingLocation: { lat: number; lon: number } | undefined;

    function renderedBounds(): TrailSearchBounds | undefined {
        if (!map) return;
        const bounds = map.getBounds();
        const normalize = (longitude: number) => ((((longitude + 180) % 360) + 360) % 360) - 180;
        const global = bounds.getEast() - bounds.getWest() >= 360;
        return {
            northEast: { lat: bounds.getNorth(), lng: global ? 180 : normalize(bounds.getEast()) },
            southWest: { lat: bounds.getSouth(), lng: global ? -180 : normalize(bounds.getWest()) },
        };
    }

    function fitPadding(margin: number) {
        return { left: margin, top: margin + 72, right: margin, bottom: margin + 48 };
    }

    function handleMoveEnd() {
        updatePopupPosition();
        if (!ready || initializingViewport) return;
        if (hiddenArea) { focusBounds(hiddenArea); return; }
        const wasProgrammatic = programmaticMove;
        programmaticMove = false;
        cameraPositioned = true;
        notifyViewport(!wasProgrammatic);
    }

    $effect(() => {
        const visible = active;
        const revision = ++resumeRevision;
        if (!visible || !ready) return;
        void tick().then(() => {
            if (!active || !ready || revision !== resumeRevision) return;
            if (!initialized) initializeViewport();
            else if (initialBounds && JSON.stringify(initialBounds) !== JSON.stringify(lastViewport)) focusBounds(initialBounds);
            else notifyViewport(false);
        });
    });

    onMount(() => {
        return () => {
            ready = false;
            ++resumeRevision;
            ++locationRequest;
        };
    });

    function notifyViewport(userInitiated = false) {
        if (!active || !ready || !map) return;
        lastViewport = renderedBounds();
        if (lastViewport) onviewport(lastViewport, map.getZoom(), userInitiated);
    }

    export function focusBounds(bounds: TrailSearchBounds) {
        if (!ready || !map) return false;
        const east = bounds.northEast.lng < bounds.southWest.lng ? bounds.northEast.lng + 360 : bounds.northEast.lng;
        hiddenArea = undefined;
        cameraPositioned = true;
        programmaticMove = true;
        map.fitBounds([[bounds.southWest.lng, bounds.southWest.lat], [east, bounds.northEast.lat]], {
            animate: false,
            ...(expanded ? { padding: fitPadding(0) } : {}),
            bearing: map.getBearing(),
            pitch: map.getPitch(),
        });
        return true;
    }

    export function focusPlace(place: TrailFilter["near"], _reveal = true) {
        if (!ready || !map || !Number.isFinite(place.lat) || !Number.isFinite(place.lon)) return;
        showMap = true;
        programmaticMove = true;
        map.fitBounds(M.LngLatBounds.fromLngLat(new M.LngLat(place.lon!, place.lat!), place.radius), {
            padding: fitPadding(32),
            maxZoom: 14,
            animate: false,
        });
    }

    export async function focusLocation(location: { lat: number; lon: number }) {
        if (!Number.isFinite(location.lat) || !Number.isFinite(location.lon)) return;
        ++locationRequest;
        showMap = true;
        if (!ready || !map) { pendingLocation = location; return; }
        await tick();
        centerOn(location, 14);
    }

    function handleMapInit() {
        ready = true;
        if (map) {
            defaultCamera = {
                center: map.getCenter().toArray(),
                zoom: map.getZoom(),
                bearing: map.getBearing(),
                pitch: map.getPitch(),
            };
            map.on("move", updatePopupPosition);
        }
        if (active) initializeViewport();
    }

    function initializeViewport() {
        initialized = true;
        initializingViewport = true;
        if (pendingLocation) {
            centerOn(pendingLocation, 14);
            pendingLocation = undefined;
        }
        else if (initialCamera) map?.jumpTo(initialCamera);
        else if (initialBounds) focusBounds(initialBounds);
        else if (initialCenter) centerOn(initialCenter, 14);
        else if (Number.isFinite(near.lat) && Number.isFinite(near.lon)) focusPlace(near, false);
        else focusDefaultViewport();
        if (!hiddenArea) cameraPositioned = true;
        initializingViewport = false;
        programmaticMove = false;
        notifyViewport(false);
    }

    export function captureView(): MapCamera | undefined {
        if (!ready || !cameraPositioned || !map) return;
        return { center: map.getCenter().toArray(), zoom: map.getZoom(), bearing: map.getBearing(), pitch: map.getPitch() };
    }

    export function focusCamera(camera: MapCamera) {
        if (!ready || !map) return false;
        hiddenArea = undefined;
        cameraPositioned = true;
        programmaticMove = true;
        map.jumpTo(camera);
        return true;
    }

    function centerOn(location: { lat: number; lon: number }, zoom: number) {
        const center: [number, number] = [location.lon, location.lat];
        programmaticMove = true;
        map?.easeTo({ center, zoom, duration: 0 });
    }

    function focusDefaultViewport() {
        map?.jumpTo({ bearing: 0, pitch: 0 });
        const request = ++locationRequest;
        const hasTrails = boundingBox.has_trails ?? (boundingBox.min_lon !== 0 || boundingBox.max_lon !== 0 || boundingBox.min_lat !== 0 || boundingBox.max_lat !== 0);
        if (settings?.mapFocus === "trails" && hasTrails) {
            if (boundingBox.min_lon === boundingBox.max_lon && boundingBox.min_lat === boundingBox.max_lat) {
                centerOn({ lon: boundingBox.min_lon, lat: boundingBox.min_lat }, 12);
            } else {
                map?.fitBounds([[boundingBox.min_lon, boundingBox.min_lat], [boundingBox.max_lon, boundingBox.max_lat]], { animate: false, padding: fitPadding(32) });
            }
        } else if (settings?.mapFocus === "location" && settings.location) {
            centerOn(settings.location, 12);
        } else {
            if (defaultCamera) map?.jumpTo(defaultCamera);
            const camera = () => map && JSON.stringify([map.getCenter().toArray(), map.getZoom(), map.getBearing(), map.getPitch()]);
            const requestedCamera = camera();
            navigator.geolocation?.getCurrentPosition(position => {
                if (!ready || !map || request !== locationRequest || map.isMoving() || camera() !== requestedCamera) return;
                centerOn({ lon: position.coords.longitude, lat: position.coords.latitude }, 12);
                lastViewport = renderedBounds();
                notifyViewport(false);
            }, () => { /* Keep the default camera when location is unavailable. */ });
        }
    }
</script>

<div bind:this={root} class="map-results">
    <div class="map-pane">
        <div id="trail-map" bind:this={mapElement} aria-busy={mapLoading}>
            <MapWithElevationMaplibre
                onmoveend={handleMoveEnd}
                oninit={handleMapInit}
                controlLayout="canvas"
                trails={mapTrails}
                serverClusters={clusters}
                showElevation={false}
                showTerrain={terrain3dEnabled}
                enable3D={terrain3dEnabled}
                onToggle3D={() => (terrain3dEnabled = !terrain3dEnabled)}
                showInfoPopup={false}
                showClusterPopups={false}
                mobileChrome={true}
                selectedPreviewTrail={selectedTrail}
                onTrailPinSelect={(t) => selectTrail(t)}
                onMapBackgroundClick={() => {
                    selectedTrail = null;
                }}
                activeTrail={-1}
                fitBounds="off"
                clusterTrails={true}
                bind:map
                bind:this={mapWithElevation}
            />
        </div>

        {#if areaDirty && onsearcharea}
            <div class="pointer-events-none absolute inset-x-0 top-4 lg:top-4 max-lg:top-[128px] flex justify-center z-25">
                <button
                    type="button"
                    data-testid="map-search-in-area-btn"
                    onclick={onsearcharea}
                    class="pointer-events-auto inline-flex items-center gap-2 h-[42px] px-4 rounded-full bg-ink hover:bg-forest-hover text-white text-[13.5px] font-semibold shadow-lg transition-colors cursor-pointer"
                >
                    <svg class="w-4 h-4 shrink-0" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8" />
                        <path d="M21 3v5h-5" />
                    </svg>
                    <span>{$_("map-search-in-area", { default: "Caută în zona asta" })}</span>
                </button>
            </div>
        {/if}

        {#if selectedTrail}
            <div
                class="hidden lg:block absolute z-30 pointer-events-none"
                style={popupCoords
                    ? `left: ${popupCoords.x}px; top: ${popupCoords.y}px; transform: translate(-50%, calc(-100% - 14px));`
                    : "left: 50%; top: 50%; transform: translate(-50%, -50%);"}
            >
                <MapTrailPopup
                    trail={selectedTrail}
                    index={Math.max(0, selectedIndex)}
                    total={trails.length}
                    ondismiss={() => (selectedTrail = null)}
                />
            </div>
        {/if}
    </div>

    <div class="lg:hidden">
        {#if selectedTrail}
            <div class="selected-card-overlay">
                <MobileSelectedTrailCard
                    trail={selectedTrail}
                    ondismiss={() => (selectedTrail = null)}
                    {ongroup}
                />
            </div>
        {:else}
            <MobileTrailsSheet
                bind:snap={sheetSnap}
                {trails}
                {loading}
                onSelectTrail={(t) => selectTrail(t)}
                onHoverTrail={hoverTrail}
                {moreResults}
            />
        {/if}
    </div>
</div>

<MergeDialog />

<style>
    .map-results {
        position: relative;
        width: 100%;
        height: 100%;
        overflow: hidden;
    }
    .map-pane,
    #trail-map {
        position: relative;
        width: 100%;
        height: 100%;
        border: 0;
        border-radius: 0;
        overflow: hidden;
    }
    .selected-card-overlay {
        position: fixed;
        left: 1rem;
        right: 1rem;
        bottom: 5.25rem;
        max-width: 500px;
        margin-inline: auto;
        z-index: 35;
    }
    #trail-map :global(.maplibregl-ctrl-scale) {
        background: rgba(var(--menu-background), 0.88);
        border: none;
        border-bottom: 2px solid rgba(var(--content));
        border-radius: 3px;
        color: rgba(var(--content));
        font-size: 11px;
        font-weight: 700;
        padding: 1px 6px;
        box-shadow: none;
    }
    #trail-map :global(.maplibregl-ctrl-top-right) {
        top: 16px;
        right: 16px;
        display: flex;
        flex-direction: column;
        align-items: flex-end;
        gap: 8px;
        z-index: 20;
    }
    @media (width < 1024px) {
        #trail-map :global(.maplibregl-ctrl-top-right) {
            top: calc(124px + env(safe-area-inset-top, 0px));
            right: 12px;
        }
    }
    #trail-map :global(.hiiko-style-switcher),
    #trail-map :global(.hiiko-3d-ctrl) {
        border: 0 !important;
        background: transparent !important;
        box-shadow: none !important;
        margin: 0 !important;
    }
    #trail-map :global(.hiiko-style-pill),
    #trail-map :global(.hiiko-3d-pill) {
        display: inline-flex !important;
        align-items: center;
        justify-content: center;
        gap: 7px;
        width: auto !important;
        height: 40px !important;
        padding: 0 14px !important;
        border-radius: 9999px !important;
        background: rgba(var(--menu-background)) !important;
        color: rgba(var(--content)) !important;
        font-size: 13px;
        font-weight: 700;
        border: 1px solid var(--color-border) !important;
        box-shadow: 0 4px 14px rgb(20 36 32 / 0.14);
        cursor: pointer;
        white-space: nowrap;
    }
    #trail-map :global(.hiiko-3d-pill[aria-pressed="true"]) {
        background: var(--color-forest) !important;
        color: #ffffff !important;
        border-color: var(--color-forest) !important;
    }
    #trail-map :global(.maplibregl-ctrl-bottom-right) {
        bottom: 16px;
        right: 16px;
        display: flex;
        flex-direction: column;
        align-items: flex-end;
        gap: 10px;
    }
    #trail-map :global(.maplibregl-ctrl-bottom-left) {
        bottom: 16px;
        left: 16px;
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: 6px;
    }
    @media (width < 1024px) {
        #trail-map :global(.maplibregl-ctrl-bottom-right) {
            bottom: 124px;
            right: 10px;
        }
        #trail-map :global(.maplibregl-ctrl-bottom-left) {
            bottom: 124px;
            left: 10px;
        }
    }
    #trail-map :global(.maplibregl-ctrl-bottom-right .maplibregl-ctrl-group) {
        border-radius: 9999px;
        box-shadow: 0 4px 14px rgb(20 36 32 / 0.14);
        border: 1px solid var(--color-border);
        overflow: hidden;
        margin: 0;
        background: rgba(var(--menu-background));
    }
    #trail-map :global(.maplibregl-ctrl-bottom-right .maplibregl-ctrl-group button) {
        width: 40px;
        height: 40px;
    }
</style>
