import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' hide Auth;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/entities/waypoint_entity.dart';
import 'package:hiiko/models/api_error.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/cookie_jar_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/profile/profile_trails_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_save_provider.dart';
import 'package:hiiko/provider/waypoint/waypoint_provider.dart';
import 'package:hiiko/services/background_upload/background_upload_gateway.dart';
import 'package:hiiko/services/background_upload/background_upload_models.dart';
import 'package:hiiko/store/current_account.dart';
import 'package:hiiko/util/trail/form_data.dart';
import 'package:hiiko/util/local/id.dart';
import 'package:hiiko/store/local_photo_store.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/local/sync_backoff.dart';

part 'trail_sync_provider.g.dart';

/// What [TrailSync.deleteUnsynced] did, so the caller cannot confuse a
/// refusal with a completion.
enum UnsyncedDeleteResult {
  /// The local row (and, if it carried one, the server copy) were deleted.
  deleted,

  /// Refused: [localId] is currently mid-drain. Nothing was touched.
  blockedInFlight,

  /// Refused: the row already carries a server id, but the DELETE request
  /// never reached a server. A connection is needed before this trail can
  /// be deleted. Nothing was touched.
  needsConnection,

  /// Refused: either the signed-in account could not be resolved, the
  /// server id was rejected as an unsafe path segment, or the server
  /// DELETE failed for a reason other than "already gone" or "offline".
  /// Nothing was touched.
  failed,
}

/// Whether [error] represents an HTTP 401 Unauthorized response during an
/// upload drain. A 401 signals an invalid/expired session rather than a trail
/// upload error, so it must not increment `syncAttempts` or park the row as
/// failed.
bool isUnauthorizedDrainError(Object error) {
  if (error is WaypointPhotoUploadException) {
    return isUnauthorizedDrainError(error.cause);
  }
  if (error is BackgroundUploadFailureException) {
    return error.httpStatusCode == 401;
  }
  return error is DioException && error.response?.statusCode == 401;
}

/// Whether [error] represents an HTTP 403 `consent_required` response during
/// an upload drain (P10). Missing legal consent is an account precondition, not
/// a trail defect, so it must not consume a retry attempt and aborts the pass
/// cleanly like [isUnauthorizedDrainError].
bool isConsentRequiredDrainError(Object error) {
  if (error is WaypointPhotoUploadException) {
    return isConsentRequiredDrainError(error.cause);
  }
  if (error is BackgroundUploadFailureException) {
    return error.httpStatusCode == 403 && error.errorCode == 'consent_required';
  }
  return error is DioException &&
      error.response?.statusCode == 403 &&
      ApiErrorEnvelope.fromDio(error)?.code == 'consent_required';
}

/// Whether [error] from a drain attempt should consume one retry attempt from
/// [kMaxSyncAttempts] (P2 retry policy).
///
/// Connection errors, timeouts, 401, 403 `consent_required`, 408, 429 (and
/// request cancels) do NOT consume a retry attempt. 4xx client errors
/// (excluding 401, 403 `consent_required`, 408, 429), 5xx responses and local
/// non-network failures (missing photo file, bad JSON, type errors) DO, so a
/// row that can never succeed parks after [kMaxSyncAttempts] instead of
/// retrying forever.
bool shouldConsumeSyncAttempt(Object error) {
  if (error is WaypointPhotoUploadException) {
    return shouldConsumeSyncAttempt(error.cause);
  }
  if (error is BackgroundUploadFailureException) {
    if (error.isConnectionError || error.isCanceled) return false;
    final status = error.httpStatusCode;
    if (status != null) {
      if (status == 401 || status == 408 || status == 429) return false;
      if (status == 502 || status == 503 || status == 504) return false;
      if (status == 403 && error.errorCode == 'consent_required') return false;
      return status >= 400 && status < 600;
    }
    return true;
  }
  if (error is TimeoutException || error is SocketException) return false;
  if (error is DioException) {
    if (isConnectionFailure(error)) return false;
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return false;
      case DioExceptionType.badResponse:
        final status = error.response?.statusCode;
        if (status == null) return false;
        // 502/503/504 come from Caddy/Cloudflare while the server restarts
        // (deploys, outages): transient, like a connection failure.
        if (status == 401 || status == 408 || status == 429) return false;
        if (status == 502 || status == 503 || status == 504) return false;
        if (status == 403 &&
            ApiErrorEnvelope.fromDio(error)?.code == 'consent_required') {
          return false;
        }
        return status >= 400 && status < 600;
    }
  }
  // Anything else (FileSystemException, FormatException, TypeError, ...) is a
  // local fault no connection will fix.
  return true;
}

/// Best-effort check for whether the device currently has an active Wi-Fi
/// interface (`en0` on iOS/macOS, `wlan*`/`wifi*` on Android/Linux).
/// Injectable via [isOnWifiProvider] for unit tests.
Future<bool> detectWifiConnection() async {
  try {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      includeLinkLocal: false,
    );
    for (final iface in interfaces) {
      final name = iface.name.toLowerCase();
      if (name == 'en0' || name.startsWith('wlan') || name.startsWith('wifi')) {
        if (iface.addresses.isNotEmpty) return true;
      }
    }
  } catch (_) {
    // Best-effort: fall back to false if the platform disallows listing.
  }
  return false;
}

/// Injectable Wi-Fi detector used by [TrailSync] to give parked rows a fresh
/// retry attempt when connected to Wi-Fi.
final isOnWifiProvider = Provider<Future<bool> Function()>(
  (ref) => detectWifiConnection,
);

/// Wall clock for [TrailSync]'s drain pass; tests replace it.
final trailSyncClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// A Wi-Fi pass this long after the previous one counts as a new Wi-Fi
/// session (the device was most likely off Wi-Fi in between, which no pass
/// may have observed), so parked rows get a fresh Wi-Fi retry.
const Duration kWifiSessionGap = Duration(hours: 1);

/// The local ids of trails whose upload is currently draining, shared
/// across every trigger (app foreground, connectivity regained, cold
/// start, manual retry) exactly like `DownloadingTrailIds` shares download
/// state across its own entry points. `keepAlive` so an in-flight drain
/// survives whichever widget happens to rebuild or unmount mid-upload.
///
/// The KEY is the local id, not the server `id` -- a trail mid-drain may
/// still have no server id at all (pre-create) or one assigned moments ago
/// (post-create, pre-waypoints), so only the local id is stable across the
/// whole resume-from-step sequence.
@Riverpod(keepAlive: true)
class TrailSync extends _$TrailSync {
  /// Whole-drain re-entrancy guard, separate from the per-trail [state] set.
  /// Both the app-foreground and connectivity-regained triggers
  /// (`main.dart`) can fire within milliseconds of each other on a flaky
  /// reconnect; without this a second call to [drainIfOnline] would start a
  /// second pass over the same candidate list while the first is still
  /// mid-flight.
  bool _draining = false;

  /// Set when [drainIfOnline] is called while a pass is already running, so
  /// the running pass loops once more instead of dropping the request.
  ///
  /// Without it, [retry] reset a row's backoff and then did nothing visible:
  /// `_draining` is a WHOLE-drain guard, not a per-trail one, so tapping
  /// "Upload failed · Tap to retry" while any OTHER trail was uploading
  /// returned immediately, and the reset row sat there until the next
  /// foreground or connectivity trigger happened to fire.
  bool _rerunRequested = false;

  /// Set when a drain step hits HTTP 401 Unauthorized so the current pass
  /// stops immediately without attempting remaining trails or counting retries.
  bool _abortedPassOnUnauthorized = false;

  /// Local ids of parked (`failed`) rows already given a Wi-Fi retry during
  /// the current Wi-Fi session, cleared when Wi-Fi disconnects or on manual
  /// retry so staying on Wi-Fi does not tight-loop parked 4xx rows.
  final Set<String> _parkedRetriedOnWifi = {};

