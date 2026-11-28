import { error, isHttpError, type RequestEvent } from "@sveltejs/kit";
import { ClientResponseError, type ListResult } from "pocketbase";
import { ZodError, type ZodType } from "zod";
import { RecordListOptionsSchema, RecordIdSchema, RecordOptionsSchema } from "#lib/models/api/base_schema.ts";

export class APIError extends Error {
    status: number;
    message: string;
    detail: any;
    code?: string;

    constructor(status: number, message: string, detail?: any, code?: string) {
        super(message);
        this.status = status;
        this.message = message;
        this.detail = detail;
        if (code !== undefined) {
            this.code = code;
        }
    }
}

export async function apiErrorFromResponse(response: Response): Promise<APIError> {
    let body: {
        code?: unknown;
        error?: unknown;
        message?: unknown;
        detail?: unknown;
        details?: unknown;
        data?: unknown;
    } | undefined;
    try {
        const parsed: unknown = await response.json();
        if (parsed !== null && typeof parsed === "object" && !Array.isArray(parsed)) {
            body = parsed;
        }
    } catch {
        // Proxies can return HTML or an empty body. Keep the HTTP status so the
        // UI can still explain size limits, rate limits, and server failures.
    }
    const code =
        typeof body?.code === "string"
            ? body.code
            : typeof body?.error === "string"
                ? body.error
                : undefined;
    const detail =
        body?.detail !== undefined
            ? body.detail
            : body?.details !== undefined
                ? body.details
                : body?.data;
    return new APIError(
        response.status,
        typeof body?.message === "string" ? body.message : response.statusText,
        detail,
        code,
    );
}

export async function ensureOk(response: Response): Promise<Response> {
    if (!response.ok) {
        throw await apiErrorFromResponse(response);
    }
    return response;
}


export enum Collection {
    users = "users",
    activitypub_activities = "activitypub_activities",
    activitypub_actors = "activitypub_actors",
    categories = "categories",
    comments = "comments",
    feed = "feed",
    follows = "follows",
    plugin_instances = "plugin_instances",
    list_share = "list_share",
    lists = "lists",
    notifications = "notifications",
    profile_feed = "profile_feed",
    settings = "settings",
    subcategories = "subcategories",
    user_category_preferences = "user_category_preferences",
    user_subcategory_preferences = "user_subcategory_preferences",
    summit_logs = "summit_logs",
    trail_like = "trail_like",
    trail_share = "trail_share",
    trail_link_share = "trail_link_share",
    trails = "trails",
    tags = "tags",
    waypoints = "waypoints",
    trails_filter = "trails_filter",
    users_anonymous = "users_anonymous",
    api_tokens = "api_tokens"

}

export async function list<T>(event: RequestEvent, collection: Collection) {
    const searchParams = Object.fromEntries(event.url.searchParams);
    const safeSearchParams = RecordListOptionsSchema.parse(searchParams);
    const { perPage, page, ...opts } = safeSearchParams;

    let r: ListResult<T>;
    if ((safeSearchParams.perPage ?? 0) < 0) {
        const activities: T[] = await event.locals.pb.collection(Collection[collection])
            .getFullList<T>({...opts})
        r = {
            items: activities,
            perPage: -1,
            page: 1,
            totalItems: activities.length,
            totalPages: 1
        }
    } else {
        r = await event.locals.pb.collection(Collection[collection])
            .getList<T>(page, perPage, opts)
    }
    return r
}

export async function show<T>(event: RequestEvent, collection: Collection) {
    const params = event.params
    const safeParams = RecordIdSchema.parse(params);

    const searchParams = Object.fromEntries(event.url.searchParams);
    const safeSearchParams = RecordOptionsSchema.parse(searchParams);

    const r = await event.locals.pb.collection(collection.toString())
        .getOne<T>(safeParams.id, safeSearchParams)

    return r
}

