import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/profile/profile_trails_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/store/local_trail_store.dart';

export 'package:hiiko/util/account_gate.dart'
    show AccountGateFn, accountGateProvider;

/// Key inside [LocalSettingsEntity.mapOverlaysJson] persisting the account id
/// for which the user tapped "Later" on the post-login guest upload prompt.
const String kGuestUploadDismissedForKey = 'guestUploadDismissedFor';

/// Reads [kGuestUploadDismissedForKey] from a raw `mapOverlaysJson` string.
String? readGuestUploadDismissedForJson(String raw) {
  final map = decodeMapOverlaysJson(raw);
  final value = map[kGuestUploadDismissedForKey];
  return value is String && value.isNotEmpty ? value : null;
}

/// Returns an updated `mapOverlaysJson` string with
/// [kGuestUploadDismissedForKey] set to [accountId] (or removed when null or
/// empty), preserving all other overlay keys.
String withGuestUploadDismissedForJson(String raw, String? accountId) {
  final map = decodeMapOverlaysJson(raw);
  if (accountId == null || accountId.isEmpty) {
    map.remove(kGuestUploadDismissedForKey);
  } else {
    map[kGuestUploadDismissedForKey] = accountId;
  }
  return jsonEncode(map);
}

/// Persistence seam for per-account dismissal of the guest-upload prompt.
abstract class GuestUploadDismissalStore {
  String? readDismissedAccountId();
  void writeDismissedAccountId(String? accountId);
}

/// Persists `guestUploadDismissedFor` inside [LocalSettingsEntity.mapOverlaysJson]
/// in ObjectBox.
class ObjectBoxGuestUploadDismissalStore implements GuestUploadDismissalStore {
  ObjectBoxGuestUploadDismissalStore(this._store);
  final Store _store;

  @override
  String? readDismissedAccountId() {
    final entity = _store.box<LocalSettingsEntity>().getAll().firstOrNull;
    if (entity == null) return null;
    return readGuestUploadDismissedForJson(entity.mapOverlaysJson);
  }

  @override
  void writeDismissedAccountId(String? accountId) {
    final box = _store.box<LocalSettingsEntity>();
    final entity = box.getAll().firstOrNull ?? LocalSettingsEntity();
    entity.mapOverlaysJson = withGuestUploadDismissedForJson(
      entity.mapOverlaysJson,
      accountId,
    );
    box.put(entity);
  }
}

/// In-memory [GuestUploadDismissalStore] fallback for isolated widget/unit
/// tests where [objectBoxProvider] is not overridden.
class InMemoryGuestUploadDismissalStore implements GuestUploadDismissalStore {
  InMemoryGuestUploadDismissalStore([this._accountId]);
  String? _accountId;

  @override
  String? readDismissedAccountId() => _accountId;

  @override
  void writeDismissedAccountId(String? accountId) {
    _accountId = (accountId == null || accountId.isEmpty) ? null : accountId;
  }
}

/// Plain Riverpod provider (no codegen) for [GuestUploadDismissalStore].
/// Falls back to [InMemoryGuestUploadDismissalStore] when [objectBoxProvider]
/// is not overridden (e.g. isolated widget tests).
final guestUploadDismissalStoreProvider = Provider<GuestUploadDismissalStore>((
  ref,
) {
  try {
    final store = ref.watch(objectBoxProvider);
    return ObjectBoxGuestUploadDismissalStore(store);
  } catch (_) {
    return InMemoryGuestUploadDismissalStore();
  }
});

/// Data and reassignment repository for trails captured locally while signed
/// out (`TrailEntity.owner == null`).
///
/// Extracted as an interface so [GuestUploadService] can be unit-tested with
/// an in-memory fake repository without opening an ObjectBox [Store] or making
/// real network requests.
abstract class GuestTrailRepository {
  /// Returns unsynced local trails captured while signed out, ordered oldest
  /// first. When [forAccountId] is provided, narrows to rows eligible for that
  /// account (`releasedFromAccountId == null || == forAccountId`).
  Future<List<Trail>> findUnsyncedGuestTrails({String? forAccountId});

  /// Reassigns unsynced guest local trails (or only [localId] when provided)
  /// to [accountId] (keeping draft rows as drafts and marking non-draft rows
  /// `pending`, leaving photo paths unchanged and deleting nothing) and
  /// returns the reassigned `localId`s.
  Future<List<String>> reassignAllToAccount({
    required String accountId,
    required String authorActorId,
  });

  /// Reassigns a single unsynced guest local trail identified by [localId] to
  /// [accountId]. Returns `true` when the row was reassigned.
  Future<bool> reassignSingleToAccount({
    required String localId,
    required String accountId,
    required String authorActorId,
  });

  /// Triggers the standard upload queue (`trailSyncProvider.notifier.drainIfOnline()`).
  Future<void> triggerSyncDrain();
}

