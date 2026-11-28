import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/models/api_error.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/cookie_jar_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/device_session_store.dart';
import 'package:hiiko/services/platform_http_adapter.dart';
import 'package:hiiko/util/app_config.dart';

part 'api_provider.g.dart';

final RegExp _semverPattern = RegExp(
  r'^[vV]?(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$',
);

class _ParsedSemver {
  const _ParsedSemver(this.major, this.minor, this.patch, this.preRelease);

  final int major;
  final int minor;
  final int patch;
  final String? preRelease;

  static _ParsedSemver? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final match = _semverPattern.firstMatch(trimmed);
    if (match == null) return null;
    final major = int.tryParse(match.group(1) ?? '');
    if (major == null) return null;
    final minor = int.tryParse(match.group(2) ?? '0');
    final patch = int.tryParse(match.group(3) ?? '0');
    if (minor == null || patch == null) return null;
    return _ParsedSemver(major, minor, patch, match.group(4));
  }
}

/// Pure semantic version comparison (`< 0` if `a < b`, `0` if equal, `> 0` if `a > b`),
/// or `null` if either string is not a valid semver.
int? compareSemver(String a, String b) {
  final pa = _ParsedSemver.tryParse(a);
  final pb = _ParsedSemver.tryParse(b);
  if (pa == null || pb == null) return null;
  if (pa.major != pb.major) return pa.major.compareTo(pb.major);
  if (pa.minor != pb.minor) return pa.minor.compareTo(pb.minor);
  if (pa.patch != pb.patch) return pa.patch.compareTo(pb.patch);
  final preA = pa.preRelease;
  final preB = pb.preRelease;
  if (preA == null && preB == null) return 0;
  if (preA != null && preB == null) return -1;
  if (preA == null && preB != null) return 1;
  return preA!.compareTo(preB!);
}

/// Returns `true` when [currentVersion] is strictly lower than [minVersion].
/// Malformed or empty strings safely return `false`.
bool isAppVersionBelowMinimum({
  required String currentVersion,
  required String minVersion,
}) {
  final cmp = compareSemver(currentVersion, minVersion);
  return cmp != null && cmp < 0;
}

/// Cached loader for `PackageInfo.version`, falling back to `null` in bare
/// unit tests where platform bindings are uninitialized.
final appVersionLoaderProvider = Provider<Future<String?> Function()>((ref) {
  String? cached;
  var resolved = false;
  Future<String?>? inFlight;
  return () {
    if (resolved) return Future<String?>.value(cached);
    return inFlight ??= () async {
      try {
        final info = await PackageInfo.fromPlatform();
        final v = info.version.trim();
        cached = v.isEmpty ? null : v;
      } catch (_) {
        cached = null;
      } finally {
        resolved = true;
        inFlight = null;
      }
      return cached;
    }();
  };
});

/// Emits `true` at most once per app start when `X-Min-App-Version` exceeds
/// the installed app version (D14); [dismiss] clears the active gate for the
/// remainder of the session.
final appUpdateRequiredProvider =
    NotifierProvider<AppUpdateRequiredNotifier, bool>(
      AppUpdateRequiredNotifier.new,
    );

class AppUpdateRequiredNotifier extends Notifier<bool> {
  bool _triggeredThisStart = false;

  @override
  bool build() {
    _triggeredThisStart = false;
    return false;
  }

  void requireUpdate() {
    if (_triggeredThisStart) return;
    _triggeredThisStart = true;
    state = true;
  }

  void dismiss() {
    if (state) state = false;
  }
}

/// Decides whether a `403 consent_required` may open the consent screen.
///
/// The screen opens at most once until the requirement is cleared (so a user
/// who dismissed it is not nagged by every background write), and never while
/// a live screen (navigation, recording) is on top.
class ConsentPromptPolicy {
  bool _prompted = false;
  GoRouter? _router;

  /// Registered by the router provider.
  void attachRouter(GoRouter router) => _router = router;

  void reset() => _prompted = false;

  bool get _liveScreenOnTop {
    final router = _router;
    if (router == null) return false;
    try {
      final config = router.routerDelegate.currentConfiguration;
      if (config.isEmpty) return false;
      final last = config.last;
      final matches = last is ImperativeRouteMatch ? last.matches : config;
      return isProtectedLivePath(matches.uri.path);
    } catch (_) {
      return false;
    }
  }

  /// `true` when the caller should open the consent screen now.
  bool tryClaimPrompt() {
    if (_prompted || _liveScreenOnTop) return false;
    _prompted = true;
    return true;
  }
}

/// Screens that must never be interrupted by an app-initiated prompt.
bool isProtectedLivePath(String path) =>
    path == '/record' ||
    path.startsWith('/record/') ||
    path.endsWith('/navigate');

