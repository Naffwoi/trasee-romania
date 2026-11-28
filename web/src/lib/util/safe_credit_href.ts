export function safeCreditHref(url: unknown): string | undefined {
    if (typeof url !== "string") return undefined;
    const trimmed = url.trim();
    if (!trimmed) return undefined;
    try {
        const parsed = new URL(trimmed);
        if ((parsed.protocol !== "http:" && parsed.protocol !== "https:") || !parsed.hostname) {
            return undefined;
        }
        return trimmed;
    } catch {
        return undefined;
    }
}
