import { describe, expect, it } from "vitest";
import type { Subcategory } from "#lib/models/subcategory.ts";
import {
    findViaFerrataSubcategory,
    isViaFerrataSelected,
    toggleViaFerrataSubcategory,
} from "./via_ferrata_filter.ts";

const VF_SUB: Subcategory = {
    id: "sub-vf-1",
    category: "cat-hiking",
    name: "Via Ferrata",
};

const OTHER_SUB: Subcategory = {
    id: "sub-alpine",
    category: "cat-hiking",
    name: "Alpine",
};

describe("via_ferrata_filter", () => {
    it("finds Via Ferrata subcategory case-insensitively and handles absence", () => {
        expect(findViaFerrataSubcategory([OTHER_SUB, VF_SUB])?.id).toBe("sub-vf-1");
        expect(findViaFerrataSubcategory([OTHER_SUB])).toBeUndefined();
        expect(
            findViaFerrataSubcategory([{ id: "s2", category: "c1", name: "  via ferrata " }])?.id,
        ).toBe("s2");
    });

    it("toggles Via Ferrata subcategory while preserving other selections", () => {
        expect(isViaFerrataSelected(["sub-alpine"], VF_SUB)).toBe(false);
        const added = toggleViaFerrataSubcategory(["sub-alpine"], VF_SUB);
        expect(added).toEqual(["sub-alpine", "sub-vf-1"]);
        expect(isViaFerrataSelected(added, VF_SUB)).toBe(true);

        const removed = toggleViaFerrataSubcategory(added, VF_SUB);
        expect(removed).toEqual(["sub-alpine"]);
        expect(isViaFerrataSelected(removed, VF_SUB)).toBe(false);
        expect(isViaFerrataSelected(["sub-vf-1"], undefined)).toBe(false);
    });
});