/// Summary of a guest-trail reassignment / prompt run.
class GuestUploadResult {
  const GuestUploadResult({
    required this.totalFound,
    required this.uploadedCount,
    this.failedCount = 0,
    required this.prompted,
    required this.accepted,
  });

  final int totalFound;
  final int uploadedCount;
  final int failedCount;
  final bool prompted;
  final bool accepted;

  static const empty = GuestUploadResult(
    totalFound: 0,
    uploadedCount: 0,
    prompted: false,
    accepted: false,
  );
}

/// Concrete [GuestTrailRepository] backed by ObjectBox (`local_trail_store`)
/// and the standard [TrailSync] upload queue.
class ObjectBoxGuestTrailRepository implements GuestTrailRepository {
  ObjectBoxGuestTrailRepository({required Store store, required Ref ref})
    : _store = store,
      _ref = ref;

  final Store _store;
  final Ref _ref;

  @override
  Future<List<Trail>> findUnsyncedGuestTrails({String? forAccountId}) async {
    return readGuestLocalTrails(
      _store,
      includeGpx: false,
      oldestFirst: true,
      forAccountId: forAccountId,
    );
  }

  void _invalidateReassigned(List<String> localIds) {
    for (final localId in localIds) {
      _ref.invalidate(localTrailProvider(localId));
    }
    if (localIds.isNotEmpty) {
      _ref.invalidate(guestLocalTrailsProvider);
    }
  }

  @override
  Future<List<String>> reassignAllToAccount({
    required String accountId,
    required String authorActorId,
  }) async {
    final reassigned = reassignGuestTrailsToAccount(
      _store,
      accountId: accountId,
      authorActorId: authorActorId,
    );
    _invalidateReassigned(reassigned);
    return reassigned;
  }

  @override
  Future<bool> reassignSingleToAccount({
    required String localId,
    required String accountId,
    required String authorActorId,
  }) async {
    final reassigned = reassignGuestTrailsToAccount(
      _store,
      localId: localId,
      accountId: accountId,
      authorActorId: authorActorId,
    );
    _invalidateReassigned(reassigned);
    return reassigned.isNotEmpty;
  }

  @override
  Future<void> triggerSyncDrain() async {
    await _ref.read(trailSyncProvider.notifier).drainIfOnline();
  }
}

/// Coordinates finding and reassigning locally saved guest hikes once a user
/// signs in or creates an account, then handing them off to
/// `trailSyncProvider`'s standard upload queue.
class GuestUploadService {
  GuestUploadService(this._repository);

  final GuestTrailRepository _repository;

  /// Returns unsynced local guest trails currently waiting on this device.
  Future<List<Trail>> findGuestTrails({String? forAccountId}) =>
      _repository.findUnsyncedGuestTrails(forAccountId: forAccountId);

  /// Reassigns every unsynced guest trail to [accountId] in the `pending`
  /// state (leaving photo paths unchanged and deleting nothing) and triggers
  /// `trailSyncProvider`'s upload queue.
  Future<GuestUploadResult> uploadAll({
    required String accountId,
    required String authorActorId,
  }) async {
    final reassigned = await _repository.reassignAllToAccount(
      accountId: accountId,
      authorActorId: authorActorId,
    );
    if (reassigned.isEmpty) return GuestUploadResult.empty;

    await _repository.triggerSyncDrain();

    return GuestUploadResult(
      totalFound: reassigned.length,
      uploadedCount: reassigned.length,
      prompted: false,
      accepted: true,
    );
  }

  /// Reassigns a single guest trail identified by [localId] to [accountId] in
  /// the `pending` state and triggers `trailSyncProvider`'s upload queue.
  Future<bool> uploadSingle({
    required String localId,
    required String accountId,
    required String authorActorId,
  }) async {
    final reassigned = await _repository.reassignSingleToAccount(
      localId: localId,
      accountId: accountId,
      authorActorId: authorActorId,
    );
    if (!reassigned) return false;

    await _repository.triggerSyncDrain();
    return true;
  }

  /// Checks for local guest trails and, when at least one exists, asks the
  /// caller-provided [confirmUpload] callback whether to upload them now.
  ///
  /// When [confirmUpload] returns `false`, local guest trails are left
  /// untouched and the upload queue is not triggered.
  Future<GuestUploadResult> promptAndUpload({
    required Future<bool> Function(int count) confirmUpload,
    required String accountId,
    required String authorActorId,
  }) async {
    final trails = await findGuestTrails(forAccountId: accountId);
    if (trails.isEmpty) return GuestUploadResult.empty;

    final accepted = await confirmUpload(trails.length);
    if (!accepted) {
      return GuestUploadResult(
        totalFound: trails.length,
        uploadedCount: 0,
        prompted: true,
        accepted: false,
      );
    }

    final result = await uploadAll(
      accountId: accountId,
      authorActorId: authorActorId,
    );
    return GuestUploadResult(
      totalFound: trails.length,
      uploadedCount: result.uploadedCount,
      prompted: true,
      accepted: true,
    );
  }
}