export async function create<T>(event: RequestEvent, schema: ZodType<Record<string, any>>, collection: Collection) {
    const searchParams = Object.fromEntries(event.url.searchParams);
    const safeSearchParams = RecordOptionsSchema.parse(searchParams);

    const data = await event.request.json();
    const safeData = schema.parse(data);

    const r = await event.locals.pb.collection(Collection[collection]).create<T>(safeData, { ...safeSearchParams, requestKey: null })

    return r
}

function extractPreconditionHeaders(
    request: Pick<Request, "headers"> | undefined,
): Record<string, string> | undefined {
    const reqHeaders = request?.headers;
    if (!reqHeaders || typeof reqHeaders.get !== "function") {
        return undefined;
    }
    const forwarded: Record<string, string> = {};
    const expectedUpdated = reqHeaders.get("X-Expected-Updated");
    if (expectedUpdated !== null) {
        forwarded["X-Expected-Updated"] = expectedUpdated;
    }
    const ifUnmodifiedSince = reqHeaders.get("If-Unmodified-Since");
    if (ifUnmodifiedSince !== null) {
        forwarded["If-Unmodified-Since"] = ifUnmodifiedSince;
    }
    return Object.keys(forwarded).length > 0 ? forwarded : undefined;
}

export async function update<T>(event: RequestEvent, schema: ZodType<Record<string, any>>, collection: Collection) {
    const params = event.params
    const safeParams = RecordIdSchema.parse(params);

    const searchParams = Object.fromEntries(event.url.searchParams);
    const safeSearchParams = RecordOptionsSchema.parse(searchParams);
    const headers = extractPreconditionHeaders(event.request);
    const options = headers ? { ...safeSearchParams, headers } : safeSearchParams;

    const data = await event.request.json();
    const safeData = schema.parse(data);

    const r = await event.locals.pb.collection(Collection[collection]).update<T>(safeParams.id, safeData, options)

    return r
}

export async function uploadCreate<T>(event: RequestEvent, collection: Collection) {
    if (!event.locals.user) throw error(401, "Unauthorized");
    const searchParams = Object.fromEntries(event.url.searchParams);
    const safeSearchParams = RecordOptionsSchema.parse(searchParams);

    const data = await event.request.formData();


    const r = await event.locals.pb.collection(Collection[collection]).create<T>(data, safeSearchParams)

    return r
}

export async function uploadUpdate<T>(event: RequestEvent, collection: Collection, data?: FormData) {
    if (!event.locals.user) throw error(401, "Unauthorized");
    const params = event.params
    const safeParams = RecordIdSchema.parse(params);

    const searchParams = Object.fromEntries(event.url.searchParams);
    const safeSearchParams = RecordOptionsSchema.parse(searchParams);
    const headers = extractPreconditionHeaders(event.request);
    const options = headers ? { ...safeSearchParams, headers } : safeSearchParams;

    data ??= await event.request.formData();

    // The path is authoritative. An id in the body is optional but must
    // agree with it, so a client cannot address one record and update another.
    const bodyId = data.get('id');
    if (bodyId !== null && bodyId !== safeParams.id) {
        throw new ClientResponseError({
            status: 400,
            response: { message: "id_mismatch", expected: safeParams.id },
        });
    }

    stripImmutableUpdateFields(collection, data);

    const r = await event.locals.pb.collection(Collection[collection]).update<T>(safeParams.id, data, options)

    return r
}

const immutableUpdateFields: Partial<Record<Collection, readonly string[]>> = {
    [Collection.trails]: ["author"],
    [Collection.lists]: ["author"],
    [Collection.comments]: ["author", "trail"],
    [Collection.waypoints]: ["author", "trail"],
    [Collection.summit_logs]: ["author", "trail"],
    [Collection.plugin_instances]: ["user", "plugin_id"],
    [Collection.trail_share]: ["trail"],
    [Collection.list_share]: ["list"],
    [Collection.trail_link_share]: ["trail"],
    [Collection.follows]: ["follower"],
    [Collection.settings]: ["user"],
    [Collection.user_category_preferences]: ["user"],
    [Collection.user_subcategory_preferences]: ["user"],
};

