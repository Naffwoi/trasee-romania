import type { Trail } from "#lib/models/trail.ts";
import type { Waypoint } from "#lib/models/waypoint.ts";
import type { Subcategory } from "#lib/models/subcategory.ts";
import { findStartAndEndPoints } from "#lib/util/geojson_util.ts";
import {
    createMarkerFromWaypoint,
    createPopupFromTrail,
    FontawesomeMarker,
} from "#lib/util/maplibre_util.ts";
import { ensureTrailheadImages, withTrailheadIcons } from "#lib/util/trailhead_marker.ts";
import { ClusterLayer } from "#lib/vendor/maplibre-layer-manager/cluster-layer.ts";
import type { LayerManager } from "#lib/vendor/maplibre-layer-manager/maplibre-layer-manager.ts";
import { PreviewLayer } from "#lib/vendor/maplibre-layer-manager/preview-layer.ts";
import { TrailLayer } from "#lib/vendor/maplibre-layer-manager/trail-layer.ts";
import type { FeatureCollection, GeoJSON } from "geojson";
import * as M from "maplibre-gl";
import { hasTrailDetails } from "./map_data";

export function buildMapLocale(localeStr: string | null | undefined): Record<string, string> | undefined {
    if (!localeStr?.startsWith("ro")) return undefined;
    return {
        "AttributionControl.ToggleAttribution": "Comută atribuirea",
        "AttributionControl.MapFeedback": "Semnalează o problemă pe hartă",
        "FullscreenControl.Enter": "Ecran complet",
        "FullscreenControl.Exit": "Ieși din ecran complet",
        "GeolocateControl.FindMyLocation": "Găsește locația mea",
        "GeolocateControl.LocationNotAvailable": "Locația nu este disponibilă",
        "NavigationControl.ResetBearing": "Resetează orientarea spre nord",
        "NavigationControl.ZoomIn": "Mărește",
        "NavigationControl.ZoomOut": "Micșorează",
    };
}

export function resolveEpcThemeColors(isDark: boolean) {
    if (isDark) {
        return {
            profileLineColor: "#34D399",
            profileBackgroundColor: "rgba(52, 211, 153, 0.20)",
            elevationGridColor: "#ddd2",
            labelColor: "#ddd8",
            crosshairColor: "#fff5",
            tooltipBackgroundColor: "#142420",
            tooltipTextColor: "#fff",
        };
    }
    return {
        profileLineColor: "#1F5A4E",
        profileBackgroundColor: "rgba(31, 90, 78, 0.16)",
        elevationGridColor: "#0002",
        labelColor: "#0009",
        crosshairColor: "#0005",
        tooltipBackgroundColor: "#fff",
        tooltipTextColor: "#000",
    };
}

export function createHoverHighlightMarker(position: M.LngLatLike, map: M.Map): M.Marker {
    const element = document.createElement("div");
    element.className = "trail-hover-marker";
    element.style.cssText =
        "width:20px;height:20px;border:3px solid white;border-radius:50%;box-shadow:0 0 0 3px #1F5A4E;pointer-events:none";
    return new M.Marker({ element }).setLngLat(position).addTo(map);
}

export function shouldCloseClusterPopupOnMove(
    map: M.Map,
    clusterPopup: M.Popup,
    clusterPopupTrail: string | undefined,
    e: M.MapMouseEvent,
): boolean {
    const trailLayers = ["unclustered-point", "preview", "preview-start-points"].filter((id) =>
        map.getLayer(id),
    );
    const onTrail = map
        .queryRenderedFeatures(e.point, { layers: trailLayers })
        .some((feature) => (feature.properties.trail ?? feature.properties.id) === clusterPopupTrail);
    return !onTrail && map.project(clusterPopup.getLngLat()).dist(map.project(e.lngLat)) > 60;
}

export function addStartEndMarkersToTrailLayer(params: {
    map: M.Map;
    layerManager: LayerManager;
    trail: Trail;
    id: string | undefined;
    geojson: GeoJSON | null | undefined;
    showInfoPopup: boolean;
    clusterTrails: boolean;
}): void {
    const { map, layerManager, trail, id, geojson, showInfoPopup, clusterTrails } = params;
    if (!map || !trail || !id || !(layerManager.layers[id] instanceof TrailLayer)) {
        return;
    }

    const startMarker = new FontawesomeMarker({ icon: "fa fa-bullseye" }, {});
    layerManager.layers[id].markers.start = startMarker;

    if (!geojson) {
        if (trail.lon && trail.lat) {
            startMarker.setLngLat([trail.lon, trail.lat]).addTo(map);
        }
        return;
    }

    const startEndPoint = findStartAndEndPoints(geojson);
    if (!startEndPoint.length) {
        return;
    }

    const endMarker = new FontawesomeMarker({ icon: "fa fa-flag-checkered" }, {});
    layerManager.layers[id].markers.end = endMarker;

    startMarker.setLngLat(startEndPoint[0] as M.LngLatLike);
    endMarker.setLngLat(startEndPoint[startEndPoint.length - 1] as M.LngLatLike);

    if (showInfoPopup) {
        const popup = createPopupFromTrail(trail);
        startMarker.setPopup(popup);
        endMarker.setPopup(popup);
    }

    startMarker.addTo(map);
    if (!clusterTrails) {
        endMarker.addTo(map);
    }
}

