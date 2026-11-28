import { proxyAccountJson } from '#lib/server/backend_proxy.ts';
import type { RequestEvent } from '@sveltejs/kit';

export async function GET(event: RequestEvent) {
    return proxyAccountJson(event, '/account/emergency', 'GET');
}

export async function PUT(event: RequestEvent) {
    return proxyAccountJson(event, '/account/emergency', 'PUT');
}
