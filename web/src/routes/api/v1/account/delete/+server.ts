import { proxyAccountJson } from '#lib/server/backend_proxy.ts';
import type { RequestEvent } from '@sveltejs/kit';

export async function POST(event: RequestEvent) {
    const response = await proxyAccountJson(event, '/account/delete', 'POST');
    if (response.status === 202) {
        event.locals?.pb?.authStore?.clear?.();
    }
    return response;
}
