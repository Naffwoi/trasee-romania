import { MEILI_URL, ORIGIN } from '$app/env/private'
import { PUBLIC_DISABLE_SIGNUP, PUBLIC_POCKETBASE_URL, PUBLIC_PRIVATE_INSTANCE } from '$app/env/public'
import type { Settings } from '#lib/models/settings.ts'

import PocketBase, { ClientResponseError } from 'pocketbase'
import { isRouteProtected } from '#lib/util/authorization_util.ts'
import { error, redirect } from '@sveltejs/kit'
import { sequence, type Handle } from '@sveltejs/kit/hooks'
import { Meilisearch } from 'meilisearch'
import { locale } from 'svelte-i18n'
import type { Actor } from '#lib/models/activitypub/actor.ts'
import { normalizeLocale, resolveAcceptLanguage } from '#lib/i18n/locales.ts'
import { handleError } from '#lib/util/api_util.ts'
import { parseConsentRequiredHeader } from '#lib/util/consent_util.ts'
import { errorJson } from '#lib/server/api_error_envelope.ts'
import { apiErrorsAsJson, isApiRequest } from '#lib/server/api_errors.ts'
import {
  authCache,
  hashAuthCredential,
  setAuthLocalsMetadata,
  type AuthCacheEntry,
} from '#lib/server/auth_cache.ts'
import { clientIpStore } from '#lib/server/client_ip_context.ts'
import { clientAddress, isClientAddressHeader, settleOnAbort } from '#lib/server/http.ts'
import { bearerToken } from '#lib/server/bearer.ts'
import { limitRequestBodies } from '#lib/server/request_body.ts'

const SEARCH_TOKEN_VERSION = 1;
const SEARCH_TOKEN_TTL_MS = 60 * 60 * 24 * 1000;
const HEALTH_PATH = "/api/v1/health";
// Budget for all PocketBase calls the auth hook makes for one request. Without
// it a hung PocketBase holds the request for undici's 300 s headers timeout.
const AUTH_BACKEND_TIMEOUT_MS = 10_000;

const CONSENT_EXEMPT_PAGE_PREFIXES = [
  "/consent",
  "/privacy",
  "/terms",
  "/logout",
  "/settings/account",
];