export function syncWaypointMarkersOnMap(params: {
    map: M.Map | null | undefined;
    markers: M.Marker[];
    waypoints: Waypoint[];
    displayWaypoints: boolean;
    onmarkerdragend?: (marker: M.Marker, wpId?: string) => void;
}): M.Marker[] {
    const { map, markers, waypoints, displayWaypoints, onmarkerdragend } = params;
    if (!map) return markers;

    if (!displayWaypoints) {
        for (const m of markers) m.remove();
        return [];
    }

    const updated = [...markers];
    for (const waypoint of waypoints) {
        if (!updated.find((m) => m._element.id == waypoint.id)) {
            const marker = createMarkerFromWaypoint(waypoint, onmarkerdragend);
            marker.addTo(map);
            updated.push(marker);
        }
    }
    return updated.filter((marker) => {
        if (!waypoints.find((w) => w.id == marker._element.id)) {
            marker.remove();
            return false;
        }
        return true;
    });
}

export async function mountClusterLayerOnMap(params: {
    map: M.Map;
    layerManager: LayerManager;
    geojson: FeatureCollection;
    subcategories: Pick<Subcategory, "id" | "icon">[];
    trails: Trail[];
    showClusterPopups: boolean;
    suppressUnclusteredZoom: boolean;
    hasTrailPinSelect: boolean;
    isStale: (target: M.Map, style: M.Map["style"]) => boolean;
    onHighlight: (trail: Trail, lngLat: M.LngLatLike) => void;
    onUnhighlight: () => void;
}): Promise<void> {
    const {
        map,
        layerManager,
        geojson,
        subcategories,
        trails,
        showClusterPopups,
        suppressUnclusteredZoom,
        hasTrailPinSelect,
        isStale,
        onHighlight,
        onUnhighlight,
    } = params;

    if (!geojson || !map.style) return;
    const style = map.style;
    const markers = withTrailheadIcons(geojson, subcategories);
    await ensureTrailheadImages(map, markers);
    if (isStale(map, style)) return;

    layerManager.addLayer(
        "clusters",
        new ClusterLayer(
            map,
            markers,
            {
                "unclustered-point": {
                    onEnter: (e) => {
                        if (!window.matchMedia("(hover: hover)").matches) return;
                        map.getCanvas().style.cursor = "pointer";
                        if (hasTrailPinSelect) return;
                        const id = (e as any).features[0].properties.id;
                        const trail = trails.find((t) => t.id === id);
                        if (!hasTrailDetails(trail)) return;
                        onHighlight(trail, e.lngLat);
                    },
                    onLeave: () => {
                        map.getCanvas().style.cursor = "";
                        if (!showClusterPopups) onUnhighlight();
                    },
                },
            },
            { suppressUnclusteredZoom },
        ),
    );
}

export async function mountPreviewLayerOnMap(params: {
    map: M.Map;
    layerManager: LayerManager;
    geojson: FeatureCollection;
    subcategories: Pick<Subcategory, "id" | "icon">[];
    showStartMarker: boolean;
    trails: Trail[];
    showClusterPopups: boolean;
    isStale: (target: M.Map, style: M.Map["style"]) => boolean;
    onHighlight: (trail: Trail, lngLat: M.LngLatLike) => void;
    onUnhighlight: () => void;
}): Promise<void> {
    const {
        map,
        layerManager,
        geojson,
        subcategories,
        showStartMarker,
        trails,
        showClusterPopups,
        isStale,
        onHighlight,
        onUnhighlight,
    } = params;

    if (!geojson || !map.style) return;
    const style = map.style;
    const lines = withTrailheadIcons(geojson, subcategories);
    if (showStartMarker) await ensureTrailheadImages(map, lines);
    if (isStale(map, style)) return;

    const listener = {
        onEnter: (e: M.MapMouseEvent) => {
            if (!window.matchMedia("(hover: hover)").matches) return;
            map.getCanvas().style.cursor = "pointer";
            const trail = trails.find((t) => t.id === (e as any).features[0].properties.trail);
            if (!hasTrailDetails(trail)) return;
            onHighlight(trail, e.lngLat);
        },
        onLeave: () => {
            map.getCanvas().style.cursor = "";
            if (!showClusterPopups) onUnhighlight();
        },
    };
    layerManager.addLayer(
        "preview",
        new PreviewLayer(map, lines, {
            showStartMarker,
            listeners: { preview: listener, "preview-start-points": listener },
        }),
    );
}