  /// When the previous drain pass that saw Wi-Fi ran; null once a pass saw
  /// no Wi-Fi. A long gap since it ([kWifiSessionGap]) starts a new session
  /// even when no pass observed the Wi-Fi -> mobile -> Wi-Fi switch.
  DateTime? _lastWifiPassAt;

  /// Memoizes the server id a completed upload retired a local row into,
  /// keyed on `localId`, so a still-mounted create/edit or detail screen for
  /// that trail can still reach it after [retireUploadedLocalTrail] removes
  /// the row -- there are no ObjectBox `Query.watch()` streams
  /// anywhere in this app, so this memo is the only surviving handle.
  ///
  /// Each entry stores the owning `accountId` alongside the server id.
  /// `trailSyncProvider` is deliberately excluded from
  /// `accountScopedProviders` (`account_scope_invalidation.dart`) so an
  /// in-flight drain survives an account switch -- which also means this
  /// memo survives one, and without the account guard [serverIdForRetired]
  /// would let account B resolve account A's server id and post an edit to
  /// A's trail.
  ///
  /// Bounded to 64 entries, oldest evicted first (Dart `Map` preserves
  /// insertion order) -- a long session that uploads many trails must not
  /// grow this without bound on a `keepAlive` notifier.
  final Map<String, ({String accountId, String serverId})> _retiredServerIds =
      {};

  /// Records that [localId]'s upload retired into [serverId], owned by
  /// [accountId]. Evicts the oldest entry once the memo exceeds 64 rows.
  void _rememberRetiredServerId(
    String localId,
    String serverId,
    String accountId,
  ) {
    _retiredServerIds[localId] = (accountId: accountId, serverId: serverId);
    while (_retiredServerIds.length > 64) {
      _retiredServerIds.remove(_retiredServerIds.keys.first);
    }
  }

  /// The server id [localId]'s row was retired into, or null when there is
  /// no such entry, no account is currently signed in, or the signed-in
  /// account does not match the one that captured it.
  ///
  /// Re-reads `currentAccountId(objectBoxProvider)` fresh at the point of
  /// use rather than a cached field -- a stale cached id here is
  /// exactly the cross-account leak the account check exists to prevent. A
  /// mismatch is refused and logged rather than silently returning null
  /// indistinguishably from "nothing memoized".
  String? serverIdForRetired(String localId) {
    final store = ref.read(objectBoxProvider);
    final accountId = currentAccountId(store);
    if (accountId == null) return null;

    final entry = _retiredServerIds[localId];
    if (entry == null) return null;
    if (entry.accountId != accountId) {
      debugPrint(
        'trail_sync_provider: serverIdForRetired("$localId") refused -- '
        'memoized for a different account',
      );
      return null;
    }
    return entry.serverId;
  }

  /// One-shot initialization / reattach future for the OS background photo
  /// upload gateway so completion events from a previous app session reconcile
  /// before the first drain pass runs.
  Future<void>? _bgUploaderInitFuture;

  /// Whether this notifier registered a callback on the current gateway.
  bool _bgUploaderCallbackRegistered = false;

  /// Serializes asynchronous background upload completion/failure handlers so
  /// concurrent photo completions cannot race on ObjectBox writes or trail
  /// retirement.
  Future<void> _bgStatusQueue = Future<void>.value();

  /// OS task ids enqueued (or re-attached after a relaunch) per local trail that
  /// have not yet been processed by [_processBackgroundStatusUpdate]. The
  /// in-flight lock for a trail is held until this set is empty, so photos that
  /// finished natively but are still queued for processing keep protecting the
  /// trail from an app-resume drain re-enqueueing them.
  final Map<String, Set<String>> _bgPendingTaskIds = {};

  /// Task ids already delivered through the status callback while the init pass
  /// (`start()` + record reconciliation) is running; `null` outside init. Stops
  /// the same completion being processed again when it also shows up in
  /// `allRecords()`.
  Set<String>? _bgInitSeenTaskIds;

  /// Local trails whose background upload was rejected with 401 (expired
  /// short-lived session): they use the foreground Dio path from then on.
  final Set<String> _bgForegroundOnlyLocalIds = {};

  /// Awaits any in-flight background upload status handlers. Exposed for unit
  /// tests that emit synthetic `TaskStatusUpdate`s.
  @visibleForTesting
  Future<void> flushBackgroundUploadEventsForTest() => _bgStatusQueue;

  @override
  Set<String> build() {
    final gateway = ref.read(backgroundUploadGatewayProvider);
    ref.onDispose(() {
      if (_bgUploaderCallbackRegistered && gateway != null) {
        gateway.unregisterStatusCallback();
        _bgUploaderCallbackRegistered = false;
      }
    });
    if (gateway != null) {
      unawaited(
        _ensureBackgroundUploaderReady().catchError((Object e, StackTrace st) {
          debugPrint(
            'trail_sync_provider: background uploader init failed: $e\n$st',
          );
        }),
      );
    }
    return {};
  }

  Future<void> _ensureBackgroundUploaderReady() {
    final gateway = ref.read(backgroundUploadGatewayProvider);
    if (gateway == null) return Future<void>.value();
    return _bgUploaderInitFuture ??= _initBackgroundUploader(gateway).catchError(
      (Object e, StackTrace st) {
        _bgUploaderInitFuture = null;
        Error.throwWithStackTrace(e, st);
      },
    );
  }

  Future<void> _initBackgroundUploader(BackgroundUploadGateway gateway) async {
    if (!ref.mounted) return;
    if (!_bgUploaderCallbackRegistered) {
      gateway.registerStatusCallback(_onBackgroundUploadStatusUpdate);
      _bgUploaderCallbackRegistered = true;
    }

    // Register callbacks BEFORE `start()` per `background_downloader` docs so
    // background completions persisted while the app was suspended/killed are
    // delivered immediately.
    _bgInitSeenTaskIds = <String>{};
    try {
      await gateway.start();
      await _bgStatusQueue;
      if (!ref.mounted) return;
      await _reconcileBackgroundRecords(gateway);
    } finally {
      _bgInitSeenTaskIds = null;
    }
    if (!ref.mounted) return;
    await _hydrateActiveBackgroundTasks(gateway);
  }

  Future<void> _reconcileBackgroundRecords(
    BackgroundUploadGateway gateway,
  ) async {

    // Reconcile any final-state records still sitting in the plugin database
    // (for instance, if the OS recorded completion before our listener attached).
    final records = await gateway.allRecords();
    for (final record in records) {
      if (!record.status.isFinalState) continue;
      final update = TaskStatusUpdate(
        record.task,
        record.status,
        record.exception,
      );
      // Already delivered through the callback during `start()`.
      if (_bgInitSeenTaskIds?.contains(record.task.taskId) ?? false) continue;
      await _enqueueBackgroundStatusUpdate(update);
    }
  }

  Future<void> _hydrateActiveBackgroundTasks(
    BackgroundUploadGateway gateway,
  ) async {
    // Hydrate in-flight `state` with any local trails that still have active OS
    // upload tasks running from before a relaunch.
    final active = await gateway.activeTasks();
    if (!ref.mounted || active.isEmpty) return;
    final store = ref.read(objectBoxProvider);
    final hydrated = <String>{};
    for (final task in active) {
      final meta = TrailPhotoUploadMetadata.tryParse(task.metaData);
      if (meta == null) continue;
      final entity = _findTrailByLocalId(store, meta.localId);
      if (entity != null && entity.localPhotos.isNotEmpty) {
        hydrated.add(meta.localId);
        (_bgPendingTaskIds[meta.localId] ??= <String>{}).add(task.taskId);
      }
    }
    if (hydrated.isNotEmpty && ref.mounted) {
      state = {...state, ...hydrated};
    }
  }

