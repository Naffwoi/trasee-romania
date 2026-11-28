import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:objectbox/objectbox.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/entities/actor_entity.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/api_error.dart';
import 'package:hiiko/models/auth_response.dart';
import 'package:hiiko/models/oauth_provider.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/user.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/cookie_jar_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/device_session_store.dart';
import 'package:hiiko/store/account_data_purge.dart';
import 'package:hiiko/store/avatar_cache.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/oauth_app_state.dart';

part 'auth_provider.g.dart';

/// Extracts a PocketBase/validation error code for [field] from a response
/// payload via [ApiErrorEnvelope] (checking `details`, `data`, and `detail`).
String? extractAuthFieldErrorCode(dynamic payload, String field) {
  return ApiErrorEnvelope.fromJson(payload).fieldErrorCode(field);
}

/// Maps an auth failure ([Auth.login], [Auth.loginWithOAuth], [Auth.register])
/// to a single user-facing localized error message.
///
/// Returns `null` when nothing should be shown: the user dismissed the OAuth
/// sheet (a cancel is not an error). Dio connection failures map to the
/// localized offline message instead of Dio's raw English text.
String? authErrorMessage(Object error, AppLocalizations l10n) {
  if (error is OAuthAppStateException) {
    return error.localizedMessage(l10n);
  }
  if (error is PlatformException && error.code == 'CANCELED') {
    return null;
  }
  if (error is DioException) {
    // An aborted request is not an error to show.
    if (error.type == DioExceptionType.cancel) return null;
    if (isConnectionFailure(error) ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return l10n.offline_action_unavailable;
    }
    final envelope = ApiErrorEnvelope.fromDio(error);
    if (envelope == null) return l10n.something_went_wrong;

    if (envelope.fieldErrorCode('email') == 'validation_not_unique') {
      return l10n.email_not_unique;
    }
    if (envelope.fieldErrorCode('username') == 'validation_not_unique') {
      return l10n.username_not_unique;
    }
    if (envelope.hasExplicitMessage) {
      return envelope.message == 'Failed to authenticate.'
          ? l10n.wrong_username_or_password
          : envelope.message;
    }
    return l10n.something_went_wrong;
  }
  return l10n.something_went_wrong;
}

const String _kLegacyLastAccountIdKey = 'lastAccountId';

String? _readLastAccountId(Store store) {
  try {
    final box = store.box<LocalSettingsEntity>();
    final entity = box.getAll().firstOrNull;
    if (entity == null) return null;
    final dedicated = entity.lastAccountId;
    if (dedicated != null && dedicated.isNotEmpty) return dedicated;

    // Backward compatibility: migrate lastAccountId left inside
    // mapOverlaysJson by an older build into the dedicated field.
    final map = decodeMapOverlaysJson(entity.mapOverlaysJson);
    final legacy = map[_kLegacyLastAccountIdKey];
    if (legacy is String && legacy.isNotEmpty) {
      entity.lastAccountId = legacy;
      map.remove(_kLegacyLastAccountIdKey);
      entity.mapOverlaysJson = jsonEncode(map);
      box.put(entity);
      return legacy;
    }
    return null;
  } catch (_) {
    return null;
  }
}

void _writeLastAccountId(Store store, String? accountId) {
  try {
    final box = store.box<LocalSettingsEntity>();
    final entity = box.getAll().firstOrNull ?? LocalSettingsEntity();
    entity.lastAccountId =
        (accountId == null || accountId.isEmpty) ? null : accountId;
    // Drop any legacy copy in mapOverlaysJson so a cleared lastAccountId is
    // never resurrected on a later read.
    final map = decodeMapOverlaysJson(entity.mapOverlaysJson);
    if (map.remove(_kLegacyLastAccountIdKey) != null) {
      entity.mapOverlaysJson = jsonEncode(map);
    }
    box.put(entity);
  } catch (_) {
    // Best-effort: unit tests with minimal fake stores may not populate
    // LocalSettingsEntity.
  }
}

