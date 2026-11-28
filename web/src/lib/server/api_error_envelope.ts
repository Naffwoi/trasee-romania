export interface ErrorJsonOptions {
  details?: unknown;
  retryAfterSec?: number;
  headers?: HeadersInit;
  extra?: Record<string, unknown>;
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

/**
 * Builds the unified /api/v1 error envelope:
 * `{ code, message, details?, retryAfterSec?, detail? }`
 *
 * Keeps the legacy `detail` property for one release so existing web callers
 * keep working while newer clients consume `code` and `details`.
 */
export function errorJson(
  status: number,
  code: string,
  message: string,
  opts?: ErrorJsonOptions,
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

export function codeForHttpStatus(status: number): string {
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