  void _onBackgroundUploadStatusUpdate(TaskStatusUpdate update) {
    if (!update.status.isFinalState) return;
    _bgInitSeenTaskIds?.add(update.task.taskId);
    unawaited(_enqueueBackgroundStatusUpdate(update));
  }

  Future<void> _enqueueBackgroundStatusUpdate(TaskStatusUpdate update) {
    final next = _bgStatusQueue.then(
      (_) => _processBackgroundStatusUpdate(update),
    );
    _bgStatusQueue = next.catchError((Object e, StackTrace st) {
      debugPrint(
        'trail_sync_provider: background upload status handler failed: $e\n$st',
      );
    });
    return next;
  }

  TrailEntity? _findTrailByLocalId(Store store, String localId) {
    final query = store
        .box<TrailEntity>()
        .query(TrailEntity_.localId.equals(localId))
        .build();
    final entity = query.findFirst();
    query.close();
    return entity;
  }

  Future<void> _processBackgroundStatusUpdate(TaskStatusUpdate update) async {
    if (!ref.mounted) return;
    final gateway = ref.read(backgroundUploadGatewayProvider);
    final meta = TrailPhotoUploadMetadata.tryParse(update.task.metaData);

    // Always clean up the finished record in the plugin DB so future launches
    // do not re-process it.
    if (gateway != null) {
      try {
        await gateway.deleteRecordWithId(update.task.taskId);
      } catch (e) {
        debugPrint(
          'trail_sync_provider: failed to delete bg upload record '
          '"${update.task.taskId}": $e',
        );
      }
    }

    if (meta == null || !ref.mounted) return;
    final store = ref.read(objectBoxProvider);
    final pendingIds = _bgPendingTaskIds[meta.localId];
    pendingIds?.remove(update.task.taskId);

    final isHttpErrorOnComplete =
        update.status == TaskStatus.complete &&
        update.responseStatusCode != null &&
        update.responseStatusCode! >= 400;

    if (update.status == TaskStatus.complete && !isHttpErrorOnComplete) {
      final serverPhotos = parseServerPhotosFromResponseBody(
        update.responseBody,
      );
      markTrailPhotoUploaded(
        store,
        localId: meta.localId,
        uploadedLocalPath: meta.photoPath,
        serverPhotoFilenames: serverPhotos,
      );

      final updatedEntity = _findTrailByLocalId(store, meta.localId);
      if (updatedEntity == null) {
        if (ref.mounted) {
          state = {...state}..remove(meta.localId);
        }
        return;
      }

      final allWaypointsSynced = updatedEntity.waypoints.every(
        (w) => !isLocalId(w.id) && w.localPhotos.isEmpty,
      );
      final readyToRetire =
          !isLocalId(updatedEntity.id) &&
          updatedEntity.localPhotos.isEmpty &&
          allWaypointsSynced;

      if (readyToRetire) {
        await _finalizeUploadedTrail(
          store,
          localId: meta.localId,
          accountId: meta.accountId,
        );
        _bgPendingTaskIds.remove(meta.localId);
        _bgForegroundOnlyLocalIds.remove(meta.localId);
        if (ref.mounted) {
          state = {...state}..remove(meta.localId);
        }
        return;
      }

      if (ref.mounted) {
        ref.invalidate(localTrailProvider(meta.localId));
      }
      // Release the in-flight lock only once every enqueued task for this trail
      // has been processed (not merely finished natively) and no OS task is
      // still active, so an app-resume drain cannot re-enqueue photos whose
      // completion is still queued.
      final stillPending = pendingIds != null && pendingIds.isNotEmpty;
      final stillActive =
          stillPending ||
          await _hasActiveBackgroundTasksForLocalId(gateway, meta.localId);
      if (!stillActive && ref.mounted) {
        _bgPendingTaskIds.remove(meta.localId);
        state = {...state}..remove(meta.localId);
      }
      return;
    }

    // Failure / notFound / canceled path: follow the exact existing retry
    // policy (`isUnauthorizedDrainError`, `isConsentRequiredDrainError`,
    // `shouldConsumeSyncAttempt`, `kMaxSyncAttempts`).
    final failure = BackgroundUploadFailureException.fromStatusUpdate(update);
    await _cancelActiveBackgroundTasksForLocalId(gateway, meta.localId);
    _bgPendingTaskIds.remove(meta.localId);
    if (ref.mounted) {
      state = {...state}..remove(meta.localId);
    }

    final current = _findTrailByLocalId(store, meta.localId);
    if (current == null || current.syncState != TrailSyncState.uploading) {
      // Already handled by an earlier failure in the same batch (or already
      // retired/deleted): do not double-count attempts.
      return;
    }

    if (isUnauthorizedDrainError(failure)) {
      debugPrint(
        'trail_sync_provider: background upload 401 unauthorized for '
        '"${meta.localId}"; reverting to pending without consuming attempt',
      );
      // The short-lived session handed to the OS transfer engine is expired or
      // rejected: finish this trail through the normal foreground Dio path
      // (which refreshes credentials) instead of re-enqueueing the same
      // rejected request.
      _bgForegroundOnlyLocalIds.add(meta.localId);
      revertTrailUploadingToPending(store, meta.localId);
      if (!ref.mounted) return;
      ref.invalidate(localTrailProvider(meta.localId));
      if (failure.errorCode == 'session_revoked') {
        ref.read(sessionRevokedSignalProvider.notifier).notifyRevoked();
      }
      unawaited(
        ref
            .read(authProvider.notifier)
            .recheckSession()
            .catchError((Object e) => debugPrint('recheckSession: $e')),
      );
      return;
    }

    if (isConsentRequiredDrainError(failure)) {
      debugPrint(
        'trail_sync_provider: background upload 403 consent_required for '
        '"${meta.localId}"; reverting to pending without consuming attempt',
      );
      revertTrailUploadingToPending(store, meta.localId);
      if (!ref.mounted) return;
      ref.invalidate(localTrailProvider(meta.localId));
      if (failure.missingConsents.isNotEmpty) {
        ref
            .read(pendingConsentsProvider.notifier)
            .setPending(failure.missingConsents);
      }
      return;
    }

    final consumeAttempt = shouldConsumeSyncAttempt(failure);
    debugPrint(
      'trail_sync_provider: background photo upload failed for "${meta.localId}" '
      '(consumeAttempt: $consumeAttempt): $failure',
    );
    recordDrainFailure(
      store,
      localId: meta.localId,
      now: ref.read(trailSyncClockProvider)(),
      maxAttempts: kMaxSyncAttempts,
      backoff: syncBackoffDelay,
      consumeAttempt: consumeAttempt,
    );
    if (ref.mounted) {
      ref.invalidate(localTrailProvider(meta.localId));
    }
  }

  Future<bool> _hasActiveBackgroundTasksForLocalId(
    BackgroundUploadGateway? gateway,
    String localId,
  ) async {
    if (gateway == null) return false;
    final active = await gateway.activeTasks();
    for (final task in active) {
      final meta = TrailPhotoUploadMetadata.tryParse(task.metaData);
      if (meta?.localId == localId) return true;
    }
    return false;
  }

  Future<void> _cancelActiveBackgroundTasksForLocalId(
    BackgroundUploadGateway? gateway,
    String localId,
  ) async {
    if (gateway == null) return;
    final active = await gateway.activeTasks();
    final idsToCancel = <String>[];
    for (final task in active) {
      final meta = TrailPhotoUploadMetadata.tryParse(task.metaData);
      if (meta?.localId == localId) {
        idsToCancel.add(task.taskId);
      }
    }
    if (idsToCancel.isNotEmpty) {
      await gateway.cancelTasksWithIds(idsToCancel);
    }
  }