// API update bodies cannot change ownership or protected relation bindings.
// Include PocketBase's modifiers and its JSON part inside multipart bodies.
function stripImmutableUpdateFields(collection: Collection, data: FormData) {
    const fields = immutableUpdateFields[collection];
    if (!fields) return;

    const protectedKey = (key: string) => fields.includes(key.replace(/^[+-]+|[+-]+$/g, ""));
    for (const key of [...data.keys()]) {
        if (protectedKey(key)) data.delete(key);
    }

    const payloads = data.getAll("@jsonPayload");
    if (!payloads.length) return;
    const sanitizedPayloads = payloads.map((payload) => {
        let body: unknown;
        try {
            body = typeof payload === "string" ? JSON.parse(payload) : null;
        } catch {
            body = null;
        }
        if (!body || typeof body !== "object" || Array.isArray(body)) {
            throw new ClientResponseError({ status: 400, response: { message: "invalid_json_payload" } });
        }
        for (const key of Object.keys(body)) {
            if (protectedKey(key)) delete (body as Record<string, unknown>)[key];
        }
        return JSON.stringify(body);
    });
    data.delete("@jsonPayload");
    for (const payload of sanitizedPayloads) data.append("@jsonPayload", payload);
}

/**
 * Rejects a multipart body that carries none of the collection's file fields.
 *
 * PocketBase silently drops multipart parts whose name does not match a
 * collection field, which would turn a misnamed part into a 200 no-op.
 * Accepts the field itself as well as PocketBase's "+"/"-" modifiers.
 */
export function assertFileField(data: FormData, fileFields: readonly string[]) {
    const hasFileField = [...data.keys()].some((key) =>
        fileFields.some((field) => key === field || key === `${field}+` || key === `${field}-`)
    );
    if (!hasFileField) {
        throw new ClientResponseError({
            status: 400,
            response: { message: "missing_file", expected: fileFields },
        });
    }
}

export async function upload<T>(event: RequestEvent, collection: Collection, fileFields: readonly string[]) {
    if (!event.locals.user) throw error(401, "Unauthorized");
    const params = event.params
    const safeParams = RecordIdSchema.parse(params);
    const searchParams = event.url ? Object.fromEntries(event.url.searchParams) : {};
    const safeSearchParams = RecordOptionsSchema.parse(searchParams);
    const headers = extractPreconditionHeaders(event.request);
    const options = headers
        ? { ...safeSearchParams, headers }
        : Object.keys(safeSearchParams).length > 0
            ? safeSearchParams
            : undefined;

    const data = await event.request.formData();

    assertFileField(data, fileFields);

    // Forward only the declared file fields: a file route must not double as
    // a way to edit the record's other fields (e.g. a user's phone).
    const fileOnly = new FormData();
    for (const [key, value] of data.entries()) {
        if (fileFields.some((field) => key === field || key === `${field}+` || key === `${field}-`)) {
            fileOnly.append(key, value);
        }
    }

    const r = options
        ? await event.locals.pb.collection(Collection[collection]).update<T>(safeParams.id, fileOnly, options)
        : await event.locals.pb.collection(Collection[collection]).update<T>(safeParams.id, fileOnly)

    return r
}

export async function remove(event: RequestEvent, collection: Collection) {
    const params = event.params
    const safeParams = RecordIdSchema.parse(params);

    const r = await event.locals.pb.collection(Collection[collection]).delete(safeParams.id)

    return { 'acknowledged': r }
}

// Note: api_util.ts is imported by client stores (for ensureOk / APIError), so it
// cannot import $lib/server/api_error_envelope.ts without tripping SvelteKit's
// client-side server-module guard. Keep the envelope builder inline in sync.
function isPlainObject(value: unknown): value is Record<string, unknown> {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}

