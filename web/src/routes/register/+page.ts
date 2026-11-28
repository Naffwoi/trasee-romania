import { fetchLegalVersion } from "#lib/util/consent_util.ts";
import type { Load } from "@sveltejs/kit";

export const load: Load = async ({ fetch }) => {
    const [privacy, terms] = await Promise.all([
        fetchLegalVersion(fetch, "privacy"),
        fetchLegalVersion(fetch, "terms"),
    ]);
    return {
        legalVersions: {
            privacy,
            terms,
        },
    };
};