  /// The single entry point every trigger calls.
  ///
  /// When (and only when) there are due candidates, refreshes
  /// [onlineStatusProvider] and bails out when it reports offline --
  /// mandatory, not defensive: `OnlineStatus.build()` is optimistic
  /// (`true`), settles only from ordinary request/response traffic, and
  /// trusting it at a cold moment already shipped a bug once. With an empty
  /// queue no probe fires at all (this runs on every app resume).
  /// A call arriving while a pass is already running is REMEMBERED, not
  /// dropped: it sets [_rerunRequested] so the running pass loops once more
  /// and picks up whatever changed. Returning immediately was what made
  /// [retry] a silent no-op whenever any other trail happened to be
  /// uploading.
  Future<void> drainIfOnline() async {
    if (_draining) {
      _rerunRequested = true;
      return;
    }
    _draining = true;
    try {
      do {
        // Cleared BEFORE the pass, so a request arriving mid-pass is honoured
        // by the next iteration rather than being cleared away by this one.
        _rerunRequested = false;
        await _drainPass();
      } while (_rerunRequested);
    } finally {
      _draining = false;
      _rerunRequested = false;
    }
  }

  /// One sweep over the currently-due candidates. Always re-reads auth
  /// validity, online status and the account id, so a pass that runs because
  /// of a rerun request is as fresh as the first one.
  Future<void> _drainPass() async {
    _abortedPassOnUnauthorized = false;

    // Ensure background photo upload callbacks are attached and any completed
    // background tasks from a prior app session are reconciled BEFORE selecting
    // drain candidates.
    await _ensureBackgroundUploaderReady();
    if (!ref.mounted) return;

    // Wait for background validation of a cached session to finish before
    // firing authenticated uploads; otherwise a stale cookie would trigger
    // doomed 401s before Auth._validateInBackground expires the session.
    if (!ref.read(sessionValidatedProvider)) return;

    final authUser = await ref
        .read(authProvider.future)
        .catchError((_) => null);
    if (authUser == null || !ref.read(sessionValidatedProvider)) return;

    final store = ref.read(objectBoxProvider);
    // Read fresh every run, never a cached field -- a stale id here
    // is exactly the leak account-scoping exists to prevent.
    final accountId = currentAccountId(store);
    if (accountId == null || authUser.id != accountId) return;

    final now = ref.read(trailSyncClockProvider)();
    final onWifi = await ref.read(isOnWifiProvider)();
    if (!onWifi) {
      _parkedRetriedOnWifi.clear();
      _lastWifiPassAt = null;
    } else {
      final last = _lastWifiPassAt;
      if (last != null && now.difference(last) >= kWifiSessionGap) {
        _parkedRetriedOnWifi.clear();
      }
      _lastWifiPassAt = now;
    }

    final candidates = selectDrainCandidates(
      store,
      accountId: accountId,
      now: now,
      onWifi: onWifi,
    ).where((e) {
      if (e.syncState != TrailSyncState.failed) return true;
      final dailyDue =
          e.syncNextAttemptAt != null && !e.syncNextAttemptAt!.isAfter(now);
      if (dailyDue) return true;
      return !_parkedRetriedOnWifi.contains(e.localId);
    }).toList();

    // Candidates BEFORE the connectivity probe: this drain runs on every app
    // resume, and probing first meant a `/health` network round-trip per
    // foreground for an almost-always-empty queue. With nothing to upload
    // there is nothing to be online FOR — the dio interceptor keeps
    // onlineStatusProvider fresh from ordinary traffic anyway.
    if (candidates.isEmpty) return;

    final isOnline = await ref.read(onlineStatusProvider.notifier).refresh();
    if (!isOnline) return;

    // Sequential, one trail at a time, on purpose: a flaky connection
    // cannot fan out into N concurrent partially-applied uploads, and the
    // in-flight set stays trivially easy to reason about for the delete
    // gate below.
    for (final entity in candidates) {
      final wasParked = entity.syncState == TrailSyncState.failed;
      final localId = entity.localId;
      if (wasParked && onWifi && localId != null) {
        _parkedRetriedOnWifi.add(localId);
      }
      await _drainOne(store, entity, accountId);
      if (_abortedPassOnUnauthorized) break;
    }
  }

