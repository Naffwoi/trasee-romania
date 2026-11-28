import GPX from "#lib/models/gpx/gpx.ts";
import type { Trail } from "#lib/models/trail.ts";
import { decodePolyline } from "#lib/util/polyline_util.ts";
import type { Feature, FeatureCollection } from "geojson";

export const TRAIL_COLORS = [
    "#1F5A4E", // forest (primary hiiko route color)
    "#ff7f0e", // orange
    "#2ca02c", // green
    "#d62728", // red
    "#9467bd", // purple
    "#8c564b", // brown
    "#e377c2", // pink
    "#373642", // gray
    "#fae455", // yellow
    "#17becf", // teal
];

export function hashStringToIndex(str: string, max: number): number {
    let hash = 0;
    for (let i = 0; i < str.length; i++) {
        hash = (hash << 5) - hash + str.charCodeAt(i);
        hash |= 0;
    }
    return Math.abs(hash) % max;
}

export function hasTrailDetails(trail: Trail | undefined): trail is Trail {
    return Boolean(trail?.name?.trim());
}

export function buildMapData(
    trails: Trail[],
    serverClusters?: GeoJSON.FeatureCollection,
    clusterTrails = false,
): [Record<string, FeatureCollection>, FeatureCollection, FeatureCollection] {
    const clusterData: FeatureCollection = serverClusters ?? {
        type: "FeatureCollection",
        features: [],
    };
    const previewData: FeatureCollection = {
        type: "FeatureCollection",
        features: [],
    };
    const gpxDataMap: Record<string, FeatureCollection> = {};

    trails.forEach((t) => {
        if (t.id) {
            let fc: FeatureCollection | null = null;
            if (t.expand?.gpx) {
                fc = t.expand.gpx.toGeoJSON();
            } else if (t.expand?.gpx_data) {
                fc = GPX.parse(t.expand.gpx_data).toGeoJSON();
            } else if (!clusterTrails && t.polyline) {
                const coords = decodePolyline(t.polyline, 5);
                if (coords.length >= 2) {
                    fc = {
                        type: "FeatureCollection",
                        features: [
                            {
                                type: "Feature",
                                properties: {},
                                geometry: {
                                    type: "LineString",
                                    coordinates: coords,
                                },
                            },
                        ],
                    };
                }
            }

            if (fc) {
                fc.features.forEach((f) => {
                    if (f.properties) {
                        f.properties.bounding_box_diagonal = t.bounding_box_diagonal;
                    }
                });
                gpxDataMap[t.id] = fc;
            }
        }

        if (clusterTrails) {
            if (!serverClusters && t.lat !== undefined && t.lon !== undefined) {
                clusterData.features.push({
                    id: t.id,
                    type: "Feature",
                    properties: {
                        trail: t.id,
                        bounding_box_diagonal: t.bounding_box_diagonal,
                        category_icon: t.expand?.category?.icon ?? "",
                        subcategory_id: t.subcategory ?? "",
                    },
                    geometry: {
                        type: "Point",
                        coordinates: [t.lon ?? 0, t.lat ?? 0],
                    },
                } as Feature);
            }

            if (t.polyline) {
                previewData.features.push({
                    id: t.id,
                    type: "Feature",
                    properties: {
                        trail: t.id,
                        bounding_box_diagonal: t.bounding_box_diagonal,
                        category_icon: t.expand?.category?.icon ?? "",
                        subcategory_id: t.subcategory ?? "",
                        color: TRAIL_COLORS[hashStringToIndex(t.id ?? "", TRAIL_COLORS.length)],
                    },
                    geometry: {
                        type: "LineString",
                        coordinates: decodePolyline(t.polyline, 5),
                    },
                });
            }
        }
    });

    return [gpxDataMap, clusterData, previewData];
}

export function hasTrailElevationData(
    active: Trail | undefined,
    gpxDataMap: Record<string, FeatureCollection>,
): boolean {
    if (!active?.id) return false;
    if ((active.elevation_gain ?? 0) > 0 || (active.elevation_loss ?? 0) > 0) {
        return true;
    }
    const fc = gpxDataMap[active.id];
    if (!fc?.features?.length) return false;
    for (const f of fc.features) {
        const g = f.geometry;
        if (!g) continue;
        if (g.type === "LineString") {
            if (g.coordinates.some((c) => Number.isFinite(c?.[2]) && c[2] !== 0)) {
                return true;
            }
        } else if (g.type === "MultiLineString") {
            if (
                g.coordinates.some((seg) =>
                    seg.some((c) => Number.isFinite(c?.[2]) && c[2] !== 0),
                )
            ) {
                return true;
            }
        }
    }
    return false;
}

export function getBboxTupleFromGpxMap(
    gpxDataMap: Record<string, FeatureCollection>,
): [number, number, number, number] {
    let minX = Infinity,
        minY = Infinity,
        maxX = -Infinity,
        maxY = -Infinity;

    for (const [xMin, yMin, xMax, yMax] of Object.values(gpxDataMap)
        .filter((d) => d.bbox !== undefined)
        .map((d) => d.bbox!)) {
        minX = Math.min(minX, xMin);
        minY = Math.min(minY, yMin);
        maxX = Math.max(maxX, xMax);
        maxY = Math.max(maxY, yMax);
    }

    if (minX < Infinity && minY < Infinity && maxX > -Infinity && maxY > -Infinity) {
        return [minX, minY, maxX, maxY];
    }
    return [0, 0, 0, 0];
}
