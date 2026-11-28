import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/models/api_error.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/util/account_routes.dart';

/// Fallback legal document version used when `/api/v1/legal/{doc}` cannot be
/// fetched ahead of recording consent (server 409 version_mismatch retry will
/// still reconcile if needed).
const String kFallbackLegalVersion = '0.1-draft';

String _legalDocumentKeyForConsent(String document) =>
    document == 'emergency_data' ? 'privacy' : document;

bool isConsentVersionMismatchError(Object err) {
  if (err is DioException && err.response?.statusCode == 409) {
    final envelope = ApiErrorEnvelope.fromDio(err);
    if (envelope != null && err.response?.data is Map) {
      return envelope.code == 'version_mismatch';
    }
    return true;
  }
  if (err is AccountApiException && err.statusCode == 409) {
    return err.message.contains('version_mismatch');
  }
  return false;
}

/// Resolves the current legal document version for [document] (mapping
/// `emergency_data` to `privacy`), falling back to [fallback] when provided or
/// rethrowing / throwing [AccountApiException] when [fallback] is null.
Future<String> resolveLegalVersion({
  required Future<LegalDocument> Function(String doc) fetchLegalDocument,
  required String document,
  String? fallback = kFallbackLegalVersion,
}) async {
  final legalDoc = _legalDocumentKeyForConsent(document);
  try {
    final loaded = await fetchLegalDocument(legalDoc);
    final version = loaded.version.trim();
    if (version.isNotEmpty) {
      return version;
    }
  } catch (_) {
    if (fallback == null) rethrow;
  }
  if (fallback != null) {
    return fallback;
  }
  throw AccountApiException('Empty $legalDoc document version');
}

/// Posts a consent record for [document]/[version]. On HTTP `409`
/// `{"error":"version_mismatch",...}`, re-fetches `/legal/{legalDoc}` and
/// retries once with the server's current version.
Future<ConsentRecord> recordConsentWithVersionRetry({
  required AccountApi api,
  required String document,
  required String version,
  void Function()? onBeforeRetry,
}) async {
  try {
    return await api.recordConsent(document: document, version: version);
  } catch (err) {
    if (!isConsentVersionMismatchError(err)) rethrow;
    onBeforeRetry?.call();
    final legalDoc = _legalDocumentKeyForConsent(document);
    String retryVersion = version;
    try {
      final refreshed = await api.getLegalDocument(legalDoc);
      final trimmed = refreshed.version.trim();
      if (trimmed.isNotEmpty) {
        retryVersion = trimmed;
      }
    } catch (_) {
      if (err is DioException) {
        final envelope = ApiErrorEnvelope.fromDio(err);
        final expectedFromDetails = envelope?.details?['expected_version'];
        final data = err.response?.data;
        final expectedRaw = expectedFromDetails is String
            ? expectedFromDetails
            : (data is Map ? data['expected_version'] : null);
        if (expectedRaw is String) {
          final expected = expectedRaw.trim();
          if (expected.isNotEmpty) {
            retryVersion = expected;
          }
        }
      }
    }
    return api.recordConsent(document: document, version: retryVersion);
  }
}

/// Resolves the current version and records consent for each document in
/// [documents] via a single shared path (with one automatic 409 version retry).
///
/// When [swallowErrors] is `true`, returns the list of documents that failed
/// to record (empty when all succeeded). When `false`, rethrows the first
/// error.
Future<List<String>> recordLegalConsents({
  required AccountApi api,
  required Iterable<String> documents,
  required Future<LegalDocument> Function(String doc) fetchLegalDocument,
  void Function(String legalDoc)? onInvalidateLegalDocument,
  Future<ConsentRecord> Function({
    required String document,
    required String version,
  })?
  recordOne,
  bool swallowErrors = false,
}) async {
  final failed = <String>[];
  for (final doc in documents) {
    final version = await resolveLegalVersion(
      fetchLegalDocument: fetchLegalDocument,
      document: doc,
    );
    try {
      if (recordOne != null) {
        await recordOne(document: doc, version: version);
      } else {
        await recordConsentWithVersionRetry(
          api: api,
          document: doc,
          version: version,
          onBeforeRetry: onInvalidateLegalDocument == null
              ? null
              : () =>
                    onInvalidateLegalDocument(_legalDocumentKeyForConsent(doc)),
        );
      }
    } catch (_) {
      if (!swallowErrors) rethrow;
      failed.add(doc);
    }
  }
  return failed;
}

/// Shared [AccountApi] backed by the app's configured Dio client (`apiProvider`).
final accountApiProvider = Provider<AccountApi>((ref) {
  return AccountApi(dio: ref.watch(apiProvider));
});

/// Fetches and updates the signed-in user's account profile (`/api/v1/account`).
final accountProfileProvider =
    AsyncNotifierProvider<AccountProfileNotifier, AccountProfile?>(
      AccountProfileNotifier.new,
    );

class AccountProfileNotifier extends AsyncNotifier<AccountProfile?> {
  @override
  Future<AccountProfile?> build() async {
    final userId = ref.watch(authProvider.select((a) => a.value?.id));
    if (userId == null) return null;
    try {
      return await ref.watch(accountApiProvider).getProfile();
    } on UnauthenticatedException {
      return null;
    }
  }

