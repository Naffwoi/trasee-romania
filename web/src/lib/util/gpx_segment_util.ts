import GPX from "#lib/models/gpx/gpx.ts";
import TrackSegment, { segmentDurationMs } from "#lib/models/gpx/track-segment.ts";
import GPXWaypoint, { hasRouteAnchor, routeAnchorElement } from "#lib/models/gpx/waypoint.ts";

// The route editor takes its anchors from the boundaries between track
// segments. When a drawn route is saved or exported, the point where two
// segments met is marked with this extension so the editor can split it again.
export const routeAnchorNamespace = "https://trasee.skillfy.ro/xmlns/gpx/1";
export const legacyRouteAnchorNamespace = "https://wanderer.to/xmlns/gpx/1";
export const acceptedRouteAnchorNamespaces = [
    routeAnchorNamespace,
    legacyRouteAnchorNamespace,
] as const;

export function isAcceptedRouteAnchorNamespace(value: string | undefined): boolean {
    return value !== undefined && (acceptedRouteAnchorNamespaces as readonly string[]).includes(value);
}

function markRouteAnchor(point: GPXWaypoint): boolean {
    const extensions = point.extensions as unknown;
    if (extensions === undefined || extensions === "") {
        (point as any).extensions = { [routeAnchorElement]: "" };
        return true;
    }
    if (typeof extensions === "object" && extensions !== null) {
        (extensions as Record<string, unknown>)[routeAnchorElement] = "";
        return true;
    }
    return false;
}

function unmarkRouteAnchor(point: GPXWaypoint, extraAnchorElements: readonly string[] = []): boolean {
    const extensions = point.extensions as unknown;
    if (typeof extensions !== "object" || extensions === null) {
        return false;
    }
    const extRecord = extensions as Record<string, unknown>;
    let removed = false;

    if (hasRouteAnchor(point)) {
        delete extRecord[routeAnchorElement];
        removed = true;
    }
    for (const elementName of extraAnchorElements) {
        if (Object.prototype.hasOwnProperty.call(extRecord, elementName)) {
            delete extRecord[elementName];
            removed = true;
        }
    }
    if (removed && Object.keys(extRecord).length === 0) {
        point.extensions = undefined;
    }
    return removed;
}

export function joinContiguousTrackSegments(gpx: GPX) {
    let marked = false;

    for (const track of gpx.trk ?? []) {
        const joined: TrackSegment[] = [];

        for (const segment of track.trkseg ?? []) {
            const points = segment.trkpt ?? [];
            if (points.length === 0) {
                continue;
            }

            const current = joined.at(-1);
            const last = current?.trkpt?.at(-1);
            const first = points[0];
            const meets = last != null && Number(last.$.lat) === Number(first.$.lat) && Number(last.$.lon) === Number(first.$.lon);

            if (current?.trkpt && !current.extensions && !segment.extensions && meets && markRouteAnchor(last)) {
                // Not a spread: a long track exceeds the argument limit.
                for (let i = 1; i < points.length; i++) current.trkpt.push(points[i]);
                marked = true;
            } else {
                joined.push(segment);
            }
        }

        track.trkseg = joined;
    }

    if (marked) {
        (gpx.$ as Record<string, string>)["xmlns:wanderer"] = routeAnchorNamespace;
    }
}

export function splitTrackSegmentsAtAnchors(gpx: GPX) {
    const attrs = (gpx.$ ?? {}) as Record<string, string>;
    const matchedXmlnsAttrs: string[] = [];
    const extraAnchorElements: string[] = [];

    for (const [key, value] of Object.entries(attrs)) {
        if (key.startsWith("xmlns:") && isAcceptedRouteAnchorNamespace(value)) {
            matchedXmlnsAttrs.push(key);
            const prefix = key.slice("xmlns:".length);
            const elementName = `${prefix}:anchor`;
            if (elementName !== routeAnchorElement) {
                extraAnchorElements.push(elementName);
            }
        }
    }

    for (const track of gpx.trk ?? []) {
        const split: TrackSegment[] = [];

        for (const segment of track.trkseg ?? []) {
            const points = segment.trkpt ?? [];
            let start = 0;

            for (let i = 0; i < points.length; i++) {
                if (!unmarkRouteAnchor(points[i], extraAnchorElements) || i === 0 || i === points.length - 1) {
                    continue;
                }
                const leg = new TrackSegment({ extensions: segment.extensions });
                leg.trkpt = points.slice(start, i + 1);
                split.push(leg);
                points[i] = new GPXWaypoint(points[i]);
                start = i;
            }

            if (start === 0) {
                split.push(segment);
            } else {
                const leg = new TrackSegment({ extensions: segment.extensions });
                leg.trkpt = points.slice(start);
                split.push(leg);
            }
        }

        track.trkseg = split;
    }

    for (const attr of matchedXmlnsAttrs) {
        delete attrs[attr];
    }
    delete attrs["xmlns:wanderer"];
}

export function routeToStoredGpx(gpx: GPX): string {
    const stored = GPX.parse(gpx.toString());
    joinContiguousTrackSegments(stored);
    return stored.toString();
}

/**
 * The duration of the file routeToStoredGpx writes, for use on every edit, where
 * serializing and parsing a long route is too slow. Joining marks the last point
 * of a leg, so those are copied to leave the route as it is.
 */
export function storedDurationMs(gpx: GPX): number {
    const joined = {
        $: {},
        trk: (gpx.trk ?? []).map((track) => ({
            trkseg: (track.trkseg ?? []).map((segment) => {
                const trkpt = [...(segment.trkpt ?? [])];
                const last = trkpt.at(-1);
                if (last) {
                    const extensions = last.extensions as unknown;
                    trkpt[trkpt.length - 1] = {
                        ...last,
                        extensions: typeof extensions === "object" && extensions !== null ? { ...extensions } : extensions,
                    } as GPXWaypoint;
                }
                return { trkpt, extensions: segment.extensions };
            }),
        })),
    } as unknown as GPX;
    joinContiguousTrackSegments(joined);

    return (joined.trk ?? []).reduce(
        (total, track) => (track.trkseg ?? []).reduce((sum, segment) => sum + segmentDurationMs(segment), total),
        0,
    );
}
