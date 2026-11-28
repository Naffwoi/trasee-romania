import { render } from "svelte/server";
import { describe, expect, it } from "vitest";
import {
    EmergencySpatialIndex,
    findBestGsm112SignalSpot,
    type GsmSignalRecommendation,
} from "#lib/emergency/gsm_viewshed.ts";
import GsmSignalResult from "./gsm_signal_result.svelte";

const index = EmergencySpatialIndex.fromJson({
    v: 1,
    towers: [[4559000, 2550000, 1800, 35, 15, 1]],
    peaks: [],
});

function renderResult(result: GsmSignalRecommendation) {
    return render(GsmSignalResult, { props: { result } }).body.replace(/<!--.*?-->/g, "");
}

describe("GsmSignalResult terrain_unknown (H2.4)", () => {
    it("renders 'Nu știm sigur' in a neutral style when DEM has no terrain", () => {
        const rec = findBestGsm112SignalSpot({
            lat: 45.5,
            lon: 25.5,
            dem: { sampleElevation: () => null },
            index,
        });
        expect(rec.status).toBe("terrain_unknown");
        const html = renderResult(rec);
        expect(html).toContain("Nu știm sigur — urcă pe un loc deschis");
        expect(html).toContain('data-status="terrain_unknown"');
        expect(html).not.toMatch(/green|emerald/);
        expect(html.toLowerCase()).not.toContain("semnal bun");
        expect(html).not.toContain("Ai deja linie vizuală");
    });

    it("still renders the normal result for already_los", () => {
        const rec = findBestGsm112SignalSpot({
            lat: 45.5,
            lon: 25.5,
            dem: { sampleElevation: () => 1750 },
            index,
        });
        expect(rec.status).toBe("already_los");
        const html = renderResult(rec);
        expect(html).toContain("Ai deja linie vizuală");
        expect(html).not.toContain("Nu știm sigur");
    });
});
