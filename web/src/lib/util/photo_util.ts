/**
 * True when the trail has no real photo: empty name or the server-generated
 * route placeholder. Callers then show the app logo instead.
 */
export function isPlaceholderPhotoName(name?: string | null): boolean {
    if (!name) return true;
    const trimmed = name.trim();
    return trimmed.length === 0 || trimmed.includes("wanderer_route_placeholder");
}