  /// Implements the resume-from-step for a single trail.
  ///
  /// Guards on the entity having a [TrailEntity.localId] (nothing to key
  /// the in-flight set or the photo directory on otherwise), adds it to the
  /// in-flight set, marks the row `uploading`, then replays whichever steps
  /// of `PUT /tag` -> `PUT /trail/form` -> `PUT /waypoint` have not
  /// completed yet.
  Future<void> _drainOne(
    Store store,
    TrailEntity entity,
    String accountId,
  ) async {
    final localId = entity.localId;
    if (localId == null) return;
    if (state.contains(localId)) return;

    // Resolved BEFORE the in-flight set is joined and before the try below,
    // so a missing row costs nothing. A vanished UserEntity is not a network
    // condition at all -- it means the account row went away underneath us (a
    // mid-logout race, `account_data_purge_util` running concurrently). Thrown
    // inside the try it landed in the generic failure handler and consumed one
    // of the four kMaxSyncAttempts; four such passes, which a lifecycle or
    // connectivity flurry can produce within seconds, parked a perfectly good
    // trail as `failed`, after which isDrainDue returns false forever and only
    // a manual tap on the chip revives it. sync_backoff.dart's own doc comment
    // argues the attempt count should escalate only on real upload failures.
    final userQuery = store
        .box<UserEntity>()
        .query(UserEntity_.id.equals(accountId))
        .build();
    final userEntity = userQuery.findFirst();
    userQuery.close();
    if (userEntity == null) {
      debugPrint(
        'trail_sync_provider: no UserEntity for "$accountId"; skipping drain '
        'of "$localId" without recording a failed attempt',
      );
      return;
    }
    final authorId = userEntity.actorId;

    // Resolved BEFORE the in-flight set is joined and before the try below,
    // same placement and reasoning as the missing-UserEntity bail above:
    // a waypoint whose id is still a local sentinel but has no
    // localKey to record the server's returned id against is an invariant
    // break, not a network condition -- `WaypointEntity.fromModel` always
    // mints a localKey for an empty-id waypoint, so no retry will ever fix
    // this row. Recording a failed attempt for it would let four fast
    // passes (a lifecycle or connectivity flurry produces these within
    // seconds, since syncBackoffDelay only starts at 30s after the FIRST
    // failure) park an otherwise-healthy trail as `failed`, after which
    // isDrainDue never picks it up again.
    if (hasKeylessPendingWaypoint(
      entity.waypoints.map((w) => (id: w.id, localKey: w.localKey)).toList(),
    )) {
      debugPrint(
        'trail_sync_provider: "$localId" has a keyless pending waypoint '
        '(invariant break); skipping drain without recording a failed '
        'attempt',
      );
      return;
    }

    state = {...state, localId};
    var keepInFlightForBackgroundPhotos = false;

    try {
      markTrailUploading(store, localId);
      final ensuredEntity = ensurePendingServerIds(store, localId);
      if (ensuredEntity == null) return;
      entity = ensuredEntity;

      // Step 1: tag reuse/create applies whether or not the trail
      // itself still needs to be created.
      final trailModel = entity.toModel();
      final resolvedTags = await ref
          .read(trailSaveProvider.notifier)
          .resolveTags(trailModel.expand?.tags ?? const []);

      var serverTrailId = entity.id;
      final wasLocalTrail = isLocalId(entity.id);
      var trailAlreadyExistedOnServer = !wasLocalTrail;

      // Step 2: create the trail itself (with client-minted pendingServerId and
      // NO photos per P1/D2), only when it has not already been created.
      if (wasLocalTrail) {
        final trailToSend = trailModel.copyWith(
          author: authorId,
          tags: resolvedTags.map((t) => t.id!).toList(),
        );
        final createdResult = await _createTrailRecordIdempotent(
          store,
          localId: localId,
          trailToSend: trailToSend,
          initialPendingId: entity.pendingServerId!,
        );
        serverTrailId = createdResult.serverId;
        if (createdResult.alreadyExisted) {
          trailAlreadyExistedOnServer = true;
        }
      }

      // Step 3: each waypoint that still needs creating or still has local
      // photos left to upload (one photo per request per D2).
      for (final waypointEntity in entity.waypoints) {
        final wasLocalWaypoint = isLocalId(waypointEntity.id);
        if (!wasLocalWaypoint && waypointEntity.localPhotos.isEmpty) continue;

        final waypointLocalKey = waypointEntity.localKey ?? waypointEntity.id;
        final waypointModel = waypointEntity.toModel();

        if (wasLocalWaypoint) {
          final Waypoint createdWaypoint;
          try {
            createdWaypoint = await ref
                .read(waypointSaveProvider.notifier)
                .create(
                  waypointModel,
                  authorId: authorId,
                  trailId: serverTrailId,
                  clientId: waypointEntity.pendingServerId,
                  onIdTakenRemint: () => remintWaypointPendingServerId(
                    store,
                    localId: localId,
                    waypointLocalKey: waypointLocalKey,
                  ),
                  onRecordCreated: (created, {required alreadyExisted}) {
                    writeServerWaypointId(
                      store,
                      localId: localId,
                      waypointLocalKey: waypointLocalKey,
                      serverWaypointId: created.id,
                      serverPhotoFilenames: created.photos,
                    );
                  },
                  fetchExistingServerPhotos: (serverWpId) =>
                      _fetchKnownServerPhotosBestEffort(
                        '/waypoint/${recordIdDirSegment(serverWpId)}',
                        seed: waypointEntity.photos,
                      ),
                  onPhotoUploaded: (uploadedPath, updated) {
                    markWaypointPhotoUploaded(
                      store,
                      localId: localId,
                      waypointLocalKey: waypointLocalKey,
                      uploadedLocalPath: uploadedPath,
                      serverPhotoFilenames: updated.photos,
                    );
                  },
                );
          } on WaypointPhotoUploadException catch (e) {
            writeServerWaypointId(
              store,
              localId: localId,
              waypointLocalKey: waypointLocalKey,
              serverWaypointId: e.created.id,
              serverPhotoFilenames: e.created.photos,
            );
            rethrow;
          }

          writeServerWaypointId(
            store,
            localId: localId,
            waypointLocalKey: waypointLocalKey,
            serverWaypointId: createdWaypoint.id,
            serverPhotoFilenames: createdWaypoint.photos,
          );
        } else {
          final knownWpPhotos = await _fetchKnownServerPhotosBestEffort(
            '/waypoint/${recordIdDirSegment(waypointEntity.id)}',
            seed: waypointEntity.photos,
          );
          await ref
              .read(waypointSaveProvider.notifier)
              .uploadWaypointPhotos(
                waypointModel,
                newPhotos: List<String>.from(waypointEntity.localPhotos),
                knownServerPhotos: knownWpPhotos,
                onPhotoUploaded: (uploadedPath, updated) {
                  markWaypointPhotoUploaded(
                    store,
                    localId: localId,
                    waypointLocalKey: waypointLocalKey,
                    uploadedLocalPath: uploadedPath,
                    serverPhotoFilenames: updated.photos,
                  );
                },
              );
        }
      }

      // Step 4: upload remaining local trail photos one photo per request
      // (`POST /trail/$serverTrailId/file` with `photos+`), updating local vs
      // server photos in one ObjectBox transaction after each photo (D2).
      // When the OS background upload gateway is available alongside a device
      // bearer token (P4/D3), enqueue photos into the OS background queue so
      // uploads continue after backgrounding or app termination; otherwise fall
      // back to in-process Dio uploads.
      if (entity.localPhotos.isNotEmpty) {
        final gateway = ref.read(backgroundUploadGatewayProvider);
        // Background transfers carry the short-lived session, never the
        // long-lived device token; without one (or after a 401) use Dio.
        final authHeaders =
            gateway != null && !_bgForegroundOnlyLocalIds.contains(localId)
            ? await _backgroundAuthHeaders()
            : null;
        if (gateway != null && authHeaders != null) {
          final enqueuedAny = await _enqueueTrailPhotosInBackground(
            store,
            gateway: gateway,
            localId: localId,
            serverTrailId: serverTrailId,
            accountId: accountId,
            localPhotos: List<String>.from(entity.localPhotos),
            initialServerPhotos: List<String>.from(entity.photos),
            fetchServerPhotosFirst: trailAlreadyExistedOnServer,
            authHeaders: authHeaders,
          );
          if (enqueuedAny) {
            keepInFlightForBackgroundPhotos = true;
            return;
          }
        } else {
          await _uploadTrailPhotosOneByOne(
            store,
            localId: localId,
            serverTrailId: serverTrailId,
            localPhotos: List<String>.from(entity.localPhotos),
            initialServerPhotos: List<String>.from(entity.photos),
            fetchServerPhotosFirst: trailAlreadyExistedOnServer,
          );
        }
      }

      // Step 5: full success. The capture row has done its job and is
      // retired here: an uploaded trail is reachable through the SERVER
      // entry, not through a
      // retained device row; the hiker downloads it like any other trail
      // to have it offline again.
      final retirement = retireUploadedLocalTrail(store, localId);
      _parkedRetriedOnWifi.remove(localId);
      final retiredServerId = retirement.serverId;
      if (retiredServerId != null) {
        _rememberRetiredServerId(localId, retiredServerId, accountId);
      }
      if (retirement.rowRemoved && retiredServerId != null) {
        await _deleteLibraryDirBestEffort(retiredServerId);
      }
      ref.invalidate(localTrailProvider(localId));
      await _deletePhotoDirBestEffort(accountId, localId);

      ref.invalidate(trailLibraryProvider);
      ref.invalidate(profileTrailsProvider('@${userEntity.preferredUsername}'));
    } catch (e, st) {
      // HTTP 401 means the auth session is invalid/expired, not that the trail
      // upload failed: leave the row pending with its attempt count unchanged
      // and abort the rest of this drain pass cleanly.
      if (isUnauthorizedDrainError(e)) {
        debugPrint(
          'trail_sync_provider: 401 unauthorized while draining "$localId"; '
          'aborting drain pass without recording a failed attempt',
        );
        _abortedPassOnUnauthorized = true;
        revertTrailUploadingToPending(store, localId);
        ref.invalidate(localTrailProvider(localId));
        unawaited(
          ref
              .read(authProvider.notifier)
              .recheckSession()
              .catchError((Object e) => debugPrint('recheckSession: $e')),
        );
        return;
      }

      // HTTP 403 `consent_required` (P10) aborts the pass cleanly without
      // consuming an attempt, leaving the row pending until consents are accepted.
      if (isConsentRequiredDrainError(e)) {
        debugPrint(
          'trail_sync_provider: 403 consent_required while draining "$localId"; '
          'aborting drain pass without recording a failed attempt',
        );
        _abortedPassOnUnauthorized = true;
        revertTrailUploadingToPending(store, localId);
        ref.invalidate(localTrailProvider(localId));
        return;
      }

      // Classify the failure per P2 retry policy. Connection errors, timeouts,
      // 502/503/504, 401, 403 consent_required, 408 and 429 do NOT consume a
      // retry attempt; a 500 and other 4xx errors do.
      final consumeAttempt = shouldConsumeSyncAttempt(e);
      debugPrint(
        'trail_sync_provider: drain failed for "$localId" '
        '(consumeAttempt: $consumeAttempt): $e\n$st',
      );
      recordDrainFailure(
        store,
        localId: localId,
        now: ref.read(trailSyncClockProvider)(),
        maxAttempts: kMaxSyncAttempts,
        backoff: syncBackoffDelay,
        consumeAttempt: consumeAttempt,
      );
      ref.invalidate(localTrailProvider(localId));
    } finally {
      if (!keepInFlightForBackgroundPhotos && ref.mounted) {
        state = {...state}..remove(localId);
      }
    }
  }

