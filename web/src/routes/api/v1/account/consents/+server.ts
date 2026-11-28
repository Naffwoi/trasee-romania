import { proxyAccountJson } from '#lib/server/backend_proxy.ts';
import type { RequestEvent } from '@sveltejs/kit';

export async function GET(event: RequestEvent) {
    return proxyAccountJson(event, '/account/consents', 'GET');
}

export async function POST(event: RequestEvent) {
    return proxyAccountJson(event, '/account/consents', 'POST');
}
