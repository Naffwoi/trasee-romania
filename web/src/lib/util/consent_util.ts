export const LEGAL_DOC_NAMES = ["privacy", "terms"] as const;
export type LegalDocName = (typeof LEGAL_DOC_NAMES)[number];

export interface LegalDocument {
    document: string;
    version: string;
    title: string;
    body_md: string;
}

export const DEFAULT_LEGAL_VERSION = "0.1-draft";
export const LEGAL_PLACEHOLDER_TEXT = "Textul politicii este în lucru.";

const VALID_LEGAL_DOCS = new Set<string>(LEGAL_DOC_NAMES);

export function isLegalPlaceholder(bodyMd: string | null | undefined): boolean {
    const trimmed = (bodyMd ?? "").trim();
    return trimmed.length === 0 || trimmed === LEGAL_PLACEHOLDER_TEXT;
}

export async function loadLegalDocument(
    fetchFn: typeof fetch,
    doc: LegalDocName,
): Promise<LegalDocument> {
    const fallback: LegalDocument = {
        document: doc,
        version: DEFAULT_LEGAL_VERSION,
        title: "",
        body_md: "",
    };
    try {
        const response = await fetchFn(`/api/v1/legal/${doc}`);
        if (response.ok) {
            const payload = (await response.json()) as Partial<LegalDocument>;
            return {
                document: payload.document || fallback.document,
                version: payload.version || fallback.version,
                title: (payload.title ?? "").trim(),
                body_md: payload.body_md ?? fallback.body_md,
            };
        }
    } catch {
        // Fall back to draft placeholder if backend legal endpoint is unavailable.
    }
    return fallback;
}

export async function fetchLegalVersion(
    fetchFn: typeof fetch,
    doc: LegalDocName,
    init?: RequestInit,
): Promise<string> {
    try {
        const response = await (init
            ? fetchFn(`/api/v1/legal/${doc}`, init)
            : fetchFn(`/api/v1/legal/${doc}`));
        if (response.ok) {
            const payload = await response.json();
            if (typeof payload?.version === "string" && payload.version.trim().length > 0) {
                return payload.version.trim();
            }
        }
    } catch {
        // Fall back to default draft version if legal endpoint is unavailable.
    }
    return DEFAULT_LEGAL_VERSION;
}

async function readVersionMismatchExpected(res: Response): Promise<string | null> {
    try {
        const cloned = res.clone();
        const body = (await cloned.json()) as {
            error?: unknown;
            expected_version?: unknown;
        };
        if (body?.error === "version_mismatch") {
            return typeof body.expected_version === "string" && body.expected_version.trim().length > 0
                ? body.expected_version.trim()
                : "";
        }
    } catch {
        // Non-JSON response body.
    }
    return null;
}

/**
 * Posts a legal consent using a plain same-origin fetch (cookie-authenticated,
 * no Authorization header). If the server responds with
 * `409 {"error":"version_mismatch"}`, re-fetches `/api/v1/legal/{doc}` and
 * retries once.
 */
export async function postConsentWithRetry(
    doc: LegalDocName,
    version: string,
    fetchFn: typeof fetch = fetch,
): Promise<Response> {
    const postOnce = (ver: string) =>
        fetchFn("/api/v1/account/consents", {
            method: "POST",
            headers: {
                "Content-Type": "application/json",
            },
            body: JSON.stringify({ document: doc, version: ver }),
        });

    const initial = await postOnce(version || DEFAULT_LEGAL_VERSION);
    if (initial.status !== 409) {
        return initial;
    }

    const mismatchExpected = await readVersionMismatchExpected(initial);
    if (mismatchExpected === null) {
        return initial;
    }

    // The server's expected_version is authoritative; only re-read the legal
    // doc (bypassing any cache) when the 409 did not carry one.
    const freshVersion =
        mismatchExpected.length > 0
            ? mismatchExpected
            : await fetchLegalVersion(fetchFn, doc, { cache: "no-store" });

    return postOnce(freshVersion);
}

export async function recordConsents(
    docs: Array<{ document: LegalDocName; version?: string }>,
    fetchFn: typeof fetch = fetch,
): Promise<void> {
    const responses = await Promise.all(
        docs.map(({ document, version }) =>
            postConsentWithRetry(document, version || DEFAULT_LEGAL_VERSION, fetchFn),
        ),
    );
    if (responses.some((res) => !res.ok)) {
        throw new Error("failed_to_record_consents");
    }
}

export function parseConsentRequiredHeader(header: string | null | undefined): LegalDocName[] {
    if (!header) {
        return [];
    }
    const seen = new Set<LegalDocName>();
    for (const part of header.split(",")) {
        const normalized = part.trim().toLowerCase();
        if (VALID_LEGAL_DOCS.has(normalized)) {
            seen.add(normalized as LegalDocName);
        }
    }
    return Array.from(seen);
}

const CONTROL_CHAR_RE = /[\u0000-\u001f\u007f]/;
const SENTINEL_ORIGIN = "https://x.invalid";
const MAX_NEXT_PATH_LENGTH = 2048;

function isConsentPath(pathname: string): boolean {
    const lower = pathname.toLowerCase();
    return lower === "/consent" || lower.startsWith("/consent/");
}

export function sanitizeNextPath(next: string | null | undefined): string {
    if (!next || next.length > MAX_NEXT_PATH_LENGTH) {
        return "/";
    }
    if (next.includes("\\") || CONTROL_CHAR_RE.test(next)) {
        return "/";
    }
    const trimmed = next.trim();
    if (!trimmed.startsWith("/") || trimmed.startsWith("//")) {
        return "/";
    }
    let decoded: string;
    try {
        decoded = decodeURIComponent(trimmed);
    } catch {
        return "/";
    }
    if (decoded.includes("\\") || CONTROL_CHAR_RE.test(decoded) || decoded.startsWith("//")) {
        return "/";
    }
    let resolved: URL;
    try {
        resolved = new URL(trimmed, SENTINEL_ORIGIN);
    } catch {
        return "/";
    }
    if (
        resolved.origin !== SENTINEL_ORIGIN ||
        resolved.pathname.startsWith("//") ||
        isConsentPath(resolved.pathname)
    ) {
        return "/";
    }
    try {
        const resolvedDecoded = new URL(decoded, SENTINEL_ORIGIN);
        if (
            resolvedDecoded.origin !== SENTINEL_ORIGIN ||
            resolvedDecoded.pathname.startsWith("//") ||
            isConsentPath(resolvedDecoded.pathname)
        ) {
            return "/";
        }
    } catch {
        return "/";
    }
    return resolved.pathname + resolved.search + resolved.hash;
}

export function buildLoginRedirectUrl(
    url: Pick<URL, "pathname" | "search"> | null | undefined,
): string {
    if (!url) {
        return "/login";
    }
    return `/login?r=${encodeURIComponent(url.pathname + url.search)}`;
}

export function buildPostLoginRedirect(
    consentRequired: LegalDocName[],
    next: string | null | undefined,
): string {
    const safeNext = sanitizeNextPath(next);
    if (consentRequired.length === 0) {
        return safeNext;
    }
    const params = new URLSearchParams();
    params.set("docs", consentRequired.join(","));
    if (safeNext !== "/") {
        params.set("next", safeNext);
    }
    return `/consent?${params.toString()}`;
}
