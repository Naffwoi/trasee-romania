import type { RequestEvent } from '@sveltejs/kit';
import { describe, expect, it, vi } from 'vitest';
import { DELETE } from './+server';

describe('DELETE /api/v1/user/[id]', () => {
    it('returns 410 Gone directing clients to /api/v1/account/delete without calling PocketBase', async () => {
        const pbDelete = vi.fn();
        const event = {
            params: { id: 'user00000000001' },
            request: new Request('http://localhost/api/v1/user/user00000000001', {
                method: 'DELETE',
            }),
            locals: {
                pb: {
                    collection: vi.fn(() => ({ delete: pbDelete })),
                    authStore: { record: { id: 'user00000000001' } },
                },
            },
        } as unknown as RequestEvent;

        const res = await DELETE(event);

        expect(res.status).toBe(410);
        expect(await res.json()).toEqual({ error: 'use /api/v1/account/delete' });
        expect(pbDelete).not.toHaveBeenCalled();
    });
});