/// Default seam that calls [releaseUnsyncedTrailsToGuest], injectable
/// in unit tests where the native ObjectBox dynamic library is unavailable.
final releaseStaleTrailsToGuestProvider =
    Provider<Future<int> Function(Store store, String ownerAccountId)>(
      (ref) => (store, ownerAccountId) async =>
          releaseUnsyncedTrailsToGuest(store, ownerAccountId),
    );

/// Default seam that calls [purgeAccountScopedData], injectable in unit tests
/// where `path_provider` is unavailable.
final purgeAccountScopedDataProvider =
    Provider<Future<void> Function(Store store)>(
      (ref) => purgeAccountScopedData,
    );

/// One-time signal emitted when a stored session expires or its cookie is
/// missing, consumed by the app root to display `session_expired_message`.
final sessionExpiredProvider =
    NotifierProvider<SessionExpiredNotifier, bool>(SessionExpiredNotifier.new);

class SessionExpiredNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void markExpired() => state = true;

  void consume() {
    if (state) state = false;
  }
}

class SessionValidatedNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void markPending() {
    if (state) state = false;
  }

  void markValidated() {
    if (!state) state = true;
  }
}

/// `false` while a cached session is being validated in the background;
/// `true` after `_validateInBackground` succeeds, after a fresh sign-in,
/// or when signed out (guest).
final sessionValidatedProvider =
    NotifierProvider<SessionValidatedNotifier, bool>(
      SessionValidatedNotifier.new,
    );

/// Exponential backoff schedule for retrying background session validation
/// after a transient network/5xx error: 5 s → 10 s → 20 s → 40 s → 80 s →
/// 160 s → 300 s (5 min cap).
Duration sessionValidationBackoffDelay(int attempt) {
  final clamped = attempt.clamp(0, 6);
  final seconds = 5 * (1 << clamped);
  return Duration(seconds: seconds > 300 ? 300 : seconds);
}

/// Injectable delay provider so unit tests can exercise validation retries
/// without waiting real wall-clock seconds.
final sessionValidationBackoffProvider =
    Provider<Duration Function(int attempt)>(
      (ref) => sessionValidationBackoffDelay,
    );

/// The custom URL scheme registered natively (Android intent-filter, iOS
/// CFBundleURLSchemes) to receive the OAuth callback from the web app's
/// `/login/redirect` page. That page hands the login over once the user
/// confirms it: on Android through an `intent:` URL bound to the app's package,
/// which resolves to flutter_web_auth_2's CallbackActivity, elsewhere through
/// `hiiko://oauth-callback`.
const _oauthCallbackScheme = "hiiko";

/// Appended to the PocketBase-generated `state` to mark an app login, for
/// servers that predate `POST /auth/oauth/app-state` only. Their
/// `/login/redirect` looks for this suffix and relays the callback to
/// `hiiko://` with the state untouched.
///
/// Anyone can compute this suffix, which is why servers that have the endpoint
/// ignore it and treat such a login as a plain web login. Remove it once no
/// supported server lacks the endpoint.
const _legacyOAuthAppStateMarker = ".hiiko-app";

@Riverpod(keepAlive: true)
class Auth extends _$Auth {
  Box<UserEntity> get _box => ref.read(objectBoxProvider).box<UserEntity>();

  UserEntity? _pendingValidationUser;
  Timer? _validationRetryTimer;
  int _validationRetryAttempt = 0;
  bool _validationInFlight = false;

  void _clearPendingValidation() {
    _validationRetryTimer?.cancel();
    _validationRetryTimer = null;
    _pendingValidationUser = null;
    _validationRetryAttempt = 0;
  }

  void _scheduleValidationRetry(UserEntity cached) {
    if (!ref.mounted) return;
    if (_pendingValidationUser?.id != cached.id) return;
    _validationRetryTimer?.cancel();
    final delay = ref.read(sessionValidationBackoffProvider)(
      _validationRetryAttempt,
    );
    _validationRetryAttempt++;
    _validationRetryTimer = Timer(delay, () {
      _validationRetryTimer = null;
      unawaited(retryPendingValidation());
    });
  }

