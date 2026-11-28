import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

@immutable
class DeviceSession {
  const DeviceSession({required this.token, required this.sessionId});

  final String token;
  final String sessionId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeviceSession &&
          runtimeType == other.runtimeType &&
          token == other.token &&
          sessionId == other.sessionId;

  @override
  int get hashCode => Object.hash(token, sessionId);
}

/// Secure-storage wrapper for the app's persistent device session token (`wds_…`)
/// and session id (Decision D8).
class DeviceSessionStore {
  DeviceSessionStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // The token is read by background work (BLE, location, SOS
            // heartbeats) while the phone is locked. The default
            // `unlocked` accessibility makes those reads fail with a
            // PlatformException; `first_unlock` keeps them readable after the
            // first unlock since boot.
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock,
            ),
          ),
      // Items written by builds that used the default accessibility are
      // invisible to a keychain query carrying a different kSecAttrAccessible,
      // so they are read back with default options once and re-written.
      _legacyStorage = storage == null ? const FlutterSecureStorage() : null;

  static const String tokenKey = 'hiiko_device_session_token';
  static const String sessionIdKey = 'hiiko_device_session_id';

  final FlutterSecureStorage _storage;
  final FlutterSecureStorage? _legacyStorage;

  /// Token most recently held by any store in this process, for code that has
  /// no [Ref] (the image cache). Never persisted or logged.
  static String? latestToken;

  DeviceSession? _cached;
  bool _loaded = false;
  int _mutationEpoch = 0;
  Future<DeviceSession?>? _inFlightRead;

  /// Latest in-memory cached session (populated after [read] or [write]).
  DeviceSession? get cached => _cached;

  set _cache(DeviceSession? value) {
    _cached = value;
    latestToken = value?.token;
  }

  /// Latest in-memory cached bearer token, or `null` if none is loaded/present.
  String? get cachedToken => _cached?.token;

  /// Reads `{token, sessionId}` from secure storage (caching in memory after
  /// the first read).
  Future<DeviceSession?> read() {
    if (_loaded) return Future<DeviceSession?>.value(_cached);
    return _inFlightRead ??= _loadFromStorage().whenComplete(() {
      _inFlightRead = null;
    });
  }

  Future<DeviceSession?> _loadFromStorage() async {
    final startEpoch = _mutationEpoch;
    try {
      var rawToken = await _storage.read(key: tokenKey);
      var rawSessionId = await _storage.read(key: sessionIdKey);
      if (_mutationEpoch != startEpoch) return _cached;

      if ((rawToken?.trim() ?? '').isEmpty && _legacyStorage != null) {
        final legacyToken = await _readLegacy(tokenKey);
        if ((legacyToken?.trim() ?? '').isNotEmpty) {
          rawToken = legacyToken;
          rawSessionId = await _readLegacy(sessionIdKey);
          if (_mutationEpoch != startEpoch) return _cached;
          await _migrateLegacy(rawToken!, rawSessionId ?? '');
        }
      }
      if (_mutationEpoch != startEpoch) return _cached;

      final token = rawToken?.trim() ?? '';
      final sessionId = rawSessionId?.trim() ?? '';
      _cache = token.isEmpty
          ? null
          : DeviceSession(token: token, sessionId: sessionId);
      _loaded = true;
      return _cached;
    } on MissingPluginException {
      if (_mutationEpoch == startEpoch) _loaded = true;
      return _cached;
    } on FlutterError {
      // Bare Dart unit tests that do not initialize ServicesBinding or
      // FlutterSecureStorage.setMockInitialValues fall back to in-memory state.
      if (_mutationEpoch == startEpoch) _loaded = true;
      return _cached;
    } on UnsupportedError {
      if (_mutationEpoch == startEpoch) _loaded = true;
      return _cached;
    } catch (_) {
      // Any other failure (PlatformException from a locked iOS keychain,
      // Android Keystore errors, ...) must never propagate: the Dio request
      // interceptor awaits this, and a throw there would hang every backend
      // request. Treat the session as absent for now and retry on the next
      // read (not marked loaded). Never log the cause, it may echo secrets.
      return _cached;
    }
  }

  Future<String?> _readLegacy(String key) async {
    try {
      return await _legacyStorage!.read(key: key);
    } catch (_) {
      return null;
    }
  }

  /// Re-writes a token found under the default (`unlocked`) accessibility with
  /// the current options. Delete ignores accessibility, so it clears the old
  /// item first (an add would otherwise fail as a duplicate). Best effort.
  Future<void> _migrateLegacy(String token, String sessionId) async {
    try {
      await _storage.delete(key: tokenKey);
      await _storage.delete(key: sessionIdKey);
      await _storage.write(key: tokenKey, value: token.trim());
      await _storage.write(key: sessionIdKey, value: sessionId.trim());
    } catch (_) {
      // Keep the in-memory session; migration is retried on a later cold start
      // only if the item is still missing under the new accessibility.
    }
  }

  /// Stores `{token, sessionId}` in memory and secure storage.
  Future<void> write({required String token, required String sessionId}) async {
    final cleanToken = token.trim();
    final cleanSessionId = sessionId.trim();
    _mutationEpoch++;
    _cache = cleanToken.isEmpty
        ? null
        : DeviceSession(token: cleanToken, sessionId: cleanSessionId);
    _loaded = true;

    if (cleanToken.isEmpty) {
      await _deleteFromStorage();
      return;
    }

    try {
      // Clear any item stored under another accessibility first: add would
      // fail as a duplicate and silently keep the old one.
      if (_legacyStorage != null) {
        await _deleteFromStorage();
      }
      await _storage.write(key: tokenKey, value: cleanToken);
      await _storage.write(key: sessionIdKey, value: cleanSessionId);
    } catch (_) {
      // Keep the in-memory session (unconfigured test harnesses, locked
      // keychain, Keystore errors); never throw into the login flow.
    }
  }

  /// Removes `{token, sessionId}` from memory and secure storage.
  Future<void> delete() async {
    _mutationEpoch++;
    _cache = null;
    _loaded = true;
    await _deleteFromStorage();
  }

  Future<void> _deleteFromStorage() async {
    try {
      await _storage.delete(key: tokenKey);
      await _storage.delete(key: sessionIdKey);
    } catch (_) {
      // Ignore unconfigured harnesses and unreadable keychains.
    }
  }
}

final deviceSessionStoreProvider = Provider<DeviceSessionStore>((ref) {
  return DeviceSessionStore();
});
