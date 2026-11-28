import {
    LEGAL_DOC_NAMES,
    fetchLegalVersion,
    parseConsentRequiredHeader,
    sanitizeNextPath,
    type LegalDocName,
} from "#lib/util/consent_util.ts";
import { redirect, type Load } from "@sveltejs/kit";

export const load: Load = async ({ fetch, url }) => {
    const next = sanitizeNextPath(url.searchParams.get("next"));

    let requiredDocs: LegalDocName[] | null = null;
    try {
        const accountRes = await fetch("/api/v1/account");
        if (accountRes.ok) {
            const account = (await accountRes.json()) as { missing_consents?: unknown };
            if (Array.isArray(account?.missing_consents)) {
                requiredDocs = parseConsentRequiredHeader(
                    account.missing_consents
                        .filter((doc): doc is string => typeof doc === "string")
                        .join(","),
                );
            }
        }
    } catch {
        // Fall back to query params below when /api/v1/account is unavailable.
    }

    if (requiredDocs !== null && requiredDocs.length === 0) {
        redirect(302, next);
    }

    if (requiredDocs === null) {
        const parsedDocs = parseConsentRequiredHeader(url.searchParams.get("docs"));
        requiredDocs = parsedDocs.length > 0 ? parsedDocs : [...LEGAL_DOC_NAMES];
    }

    const entries = await Promise.all(
        requiredDocs.map(async (doc) => [doc, await fetchLegalVersion(fetch, doc)] as const),
    );
    const legalVersions = Object.fromEntries(entries) as Partial<Record<LegalDocName, string>>;

    return {
        requiredDocs,
        next,
        legalVersions,
    };
};