function isConsentExemptPagePath(pathname: string): boolean {
  return CONSENT_EXEMPT_PAGE_PREFIXES.some(
    (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`),
  );
}

export type FastPathKind =
  | "live_stateless"
  | "live_optional_actor"
  | "public_file"
  | "public_legal"
  | "public_map_asset"
  | "public_tile"
  | null;

const MAP_STATIC_ASSET_CACHE_CONTROL =
  "public, max-age=86400, stale-while-revalidate=604800";

export function isStaticMapAssetPath(pathname: string): boolean {
  return (
    pathname.startsWith("/styles/") ||
    pathname.startsWith("/sprites/") ||
    pathname.startsWith("/fonts/")
  );
}

export function classifyFastPathRequest(
  pathname: string,
  method: string,
  privateInstance: boolean,
): FastPathKind {
  if (pathname === "/api/v1/live" || pathname.startsWith("/api/v1/live/")) {
    if (pathname === "/api/v1/live/reports" && method.toUpperCase() === "POST") {
      return "live_optional_actor";
    }
    return "live_stateless";
  }
  const upperMethod = method.toUpperCase();
  if ((upperMethod === "GET" || upperMethod === "HEAD") && isStaticMapAssetPath(pathname)) {
    return "public_map_asset";
  }
  // Public, cacheable legal documents: no auth processing, so no Set-Cookie.
  if (upperMethod === "GET" && pathname.startsWith("/api/v1/legal/")) {
    return "public_legal";
  }
  // Public, cacheable cluster tiles: no auth processing, no Set-Cookie.
  if (upperMethod === "GET" && pathname.startsWith("/api/v1/trails/clusters/")) {
    return "public_tile";
  }
  if (!privateInstance && pathname.startsWith("/api/v1/files/")) {
    return "public_file";
  }
  return null;
}

// adapter-node no longer applies ORIGIN to event.url, which otherwise
// defaults to https behind a plain-http deployment.
function publicOrigin(url: URL): string {
  return ORIGIN ? new URL(ORIGIN).origin : url.origin
}

function csrf(allowedPaths: string[]): Handle {
  return async ({ event, resolve }) => {
    const { request, url } = event;
    const forbidden =
      isFormContentType(request) &&
      (request.method === "POST" ||
        request.method === "PUT" ||
        request.method === "PATCH" ||
        request.method === "DELETE") &&
      request.headers.get("origin") !== publicOrigin(url) &&
      !allowedPaths.some(p => url.pathname.startsWith(p));

    if (forbidden) {
      const message = `Cross-site ${request.method} form submissions are forbidden`;
      if (isApiRequest(url) || request.headers.get("accept") === "application/json") {
        return errorJson(403, "forbidden", message);
      }
      return new Response(message, { status: 403 });
    }

    return resolve(event);
  };
}

function isContentType(request: Request, ...types: string[]) {
  const type = request.headers.get("content-type")?.split(";", 1)[0].trim() ?? "";
  return types.includes(type.toLowerCase());
}
function isFormContentType(request: Request) {
  return isContentType(
    request,
    "application/x-www-form-urlencoded",
    "multipart/form-data",
    "text/plain",
  );
}

// No response (network failure or timeout) or a 5xx: the backend said nothing
// about the request, so nothing can be concluded from it.
function isBackendFailure(e: unknown) {
  return e instanceof ClientResponseError && (e.status === 0 || e.status >= 500)
}

// Answers without calling resolve, so the request is never handled as
// authenticated and neither queued nor exported cookies reach the client.
function backendUnavailable(url: URL) {
  if (isApiRequest(url)) {
    return errorJson(503, "backend_unavailable", "backend_unavailable")
  }
  throw error(503, "The server is temporarily unavailable")
}

function shouldInvalidateAuthCacheAfterWrite(pathname: string, method: string): boolean {
  const m = method.toUpperCase();
  if (m === "GET" || m === "HEAD" || m === "OPTIONS") {
    return false;
  }
  return (
    pathname === "/api/v1/account/consents" ||
    pathname === "/api/v1/account/delete" ||
    pathname === "/api/v1/account" ||
    pathname.startsWith("/api/v1/user/") ||
    pathname.startsWith("/api/v1/settings")
  );
}

const auth: Handle = async ({ event, resolve }) => {
  let activeDeviceSessionId: string | undefined = undefined;
  const pb = new PocketBase(PUBLIC_POCKETBASE_URL)
  pb.beforeSend = (url, options) => {
    // Keep a plain object: the SDK reads headers by key after beforeSend
    // (e.g. to JSON-serialize the body), which a Headers instance breaks.
    const headers: Record<string, string> = {}
    for (const [key, value] of Object.entries(options.headers ?? {})) {
      if (!isClientAddressHeader(key) && key.toLowerCase() !== 'x-device-session-id') {
        headers[key] = value
      }
    }
    const address = clientAddress(event)
    if (address) {
      headers['X-Real-IP'] = address
    }
    if (activeDeviceSessionId) {
      headers['X-Device-Session-Id'] = activeDeviceSessionId
    }
    return { url, options: { ...options, headers } }
  }
  const url = new URL(event.request.url);

  // The health probe reports whether PocketBase is responding, so it must not
  // depend on the token checks and search-token fetch below: those can wait for
  // the full timeout or fail with a 500, and clients only treat 503 as offline.
  if (url.pathname === HEALTH_PATH) {
    event.locals.pb = pb
    return resolve(event)
  }

  const fastPath = classifyFastPathRequest(
    url.pathname,
    event.request.method,
    PUBLIC_PRIVATE_INSTANCE === "true",
  );
  if (fastPath === "public_map_asset") {
    event.locals.pb = pb;
    const response = await resolve(event);
    if (response.status < 400) {
      response.headers.set("Cache-Control", MAP_STATIC_ASSET_CACHE_CONTROL);
    }
    return response;
  }
  if (
    fastPath === "live_stateless" ||
    fastPath === "public_file" ||
    fastPath === "public_legal" ||
    fastPath === "public_tile"
  ) {
    event.locals.pb = pb;
    return resolve(event);
  }
  if (fastPath === "live_optional_actor") {
    event.locals.pb = pb;
    const hasCookieOrAuth =
      event.request.headers.has("Authorization") ||
      (event.request.headers.get("cookie") ?? "").includes("pb_auth=");
    if (hasCookieOrAuth) {
      const actorSignal = AbortSignal.timeout(AUTH_BACKEND_TIMEOUT_MS);
      const actorFetch: typeof fetch = (input, init) =>
        settleOnAbort(event.fetch(input, init), actorSignal);
      try {
        if (event.request.headers.has("Authorization")) {
          const apiToken = bearerToken(event.request.headers.get("Authorization"));
          if (apiToken.startsWith("wds_")) {
            const cacheKey = hashAuthCredential(apiToken);
            const hit = authCache.get(cacheKey);
            if (hit) {
              activeDeviceSessionId = hit.deviceSessionId;
              pb.authStore.save(hit.pbToken, hit.record as any);
              event.locals.user = pb.authStore.record;
              if (event.locals.user) {
                event.locals.user.actor = hit.actorId;
              }
              event.locals.settings = hit.settings!;
              setAuthLocalsMetadata(event.locals, {
                deviceSessionId: hit.deviceSessionId,
                missingConsents: hit.missingConsents,
              });
              return resolve(event);
            }
            if (authCache.getNegative(cacheKey)) {
              return resolve(event);
            }
            try {
              const authData = await pb.send("/auth/device-session/exchange", {
                method: "POST",
                body: JSON.stringify({ token: apiToken }),
                fetch: actorFetch,
                requestKey: null,
                signal: actorSignal,
              });
              activeDeviceSessionId =
                typeof authData.session_id === "string" && authData.session_id
                  ? authData.session_id
                  : undefined;
              const missing = Array.isArray(authData.missing_consents)
                ? authData.missing_consents.filter((c: unknown): c is string => typeof c === "string")
                : [];
              pb.authStore.save(authData.token, authData.record);
              if (pb.authStore.record) {
                const [settingsRec, actorRec] = await Promise.all([
                  pb
                    .collection("settings")
                    .getFirstListItem<Settings>(`user="${pb.authStore.record.id}"`, {
                      requestKey: null,
                      signal: actorSignal,
                    }),
                  pb
                    .collection("activitypub_actors")
                    .getFirstListItem(`is_local=1&&user='${pb.authStore.record.id}'`, {
                      requestKey: null,
                      signal: actorSignal,
                    }),
                ]);
                authCache.set(cacheKey, {
                  pbToken: authData.token,
                  record: authData.record,
                  settings: settingsRec,
                  actorId: actorRec?.id,
                  missingConsents: missing,
                  deviceSessionId: activeDeviceSessionId,
                });
                event.locals.user = pb.authStore.record;
                event.locals.user.actor = actorRec?.id;
                event.locals.settings = settingsRec;
                setAuthLocalsMetadata(event.locals, {
                  deviceSessionId: activeDeviceSessionId,
                  missingConsents: missing,
                });
              }
            } catch (e) {
              if (e instanceof ClientResponseError && e.status === 401) {
                authCache.setNegative(cacheKey, "session_revoked");
              }
            }
            return resolve(event);
          }
          if (apiToken.startsWith("hiiko_key")) {
            const authData = await pb.send("/auth/token", {
              method: "POST",
              body: JSON.stringify({ api_token: apiToken }),
              fetch: actorFetch,
              requestKey: null,
              signal: actorSignal,
            });
            pb.authStore.save(authData.token, authData.record);
          }
        } else {
          pb.authStore.loadFromCookie(event.request.headers.get("cookie") || "");
          if (pb.authStore.token) {
            const hit = authCache.get(hashAuthCredential(pb.authStore.token));
            if (hit) {
              pb.authStore.save(hit.pbToken, hit.record as any);
              event.locals.user = pb.authStore.record;
              if (event.locals.user) {
                event.locals.user.actor = hit.actorId;
              }
              event.locals.settings = hit.settings!;
              setAuthLocalsMetadata(event.locals, { missingConsents: hit.missingConsents });
              return resolve(event);
            }
          }
          if (pb.authStore.isValid) {
            await pb.collection("users").authRefresh({ requestKey: null, signal: actorSignal });
          }
        }
        if (pb.authStore.record) {
          const actorRec = await pb
            .collection("activitypub_actors")
            .getFirstListItem(`is_local=1&&user='${pb.authStore.record.id}'`, {
              requestKey: null,
              signal: actorSignal,
            });
          event.locals.user = pb.authStore.record;
          event.locals.user.actor = actorRec?.id;
        }
      } catch {
        // Best-effort optional attribution on /api/v1/live/reports
      }
    }
    return resolve(event);
  }

  // requestKey: null on the calls below is required: the SDK's auto-cancellation
  // replaces the signal of any request that has a key.
  const signal = AbortSignal.timeout(AUTH_BACKEND_TIMEOUT_MS);
  const backendFetch: typeof fetch = (input, init) => settleOnAbort(event.fetch(input, init), signal);

  let viaStatelessToken = false;
  let viaDeviceToken = false;
  let deviceCacheKey: string | undefined = undefined;
  let initialCookieToken = "";
  let cookieCacheKey: string | undefined = undefined;
  let cachedEntry: AuthCacheEntry | undefined = undefined;
  let missingConsents: string[] = [];

  // Handle API token / device session based auth for API requests
  if (event.request.headers.has("Authorization") && url.pathname.startsWith("/api")) {
    const authHeader = event.request.headers.get("Authorization") as string;
    const apiToken = bearerToken(authHeader);
    if (apiToken.startsWith("wds_")) {
      viaStatelessToken = true;
      viaDeviceToken = true;
      deviceCacheKey = hashAuthCredential(apiToken);
      const hit = authCache.get(deviceCacheKey);
      if (hit) {
        cachedEntry = hit;
        activeDeviceSessionId = hit.deviceSessionId;
        missingConsents = hit.missingConsents;
        pb.authStore.save(hit.pbToken, hit.record as any);
      } else if (authCache.getNegative(deviceCacheKey)) {
        return errorJson(401, "session_revoked", "session_revoked");
      } else {
        try {
          const authData = await pb.send("/auth/device-session/exchange", {
            method: "POST",
            body: JSON.stringify({ token: apiToken }),
            fetch: backendFetch,
            requestKey: null,
            signal,
          });
          activeDeviceSessionId =
            typeof authData.session_id === "string" && authData.session_id
              ? authData.session_id
              : undefined;
          missingConsents = Array.isArray(authData.missing_consents)
            ? authData.missing_consents.filter((c: unknown): c is string => typeof c === "string")
            : [];
          pb.authStore.save(authData.token, authData.record);
        } catch (e) {
          if (e instanceof ClientResponseError && e.status === 401) {
            authCache.setNegative(deviceCacheKey, "session_revoked");
            return errorJson(401, "session_revoked", "session_revoked");
          }
          if (e instanceof ClientResponseError && e.status === 429) {
            return handleError(e);
          }
          if (isBackendFailure(e)) {
            return backendUnavailable(url);
          }
          throw error(500, "Failed to verify device session " + e);
        }
      }
    } else if (apiToken.startsWith("hiiko_key")) {
      try {
        const authData = await pb.send("/auth/token", {
          method: "POST",
          body: JSON.stringify({
            api_token: apiToken
          }),
          fetch: backendFetch,
          requestKey: null,
          signal,
        })
        pb.authStore.save(authData.token, authData.record)
        viaStatelessToken = true;
      } catch (e) {
        // Only a 401 rejects the token; a missing auth endpoint or a backend
        // failure is not a token rejection.
        if (e instanceof ClientResponseError && e.status === 401) {
          return errorJson(401, "unauthorized", "invalid_token", {
            headers: { "WWW-Authenticate": 'Bearer error="invalid_token"' },
          })
        }
        if (isBackendFailure(e)) {
          return backendUnavailable(url)
        }
        throw error(500, "Failed to verify API token " + e)
      }
    }
  } else {
    // load the store data from the request cookie string
    pb.authStore.loadFromCookie(event.request.headers.get('cookie') || '')
    initialCookieToken = pb.authStore.token;
    if (initialCookieToken) {
      cookieCacheKey = hashAuthCredential(initialCookieToken);
      const hit = authCache.get(cookieCacheKey);
      if (hit) {
        cachedEntry = hit;
        missingConsents = hit.missingConsents;
        pb.authStore.save(hit.pbToken, hit.record as any);
      }
    }
  }

  const secure = publicOrigin(event.url).startsWith("https:")
  let meiliCookie = viaDeviceToken ? undefined : event.cookies.get('meilisearch_token');
  let meilisearchToken: string | undefined = cachedEntry?.meilisearchToken;
  const currentUserId = pb.authStore.record?.id || 'public';

  if (meiliCookie) {
    const [token, ownerId, version, expiresAtMs] = meiliCookie.split('|');

    if (ownerId === currentUserId && Number(version) === SEARCH_TOKEN_VERSION && Number(expiresAtMs) > Date.now() + 60_000) {
      meilisearchToken = token;
    } else {
      // Identity mismatch (e.g. just logged in/out), stale token version, or expired token
      event.cookies.delete('meilisearch_token', { path: '/' });
    }
  }

  if (!meilisearchToken) {
    try {
      const tokenResponse = await pb.send("/search/token", { method: "GET", fetch: backendFetch, requestKey: null, signal });
      meilisearchToken = tokenResponse.token
      if (viaDeviceToken && deviceCacheKey && cachedEntry && meilisearchToken) {
        // Entries primed by /live/reports lack the token; keep it for later hits.
        authCache.setMeilisearchToken(deviceCacheKey, meilisearchToken)
      }
      if (!viaDeviceToken) {
        const expiresAtMs = Date.now() + SEARCH_TOKEN_TTL_MS;
        event.cookies.set('meilisearch_token', `${meilisearchToken}|${currentUserId}|${SEARCH_TOKEN_VERSION}|${expiresAtMs}`, {
          path: '/',
          httpOnly: false,
          maxAge: SEARCH_TOKEN_TTL_MS / 1000,
          sameSite: 'lax',
          secure: secure
        });
      }
    } catch (e) {
      if (isBackendFailure(e)) {
        return backendUnavailable(url)
      }
      if (url.pathname.startsWith("/api")) {
        return handleError(e)
      }
      throw error(500, "Failed to invalidate meilisearch token: " + e)
    }
  }

  // validate the user existence and if the path is accessible
  if (!pb.authStore.record && isRouteProtected(url)) {
    if (url.pathname.startsWith("/api")) {
      return errorJson(401, "unauthorized", "Unauthorized")
    }
    throw redirect(302, '/login?r=' + encodeURIComponent(url.pathname + url.search));
  } else if (pb.authStore.record && url.pathname === "/login") {
    throw redirect(302, '/');
  } else if (PUBLIC_DISABLE_SIGNUP === "true" && url.pathname === "/register") {
    throw redirect(302, '/');
  }

  let settings: Settings | undefined;
  let actorId: string | undefined;

  if (cachedEntry) {
    settings = cachedEntry.settings;
    actorId = cachedEntry.actorId;
  } else {
    let cookieVerified = false;
    try {
      // get an up-to-date auth store state by verifying and refreshing the loaded auth model (if any)
      // Static API-key tokens and wds_ device sessions were just verified via exchange.
      if (!viaStatelessToken && pb.authStore.isValid) {
        let consentHeader: string | null = null;
        const prevAfterSend = pb.afterSend;
        pb.afterSend = (response, responseData) => {
          consentHeader = response.headers.get('X-Consent-Required') ?? consentHeader;
          return prevAfterSend ? prevAfterSend(response, responseData) : responseData;
        };
        try {
          await pb.collection('users').authRefresh({ requestKey: null, signal })
        } finally {
          pb.afterSend = prevAfterSend;
        }
        missingConsents = parseConsentRequiredHeader(consentHeader);
        cookieVerified = true;
      }
    } catch (e) {
      // The cookie is client-supplied and still unverified, so any other outcome
      // must not continue as authenticated, nor log the user out.
      if (!(e instanceof ClientResponseError && (e.status === 401 || e.status === 403))) {
        return backendUnavailable(url)
      }
      pb.authStore.clear()
      event.cookies.delete('meilisearch_token', { path: '/' });
    }

    if (pb.authStore.record) {
      try {
        const [settingsRec, actor] = await Promise.all([
          pb.collection('settings').getFirstListItem<Settings>(`user="${pb.authStore.record.id}"`, { requestKey: null, signal }),
          pb.collection("activitypub_actors").getFirstListItem<Actor>(`is_local=1&&user='${pb.authStore.record.id}'`, { requestKey: null, signal }),
        ]);
        settings = settingsRec;
        actorId = actor?.id;
      } catch (e) {
        if (isBackendFailure(e)) {
          return backendUnavailable(url)
        }
        throw e
      }

      if (viaDeviceToken && deviceCacheKey) {
        authCache.set(deviceCacheKey, {
          pbToken: pb.authStore.token,
          record: pb.authStore.record,
          settings,
          actorId,
          missingConsents,
          deviceSessionId: activeDeviceSessionId,
          meilisearchToken,
        });
      } else if (cookieVerified && cookieCacheKey) {
        const entry: AuthCacheEntry = {
          pbToken: pb.authStore.token,
          record: pb.authStore.record,
          settings,
          actorId,
          missingConsents,
          meilisearchToken,
        };
        authCache.set(cookieCacheKey, entry);
        if (pb.authStore.token && pb.authStore.token !== initialCookieToken) {
          authCache.set(hashAuthCredential(pb.authStore.token), entry);
        }
      }
    }
  }

  if (
    pb.authStore.record &&
    !url.pathname.startsWith("/api") &&
    missingConsents.length > 0 &&
    !isConsentExemptPagePath(url.pathname)
  ) {
    // event.url has SvelteKit's /__data.json suffix and invalidation params
    // stripped; request.url keeps them for client-side navigations.
    const target = event.url
    throw redirect(302, '/consent?next=' + encodeURIComponent(target.pathname + target.search));
  }

  const meiliHost = MEILI_URL;
  if (!meiliHost) {
    throw error(500, "Missing MEILI_URL");
  }
  const ms = new Meilisearch({ host: meiliHost, apiKey: meilisearchToken });

  event.locals.ms = ms
  event.locals.pb = pb
  event.locals.user = pb.authStore.record
  if (event.locals.user) {
    event.locals.user.actor = actorId
  }
  event.locals.settings = settings!
  setAuthLocalsMetadata(event.locals, {
    deviceSessionId: activeDeviceSessionId,
    missingConsents,
  });

  const acceptLang = event.request.headers.get('accept-language');
  const resolvedLocale = settings?.language
    ? normalizeLocale(settings.language)
    : resolveAcceptLanguage(acceptLang);

  locale.set(resolvedLocale);
  if (pb.authStore.record) {
    pb.authStore.record!.language = resolvedLocale;
  }

  const authenticatedUserId = pb.authStore.record?.id;

  const response = await resolve(event, {
    transformPageChunk: ({ html }) =>
      html.replace('<html lang="en">', `<html lang="${resolvedLocale}">`),
  })

  if (
    shouldInvalidateAuthCacheAfterWrite(url.pathname, event.request.method) &&
    response.status >= 200 &&
    response.status < 300
  ) {
    const targetUserId = authenticatedUserId || pb.authStore.record?.id;
    if (targetUserId) {
      authCache.invalidateUser(targetUserId);
    }
  }

  // Emit 'pb_auth' Set-Cookie only when the cookie token actually changed or was cleared.
  if (!viaStatelessToken && pb.authStore.token !== initialCookieToken) {
    const pbCookie = pb.authStore.exportToCookie({ httpOnly: false, secure: secure, sameSite: "Lax" });
    if (pbCookie) {
      response.headers.append('set-cookie', pbCookie);
    }
  }

  return response
}

const clientIpContext: Handle = ({ event, resolve }) =>
  clientIpStore.run(clientAddress(event), () => resolve(event))

const removeLinkFromHeaders: Handle =
  async ({ event, resolve }) => {
    const response = await resolve(event);
    response.headers.delete('link');
    return response;
  }


export const handle = sequence(apiErrorsAsJson, limitRequestBodies, csrf(['/api/v1']), auth, removeLinkFromHeaders, clientIpContext)