function statusToErrorCode(status: number): string {
    switch (status) {
        case 400:
            return "bad_request";
        case 401:
            return "unauthorized";
        case 403:
            return "forbidden";
        case 404:
            return "not_found";
        case 405:
            return "method_not_allowed";
        case 409:
            return "conflict";
        case 413:
            return "payload_too_large";
        case 429:
            return "rate_limited";
        case 503:
            return "backend_unavailable";
        case 504:
            return "backend_timeout";
        default:
            return status >= 500 ? "internal_error" : "bad_request";
    }
}

function envelopeErrorJson(
    status: number,
    code: string,
    message: string,
    opts?: {
        details?: unknown;
        retryAfterSec?: number;
        headers?: HeadersInit;
        extra?: Record<string, unknown>;
    },
): Response {
    const body: Record<string, unknown> = {
        ...(opts?.extra ?? {}),
        code,
        message,
    };

    if (opts?.details !== undefined) {
        if (Array.isArray(opts.details)) {
            body.details = { issues: opts.details };
            body.detail = opts.details;
        } else if (isPlainObject(opts.details)) {
            if (Object.keys(opts.details).length > 0) {
                body.details = opts.details;
                body.detail = opts.details;
            }
        } else {
            body.details = { value: opts.details };
            body.detail = opts.details;
        }
    }

    const headers = new Headers(opts?.headers);
    if (opts?.retryAfterSec !== undefined) {
        const secs = Math.max(1, Math.ceil(opts.retryAfterSec));
        body.retryAfterSec = secs;
        if (!headers.has("Retry-After")) {
            headers.set("Retry-After", String(secs));
        }
    }

    return Response.json(body, { status, headers });
}

export function handleError(e: any) {
    // Upload helpers reject anonymous requests before reading the body; API
    // clients expect that rejection as JSON rather than an error page.
    if (isHttpError(e, 401)) {
        return envelopeErrorJson(401, "unauthorized", e.body.message);
    } else if (isHttpError(e)) {
        throw e;
    } else if (e instanceof ZodError) {
        return envelopeErrorJson(400, "bad_request", "invalid_params", { details: e.issues });
    } else if (e instanceof ClientResponseError && e.status > 0) {
        const resp = isPlainObject(e.response) ? e.response : {};
        const code =
            typeof resp.code === "string" && resp.code.length > 0
                ? resp.code
                : statusToErrorCode(e.status);
        const message =
            typeof resp.message === "string" && resp.message.length > 0
                ? resp.message
                : e.message || code;
        // Go envelopes pass through unchanged: only PocketBase's native
        // validation errors carry field details under `data`. Never fall back to
        // originalError.data, which is the whole response body in the SDK.
        const details = resp.details !== undefined ? resp.details : resp.data;
        const retryAfterSec =
            typeof resp.retryAfterSec === "number" ? resp.retryAfterSec : undefined;
        const extra: Record<string, unknown> = {};
        for (const [key, val] of Object.entries(resp)) {
            if (
                key !== "code" &&
                key !== "message" &&
                key !== "details" &&
                key !== "detail" &&
                key !== "retryAfterSec"
            ) {
                extra[key] = val;
            }
        }
        return envelopeErrorJson(e.status, code, message, {
            details,
            retryAfterSec,
            extra,
        });
    } else if (e instanceof SyntaxError) {
        return envelopeErrorJson(400, "bad_request", "invalid_json");
    } else if (e instanceof Error) {
        const status = "status" in e && e.status === 413 ? 413 : 500;
        return envelopeErrorJson(status, statusToErrorCode(status), e.message);
    } else {
        const message = typeof e?.message === "string"
            ? e.message
            : typeof e === "string"
                ? e
                : "internal_server_error";
        return envelopeErrorJson(500, "internal_error", message, { details: e });
    }
}