final consentPromptPolicyProvider = Provider<ConsentPromptPolicy>(
  (ref) => ConsentPromptPolicy(),
);

/// Monotonic signal incremented when any backend response returns
/// `401 session_revoked`, observed by `Auth` to expire the session with
/// `session_revoked_message`.
final sessionRevokedSignalProvider =
    NotifierProvider<SessionRevokedSignalNotifier, int>(
      SessionRevokedSignalNotifier.new,
    );

class SessionRevokedSignalNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void notifyRevoked() => state++;
}

/// Whether [uri] addresses the configured backend — the only traffic that says
/// anything about that backend's reachability.
///
/// This client is shared by more than the API: it also warms the map
/// glyph/sprite cache, whose URLs come from `/map/style-sources` and default to
/// a THIRD-PARTY host (`protomaps.github.io`) unless the operator sets
/// `MAP_ASSETS_URL`. That warm is ~1000 requests on a fresh install
/// (`glyph_sprite_cache_provider.dart`), and without this gate a single dropped
/// connection anywhere in that burst — throttling, a carrier NAT, a slow link —
/// flipped the whole app offline while the backend was perfectly reachable.
///
/// Compared by host alone: a differing port or path still addresses the same
/// server.
bool isBackendRequest(Dio dio, Uri uri) {
  final baseHost = Uri.parse(dio.options.baseUrl).host;
  if (baseHost.isEmpty) return false;
  return uri.host == baseHost;
}

@Riverpod(keepAlive: true)
class Api extends _$Api {
  /// The default [CancelToken] attached to any request that does not bring
  /// its own — which is every ordinary API call (auth, feed, trail, profile).
  /// [cancelPendingRequests] cancels this one and swaps in a fresh instance,
  /// so `Auth.logout()` can abort whatever is still awaiting a response on
  /// the shared client without disturbing callers that already manage their
  /// own token, notably region/tile downloads and trail uploads
  /// (`tile_repository_manager.dart`, `trail_download_service.dart`), which
  /// must keep running across a logout per `account_scope_invalidation.dart`.
  ///
  /// Not `late final`: this field is assigned at construction and reassigned
  /// by [cancelPendingRequests], never inside [build] — `build` can run again
  /// on the same instance and a `late final` reassignment would throw.
  CancelToken _sessionCancelToken = CancelToken();

