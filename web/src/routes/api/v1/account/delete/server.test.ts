import type { RequestEvent } from '@sveltejs/kit';
import { describe, expect, it, vi } from 'vitest';
import { POST } from './+server';

type FetchMock = ReturnType<typeof vi.fn<typeof fetch>>;

function mockFetch(impl?: (...args: Parameters<typeof fetch>) => Promise<Response>): FetchMock {
    return vi.fn<typeof fetch>(impl);
}

function makeEvent(options: {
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
    const request = new Request('http://localhost/api/v1/account/delete', {
        method: 'POST',
        headers,
        body: options.body,
    });
    const clear = vi.fn();
    const fetchMock = options.fetch ?? mockFetch();
    return {
        event: {
            request,
            locals: {
                pb: {
                    baseURL: 'http://pb.internal',
                    authStore: { token: options.pbToken ?? '', clear },
                },
            },
            fetch: fetchMock,
        } as unknown as RequestEvent,
        fetchMock,
        clear,
    };
}

describe('POST /api/v1/account/delete', () => {
    it('forwards password and Authorization, returns 202 and clears auth store', async () => {
        const fetchMock = mockFetch(async () => new Response(null, { status: 202 }));
        const { event, clear } = makeEvent({
            body: JSON.stringify({ password: 'correct-password' }),
            pbToken: 'tok-del',
            fetch: fetchMock,
        });

        const res = await POST(event);

        expect(res.status).toBe(202);
        expect(clear).toHaveBeenCalledOnce();
        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe('http://pb.internal/account/delete');
        expect(init?.method).toBe('POST');
        expect(new Headers(init?.headers).get('Authorization')).toBe('Bearer tok-del');
        expect(JSON.parse(String(init?.body))).toEqual({ password: 'correct-password' });
    });

    it('maps 403 on wrong password and does not clear auth store', async () => {
        const fetchMock = mockFetch(async () =>
            Response.json({ message: 'invalid_password' }, { status: 403 }),
        );
        const { event, clear } = makeEvent({
            body: JSON.stringify({ password: 'wrong' }),
            pbToken: 'tok-del',
            fetch: fetchMock,
        });

        const res = await POST(event);

        expect(res.status).toBe(403);
        expect(await res.json()).toEqual({ message: 'invalid_password' });
        expect(clear).not.toHaveBeenCalled();
    });

    it('returns 401 when unauthenticated', async () => {
        const fetchMock = mockFetch();
        const { event } = makeEvent({
            body: JSON.stringify({ password: 'any' }),
            fetch: fetchMock,
        });

        const res = await POST(event);

        expect(res.status).toBe(401);
        expect(fetchMock).not.toHaveBeenCalled();
    });
});
