import { proxyAccountJson } from '#lib/server/backend_proxy.ts';
import type { RequestEvent } from '@sveltejs/kit';

export async function GET(event: RequestEvent) {
    return proxyAccountJson(event, '/account', 'GET');
}

export async function PATCH(event: RequestEvent) {
    return proxyAccountJson(event, '/account', 'PATCH');
}
