import { bearerToken } from '#lib/server/bearer.ts';
import { clientAddress, isClientAddressHeader, settleOnAbort } from '#lib/server/http.ts';
import { handleError } from '#lib/util/api_util.ts';
import type { RequestEvent } from '@sveltejs/kit';

const BACKEND_TIMEOUT_MS = 30_000;

export function resolveAuthHeader(event: RequestEvent): string | null {
    const pbToken = event.locals?.pb?.authStore?.token?.trim();
    if (pbToken) {
        return `Bearer ${bearerToken(pbToken)}`;
    }
    const reqAuth = event.request.headers.get('Authorization')?.trim();
    if (reqAuth) {
        const token = bearerToken(reqAuth);
        return token ? `Bearer ${token}` : null;
    }
    return null;
}

export function backendBaseUrl(event: RequestEvent): string {
    return (event.locals?.pb?.baseURL ?? '').replace(/\/+$/, '');
}

export async function forwardBackendFetch(
    event: RequestEvent,
    backendPath: string,
    init: {
        method: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE';
        headers?: Record<string, string>;
        body?: string;
        timeoutMs?: number;
        redirect?: RequestRedirect;
    },
): Promise<{ response: Response } | { error: Response }> {
    const headers: Record<string, string> = {};
    for (const [key, value] of Object.entries(init.headers ?? {})) {
        if (!isClientAddressHeader(key)) headers[key] = value;
    }
    const address = clientAddress(event);
    if (address) {
        headers['X-Real-IP'] = address;
    }

    const controller = new AbortController();
    const timeout = setTimeout(
        () => controller.abort(),
        init.timeoutMs ?? BACKEND_TIMEOUT_MS,
    );
    try {
        const response = await settleOnAbort(
            event.fetch(`${backendBaseUrl(event)}${backendPath}`, {
                method: init.method,
                headers,
                body: init.body,
                redirect: init.redirect,
                signal: controller.signal,
            }),
            controller.signal,
        );
        return { response };
    } catch {
        if (controller.signal.aborted) {
            return {
                error: Response.json({ message: 'backend_timeout' }, { status: 504 }),
            };
        }
        return {
            error: Response.json({ message: 'backend_unavailable' }, { status: 503 }),
        };
    } finally {
        clearTimeout(timeout);
    }
}

export async function toProxiedJsonResponse(
    response: Response,
    extraHeaders?: Record<string, string>,
): Promise<Response> {
    const headers = extraHeaders && Object.keys(extraHeaders).length > 0 ? extraHeaders : undefined;
    if (response.status === 204) {
        return new Response(null, { status: 204, headers });
    }
    const text = await response.text();
    if (!text.length) {
        return new Response(null, { status: response.status, headers });
    }
    try {
        return Response.json(JSON.parse(text), { status: response.status, headers });
    } catch {
        return Response.json({ message: text }, { status: response.status, headers });
    }
}

export async function proxyAccountJson(
    event: RequestEvent,
    backendPath: string,
    method: 'GET' | 'POST' | 'PUT' | 'PATCH',
): Promise<Response> {
    const authHeader = resolveAuthHeader(event);
    if (!authHeader) {
        return Response.json({ message: 'Unauthorized' }, { status: 401 });
    }

    const headers: Record<string, string> = {
        Authorization: authHeader,
        Accept: 'application/json',
    };

    let body: string | undefined;
    if (method !== 'GET') {
        const raw = await event.request.text();
        if (raw.length > 0) {
            try {
                JSON.parse(raw);
            } catch {
                return Response.json({ message: 'invalid_json' }, { status: 400 });
            }
            body = raw;
            headers['Content-Type'] = 'application/json';
        }
    }

    const result = await forwardBackendFetch(event, backendPath, {
        method,
        headers,
        body,
    });
    if ('error' in result) {
        return result.error;
    }

    return toProxiedJsonResponse(result.response);
}

export async function proxyPublicBackendJson(
    event: RequestEvent,
    backendPath: string,
    extraHeaders?: Record<string, string>,
): Promise<Response> {
    const result = await forwardBackendFetch(event, backendPath, {
        method: 'GET',
        headers: { Accept: 'application/json' },
    });
    if ('error' in result) {
        return result.error;
    }
    return toProxiedJsonResponse(result.response, extraHeaders);
}

export async function proxyPublicBackendRedirect(
    event: RequestEvent,
    backendPath: string,
): Promise<Response> {
    const result = await forwardBackendFetch(event, backendPath, {
        method: 'GET',
        redirect: 'manual',
    });
    if ('error' in result) {
        return result.error;
    }
    const { response } = result;
    if (response.status >= 300 && response.status < 400) {
        const location = response.headers.get('Location');
        if (location) {
            return new Response(null, {
                status: response.status,
                headers: {
                    Location: location,
                    'Cache-Control': 'no-store',
                },
            });
        }
    }
    return toProxiedJsonResponse(response, { 'Cache-Control': 'no-store' });
}

type AfterSendHook = (response: Response, responseData: any) => any;

export async function withConsentRequiredHeader<T>(
    pb: { afterSend?: AfterSendHook },
    action: () => Promise<T>,
): Promise<Response> {
    let consentRequired: string | null = null;
    const prevAfterSend = pb.afterSend;
    pb.afterSend = (response, responseData) => {
        consentRequired = response.headers.get('X-Consent-Required') ?? consentRequired;
        return prevAfterSend ? prevAfterSend(response, responseData) : responseData;
    };
    let result: T;
    try {
        result = await action();
    } finally {
        pb.afterSend = prevAfterSend;
    }
    const headers: Record<string, string> = {};
    if (consentRequired) {
        headers['X-Consent-Required'] = consentRequired;
    }
    return Response.json(result, { headers });
}

export async function proxyPbSend(
    event: RequestEvent,
    backendPath: string,
    method: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE' = 'POST',
): Promise<Response> {
    try {
        const options: {
            method: string;
            body?: unknown;
            fetch: typeof event.fetch;
        } = {
            method,
            fetch: event.fetch,
        };
        if (method !== 'GET' && method !== 'DELETE') {
            options.body = await event.request.json();
        }
        const r = await event.locals.pb.send(backendPath, options);
        return Response.json(r);
    } catch (e) {
        return handleError(e);
    }
}

const MEILISEARCH_BAD_REQUEST_CODES = new Set([
    'invalid_search_filter',
    'invalid_search_sort',
]);

export function meilisearchErrorResponse(
    e: unknown,
    fallbackMessage = 'internal_server_error',
): Response {
    const err = e as {
        code?: unknown;
        httpStatus?: unknown;
        message?: unknown;
        cause?: { code?: unknown; message?: unknown };
        response?: { status?: unknown };
    } | null;

    const code =
        typeof err?.cause?.code === 'string'
            ? err.cause.code
            : typeof err?.code === 'string'
              ? err.code
              : null;

    let status = 500;
    if (code && MEILISEARCH_BAD_REQUEST_CODES.has(code)) {
        status = 400;
    } else if (
        typeof err?.response?.status === 'number' &&
        err.response.status >= 400 &&
        err.response.status < 600
    ) {
        status = err.response.status;
    } else if (
        typeof err?.httpStatus === 'number' &&
        err.httpStatus >= 400 &&
        err.httpStatus < 600
    ) {
        status = err.httpStatus;
    }

    const message =
        typeof err?.cause?.message === 'string' && err.cause.message.length > 0
            ? err.cause.message
            : typeof err?.message === 'string' && err.message.length > 0
              ? err.message
              : fallbackMessage;

    return Response.json({ message }, { status });
}
