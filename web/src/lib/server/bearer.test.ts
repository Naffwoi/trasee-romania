import type { RequestEvent } from '@sveltejs/kit';
import { describe, expect, it } from 'vitest';
import { bearerToken } from './bearer';
import { resolveAuthHeader } from './backend_proxy';

function ev(auth: string | null, pbToken = ''): RequestEvent {
    return {
        locals: { pb: { authStore: { token: pbToken } } },
        request: new Request('http://x/', { headers: auth ? { Authorization: auth } : {} }),
    } as unknown as RequestEvent;
}

describe('bearerToken', () => {
    it.each(['Bearer', 'BEARER', 'bEaReR', 'bearer'])('strips %s prefix', (p) => {
        expect(bearerToken(`${p} abc.def`)).toBe('abc.def');
    });
    it('keeps raw tokens and handles null', () => {
        expect(bearerToken('abc')).toBe('abc');
        expect(bearerToken(null)).toBe('');
    });
});

describe('resolveAuthHeader', () => {
    it.each(['Bearer', 'BEARER', 'bEaReR', 'bearer'])('normalises %s from the request', (p) => {
        expect(resolveAuthHeader(ev(`${p} tok`))).toBe('Bearer tok');
    });
    it('normalises a raw token without prefix', () => {
        expect(resolveAuthHeader(ev('tok'))).toBe('Bearer tok');
    });
    it('normalises the pb store token in any case', () => {
        expect(resolveAuthHeader(ev(null, 'BEARER tok'))).toBe('Bearer tok');
        expect(resolveAuthHeader(ev(null, 'tok'))).toBe('Bearer tok');
    });
    it('returns null with nothing', () => {
        expect(resolveAuthHeader(ev(null))).toBeNull();
    });
});
