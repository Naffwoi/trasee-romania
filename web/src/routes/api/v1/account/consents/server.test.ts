import type { RequestEvent } from '@sveltejs/kit';
import { describe, expect, it, vi } from 'vitest';
import { GET, POST } from './+server';

type FetchMock = ReturnType<typeof vi.fn<typeof fetch>>;

function mockFetch(impl?: (...args: Parameters<typeof fetch>) => Promise<Response>): FetchMock {
    return vi.fn<typeof fetch>(impl);
}

function makeEvent(options: {
    method?: string;
    body?: string;
    pbToken?: string;
    authHeader?: string;
    fetch?: FetchMock;
} = {}) {
    const headers: Record<string, string> = {};
    if (options.authHeader) {
        headers['Authorization'] = options.authHeader;
    }
    if (options.body !== undefined) {
        headers['Content-Type'] = 'application/json';
    }
    const request = new Request('http://localhost/api/v1/account/consents', {
        method: options.method ?? 'GET',
        headers,
        body: options.body,
    });
    const fetchMock = options.fetch ?? mockFetch();
    return {
        event: {
            request,
            locals: {
                pb: {
                    baseURL: 'http://pb.internal',
                    authStore: { token: options.pbToken ?? '' },
                },
            },
            fetch: fetchMock,
        } as unknown as RequestEvent,
        fetchMock,
    };
}

describe('/api/v1/account/consents', () => {
    it('GET forwards Authorization and returns consents array', async () => {
        const consents = [
            { document: 'privacy', version: '0.1-draft', accepted_at: '2026-11-19T12:00:00Z' },
            { document: 'terms', version: '0.1-draft', accepted_at: '2026-11-19T12:00:00Z' },
        ];
        const fetchMock = mockFetch(async () => Response.json(consents, { status: 200 }));
        const { event } = makeEvent({ pbToken: 'tok-c', fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(200);
        expect(await res.json()).toEqual(consents);
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe('http://pb.internal/account/consents');
        expect(new Headers(init?.headers).get('Authorization')).toBe('Bearer tok-c');
    });

    it('POST creates a consent and preserves status', async () => {
        const created = {
            document: 'emergency_data',
            version: '0.1-draft',
            accepted_at: '2026-11-19T12:05:00Z',
        };
        const fetchMock = mockFetch(async () => Response.json(created, { status: 201 }));
        const { event } = makeEvent({
            method: 'POST',
            body: JSON.stringify({ document: 'emergency_data', version: '0.1-draft' }),
            pbToken: 'tok-c',
            fetch: fetchMock,
        });

        const res = await POST(event);

        expect(res.status).toBe(201);
        expect(await res.json()).toEqual(created);
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe('http://pb.internal/account/consents');
        expect(init?.method).toBe('POST');
        expect(JSON.parse(String(init?.body))).toEqual({
            document: 'emergency_data',
            version: '0.1-draft',
        });
    });

    it('POST returns 401 when unauthenticated', async () => {
        const fetchMock = mockFetch();
        const { event } = makeEvent({
            method: 'POST',
            body: JSON.stringify({ document: 'privacy', version: '0.1-draft' }),
            fetch: fetchMock,
        });

        const res = await POST(event);

        expect(res.status).toBe(401);
        expect(fetchMock).not.toHaveBeenCalled();
    });

    it('POST maps upstream 409 / 400 errors', async () => {
        const fetchMock = mockFetch(async () =>
            Response.json({ error: 'version_mismatch' }, { status: 409 }),
        );
        const { event } = makeEvent({
            method: 'POST',
            body: JSON.stringify({ document: 'privacy', version: '0.0-old' }),
            pbToken: 'tok-c',
            fetch: fetchMock,
        });

        const res = await POST(event);

        expect(res.status).toBe(409);
        expect(await res.json()).toEqual({ error: 'version_mismatch' });
    });
});
