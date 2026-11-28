import type { Subcategory } from "#lib/models/subcategory.ts";

export function findViaFerrataSubcategory(subcategories: Subcategory[]): Subcategory | undefined {
    return subcategories.find((sub) => sub.name.trim().toLowerCase() === "via ferrata");
}

export function isViaFerrataSelected(
    selectedSubcategories: string[] | undefined,
    viaFerrataSub?: Subcategory,
): boolean {
    if (!viaFerrataSub) {
        return false;
    }
    return Boolean(selectedSubcategories?.includes(viaFerrataSub.id));
}

export function toggleViaFerrataSubcategory(
    selectedSubcategories: string[] | undefined,
    viaFerrataSub: Subcategory,
): string[] {
    const current = selectedSubcategories ?? [];
    if (current.includes(viaFerrataSub.id)) {
        return current.filter((id) => id !== viaFerrataSub.id);
    }
    return [...current, viaFerrataSub.id];
}