  @override
  Dio build() {
    final cookieJar = ref.watch(cookieJarProvider);

    // Once the requirement is cleared (accepted), a later consent_required
    // (new document version) may prompt again.
    ref.listen<List<String>>(pendingConsentsProvider, (previous, next) {
      if (next.isEmpty) ref.read(consentPromptPolicyProvider).reset();
    });

    // Bound the connect phase so an offline call fails fast instead of hanging
    // on the OS socket timeout — this is what lets the trail-load fallback in
    // TrailNotifier reach its local-entity path quickly when offline. Only
    // connectTimeout is set: a receiveTimeout would fire on inter-chunk gaps
    // and could abort legitimate large region/tile downloads.
    final dio = Dio(
      BaseOptions(
        baseUrl: "$kDefaultServerUrl$_apiPath",
        connectTimeout: const Duration(seconds: 8),
      ),
    );
    dio.httpClientAdapter = createPlatformHttpClientAdapter();

    // Must run before CookieManager below: a request still awaiting its
    // response when `Auth.logout()` calls `cancelPendingRequests()` must be
    // aborted before CookieManager's `onResponse` can persist a Set-Cookie
    // from it into the (just-cleared) jar. `web/src/hooks.server.ts` appends
    // a fresh `pb_auth` Set-Cookie to every response, so any response landing
    // after logout would otherwise resurrect the signed-out session. See
    // `.planning/debug/app-relogin-after-logout.md`.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          // handler.next MUST run on every path: a throw here would leave the
          // request pending forever, including /live/* SOS traffic and guest
          // map search. Header enrichment is best effort.
          try {
            options.cancelToken ??= _sessionCancelToken;
            if (isBackendRequest(dio, options.uri)) {
              options.headers['Accept-Language'] ??=
                  PlatformDispatcher.instance.locale.toLanguageTag();
              try {
                final deviceSession = await ref
                    .read(deviceSessionStoreProvider)
                    .read();
                if (deviceSession != null && deviceSession.token.isNotEmpty) {
                  options.headers['Authorization'] ??=
                      'Bearer ${deviceSession.token}';
                }
              } catch (_) {
                // Unreadable secure storage: send the request as guest.
              }
              try {
                final appVersion = await ref.read(appVersionLoaderProvider)();
                if (appVersion != null && appVersion.isNotEmpty) {
                  options.headers['X-App-Version'] ??= appVersion;
                }
              } catch (_) {}
            }
          } catch (_) {
            // Fall through to handler.next below.
          } finally {
            handler.next(options);
          }
        },
      ),
    );
    dio.interceptors.add(CookieManager(cookieJar));

    Future<void> checkMinAppVersionHeader(Headers headers) async {
      final minVer = headers.value('x-min-app-version')?.trim() ?? '';
      if (minVer.isEmpty) return;
      final currentVer = await ref.read(appVersionLoaderProvider)();
      if (currentVer == null || !ref.mounted) return;
      if (isAppVersionBelowMinimum(
        currentVersion: currentVer,
        minVersion: minVer,
      )) {
        ref.read(appUpdateRequiredProvider.notifier).requireUpdate();
      }
    }

    // Feeds `onlineStatusProvider` from every request this shared client makes
    // TO THE CONFIGURED BACKEND — see [isBackendRequest] for why third-party
    // traffic on this same client must never move the status. The notifier is
    // resolved lazily inside each closure body (never here, at build time) —
    // resolving it during `Api.build()` would re-enter `OnlineStatus`
    // mid-build. Interceptor callbacks run in the async request pipeline,
    // outside the widget build phase, so this cannot trip Riverpod's debug
    // "modified a provider while the widget tree was building" guard.
    // `handler.next(...)` is always called so the response or error still
    // reaches its original caller.
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) async {
          if (isBackendRequest(dio, response.requestOptions.uri)) {
            ref.read(onlineStatusProvider.notifier).markOnline();
            await checkMinAppVersionHeader(response.headers);
          }
          handler.next(response);
        },
        onError: (err, handler) async {
          if (isBackendRequest(dio, err.requestOptions.uri) && ref.mounted) {
            final notifier = ref.read(onlineStatusProvider.notifier);
            if (isConnectionFailure(err)) {
              notifier.markOffline(
                isTimeout: err.type == DioExceptionType.connectionTimeout,
              );
            } else {
              notifier.markOnline();
            }

            final res = err.response;
            if (res != null) {
              await checkMinAppVersionHeader(res.headers);
              final envelope = ApiErrorEnvelope.fromDio(err);
              if (res.statusCode == 401 &&
                  envelope?.code == 'session_revoked' &&
                  ref.mounted) {
                ref.read(sessionRevokedSignalProvider.notifier).notifyRevoked();
              } else if (res.statusCode == 403 &&
                  envelope?.code == 'consent_required' &&
                  ref.mounted) {
                final missing = envelope!.missingConsents;
                ref
                    .read(pendingConsentsProvider.notifier)
                    .setPending(
                      missing.isEmpty ? const ['privacy', 'terms'] : missing,
                    );
                // Background writes may fail repeatedly: open the screen at
                // most once per requirement and never over a live screen.
                if (ref.read(consentPromptPolicyProvider).tryClaimPrompt()) {
                  ref
                      .read(consentNavigationControllerProvider)
                      .pushConsentIfNeeded();
                }
              }
            }
          }
          handler.next(err);
        },
      ),
    );

    return dio;
  }

  /// Aborts every request currently in flight on the shared client that did
  /// not bring its own [CancelToken], then arms a fresh token for requests
  /// issued from now on.
  ///
  /// Called from `Auth.logout()` before any local teardown, so a request
  /// that was already awaiting a response — e.g. `_validateInBackground`'s
  /// GET `/user/:id` — is aborted instead of allowed to land afterwards. A
  /// request genuinely still awaiting network I/O at that point has its
  /// underlying socket aborted (`dio`'s `IOHttpClientAdapter` ties
  /// `CancelToken` to `HttpClientRequest.abort()`), so neither
  /// `CookieManager` nor the caller ever sees a response to act on. See
  /// `.planning/debug/app-relogin-after-logout.md` for the full mechanism.
  ///
  /// Deliberately scoped to the default token only: requests that already
  /// carry their own `CancelToken` (region/tile downloads, trail uploads)
  /// are untouched, since those are designed to survive a logout — see the
  /// exclusion notes in `account_scope_invalidation.dart`.
  void cancelPendingRequests() {
    final expiring = _sessionCancelToken;
    _sessionCancelToken = CancelToken();
    if (!expiring.isCancelled) {
      expiring.cancel('Signed out');
    }
  }

  /// The backend address the client currently talks to.
  String get serverUrl {
    final baseUrl = state.options.baseUrl;
    return baseUrl.endsWith(_apiPath)
        ? baseUrl.substring(0, baseUrl.length - _apiPath.length)
        : baseUrl;
  }

  static const _apiPath = '/api/v1';
}