  Future<void> _finalizeUploadedTrail(
    Store store, {
    required String localId,
    required String accountId,
  }) async {
    final retirement = retireUploadedLocalTrail(store, localId);
    _parkedRetriedOnWifi.remove(localId);
    final retiredServerId = retirement.serverId;
    if (retiredServerId != null) {
      _rememberRetiredServerId(localId, retiredServerId, accountId);
    }
    if (retirement.rowRemoved && retiredServerId != null) {
      await _deleteLibraryDirBestEffort(retiredServerId);
    }
    if (!ref.mounted) return;
    ref.invalidate(localTrailProvider(localId));
    await _deletePhotoDirBestEffort(accountId, localId);
    if (!ref.mounted) return;

    ref.invalidate(trailLibraryProvider);
    final userQuery = store
        .box<UserEntity>()
        .query(UserEntity_.id.equals(accountId))
        .build();
    final userEntity = userQuery.findFirst();
    userQuery.close();
    if (userEntity != null) {
      ref.invalidate(profileTrailsProvider('@${userEntity.preferredUsername}'));
    }
  }

  /// Auth headers for OS background transfers, derived from the current
  /// short-lived PocketBase session cookie (`pb_auth`). Returns `null` when
  /// there is no such session (e.g. device-token-only sessions after the
  /// cookie was retired) so the caller uses the foreground Dio upload.
  Future<Map<String, String>?> _backgroundAuthHeaders() async {
    try {
      final jar = ref.read(cookieJarProvider);
      final base = Uri.parse(ref.read(apiProvider).options.baseUrl);
      final cookies = await jar.loadForRequest(base);
      final pbAuth = cookies.where((c) => c.name == 'pb_auth').firstOrNull;
      return backgroundUploadAuthHeaders(pbAuth?.value);
    } catch (_) {
      return null;
    }
  }

  /// Enqueues remaining local trail photos into the OS background uploader.
  ///
  /// Returns `true` when at least one background task is enqueued or already
  /// active for [localId] (so the caller keeps the row in `uploading` until
  /// OS callbacks arrive), or `false` when every photo was already present on
  /// the server and migrated immediately.
  Future<bool> _enqueueTrailPhotosInBackground(
    Store store, {
    required BackgroundUploadGateway gateway,
    required String localId,
    required String serverTrailId,
    required String accountId,
    required List<String> localPhotos,
    required List<String> initialServerPhotos,
    required bool fetchServerPhotosFirst,
    required Map<String, String> authHeaders,
  }) async {
    final safeTrailId = recordIdDirSegment(serverTrailId);
    var serverPhotos = <String>[...initialServerPhotos];
    if (fetchServerPhotosFirst) {
      serverPhotos = await _fetchKnownServerPhotosBestEffort(
        '/trail/$safeTrailId',
        seed: serverPhotos,
      );
    }

    final remainingPhotos = <String>[];
    for (final photoPath in localPhotos) {
      if (isLocalPhotoOnServer(photoPath, serverPhotos)) {
        markTrailPhotoUploaded(
          store,
          localId: localId,
          uploadedLocalPath: photoPath,
          serverPhotoFilenames: serverPhotos,
        );
        continue;
      }
      remainingPhotos.add(photoPath);
    }

    if (remainingPhotos.isEmpty) return false;

    for (final photoPath in remainingPhotos) {
      if (!File(photoPath).existsSync()) {
        throw FileSystemException('Trail photo file not found', photoPath);
      }
    }

    final activeIds = (await gateway.activeTasks()).map((t) => t.taskId).toSet();
    final apiBaseUrl = ref.read(apiProvider).options.baseUrl;
    final appVersion = await ref.read(appVersionLoaderProvider)();

    for (final photoPath in remainingPhotos) {
      final task = await buildTrailPhotoUploadTask(
        apiBaseUrl: apiBaseUrl,
        localId: localId,
        serverTrailId: safeTrailId,
        accountId: accountId,
        photoPath: photoPath,
        authHeaders: authHeaders,
        appVersion: appVersion,
      );
      (_bgPendingTaskIds[localId] ??= <String>{}).add(task.taskId);
      if (activeIds.contains(task.taskId)) continue;
      final enqueued = await gateway.enqueue(task);
      if (!enqueued) {
        _bgPendingTaskIds[localId]?.remove(task.taskId);
        throw BackgroundUploadFailureException(
          taskId: task.taskId,
          status: TaskStatus.failed,
          message: 'OS background uploader refused to enqueue task',
        );
      }
      activeIds.add(task.taskId);
    }

    if (ref.mounted) {
      ref.invalidate(localTrailProvider(localId));
    }
    return true;
  }

  Future<({String serverId, bool alreadyExisted})>
  _createTrailRecordIdempotent(
    Store store, {
    required String localId,
    required Trail trailToSend,
    required String initialPendingId,
  }) async {
    var pendingId = initialPendingId;
    for (var idAttempt = 0; idAttempt < 2; idAttempt++) {
      final formData = await trailToSend.toFormData(
        isCreate: true,
        clientId: pendingId,
      );
      try {
        final response = await ref
            .read(apiProvider)
            .put(
              '/trail/form',
              data: formData,
              queryParameters: {'expand': 'category,tags,author'},
            );
        final body = response.data;
        final rawBody = body is Map ? body : const {};
        final rawId = rawBody['id'];
        final resolvedId = (rawId is String && rawId.isNotEmpty)
            ? rawId
            : pendingId;
        final rawPhotos = rawBody['photos'];
        writeServerTrailId(
          store,
          localId: localId,
          serverId: resolvedId,
          serverPhotoFilenames: rawPhotos is List
              ? rawPhotos.whereType<String>().toList()
              : null,
        );
        return (serverId: resolvedId, alreadyExisted: false);
      } on DioException catch (e) {
        if (e.response?.statusCode == 409) {
          final envelope = ApiErrorEnvelope.fromDio(e);
          if (envelope?.code == 'already_exists') {
            final detailId = envelope?.details?['id'];
            final resolvedId = (detailId is String && detailId.isNotEmpty)
                ? detailId
                : pendingId;
            writeServerTrailId(
              store,
              localId: localId,
              serverId: resolvedId,
            );
            return (serverId: resolvedId, alreadyExisted: true);
          }
          if (envelope?.code == 'id_taken' && idAttempt == 0) {
            pendingId = remintTrailPendingServerId(store, localId);
            continue;
          }
        }
        rethrow;
      }
    }
    throw ArgumentError('unreachable');
  }

  Future<List<String>> _fetchKnownServerPhotosBestEffort(
    String path, {
    required List<String> seed,
  }) async {
    final merged = <String>[...seed];
    try {
      final response = await ref.read(apiProvider).get(path);
      final body = response.data;
      final rawPhotos = body is Map ? body['photos'] : null;
      if (rawPhotos is List) {
        for (final name in rawPhotos.whereType<String>()) {
          if (name.isNotEmpty && !merged.contains(name)) {
            merged.add(name);
          }
        }
      }
    } on DioException catch (e) {
      if (isUnauthorizedDrainError(e) || isConsentRequiredDrainError(e)) {
        rethrow;
      }
      final status = e.response?.statusCode;
      if (status == null || status >= 500 || status == 408 || status == 429) {
        rethrow;
      }
      debugPrint(
        'trail_sync_provider: could not inspect existing server photos at '
        '"$path" (status: $status); continuing with local photo snapshot',
      );
    }
    return merged;
  }

