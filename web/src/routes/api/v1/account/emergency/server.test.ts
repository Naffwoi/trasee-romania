import type { RequestEvent } from '@sveltejs/kit';
import { describe, expect, it, vi } from 'vitest';
import { GET, PUT } from './+server';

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
    const request = new Request('http://localhost/api/v1/account/emergency', {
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

describe('/api/v1/account/emergency', () => {
    it('GET forwards auth and maps 200 emergency contact', async () => {
        const emergency = { name: 'Mihai', phone: '+40700111222', relation: 'Frate', medical_notes: '' };
        const fetchMock = mockFetch(async () => Response.json(emergency, { status: 200 }));
        const { event } = makeEvent({ pbToken: 'tok-1', fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(200);
        expect(await res.json()).toEqual(emergency);
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe('http://pb.internal/account/emergency');
        expect(new Headers(init?.headers).get('Authorization')).toBe('Bearer tok-1');
    });

    it('GET maps 404 when no emergency contact exists', async () => {
        const fetchMock = mockFetch(async () => Response.json({ message: 'not_found' }, { status: 404 }));
        const { event } = makeEvent({ pbToken: 'tok-1', fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(404);
    });

    it('GET returns 401 without auth', async () => {
        const fetchMock = mockFetch();
        const { event } = makeEvent({ fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(401);
        expect(fetchMock).not.toHaveBeenCalled();
    });

    it('PUT maps 409 consent_required when medical_notes lack consent', async () => {
        const payload = {
            name: 'Mihai',
            phone: '+40700111222',
            relation: 'Frate',
            medical_notes: 'Alergie la penicilină',
        };
        const fetchMock = mockFetch(async () =>
            Response.json({ error: 'consent_required' }, { status: 409 }),
        );
        const { event } = makeEvent({
            method: 'PUT',
            body: JSON.stringify(payload),
            pbToken: 'tok-1',
            fetch: fetchMock,
        });

        const res = await PUT(event);

        expect(res.status).toBe(409);
        expect(await res.json()).toEqual({ error: 'consent_required' });
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe('http://pb.internal/account/emergency');
        expect(init?.method).toBe('PUT');
        expect(new Headers(init?.headers).get('Authorization')).toBe('Bearer tok-1');
    });

    it('PUT saves emergency contact and returns 200', async () => {
        const payload = { name: 'Mihai', phone: '+40700111222', relation: 'Frate' };
        const fetchMock = mockFetch(async () => Response.json({ ...payload, medical_notes: '' }, { status: 200 }));
        const { event } = makeEvent({
            method: 'PUT',
            body: JSON.stringify(payload),
            authHeader: 'Bearer header-tok',
            fetch: fetchMock,
        });

        const res = await PUT(event);

        expect(res.status).toBe(200);
        expect(await res.json()).toEqual({ ...payload, medical_notes: '' });
    });
});
