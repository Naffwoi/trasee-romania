import { proxyPublicBackendJson } from '#lib/server/backend_proxy.ts';
import type { RequestEvent } from '@sveltejs/kit';

export async function GET(event: RequestEvent) {
    const trailId = event.params.id?.trim() ?? '';
    if (!trailId) {
        return Response.json({ message: 'missing_trail_id' }, { status: 400 });
    }
    return proxyPublicBackendJson(
        event,
        `/api/v1/trails/${encodeURIComponent(trailId)}/google-photos`,
        { 'Cache-Control': 'no-store' },
    );
}
