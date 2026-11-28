import { forwardBackendFetch, toProxiedJsonResponse } from '#lib/server/backend_proxy.ts';
import { LEGAL_DOC_NAMES } from '#lib/util/consent_util.ts';
import type { RequestEvent } from '@sveltejs/kit';

const ALLOWED_LEGAL_DOCS = new Set<string>(LEGAL_DOC_NAMES);
const LEGAL_CACHE_CONTROL = 'public, max-age=300, stale-while-revalidate=600';

export async function GET(event: RequestEvent) {
    const doc = event.params.doc ?? '';
    if (!ALLOWED_LEGAL_DOCS.has(doc)) {
        return Response.json({ message: 'not_found' }, { status: 404 });
    }

    const result = await forwardBackendFetch(event, `/legal/${encodeURIComponent(doc)}`, {
        method: 'GET',
        headers: {
            Accept: 'application/json',
        },
    });
    if ('error' in result) {
        return result.error;
    }

    return toProxiedJsonResponse(
        result.response,
        result.response.ok ? { 'Cache-Control': LEGAL_CACHE_CONTROL } : undefined,
    );
}