  Future<void> _uploadTrailPhotosOneByOne(
    Store store, {
    required String localId,
    required String serverTrailId,
    required List<String> localPhotos,
    required List<String> initialServerPhotos,
    required bool fetchServerPhotosFirst,
  }) async {
    final safeTrailId = recordIdDirSegment(serverTrailId);
    var serverPhotos = <String>[...initialServerPhotos];
    if (fetchServerPhotosFirst) {
      serverPhotos = await _fetchKnownServerPhotosBestEffort(
        '/trail/$safeTrailId',
        seed: serverPhotos,
      );
    }

    for (final photoPath in localPhotos) {
      if (isLocalPhotoOnServer(photoPath, serverPhotos)) {
        markTrailPhotoUploaded(
          store,
          localId: localId,
          uploadedLocalPath: photoPath,
          serverPhotoFilenames: serverPhotos,
        );
        continue;
      }

      final formData = FormData()
        ..files.add(
          MapEntry(
            'photos+',
            await MultipartFile.fromFile(
              photoPath,
              filename: File(photoPath).uri.pathSegments.last,
            ),
          ),
        );

      final response = await ref
          .read(apiProvider)
          .post('/trail/$safeTrailId/file', data: formData);
      final body = response.data;
      final rawPhotos = body is Map ? body['photos'] : null;
      if (rawPhotos is List) {
        for (final name in rawPhotos.whereType<String>()) {
          if (name.isNotEmpty && !serverPhotos.contains(name)) {
            serverPhotos.add(name);
          }
        }
      }

      markTrailPhotoUploaded(
        store,
        localId: localId,
        uploadedLocalPath: photoPath,
        serverPhotoFilenames: serverPhotos,
      );
    }
  }

  /// Deletes [accountId]'s [localId] unsynced photo directory, plus
  /// `unsynced/_guest/<localId>` (for trails originally captured as guest and
  /// later reassigned to [accountId]), swallowing and logging any failure.
  ///
  /// `deleteUnsyncedPhotoDir` swallows filesystem errors but evaluates
  /// `unsyncedTrailPhotoDir` -- and therefore the `^local-\d+-\d+$`/
  /// `recordIdDirSegment` validation on BOTH segments -- outside its
  /// own try, on purpose, so a malformed id is a loud caller bug. Neither of
  /// this notifier's two call sites can act on that ArgumentError, and both
  /// run AFTER the row has already been deleted or marked synced, so both
  /// need it to degrade rather than escape into a button callback.
  Future<void> _deletePhotoDirBestEffort(
    String accountId,
    String localId,
  ) async {
    try {
      await deleteUnsyncedPhotoDir(
        accountId,
        localId,
        alsoDeleteBucket: accountId == kGuestPhotoBucket
            ? null
            : kGuestPhotoBucket,
      );
    } catch (e, st) {
      debugPrint(
        'trail_sync_provider: photo dir cleanup failed for "$localId": '
        '$e\n$st',
      );
    }
  }

