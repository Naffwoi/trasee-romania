import type { RequestEvent } from '@sveltejs/kit';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { GET } from './+server';

type FetchMock = ReturnType<typeof vi.fn<typeof fetch>>;

function mockFetch(impl?: (...args: Parameters<typeof fetch>) => Promise<Response>): FetchMock {
    return vi.fn<typeof fetch>(impl);
}

function makeEvent(options: {
    pbToken?: string;
    authHeader?: string;
    fetch?: FetchMock;
} = {}) {
    const headers: Record<string, string> = {};
    if (options.authHeader) {
        headers['Authorization'] = options.authHeader;
    }
    const request = new Request('http://localhost/api/v1/account/export', {
        method: 'GET',
        headers,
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

describe('GET /api/v1/account/export', () => {
    afterEach(() => {
        vi.useRealTimers();
    });

    it('streams application/zip with Content-Type and Content-Disposition but does NOT forward Content-Length', async () => {
        const zipBytes = new Uint8Array([0x50, 0x4b, 0x03, 0x04]);
        const fetchMock = mockFetch(
            async () =>
                new Response(zipBytes, {
                    status: 200,
                    headers: {
                        'Content-Type': 'application/zip',
                        'Content-Disposition': 'attachment; filename="trasee-romania-date.zip"',
                        'Content-Length': '4',
                    },
                }),
        );
        const { event } = makeEvent({ pbToken: 'tok-zip', fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(200);
        expect(res.headers.get('Content-Type')).toBe('application/zip');
        expect(res.headers.get('Content-Disposition')).toBe(
            'attachment; filename="trasee-romania-date.zip"',
        );
        expect(res.headers.get('Content-Length')).toBeNull();
        const out = new Uint8Array(await res.arrayBuffer());
        expect(out).toEqual(zipBytes);

        const [url, init] = fetchMock.mock.calls[0];
        expect(url).toBe('http://pb.internal/account/export');
        expect(new Headers(init?.headers).get('Authorization')).toBe('Bearer tok-zip');
    });

    it('uses a 120s timeout (does not abort at 30s, aborts at 120s with 504)', async () => {
        vi.useFakeTimers();

        let capturedSignal: AbortSignal | undefined;
        const fetchMock = mockFetch((_input, init) => {
            capturedSignal = init?.signal ?? undefined;
            return new Promise<Response>(() => {
                // Intentionally never resolves; settled by abort signal.
            });
        });
        const { event } = makeEvent({ pbToken: 'tok-zip', fetch: fetchMock });

        const responsePromise = GET(event);

        await vi.advanceTimersByTimeAsync(30_000);
        expect(capturedSignal?.aborted).toBe(false);

        await vi.advanceTimersByTimeAsync(89_999);
        expect(capturedSignal?.aborted).toBe(false);

        await vi.advanceTimersByTimeAsync(1);
        expect(capturedSignal?.aborted).toBe(true);

        const res = await responsePromise;
        expect(res.status).toBe(504);
        expect(await res.json()).toEqual({ message: 'backend_timeout' });
    });

    it('returns 401 when unauthenticated', async () => {
        const fetchMock = mockFetch();
        const { event } = makeEvent({ fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(401);
        expect(fetchMock).not.toHaveBeenCalled();
    });

    it('forwards upstream 401 JSON error', async () => {
        const fetchMock = mockFetch(async () =>
            Response.json({ message: 'Unauthorized' }, { status: 401 }),
        );
        const { event } = makeEvent({ authHeader: 'Bearer bad-tok', fetch: fetchMock });

        const res = await GET(event);

        expect(res.status).toBe(401);
        expect(await res.json()).toEqual({ message: 'Unauthorized' });
    });
});
