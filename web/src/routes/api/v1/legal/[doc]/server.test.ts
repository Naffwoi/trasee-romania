import type { RequestEvent } from '@sveltejs/kit';
import { describe, expect, it, vi } from 'vitest';
import { GET } from './+server';

type FetchMock = ReturnType<typeof vi.fn<typeof fetch>>;

function mockFetch(impl?: (...args: Parameters<typeof fetch>) => Promise<Response>): FetchMock {
    return vi.fn<typeof fetch>(impl);
}

function makeEvent(doc: string, fetchMock = mockFetch()) {
    const request = new Request(`http://localhost/api/v1/legal/${doc}`, {
        method: 'GET',
    });
    return {
        event: {
            request,
            params: { doc },
            locals: {
                pb: {
                    baseURL: 'http://pb.internal',
                    authStore: { token: '' },
                },
            },
            fetch: fetchMock,
        } as unknown as RequestEvent,
        fetchMock,
    };
}

describe('GET /api/v1/legal/[doc]', () => {
    it.each(['privacy', 'terms'])(
        'allows public access for %s without Authorization header and returns legal document',
        async (slug) => {
            const doc = {
                document: slug,
                version: '0.1-draft',
                title: slug === 'privacy' ? 'Politica de confidențialitate' : 'Termeni și condiții',
                body_md: 'Textul politicii este în lucru.',
            };
            const fetchMock = mockFetch(async () => Response.json(doc, { status: 200 }));
            const { event } = makeEvent(slug, fetchMock);

            const res = await GET(event);

            expect(res.status).toBe(200);
            expect(res.headers.get('Cache-Control')).toBe(
                'public, max-age=300, stale-while-revalidate=600',
            );
            expect(await res.json()).toEqual(doc);
            expect(fetchMock).toHaveBeenCalledOnce();
            const [url, init] = fetchMock.mock.calls[0];
            expect(url).toBe(`http://pb.internal/legal/${slug}`);
            expect(init?.method).toBe('GET');
            expect(new Headers(init?.headers).get('Authorization')).toBeNull();
        },
    );

    it.each(['nonexistent', 'emergency_data', 'cookies', '../etc/passwd', ''])(
        'returns 404 for unsupported document %j without calling backend',
        async (slug) => {
            const fetchMock = mockFetch();
            const { event } = makeEvent(slug, fetchMock);

            const res = await GET(event);

            expect(res.status).toBe(404);
            expect(res.headers.get('Cache-Control')).toBeNull();
            expect(fetchMock).not.toHaveBeenCalled();
        },
    );

    it('does not attach public Cache-Control on backend error responses', async () => {
        const fetchMock = mockFetch(async () =>
            Response.json({ message: 'internal' }, { status: 500 }),
        );
        const { event } = makeEvent('privacy', fetchMock);

        const res = await GET(event);

        expect(res.status).toBe(500);
        expect(res.headers.get('Cache-Control')).toBeNull();
    });
});