  /// Deletes `library/<serverId>/` -- the downloaded-photo directory keyed
  /// on the trail's SERVER id -- swallowing and logging any failure.
  ///
  /// Only ever called after [deleteLocalTrailRow] reported
  /// [LocalRowDeleteOutcome.removed], i.e. no account held the row in
  /// `savedByUserIds`. Nothing used to reclaim this directory on the
  /// capture-delete path: `deleteUnsynced` cleaned only
  /// `unsynced/<accountId>/<localId>/`, and the row whose `photos` column
  /// held the absolute paths into `library/<serverId>/` had just been
  /// removed, so the whole downloaded photo set (tens of MB) leaked
  /// permanently.
  ///
  /// Best-effort by the same reasoning as [_deletePhotoDirBestEffort]: the
  /// row is already gone by this line, so an I/O error or a
  /// [recordIdDirSegment] rejection must degrade into a leaked directory,
  /// never escape into the delete button's async callback.
  Future<void> _deleteLibraryDirBestEffort(String serverId) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      // p.join + a whitelisted segment, never interpolation: `serverId`
      // arrives from a response body that a federated or compromised
      // instance controls (`trail_download_service.dart` builds the same
      // path the same way).
      final dir = Directory(
        p.join(appDir.path, 'library', recordIdDirSegment(serverId)),
      );
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (e, st) {
      debugPrint(
        'trail_sync_provider: library dir cleanup failed for "$serverId": '
        '$e\n$st',
      );
    }
  }

  /// The manual retry: resets the row's backoff/attempt bookkeeping
  /// then immediately re-drains.
  ///
  /// Safe to call on a row that is already draining -- [_drainOne]'s
  /// in-flight guard makes the resulting pass a no-op for THAT row. Safe to
  /// call while some OTHER trail is draining too: [drainIfOnline] records the
  /// request and the running pass loops again, so the reset row is picked up
  /// as soon as the current one finishes rather than waiting for the next
  /// foreground or connectivity trigger.
  Future<void> retry(String localId) async {
    final store = ref.read(objectBoxProvider);
    // Read fresh, never cached -- a null account means nothing to
    // scope the reset to, so the retry is a no-op rather than an unscoped
    // write.
    final accountId = currentAccountId(store);
    if (accountId == null) return;
    _parkedRetriedOnWifi.remove(localId);
    resetDrainBackoff(store, localId, accountId: accountId);
    await drainIfOnline();
  }

  /// The detail screen's explicit Upload for a local draft: promotes it to
  /// pending ([promoteDraftToPending], owner-scoped) and drains.
  ///
  /// Returns whether a draft was promoted. Offline, [drainIfOnline] bails and
  /// the now-pending row uploads on the next connectivity, resume or start
  /// trigger. A double tap is harmless: the second promote is a no-op, and
  /// [drainIfOnline]'s re-entrancy guard holds.
  Future<bool> uploadDraft(String localId) async {
    final store = ref.read(objectBoxProvider);
    // Read fresh, never cached.
    final accountId = currentAccountId(store);
    if (accountId == null) return false;

    final promoted = promoteDraftToPending(
      store,
      localId,
      accountId: accountId,
    );
    // Always, so a stale detail screen re-reads even on a no-op.
    ref.invalidate(localTrailProvider(localId));
    if (promoted) {
      ref.invalidate(trailLibraryProvider);
      final userQuery = store
          .box<UserEntity>()
          .query(UserEntity_.id.equals(accountId))
          .build();
      final userEntity = userQuery.findFirst();
      userQuery.close();
      if (userEntity != null) {
        ref.invalidate(
          profileTrailsProvider('@${userEntity.preferredUsername}'),
        );
      }
      await drainIfOnline();
    }
    return promoted;
  }

  /// Deletes the local row and its photo copies for [localId] --
  /// and, when the row already carries a real server id, the server's copy
  /// too -- classifying every outcome instead of throwing.
  ///
  /// Returns [UnsyncedDeleteResult.blockedInFlight] without doing anything
  /// while [localId] is in [state] -- deletion is blocked while a drain is
  /// in flight, never raced against it.
  ///
  /// The server id is read via [readLocalTrailServerId], never
  /// `readLocalTrail`/`toModel()`: a delete decision must not
  /// depend on the row's cached GPX still parsing. When a server id exists,
  /// it is validated through [recordIdDirSegment] before it reaches the
  /// Dio path -- a rejected id returns
  /// [UnsyncedDeleteResult.failed] without touching the local row.
  ///
  /// A DELETE failure is classified via [resolveServerDeleteOutcome]:
  /// a 404 (the server copy is already gone) still proceeds with the local
  /// delete; an unreachable server returns [UnsyncedDeleteResult.needsConnection]
  /// so the hiker is told to reconnect rather than being offered a
  /// "delete on this device only" escape hatch that would strand a
  /// possibly-public server trail with no device left pointing at it; every
  /// other failure (401, 403, 500, ...) returns
  /// [UnsyncedDeleteResult.failed]. Every branch logs the underlying
  /// exception via [debugPrint].
  ///
  /// [deleteLocalTrailRow]'s owner-scoped write can match no row -- the row
  /// this caller intended to delete may actually be owned by another account
  /// (`savedByUserIds` scoping can hand a non-owning account a
  /// `localId`/non-synced `syncState` that were really someone else's). When it matches nothing, this method skips the photo
  /// directory delete and the provider invalidations entirely -- it never
  /// touches data it was not allowed to touch.
  ///
  /// The no-match branch still reports [UnsyncedDeleteResult.deleted]
  /// in exactly one case -- when the owner-scoped [readLocalTrailServerId]
  /// yielded an id for THIS account and the server DELETE then succeeded (or
  /// 404'd), proving we owned the row and the server copy is gone. That is a
  /// race with the drain, not a scoping failure, and reporting `failed` for it
  /// suppressed the map announcement and route pop. In the cross-account
  /// case the
  /// owner-scoped read returns null, no DELETE is issued, and this still
  /// returns [UnsyncedDeleteResult.failed] having deleted nothing.
  Future<UnsyncedDeleteResult> deleteUnsynced(String localId) async {
    if (state.contains(localId)) return UnsyncedDeleteResult.blockedInFlight;

    final store = ref.read(objectBoxProvider);
    // Read fresh, never cached -- a stale id here is exactly the
    // leak account-scoping exists to prevent.
    final accountId = currentAccountId(store);
    if (accountId == null) {
      return _deleteGuestUnsynced(store, localId);
    }

    final serverId = readLocalTrailServerId(
      store,
      localId: localId,
      accountId: accountId,
    );

    // Tracks whether the server copy is provably gone by the
    // time the local row is touched. Only meaningful when `serverId != null`.
    var serverCopyDeleted = false;

    if (serverId != null) {
      final String path;
      try {
        path = '/trail/${recordIdDirSegment(serverId)}';
      } on ArgumentError catch (e) {
        debugPrint(
          'trail_sync_provider: deleteUnsynced("$localId") rejected server '
          'id "$serverId" as an unsafe path segment: $e',
        );
        return UnsyncedDeleteResult.failed;
      }

      try {
        await ref.read(apiProvider).delete(path);
        serverCopyDeleted = true;
      } on DioException catch (e) {
        final outcome = resolveServerDeleteOutcome(
          statusCode: e.response?.statusCode,
          connectionFailed: isConnectionFailure(e),
        );
        debugPrint(
          'trail_sync_provider: deleteUnsynced("$localId") server DELETE '
          'failed: $e (resolved: $outcome)',
        );
        switch (outcome) {
          case ServerDeleteOutcome.abortNeedsConnection:
            return UnsyncedDeleteResult.needsConnection;
          case ServerDeleteOutcome.abortAndReport:
            return UnsyncedDeleteResult.failed;
          case ServerDeleteOutcome.proceedWithLocalDelete:
            // 404: the server already agrees there is nothing left to
            // delete. Fall through to the local delete below.
            serverCopyDeleted = true;
            break;
        }
      }
    }

    final rowOutcome = deleteLocalTrailRow(
      store,
      localId,
      accountId: accountId,
    );
    if (rowOutcome == LocalRowDeleteOutcome.noMatch) {
      // `deleteLocalTrailRow` is owner-scoped and matched no row for this
      // account -- either the row belongs to another account or it is
      // already gone. Reporting
      // `deleted` here, or running the unscoped recursive photo-dir delete
      // below, is how a no-op row delete turned into destroying another
      // account's un-uploaded photos and a success toast for an operation
      // that touched nothing. Refuse instead: no photo delete, no provider
      // invalidation, no `deleted` result.
      debugPrint(
        'trail_sync_provider: deleteUnsynced("$localId") matched no row '
        'owned by account "$accountId"; nothing was deleted '
        '(serverCopyDeleted: $serverCopyDeleted)',
      );
      // Distinguish "raced" from "not ours". `serverCopyDeleted`
      // can only be true when `readLocalTrailServerId` -- itself owner-scoped
      // -- returned an id for THIS account, so we provably owned the row when
      // the method started and the server copy is now gone. The row vanishing
      // between the DELETE and here is a drain pass or a concurrent tap, not a
      // scoping failure; reporting `failed` toasted an error for a trail the
      // server had already deleted and skipped both the map announcement and
      // the route pop, leaving the map rendering a trail that exists nowhere.
      //
      // This does NOT weaken account scoping: in the cross-account case the
      // localId belongs to another account, the owner-scoped
      // `readLocalTrailServerId` returns
      // null, no DELETE is issued, `serverCopyDeleted` stays false, and this
      // still returns `failed` having touched nothing.
      return serverCopyDeleted
          ? UnsyncedDeleteResult.deleted
          : UnsyncedDeleteResult.failed;
    }

    // `unsyncedTrailPhotoDir` validates the id OUTSIDE
    // `deleteUnsyncedPhotoDir`'s own try, deliberately, so a malformed
    // localId throws an ArgumentError. The row is already gone by this line,
    // so letting that escape into the button's async callback would leave the
    // user with an orphaned photo directory and an unexplained failure. Match
    // the sweep's best-effort discipline instead.
    await _deletePhotoDirBestEffort(accountId, localId);

    // The row was the ONLY handle on `library/<serverId>/` --
    // `entity.photos` held the absolute paths into it and there is no
    // `library/` sweep anywhere in the app. Reclaim it here, and ONLY on the
    // `removed` branch: on `demotedStillHeld` another account still holds
    // the trail in its offline library and those files are its photos.
    if (rowOutcome == LocalRowDeleteOutcome.removed && serverId != null) {
      await _deleteLibraryDirBestEffort(serverId);
    }

    ref.invalidate(trailLibraryProvider);
    ref.invalidate(localTrailProvider(localId));
    ref.invalidate(ownLiveCaptureProvider(localId));
    final userEntity = store.box<UserEntity>().getAll().firstOrNull;
    if (userEntity != null) {
      ref.invalidate(profileTrailsProvider('@${userEntity.preferredUsername}'));
    }

    return UnsyncedDeleteResult.deleted;
  }

  Future<UnsyncedDeleteResult> _deleteGuestUnsynced(
    Store store,
    String localId,
  ) async {
    final guestOutcome = deleteGuestLocalTrailRow(store, localId);
    if (guestOutcome == LocalRowDeleteOutcome.noMatch) {
      debugPrint(
        'trail_sync_provider: deleteUnsynced("$localId") found no guest '
        'local trail; refusing',
      );
      return UnsyncedDeleteResult.failed;
    }
    await _deletePhotoDirBestEffort(kGuestPhotoBucket, localId);
    ref.invalidate(trailLibraryProvider);
    ref.invalidate(localTrailProvider(localId));
    ref.invalidate(ownLiveCaptureProvider(localId));
    return UnsyncedDeleteResult.deleted;
  }

  /// The guarded entry for the detail screen's Discard of a local draft.
  ///
  /// The row is re-read at execution time ([isOwnDraftRow]), so a row that was
  /// promoted, uploaded or switched account in the meantime is never deleted
  /// through this door. [deleteUnsynced] does the row, photo-dir and
  /// list-provider work exactly as the menu's delete does. A draft has no
  /// server id, so no network call is made.
  Future<bool> discardDraft(String localId) async {
    final store = ref.read(objectBoxProvider);
    // Read fresh, never cached.
    final accountId = currentAccountId(store);
    final isDraft = accountId != null
        ? isOwnDraftRow(store, localId: localId, accountId: accountId)
        : isGuestDraftRow(store, localId: localId);
    if (!isDraft) {
      debugPrint(
        'trail_sync_provider: discardDraft("$localId") is not a draft owned '
        'by account "$accountId"; refusing',
      );
      return false;
    }
    return await deleteUnsynced(localId) == UnsyncedDeleteResult.deleted;
  }
}
