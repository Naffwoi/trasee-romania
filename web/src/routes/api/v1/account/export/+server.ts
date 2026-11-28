import {
    forwardBackendFetch,
    resolveAuthHeader,
    toProxiedJsonResponse,
} from '#lib/server/backend_proxy.ts';
import type { RequestEvent } from '@sveltejs/kit';

const DEFAULT_CONTENT_TYPE = 'application/zip';
const DEFAULT_CONTENT_DISPOSITION = 'attachment; filename="trasee-romania-date.zip"';
const EXPORT_TIMEOUT_MS = 120_000;

export async function GET(event: RequestEvent) {
    const authHeader = resolveAuthHeader(event);
    if (!authHeader) {
        return Response.json({ message: 'Unauthorized' }, { status: 401 });
    }

    const result = await forwardBackendFetch(event, '/account/export', {
        method: 'GET',
        headers: {
            Authorization: authHeader,
        },
        timeoutMs: EXPORT_TIMEOUT_MS,
    });
    if ('error' in result) {
        return result.error;
    }

    const { response } = result;
    if (!response.ok) {
        return toProxiedJsonResponse(response);
    }

    const headers: Record<string, string> = {
        'Content-Type': response.headers.get('Content-Type') || DEFAULT_CONTENT_TYPE,
        'Content-Disposition':
            response.headers.get('Content-Disposition') || DEFAULT_CONTENT_DISPOSITION,
        'Cache-Control': 'private, no-store',
    };

    return new Response(response.body, {
        status: response.status,
        headers,
    });
}
