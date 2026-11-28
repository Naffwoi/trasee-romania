import type { RequestEvent } from '@sveltejs/kit';
import { describe, expect, it, vi } from 'vitest';
import { GET, PATCH } from './+server';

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
    const request = new Request('http://localhost/api/v1/account', {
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

describe('/api/v1/account', () => {
    it('GET forwards pb auth token and returns profile JSON', async () => {
        const profile = {
            id: 'u1',
            email: 'hiker@example.com',
            verified: true,
            display_name: 'Ioana',
            phone: '+40712345678',
            city: 'Brașov',
            language: 'ro',
            experience_level: 'intermediate',
            avatar_url: '',
            created: '2026-11-19T00:00:00Z',
        };
        const fetchMock = mockFetch(async () => Response.json(profile, { status: 200 }));
        const { event } = makeEvent({ pbToken: 'pb-jwt-123', fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(200);
        expect(await res.json()).toEqual(profile);
        expect(fetchMock).toHaveBeenCalledOnce();
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe('http://pb.internal/account');
        expect(init?.method).toBe('GET');
        expect(new Headers(init?.headers).get('Authorization')).toBe('Bearer pb-jwt-123');
    });

    it('GET falls back to request Authorization header when pb token is empty', async () => {
        const fetchMock = mockFetch(async () => Response.json({ id: 'u1' }, { status: 200 }));
        const { event } = makeEvent({ authHeader: 'Bearer req-token-456', fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(200);
        const [, init] = fetchMock.mock.calls[0];
        expect(new Headers(init?.headers).get('Authorization')).toBe('Bearer req-token-456');
    });

    it('GET returns 401 when unauthenticated', async () => {
        const fetchMock = mockFetch();
        const { event } = makeEvent({ fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(401);
        expect(fetchMock).not.toHaveBeenCalled();
    });

    it('GET maps upstream 401 response', async () => {
        const fetchMock = mockFetch(async () =>
            Response.json({ error: 'unauthorized' }, { status: 401 }),
        );
        const { event } = makeEvent({ pbToken: 'expired-token', fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(401);
        expect(await res.json()).toEqual({ error: 'unauthorized' });
    });

    it('PATCH forwards JSON body and Authorization header', async () => {
        const body = { display_name: 'Ana', city: 'Cluj', language: 'ro', experience_level: 'advanced' };
        const fetchMock = mockFetch(async () => Response.json({ id: 'u1', ...body }, { status: 200 }));
        const { event } = makeEvent({
            method: 'PATCH',
            body: JSON.stringify(body),
            pbToken: 'pb-jwt-123',
            fetch: fetchMock,
        });

        const res = await PATCH(event);

        expect(res.status).toBe(200);
        expect(await res.json()).toMatchObject(body);
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe('http://pb.internal/account');
        expect(init?.method).toBe('PATCH');
        expect(new Headers(init?.headers).get('Authorization')).toBe('Bearer pb-jwt-123');
        expect(JSON.parse(String(init?.body))).toEqual(body);
    });

    it('PATCH returns 400 on invalid JSON', async () => {
        const fetchMock = mockFetch();
        const { event } = makeEvent({
            method: 'PATCH',
            body: '{bad json',
            pbToken: 'pb-jwt-123',
            fetch: fetchMock,
        });

        const res = await PATCH(event);

        expect(res.status).toBe(400);
        expect(fetchMock).not.toHaveBeenCalled();
    });
});
