import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import type { TrailFilterValues } from '#lib/models/trail.ts';
import type { RequestEvent } from '@sveltejs/kit';
import { describe, expect, it, vi } from 'vitest';
import { GET } from './+server';

describe('GET /api/v1/trail/filter', () => {
    it('returns all TrailFilterValues fields including min_duration and max_duration for anonymous requests', async () => {
        const event = {
            locals: {
                pb: {
                    authStore: { record: null },
                    collection: vi.fn(),
                },
            },
        } as unknown as RequestEvent;

        const res = await GET(event);

        expect(res.status).toBe(200);
        const body = await res.json();
        expect(body).toEqual(
            expect.objectContaining({
                min_distance: expect.any(Number),
                max_distance: expect.any(Number),
                min_elevation_gain: expect.any(Number),
                max_elevation_gain: expect.any(Number),
                min_elevation_loss: expect.any(Number),
                max_elevation_loss: expect.any(Number),
                min_duration: expect.any(Number),
                max_duration: expect.any(Number),
            }),
        );
        expect(body.min_duration).toBeGreaterThanOrEqual(0);
        expect(body.max_duration).toBeGreaterThan(0);
    });

    it('fills missing min_duration/max_duration on authenticated response', async () => {
        const getOne = vi.fn(async () => ({
            min_distance: 100,
            max_distance: 15000,
            min_elevation_gain: 10,
            max_elevation_gain: 1200,
            min_elevation_loss: 10,
            max_elevation_loss: 1100,
        }));
        const event = {
            locals: {
                user: { actor: 'actor001' },
                pb: {
                    authStore: { record: { id: 'user001' } },
                    collection: vi.fn(() => ({ getOne })),
                },
            },
        } as unknown as RequestEvent;

        const res = await GET(event);

        expect(res.status).toBe(200);
        const body = await res.json();
        expect(body.min_duration).toBe(0);
        expect(body.max_duration).toBeGreaterThan(0);
        expect(body.max_distance).toBe(15000);
    });

    it('uses min_duration directly on TrailFilterValues without intersection cast', () => {
        const filterValues: TrailFilterValues = {
            min_distance: 0,
            max_distance: 20000,
            min_elevation_gain: 0,
            max_elevation_gain: 4000,
            min_elevation_loss: 0,
            max_elevation_loss: 4000,
            min_duration: 0,
            max_duration: 86400,
        };
        expect(filterValues.min_duration).toBe(0);

        const serverSrc = readFileSync(resolve(import.meta.dirname, '+server.ts'), 'utf8');
        expect(serverSrc).not.toContain('min_duration?: number');
        expect(serverSrc).toContain('.getOne<TrailFilterValues>');
    });
});