  Future<AccountProfile> updateProfile({
    String? displayName,
    String? phone,
    String? city,
    String? language,
    String? experienceLevel,
  }) async {
    final updated = await ref
        .read(accountApiProvider)
        .updateProfile(
          displayName: displayName,
          phone: phone,
          city: city,
          language: language,
          experienceLevel: experienceLevel,
        );
    state = AsyncData(updated);
    return updated;
  }
}

const String kLocalEmergencyContactGuestKey =
    'hiiko_emergency_contact_guest_v1';

String _localEmergencyContactKeyFor(String? userId) =>
    userId == null || userId.isEmpty
    ? kLocalEmergencyContactGuestKey
    : 'hiiko_emergency_contact_user_$userId';

/// Fetches and saves the user's emergency contact locally (for guests and
/// offline access) and syncs with `/api/v1/account/emergency` when signed in.
final emergencyContactProvider =
    AsyncNotifierProvider<EmergencyContactNotifier, EmergencyContact?>(
      EmergencyContactNotifier.new,
    );

class EmergencyContactNotifier extends AsyncNotifier<EmergencyContact?> {
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
    ),
  );

  Future<EmergencyContact?> _readLocal(String key) async {
    try {
      final raw = await _storage.read(key: key);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return EmergencyContact.fromJson(decoded);
    } on MissingPluginException {
      return null;
    } on FlutterError {
      return null;
    } on UnsupportedError {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeLocal(String key, EmergencyContact contact) async {
    try {
      await _storage.write(
        key: key,
        value: jsonEncode(contact.toJson()),
      );
    } on MissingPluginException {
      // Bare unit tests without storage bindings.
    } on FlutterError {
      // Bare unit tests without storage bindings.
    } on UnsupportedError {
      // Unsupported platform.
    } catch (_) {
      // Ignore storage write errors so remote save still succeeds.
    }
  }

  @override
  Future<EmergencyContact?> build() async {
    final userId = ref.watch(authProvider.select((a) => a.value?.id));
    final localKey = _localEmergencyContactKeyFor(userId);
    final local = await _readLocal(localKey);
    if (userId == null) return local;
    try {
      final remote = await ref.watch(accountApiProvider).getEmergencyContact();
      if (remote != null) {
        await _writeLocal(localKey, remote);
        return remote;
      }
      return local;
    } on UnauthenticatedException {
      return local;
    } catch (_) {
      return local;
    }
  }

  Future<EmergencyContact> save(
    EmergencyContact contact, {
    bool syncRemote = true,
  }) async {
    final userId = ref.read(authProvider).value?.id;
    final localKey = _localEmergencyContactKeyFor(userId);
    await _writeLocal(localKey, contact);
    if (syncRemote && userId != null) {
      final saved = await ref
          .read(accountApiProvider)
          .saveEmergencyContact(contact);
      await _writeLocal(localKey, saved);
      state = AsyncData(saved);
      return saved;
    }
    state = AsyncData(contact);
    return contact;
  }
}

const String kLocalEmergencyContactsListGuestKey =
    'hiiko_emergency_contacts_list_guest_v1';

String _localEmergencyContactsListKeyFor(String? userId) =>
    userId == null || userId.isEmpty
    ? kLocalEmergencyContactsListGuestKey
    : 'hiiko_emergency_contacts_list_user_$userId';

/// Stores the full list of emergency contacts locally.
/// The first contact in the list is always kept in sync with
/// [emergencyContactProvider] so SOS and existing callers continue to use it.
final emergencyContactsListProvider =
    AsyncNotifierProvider<
      EmergencyContactsListNotifier,
      List<EmergencyContact>
    >(EmergencyContactsListNotifier.new);

class EmergencyContactsListNotifier
    extends AsyncNotifier<List<EmergencyContact>> {
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
    ),
  );

  Future<List<EmergencyContact>> _readLocalList(String key) async {
    try {
      final raw = await _storage.read(key: key);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(EmergencyContact.fromJson)
          .toList();
    } on MissingPluginException {
      return const [];
    } on FlutterError {
      return const [];
    } on UnsupportedError {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeLocalList(
    String key,
    List<EmergencyContact> contacts,
  ) async {
    try {
      await _storage.write(
        key: key,
        value: jsonEncode(contacts.map((c) => c.toJson()).toList()),
      );
    } on MissingPluginException {
      // Bare unit tests without storage bindings.
    } on FlutterError {
      // Bare unit tests without storage bindings.
    } on UnsupportedError {
      // Unsupported platform.
    } catch (_) {
      // Ignore storage write errors.
    }
  }

  @override
  Future<List<EmergencyContact>> build() async {
    final userId = ref.watch(authProvider.select((a) => a.value?.id));
    final localKey = _localEmergencyContactsListKeyFor(userId);
    final list = await _readLocalList(localKey);
    if (list.isNotEmpty) return list;
    final primary = ref.watch(emergencyContactProvider).value;
    if (primary != null) return [primary];
    return const [];
  }

  Future<List<EmergencyContact>> saveList(
    List<EmergencyContact> contacts, {
    bool syncRemote = true,
  }) async {
    final userId = ref.read(authProvider).value?.id;
    final localKey = _localEmergencyContactsListKeyFor(userId);
    await _writeLocalList(localKey, contacts);
    if (contacts.isNotEmpty) {
      final savedPrimary = await ref
          .read(emergencyContactProvider.notifier)
          .save(contacts.first, syncRemote: syncRemote);
      final updated = [savedPrimary, ...contacts.skip(1)];
      await _writeLocalList(localKey, updated);
      state = AsyncData(updated);
      return updated;
    }
    state = AsyncData(contacts);
    return contacts;
  }
}

/// Fetches and records the signed-in user's consent records
/// (`/api/v1/account/consents`).
final consentsProvider =
    AsyncNotifierProvider<ConsentsNotifier, List<ConsentRecord>>(
      ConsentsNotifier.new,
    );

class ConsentsNotifier extends AsyncNotifier<List<ConsentRecord>> {
  @override
  Future<List<ConsentRecord>> build() async {
    final userId = ref.watch(authProvider.select((a) => a.value?.id));
    if (userId == null) return const [];
    try {
      return await ref.watch(accountApiProvider).getConsents();
    } on UnauthenticatedException {
      return const [];
    }
  }

  Future<ConsentRecord> recordConsent({
    required String document,
    required String version,
  }) async {
    final legalDoc = _legalDocumentKeyForConsent(document);
    final created = await recordConsentWithVersionRetry(
      api: ref.read(accountApiProvider),
      document: document,
      version: version,
      onBeforeRetry: () => ref.invalidate(legalDocumentProvider(legalDoc)),
    );
    final current = state.value ?? const <ConsentRecord>[];
    state = AsyncData([...current, created]);
    return created;
  }
}

/// Fetches a public legal document (`privacy` or `terms`) from `/api/v1/legal/{doc}`.
final legalDocumentProvider = FutureProvider.family<LegalDocument, String>((
  ref,
  doc,
) {
  return ref.watch(accountApiProvider).getLegalDocument(doc);
});

/// Holds legal document names requested via the `X-Consent-Required` response
/// header during login so [ConsentScreen] can prompt re-acceptance.
final pendingConsentsProvider =
    NotifierProvider<PendingConsentsNotifier, List<String>>(
      PendingConsentsNotifier.new,
    );

class PendingConsentsNotifier extends Notifier<List<String>> {
  @override
  List<String> build() => const [];

  void setPending(List<String> documents) {
    state = List.unmodifiable(documents);
  }

  void clear() {
    state = const [];
  }
}

/// Coordinates pushing [AccountRoutes.consent] at most once when a backend
/// write returns `403 consent_required` (P10), guarding against loops while
/// [ConsentScreen] is already on top or mid-push.
class ConsentNavigationController {
  GoRouter? _router;
  bool _pushInFlight = false;

  void attachRouter(GoRouter router) {
    _router = router;
  }

  String _currentTopPath(GoRouter router) {
    final config = router.routerDelegate.currentConfiguration;
    if (config.isNotEmpty) {
      final lastMatch = config.last;
      final matchList = lastMatch is ImperativeRouteMatch
          ? lastMatch.matches
          : config;
      return matchList.uri.path;
    }
    return router.state.uri.path;
  }

  void pushConsentIfNeeded() {
    final router = _router;
    if (router == null || _pushInFlight) return;
    final topPath = _currentTopPath(router);
    if (topPath == AccountRoutes.consent ||
        topPath.startsWith('${AccountRoutes.consent}/')) {
      return;
    }
    _pushInFlight = true;
    unawaited(
      router.push<Object?>(AccountRoutes.consent).whenComplete(() {
        _pushInFlight = false;
      }),
    );
  }
}

final consentNavigationControllerProvider =
    Provider<ConsentNavigationController>((ref) {
      return ConsentNavigationController();
    });

/// Lists and revokes the signed-in user's connected device sessions
/// (`/api/v1/account/devices`).
final connectedDevicesProvider =
    AsyncNotifierProvider<ConnectedDevicesNotifier, List<ConnectedDevice>>(
      ConnectedDevicesNotifier.new,
    );

class ConnectedDevicesNotifier extends AsyncNotifier<List<ConnectedDevice>> {
  @override
  Future<List<ConnectedDevice>> build() async {
    final userId = ref.watch(authProvider.select((a) => a.value?.id));
    if (userId == null) return const [];
    try {
      return await ref.watch(accountApiProvider).listDevices();
    } on UnauthenticatedException {
      return const [];
    }
  }

  Future<void> revokeDevice(String id) async {
    await ref.read(accountApiProvider).revokeDevice(id);
    final current = state.value ?? const <ConnectedDevice>[];
    state = AsyncData(
      current.where((d) => d.id != id).toList(growable: false),
    );
  }

  Future<void> revokeOthers() async {
    await ref.read(accountApiProvider).revokeOtherDevices();
    final current = state.value ?? const <ConnectedDevice>[];
    state = AsyncData(
      current.where((d) => d.current).toList(growable: false),
    );
  }
}
