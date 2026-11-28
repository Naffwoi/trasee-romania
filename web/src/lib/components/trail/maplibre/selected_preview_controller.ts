import { haversineDistance } from "#lib/models/gpx/utils.ts";
import type { Trail } from "#lib/models/trail.ts";
import { decodePolyline } from "#lib/util/polyline_util.ts";
import type { BaseLayer } from "#lib/vendor/maplibre-layer-manager/layers.ts";
import type { LayerManager } from "#lib/vendor/maplibre-layer-manager/maplibre-layer-manager.ts";
import * as M from "maplibre-gl";

export function createSelectedEndpointElement(kind: "start" | "end"): HTMLDivElement {
    const element = document.createElement("div");
    if (kind === "start") {
        element.setAttribute("data-testid", "selected-trail-start-marker");
        element.style.cssText =
            "width:16px;height:16px;border-radius:50%;background:#ffffff;border:2.5px solid #1F5A4E;box-shadow:0 1px 4px rgba(0,0,0,0.35);pointer-events:none;";
    } else {
        element.setAttribute("data-testid", "selected-trail-end-marker");
        element.style.cssText =
            "width:16px;height:16px;border-radius:50%;background:#1F5A4E;border:2px solid #ffffff;box-shadow:0 1px 4px rgba(0,0,0,0.35);display:flex;align-items:center;justify-content:center;color:#ffffff;font-size:8px;pointer-events:none;";
        const icon = document.createElement("i");
        icon.className = "fa fa-flag-checkered";
        icon.setAttribute("aria-hidden", "true");
        element.appendChild(icon);
    }
    return element;
}

export async function syncSelectedPreviewRouteOnMap(params: {
    map: M.Map;
    layerManager: LayerManager;
    preview: Trail | null;
    selectedPolylineCache: Map<string, string>;
    isStale: () => boolean;
    onMarkers: (markers: M.Marker[]) => void;
    clearMarkers: () => void;
}): Promise<void> {
    const { map, layerManager, preview, selectedPolylineCache, isStale, onMarkers, clearMarkers } = params;

    layerManager.removeLayer("selected-trail-route");
    clearMarkers();
    if (!preview?.id) return;

    let encoded =
        preview.hover_polyline ||
        preview.polyline ||
        selectedPolylineCache.get(preview.id);

    if (!encoded) {
        try {
            const res = await fetch("/api/v1/search/multi", {
                method: "POST",
                body: JSON.stringify({
                    queries: [
                        {
                            indexUid: "trails",
                            q: "",
                            filter: [`id = '${preview.id}'`],
                            attributesToRetrieve: ["id", "polyline"],
                            hitsPerPage: 1,
                        },
                    ],
                }),
            });
            if (res.ok) {
                const data = await res.json();
                encoded = data?.results?.[0]?.hits?.[0]?.polyline;
            }
        } catch {
            // Ignore transient search error on selection preview.
        }
    }

    if (isStale() || !encoded) {
        return;
    }
    selectedPolylineCache.set(preview.id, encoded);

    const coords = decodePolyline(encoded, 5);
    if (coords.length < 2) return;

    const isClosedLoop =
        coords.length >= 4 &&
        haversineDistance(
            coords[0][1],
            coords[0][0],
            coords[coords.length - 1][1],
            coords[coords.length - 1][0],
        ) <= 180;

    const lineGeoJson: GeoJSON.FeatureCollection = {
        type: "FeatureCollection",
        features: [
            {
                type: "Feature",
                properties: { trail: preview.id },
                geometry: { type: "LineString", coordinates: coords },
            },
        ],
    };

    const sources: Record<string, M.SourceSpecification> = {
        "selected-trail-route": {
            type: "geojson",
            data: lineGeoJson,
        },
    };
    const layers: M.LayerSpecification[] = [];

    if (isClosedLoop) {
        sources["selected-trail-loop-fill"] = {
            type: "geojson",
            data: {
                type: "FeatureCollection",
                features: [
                    {
                        type: "Feature",
                        properties: { trail: preview.id },
                        geometry: {
                            type: "Polygon",
                            coordinates: [[...coords, coords[0]]],
                        },
                    },
                ],
            },
        };
        layers.push({
            id: "selected-trail-loop-fill",
            type: "fill",
            source: "selected-trail-loop-fill",
            paint: {
                "fill-color": "#1F5A4E",
                "fill-opacity": 0.16,
            },
        });
    }

    layers.push(
        {
            id: "selected-trail-casing",
            type: "line",
            source: "selected-trail-route",
            layout: { "line-cap": "round", "line-join": "round" },
            paint: { "line-color": "#ffffff", "line-width": 9 },
        },
        {
            id: "selected-trail-route",
            type: "line",
            source: "selected-trail-route",
            layout: { "line-cap": "round", "line-join": "round" },
            paint: { "line-color": "#1F5A4E", "line-width": 5 },
        },
        {
            id: "selected-trail-carets",
            type: "symbol",
            source: "selected-trail-route",
            minzoom: 8,
            layout: {
                "symbol-placement": "line",
                "symbol-spacing": 140,
                "icon-image": "direction-caret",
                "icon-size": 0.65,
            },
        },
    );

    const layerSpec: BaseLayer = {
        spec: {
            version: 8,
            name: "selected-trail-route",
            glyphs: "/fonts/map/{fontstack}/{range}.pbf",
            sources,
            layers,
        },
    };
    layerManager.addLayer("selected-trail-route", layerSpec);

    const firstCoord = coords[0];
    const lastCoord = coords[coords.length - 1];
    const startMarker = new M.Marker({
        element: createSelectedEndpointElement("start"),
    })
        .setLngLat([firstCoord[0], firstCoord[1]])
        .addTo(map);
    const endMarker = new M.Marker({
        element: createSelectedEndpointElement("end"),
    })
        .setLngLat([lastCoord[0], lastCoord[1]])
        .addTo(map);
    onMarkers([startMarker, endMarker]);

    let minLon = Infinity,
        minLat = Infinity,
        maxLon = -Infinity,
        maxLat = -Infinity;
    for (const [lon, lat] of coords) {
        if (lon < minLon) minLon = lon;
        if (lon > maxLon) maxLon = lon;
        if (lat < minLat) minLat = lat;
        if (lat > maxLat) maxLat = lat;
    }
    if (Number.isFinite(minLon) && Number.isFinite(minLat)) {
        map.fitBounds(
            [
                [minLon, minLat],
                [maxLon, maxLat],
            ],
            {
                padding: { top: 120, bottom: 280, left: 60, right: 60 },
                maxZoom: 15,
                duration: 650,
            },
        );
    }
}
