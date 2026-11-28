import GPX from "#lib/models/gpx/gpx.ts";
import { describe, expect, it } from "vitest";
import {
    acceptedRouteAnchorNamespaces,
    isAcceptedRouteAnchorNamespace,
    legacyRouteAnchorNamespace,
    routeAnchorNamespace,
    routeToStoredGpx,
    splitTrackSegmentsAtAnchors,
} from "./gpx_segment_util";

const twoLegGpx = `<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1"><trk>
  <trkseg>
    <trkpt lat="45.5" lon="25.5" />
    <trkpt lat="45.6" lon="25.6" />
  </trkseg>
  <trkseg>
    <trkpt lat="45.6" lon="25.6" />
    <trkpt lat="45.7" lon="25.7" />
  </trkseg>
</trk></gpx>`;

describe("gpx_segment_util namespaces", () => {
    it("writes the trasee.skillfy.ro namespace on stored GPX", () => {
        expect(routeAnchorNamespace).toBe("https://trasee.skillfy.ro/xmlns/gpx/1");
        expect(legacyRouteAnchorNamespace).toBe("https://wanderer.to/xmlns/gpx/1");
        expect(acceptedRouteAnchorNamespaces).toContain(routeAnchorNamespace);
        expect(acceptedRouteAnchorNamespaces).toContain(legacyRouteAnchorNamespace);
        expect(isAcceptedRouteAnchorNamespace("https://trasee.skillfy.ro/xmlns/gpx/1")).toBe(true);
        expect(isAcceptedRouteAnchorNamespace("https://wanderer.to/xmlns/gpx/1")).toBe(true);
        expect(isAcceptedRouteAnchorNamespace("https://example.com/xmlns/gpx/1")).toBe(false);

        const stored = routeToStoredGpx(GPX.parse(twoLegGpx));
        expect(stored).toContain('xmlns:wanderer="https://trasee.skillfy.ro/xmlns/gpx/1"');
        expect(stored).not.toContain("wanderer.to");
    });

    it("reads and splits GPX using the legacy wanderer.to namespace", () => {
        const legacyXml = `<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1" xmlns:wanderer="https://wanderer.to/xmlns/gpx/1"><trk><trkseg>
          <trkpt lat="45.5" lon="25.5" />
          <trkpt lat="45.6" lon="25.6"><extensions><wanderer:anchor /></extensions></trkpt>
          <trkpt lat="45.7" lon="25.7" />
        </trkseg></trk></gpx>`;

        const parsed = GPX.parse(legacyXml);
        splitTrackSegmentsAtAnchors(parsed);

        expect(parsed.trk?.[0].trkseg).toHaveLength(2);
        expect((parsed.$ as Record<string, string>)["xmlns:wanderer"]).toBeUndefined();
    });

    it("reads and splits GPX using the new trasee.skillfy.ro namespace with custom prefix", () => {
        const newXml = `<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1" xmlns:trasee="https://trasee.skillfy.ro/xmlns/gpx/1"><trk><trkseg>
          <trkpt lat="45.5" lon="25.5" />
          <trkpt lat="45.6" lon="25.6"><extensions><trasee:anchor /></extensions></trkpt>
          <trkpt lat="45.7" lon="25.7" />
        </trkseg></trk></gpx>`;

        const parsed = GPX.parse(newXml);
        splitTrackSegmentsAtAnchors(parsed);

        expect(parsed.trk?.[0].trkseg).toHaveLength(2);
        expect((parsed.$ as Record<string, string>)["xmlns:trasee"]).toBeUndefined();
    });
});
