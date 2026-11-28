import { loadLegalDocument, type LegalDocument } from "#lib/util/consent_util.ts";
import type { Load } from "@sveltejs/kit";

export type { LegalDocument };

export const load: Load = async ({ fetch }) => ({
    legal: await loadLegalDocument(fetch, "privacy"),
});