  /// Retries background session validation when a prior check failed due to a
  /// network/5xx error (triggered on connectivity regained, app resume, or
  /// backoff timer expiry). No-op when already validated, signed out, or
  /// already checking.
  Future<void> retryPendingValidation() async {
    if (!ref.mounted) return;
    if (ref.read(sessionValidatedProvider)) return;
    if (_validationInFlight) return;
    final cached = _pendingValidationUser ?? state.value;
    if (cached == null) return;
    _validationRetryTimer?.cancel();
    _validationRetryTimer = null;
    await _validateInBackground(cached);
  }

  DateTime? _lastRecheckAt;

  /// Re-checks the current session against the server after something else
  /// (an upload drain) saw a 401 on a session that had been validated. A real
  /// 401/403/404 on the check expires the session; a success just validates
  /// again. Throttled to one check per 30 s so a persistent 401 on a
  /// non-session endpoint cannot loop validate -> drain -> 401.
  Future<void> recheckSession() async {
    if (!ref.mounted) return;
    final cached = state.value;
    if (cached == null || _validationInFlight) return;
    final now = DateTime.now();
    final last = _lastRecheckAt;
    if (last != null && now.difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _lastRecheckAt = now;
    _pendingValidationUser = cached;
    _validationRetryAttempt = 0;
    ref.read(sessionValidatedProvider.notifier).markPending();
    await _validateInBackground(cached);
  }

  @override
  FutureOr<UserEntity?> build() async {
    _clearPendingValidation();
    ref.onDispose(_clearPendingValidation);

    // Retry pending background validation immediately when connectivity comes
    // back after an offline startup.
    ref.listen<bool>(onlineStatusProvider, (bool? prev, bool next) {
      if (prev == false && next == true) {
        unawaited(retryPendingValidation());
      }
    });

    ref.listen<int>(sessionRevokedSignalProvider, (int? prev, int next) {
      if (next > (prev ?? 0)) {
        unawaited(expireRevokedSession());
      }
    });

    final store = ref.watch(objectBoxProvider);
    final box = store.box<UserEntity>();

    final savedUserEntity = box.getAll().firstOrNull;
    if (savedUserEntity == null) {
      // The iOS keychain survives reinstall: a token left from an earlier
      // account would make the interceptor send that account's Bearer while
      // the UI shows guest.
      await ref.read(deviceSessionStoreProvider).delete();
      ref.read(sessionValidatedProvider.notifier).markValidated();
      return null;
    }

    final jar = ref.watch(cookieJarProvider);
    final deviceSession = await ref.read(deviceSessionStoreProvider).read();

    final cookies = await jar.loadForRequest(Uri.parse(kDefaultServerUrl));
    final pbAuthCookie = cookies.where((c) => c.name == 'pb_auth').firstOrNull;

    if (deviceSession == null && pbAuthCookie == null) {
      // Stored user without a valid device session token or pb_auth cookie:
      // release unsynced captures to guest and remember the expired account id
      // BEFORE clearing UserEntity so switching to another account later still
      // purges account-scoped data.
      await ref.read(releaseStaleTrailsToGuestProvider)(
        store,
        savedUserEntity.id,
      );
      _writeLastAccountId(store, savedUserEntity.id);
      box.removeAll();
      ref.read(pendingConsentsProvider.notifier).clear();
      ref.read(sessionExpiredProvider.notifier).markExpired();
      ref.read(sessionValidatedProvider.notifier).markValidated();
      return null;
    }

    _pendingValidationUser = savedUserEntity;
    _validationRetryAttempt = 0;
    ref.read(sessionValidatedProvider.notifier).markPending();
    unawaited(
      _validateInBackground(
        savedUserEntity,
        needsTokenUpgrade: deviceSession == null && pbAuthCookie != null,
      ),
    );
    return savedUserEntity;
  }

  void _handleConsentRequiredHeader(Headers headers) {
    final pending = parseConsentRequiredHeader(headers);
    if (pending.isNotEmpty) {
      ref.read(pendingConsentsProvider.notifier).setPending(pending);
    } else {
      ref.read(pendingConsentsProvider.notifier).clear();
    }
  }

  String _resolveRevokedToastText() {
    String? langCode;
    try {
      langCode = ref.read(settingsProvider)?.language?.name;
    } catch (_) {
      langCode = null;
    }
    final rawCode =
        (langCode ?? PlatformDispatcher.instance.locale.languageCode)
            .toLowerCase();
    final supported = AppLocalizations.supportedLocales.any(
      (l) => l.languageCode == rawCode,
    );
    final l10n = lookupAppLocalizations(Locale(supported ? rawCode : 'en'));
    return l10n.session_revoked_message;
  }

  /// Expires the active session when any backend request observes
  /// `401 session_revoked`, surfacing `session_revoked_message`.
  Future<void> expireRevokedSession() async {
    if (!ref.mounted) return;
    final currentId =
        state.value?.id ?? _pendingValidationUser?.id ?? _box.getAll().firstOrNull?.id;
    if (currentId == null) {
      await ref.read(deviceSessionStoreProvider).delete();
      return;
    }
    await _expireSession(currentId, revoked: true);
  }

  /// Drops an expired/rejected session after releasing unsynced captures to
  /// guest and recording `lastAccountId` for future account-switch purges,
  /// resolves [authProvider] to guest (`AsyncData(null)`), and emits either
  /// `session_revoked_message` (when [revoked] is `true`) or the one-time
  /// [sessionExpiredProvider] signal.
  Future<void> _expireSession(
    String expiredUserId, {
    bool revoked = false,
  }) async {
    _clearPendingValidation();
    final store = ref.read(objectBoxProvider);
    ref.read(apiProvider.notifier).cancelPendingRequests();
    await ref.read(deviceSessionStoreProvider).delete();
    await ref.read(cookieJarProvider).deleteAll();
    await ref.read(releaseStaleTrailsToGuestProvider)(store, expiredUserId);
    _writeLastAccountId(store, expiredUserId);
    _box.removeAll();
    if (!ref.mounted) return;
    ref.read(pendingConsentsProvider.notifier).clear();
    if (revoked) {
      ref.read(toastProvider.notifier).add(
        ToastMessage(
          type: ToastType.warning,
          icon: FontAwesomeIcons.circleExclamation,
          text: _resolveRevokedToastText(),
        ),
      );
    } else {
      ref.read(sessionExpiredProvider.notifier).markExpired();
    }
    state = const AsyncData(null);
    ref.read(sessionValidatedProvider.notifier).markValidated();
  }

  ({String name, String platform}) _resolveDeviceIdentity() {
    final isAndroid = Platform.isAndroid;
    final platform = isAndroid ? 'android' : 'ios';
    final fallbackName = isAndroid ? 'Android' : 'iPhone';
    String host = '';
    try {
      host = Platform.localHostname.trim();
    } catch (_) {
      host = '';
    }
    var name = (host.isEmpty || host.toLowerCase() == 'localhost')
        ? fallbackName
        : host;
    if (name.runes.length > 60) {
      name = String.fromCharCodes(name.runes.take(60));
    }
    return (name: name, platform: platform);
  }

  Future<void> _clearPbAuthCookie(PersistCookieJar jar) async {
    final uri = Uri.parse(kDefaultServerUrl);
    final existing = await jar.loadForRequest(uri);
    final remaining = existing.where((c) => c.name != 'pb_auth').toList();
    await jar.deleteAll();
    if (remaining.isNotEmpty) {
      await jar.saveFromResponse(uri, remaining);
    }
  }

  Future<void> _mintDeviceSessionBestEffort() async {
    try {
      final identity = _resolveDeviceIdentity();
      final minted = await ref
          .read(accountApiProvider)
          .createDeviceSession(
            name: identity.name,
            platform: identity.platform,
          );
      if (!ref.mounted || minted.token.isEmpty) return;
      await ref
          .read(deviceSessionStoreProvider)
          .write(token: minted.token, sessionId: minted.id);
      if (!ref.mounted) return;
      await _clearPbAuthCookie(ref.read(cookieJarProvider));
    } catch (_) {
      // Best-effort: older servers without /auth/device-session or transient
      // errors keep the session working.
    }
  }

  /// Validates the cached session against `GET /account` without holding up
  /// app startup.
  Future<void> _validateInBackground(
    UserEntity cached, {
    bool needsTokenUpgrade = false,
  }) async {
    if (_validationInFlight) return;
    _validationInFlight = true;
    _pendingValidationUser = cached;
    try {
      final AccountProfile profile;
      try {
        final response = await ref.read(apiProvider).get<dynamic>('/account');
        final data = response.data;
        profile = AccountProfile.fromJson(
          data is Map<String, dynamic>
              ? data
              : (data is Map ? Map<String, dynamic>.from(data) : const {}),
        );
      } catch (err) {
        if (!ref.mounted || _pendingValidationUser?.id != cached.id) return;
        if (_isAuthError(err)) {
          final isRevoked =
              err is DioException &&
              err.response?.statusCode == 401 &&
              ApiErrorEnvelope.fromDio(err)?.code == 'session_revoked';
          _clearPendingValidation();
          await _expireSession(cached.id, revoked: isRevoked);
          return;
        }
        // Any other error (a 5xx, or a Dio connectionError/connectionTimeout)
        // is treated as offline/transient: the cached session stands,
        // sessionValidatedProvider stays false, and a retry is scheduled
        // (also retried on connectivity return and app resume).
        _scheduleValidationRetry(cached);
        return;
      }

      if (!ref.mounted || _pendingValidationUser?.id != cached.id) {
        return;
      }

      _clearPendingValidation();

      if (profile.missingConsents.isNotEmpty) {
        ref
            .read(pendingConsentsProvider.notifier)
            .setPending(profile.missingConsents);
      } else {
        ref.read(pendingConsentsProvider.notifier).clear();
      }

      final hasDeviceToken =
          (await ref.read(deviceSessionStoreProvider).read()) != null;
      if (!ref.mounted) return;
      if (needsTokenUpgrade || !hasDeviceToken) {
        await _mintDeviceSessionBestEffort();
        if (!ref.mounted) return;
      }

      try {
        final fresh = await _updateUserEntity(cached.id);
        if (fresh != null &&
            ref.mounted &&
            _materiallyDiffers(state.value, fresh)) {
          state = AsyncData(fresh);
        }
      } catch (_) {
        // Best-effort refresh of expanded user/actor/settings after /account
        // already validated the session.
      }

      if (!ref.mounted) return;
      ref.read(sessionValidatedProvider.notifier).markValidated();
    } finally {
      _validationInFlight = false;
    }
  }

  /// Whether re-publishing [fresh] would change anything a widget can see.
  bool _materiallyDiffers(UserEntity? cached, UserEntity fresh) {
    if (cached == null) return true;
    return cached.id != fresh.id ||
        cached.actorId != fresh.actorId ||
        cached.username != fresh.username ||
        cached.preferredUsername != fresh.preferredUsername ||
        cached.email != fresh.email ||
        cached.avatar != fresh.avatar ||
        cached.iri != fresh.iri ||
        cached.serverUrl != fresh.serverUrl;
  }

  bool _isAuthError(Object err) {
    if (err is DioException) {
      final statusCode = err.response?.statusCode;
      if (statusCode == 403 &&
          ApiErrorEnvelope.fromDio(err)?.code == 'consent_required') {
        return false;
      }
      return statusCode == 401 || statusCode == 403 || statusCode == 404;
    }
    return false;
  }

  Future<UserEntity?> register(
    String username,
    String email,
    String password,
  ) async {
    if (username.isEmpty || email.isEmpty || password.isEmpty) {
      state = AsyncError(
        Exception("Fields cannot be empty"),
        StackTrace.current,
      );
      return null;
    }

    state = const AsyncLoading();

    // register
    state = await AsyncValue.guard(() async {
      await ref
          .read(apiProvider)
          .put(
            '/user',
            data: {
              'username': username,
              'email': email,
              'password': password,
              'passwordConfirm': password,
            },
          );
      final user = await _passwordSignIn(
        username,
        password,
        ignoreConsentHeader: true,
      );
      if (user != null) {
        ref.read(sessionExpiredProvider.notifier).consume();
        try {
          final settings = ref.read(settingsProvider);
          if (settings != null) {
            final deviceCode = PlatformDispatcher.instance.locale.languageCode
                .toLowerCase();
            Language? matchedLang;
            for (final lang in Language.values) {
              if (lang.name == deviceCode) {
                matchedLang = lang;
                break;
              }
            }
            if (matchedLang != null && matchedLang != settings.language) {
              await ref
                  .read(settingsProvider.notifier)
                  .saveToServer(settings.copyWith(language: matchedLang));
            }
          }
        } catch (_) {
          // Best-effort: account creation and sign-in already succeeded.
        }
      }
      return user;
    });
    return state.value;
  }

  Future<UserEntity?> login(String username, String password) async {
    if (username.isEmpty || password.isEmpty) {
      state = AsyncError(
        Exception("Fields cannot be empty"),
        StackTrace.current,
      );
      return null;
    }

    state = const AsyncLoading();

    // Login
    state = await AsyncValue.guard(() async {
      return _passwordSignIn(username, password);
    });
    return state.value;
  }

  Future<UserEntity?> _passwordSignIn(
    String username,
    String password, {
    bool ignoreConsentHeader = false,
  }) async {
    final loginResponse = await ref
        .read(apiProvider)
        .post(
          '/auth/login',
          data: {'username': username, 'password': password},
        );
    if (!ignoreConsentHeader) {
      _handleConsentRequiredHeader(loginResponse.headers);
    }
    final authData = AuthResponse.fromJson(loginResponse.data);

    // Fetch user data with expanded actor
    final userEntity = await _updateUserEntity(authData.record.id);
    if (userEntity != null) {
      await _mintDeviceSessionBestEffort();
      if (!ref.mounted) return null;
      _clearPendingValidation();
      ref.read(sessionExpiredProvider.notifier).consume();
      ref.read(sessionValidatedProvider.notifier).markValidated();
    }
    return userEntity;
  }

  /// The `state` for one OAuth login attempt, sent to the provider unchanged
  /// and compared exactly on the callback. Requested per attempt, as it expires
  /// 600 seconds after it is issued; opaque to the app.
  Future<String> _requestOAuthState(OAuthProvider provider) async {
    final Response<dynamic> response;
    try {
      response = await ref
          .read(apiProvider)
          .post('/auth/oauth/app-state', data: {'provider': provider.name});
    } on DioException catch (err) {
      final errorResponse = err.response;
      if (errorResponse == null) rethrow;
      if (errorResponse.statusCode == 404) {
        return '${provider.state}$_legacyOAuthAppStateMarker';
      }
      throw OAuthAppStateException.fromResponse(errorResponse);
    }

    final data = response.data;
    final issued = data is Map ? data['state'] : null;
    if (issued is! String || issued.isEmpty) {
      throw const OAuthAppStateException(OAuthAppStateFailure.rejected);
    }
    return issued;
  }

  Future<UserEntity?> loginWithOAuth(OAuthProvider provider) async {
    state = const AsyncLoading();

    state = await AsyncValue.guard(() async {
      final sentState = await _requestOAuthState(provider);

      final authUrl = Uri.parse(provider.url);
      final launchUrl = authUrl.replace(
        queryParameters: {...authUrl.queryParameters, 'state': sentState},
      );

      final callbackUrl = await FlutterWebAuth2.authenticate(
        url: launchUrl.toString(),
        callbackUrlScheme: _oauthCallbackScheme,
        options: const FlutterWebAuth2Options(),
      );

      // Before anything else in the callback is read: one that does not
      // belong to this attempt has no say, not even in the error shown.
      final callback = Uri.parse(callbackUrl);
      if (callback.queryParameters['state'] != sentState) {
        throw Exception(
          "OAuth provider response did not match the requested login.",
        );
      }

      final oauthError = callback.queryParameters['error'];
      if (oauthError != null) {
        throw Exception(
          callback.queryParameters['error_description'] ?? oauthError,
        );
      }

      final code = callback.queryParameters['code'];
      if (code == null) {
        throw Exception(
          "OAuth provider response did not match the requested login.",
        );
      }

      final exchangeResponse = await ref
          .read(apiProvider)
          .post(
            '/auth/oauth',
            data: {
              'name': provider.name,
              'code': code,
              'codeVerifier': provider.codeVerifier,
            },
          );
      _handleConsentRequiredHeader(exchangeResponse.headers);
      final authData = AuthResponse.fromJson(exchangeResponse.data);

      final userEntity = await _updateUserEntity(authData.record.id);
      if (userEntity != null) {
        await _mintDeviceSessionBestEffort();
        if (!ref.mounted) return null;
        _clearPendingValidation();
        ref.read(sessionExpiredProvider.notifier).consume();
        ref.read(sessionValidatedProvider.notifier).markValidated();
      }
      return userEntity;
    });
    return state.value;
  }

  Future<void> refresh() async {
    final id = state.value?.id;
    if (id == null) return;
    state = await AsyncValue.guard(() => _updateUserEntity(id));
  }

  /// Signs the current user out.
  Future<void> logout() async {
    _clearPendingValidation();
    state = const AsyncLoading();
    ref.read(apiProvider.notifier).cancelPendingRequests();

    final deviceStore = ref.read(deviceSessionStoreProvider);
    final activeDeviceSession = await deviceStore.read();
    if (activeDeviceSession != null && ref.mounted) {
      try {
        await ref
            .read(apiProvider)
            .delete<dynamic>(
              '/account/devices/current',
              options: Options(
                sendTimeout: const Duration(seconds: 3),
                receiveTimeout: const Duration(seconds: 3),
              ),
            );
      } catch (_) {
        // Best-effort server revocation; local teardown always completes.
      }
    }

    await deviceStore.delete();
    if (!ref.mounted) return;
    final jar = ref.read(cookieJarProvider);
    await jar.deleteAll();
    if (!ref.mounted) return;
    final store = ref.read(objectBoxProvider);
    _box.removeAll();
    await ref.read(purgeAccountScopedDataProvider)(store);
    _writeLastAccountId(store, null);
    ref.read(pendingConsentsProvider.notifier).clear();
    ref.read(sessionValidatedProvider.notifier).markValidated();
    ref.invalidateSelf();
  }

  Future<UserEntity?> _updateUserEntity(String id) async {
    final userResponse = await ref
        .read(apiProvider)
        .get(
          "/user/$id",
          queryParameters: {
            "expand": "activitypub_actors_via_user, settings_via_user",
          },
        );

    if (!ref.mounted) return null;

    final userData = User.fromJson(userResponse.data);

    final UserEntity userEntity = userData.toEntity(
      serverUrl: ref.read(apiProvider.notifier).serverUrl,
    );

    final incomingActor = userData.expand?.actor;
    if (incomingActor != null) {
      userEntity.actor.target = actorEntityForUpsert(
        ref.read(objectBoxProvider),
        incomingActor,
      );
    }

    final store = ref.read(objectBoxProvider);
    final previousUserId =
        _box.getAll().firstOrNull?.id ?? _readLastAccountId(store);
    if (shouldPurgeForIncomingUser(previousUserId, userEntity.id)) {
      _box.removeAll();
      await ref.read(purgeAccountScopedDataProvider)(store);
    }
    _writeLastAccountId(store, userEntity.id);

    if (userData.expand?.settings != null) {
      await ref
          .read(settingsProvider.notifier)
          .updateFromServer(userData.expand!.settings!);
    }
    _box.put(userEntity);

    final avatar = userEntity.avatar;
    if (avatar != null && avatar.isNotEmpty) {
      unawaited(
        cacheAvatar(
          ref.read(apiProvider),
          userEntity.getFileUrl(userEntity.serverUrl, avatar)!,
          userEntity.id,
          avatar,
        ),
      );
    }

    return userEntity;
  }
}
