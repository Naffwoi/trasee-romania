/**
 * Strips a case-insensitive "Bearer " prefix (same rule as PocketBase) and
 * returns the bare token; a header without the prefix is returned trimmed.
 */
export function bearerToken(header: string | null | undefined): string {
    const h = (header ?? '').trim();
    if (h.length > 7 && h.slice(0, 7).toLowerCase() === 'bearer ') {
        return h.slice(7).trim();
    }
    return h;
}