/// Plain Riverpod provider (no codegen) for [GuestUploadService].
final guestUploadServiceProvider = Provider<GuestUploadService>((ref) {
  final store = ref.watch(objectBoxProvider);
  return GuestUploadService(
    ObjectBoxGuestTrailRepository(store: store, ref: ref),
  );
});

bool _guestUploadPromptInFlight = false;
String? _guestUploadPromptHandledAccountId;

/// Clears the session prompt guard when the user signs out so a subsequent
/// sign-in can re-offer remaining guest trails.
void resetGuestUploadPromptState() {
  _guestUploadPromptInFlight = false;
  _guestUploadPromptHandledAccountId = null;
}

void _afterGuestUpload(
  WidgetRef ref,
  UserEntity user,
  GuestUploadDismissalStore dismissalStore,
) {
  if (dismissalStore.readDismissedAccountId() == user.id) {
    dismissalStore.writeDismissedAccountId(null);
  }
  ref.invalidate(guestLocalTrailsProvider);
  ref.invalidate(trailLibraryProvider);
  ref.invalidate(profileTrailsProvider('@${user.preferredUsername}'));
}

/// Reassigns all remaining guest trails on this device to the currently
/// signed-in account and triggers the upload queue, without showing a dialog.
///
/// Intended for explicit upload buttons (such as the signed-in library's
/// "Ture fără cont" section after the user previously tapped "Later").
Future<GuestUploadResult> uploadAllGuestTrailsForCurrentUser(
  WidgetRef ref,
) async {
  final user = ref.read(authProvider).value;
  if (user == null) return GuestUploadResult.empty;

  final service = ref.read(guestUploadServiceProvider);
  final result = await service.uploadAll(
    accountId: user.id,
    authorActorId: user.actorId,
  );
  if (result.uploadedCount > 0) {
    _afterGuestUpload(ref, user, ref.read(guestUploadDismissalStoreProvider));
  }
  return result;
}

/// After sign-in or registration, checks whether any locally recorded guest
/// trails exist on this device. If `count > 0`, displays a confirmation dialog
/// using `guest_upload_title` / `guest_upload_body(count)` /
/// `guest_upload_yes` / `guest_upload_later` and reassigns + queues them when
/// confirmed.
///
/// Re-entrancy, per-session account deduplication, and persisted per-account
/// dismissal (`guestUploadDismissedFor`) ensure the prompt is not repeated on
/// every launch after the user taps "Later".
Future<GuestUploadResult> promptAndUploadGuestTrails(
  BuildContext context,
  WidgetRef ref, {
  bool force = false,
}) async {
  final user = ref.read(authProvider).value;
  if (user == null) {
    resetGuestUploadPromptState();
    return GuestUploadResult.empty;
  }

  final dismissalStore = ref.read(guestUploadDismissalStoreProvider);
  if (!force &&
      (_guestUploadPromptInFlight ||
          _guestUploadPromptHandledAccountId == user.id ||
          dismissalStore.readDismissedAccountId() == user.id)) {
    return GuestUploadResult.empty;
  }

  _guestUploadPromptInFlight = true;
  try {
    var dialogShown = false;
    bool? dialogDecision;
    final service = ref.read(guestUploadServiceProvider);
    final result = await service.promptAndUpload(
      accountId: user.id,
      authorActorId: user.actorId,
      confirmUpload: (count) async {
        if (!context.mounted) return false;
        dialogShown = true;
        final l10n = AppLocalizations.of(context)!;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.guest_upload_title),
            content: Text(l10n.guest_upload_body(count)),
            actions: [
              TextButton(
                key: const ValueKey('guest-upload-later-btn'),
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.guest_upload_later),
              ),
              FilledButton(
                key: const ValueKey('guest-upload-yes-btn'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.guest_upload_yes),
              ),
            ],
          ),
        );
        dialogDecision = confirmed;
        return confirmed == true;
      },
    );

    // If trails existed but the dialog could not be shown (e.g. context
    // unmounted before the async lookup completed), do NOT mark this account
    // handled or persist a "Later" dismissal.
    if (result.totalFound > 0 && !dialogShown) {
      return GuestUploadResult(
        totalFound: result.totalFound,
        uploadedCount: 0,
        prompted: false,
        accepted: false,
      );
    }

    _guestUploadPromptHandledAccountId = user.id;

    // Persist "Later" dismissal only when the user actually answered "Later"
    // (`confirmed == false`), never when the dialog did not show or was
    // dismissed without choosing.
    if (dialogShown && dialogDecision == false) {
      dismissalStore.writeDismissedAccountId(user.id);
    } else if (result.uploadedCount > 0) {
      _afterGuestUpload(ref, user, dismissalStore);
    }

    return result;
  } finally {
    _guestUploadPromptInFlight = false;
  }
}
