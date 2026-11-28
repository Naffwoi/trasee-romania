import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/waypoint_entity.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/local/id.dart';
import 'package:hiiko/util/local/sync_backoff.dart';

// ---------------------------------------------------------------------------
// Pure-decision tests for local_trail_store.dart. No Store construction --
// There is no ObjectBox test harness for plain
// `flutter test`, so every Store-touching function here is covered only at
// source level (see the plan's grep-based acceptance criteria) or verified
// on-device. The one exception is persistDraftThenClearSession: it is
// Store-free by design, so its write-then-clear ordering is covered
// behaviourally with fakes. promoteDraftToPending and isOwnDraftRow are
// covered at source level (test/store/local_trail_draft_gate_test.dart) and
// their decision, isOwnDraft, behaviourally.
// ---------------------------------------------------------------------------

void main() {
  group('resolveLocalSaveMode', () {
    test('returns networkUpdate for a synced trail with a server id', () {
      final trail = Trail.empty().copyWith(
        id: 'server-id-123',
        syncState: TrailSyncState.synced,
      );

      expect(resolveLocalSaveMode(trail), LocalSaveMode.networkUpdate);
    });

    test('returns createLocal for a trail with id: "" and localId: null', () {
      final trail = Trail.empty().copyWith(id: '', localId: null);

      expect(resolveLocalSaveMode(trail), LocalSaveMode.createLocal);
    });

    test('returns updateLocal for a trail with id: "", a non-null localId and '
        'syncState: pending', () {
      final trail = Trail.empty().copyWith(
        id: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );

      expect(resolveLocalSaveMode(trail), LocalSaveMode.updateLocal);
    });

    test('returns updateLocal -- NOT networkUpdate -- for a trail with a '
        'non-empty server id whose syncState is still uploading (the '
        'mid-drain resume case)', () {
      final trail = Trail.empty().copyWith(
        id: 'server-id-456',
        localId: 'local-1-0',
        syncState: TrailSyncState.uploading,
      );

      expect(resolveLocalSaveMode(trail), LocalSaveMode.updateLocal);
    });
  });

  group('resolveLocalSaveMode routing input: snapshot vs persisted row', () {
    // TrailCreateScreen used to route on its own `trail` field, captured at
    // the end of _finishLocalSave while syncState was still `pending`. The
    // screen never watches the drain, so once the upload finished moments
    // later the snapshot was stale. These two cases are the SAME trail at the
    // same instant, seen through the two different inputs -- they disagree,
    // and the disagreement is the whole bug: routing on the stale one sent a
    // post-upload edit into updateLocal, which carried `synced` forward, and
    // selectDrainCandidates skips synced rows. The edit never left the device,
    // under a green "trail saved successfully" toast.
    final staleScreenSnapshot = Trail.empty().copyWith(
      id: '',
      localId: 'local-1-0',
      syncState: TrailSyncState.pending,
    );

    final persistedRowAfterUpload = Trail.empty().copyWith(
      id: 'server-id-789',
      localId: 'local-1-0',
      syncState: TrailSyncState.synced,
    );

    test(
      'the stale screen snapshot routes to updateLocal -- a local-only write',
      () {
        expect(
          resolveLocalSaveMode(staleScreenSnapshot),
          LocalSaveMode.updateLocal,
        );
      },
    );

    test('the persisted row routes to networkUpdate, the only target that can '
        'carry a post-upload edit anywhere', () {
      expect(
        resolveLocalSaveMode(persistedRowAfterUpload),
        LocalSaveMode.networkUpdate,
      );
    });

    test('the two inputs disagree, so which one is passed is load-bearing', () {
      expect(
        resolveLocalSaveMode(staleScreenSnapshot),
        isNot(resolveLocalSaveMode(persistedRowAfterUpload)),
      );
    });
  });

  group('shouldDeleteUploadedRow', () {
    test('returns true for an empty savedByUserIds list -- the '
        'overwhelmingly common case', () {
      expect(shouldDeleteUploadedRow(const []), isTrue);
    });

    test('returns false when one account holds the trail in its offline '
        'library', () {
      expect(shouldDeleteUploadedRow(const ['user-a']), isFalse);
    });

    test('returns false when multiple accounts hold the trail in their '
        'offline library', () {
      expect(shouldDeleteUploadedRow(const ['user-a', 'user-b']), isFalse);
    });
  });

  group('resolveLocalSaveModeForRow (draft)', () {
    final draft = Trail.empty().copyWith(
      id: '',
      localId: 'local-1-0',
      syncState: TrailSyncState.draft,
    );

    test('routes a persisted draft row to updateLocal, never createLocal', () {
      expect(
        resolveLocalSaveModeForRow(
          screenTrail: draft,
          persistedLocalId: 'local-1-0',
          persisted: draft,
        ),
        LocalSaveMode.updateLocal,
      );
    });

    test('resolveLocalSaveMode on a draft trail is updateLocal', () {
      expect(resolveLocalSaveMode(draft), LocalSaveMode.updateLocal);
    });
  });

  group('resolveLocalSaveModeForRow', () {
    test('returns networkUpdate when persistedLocalId is set but persisted is '
        'null -- the row was retired because the upload finished', () {
      final screenTrail = Trail.empty().copyWith(
        id: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );

      expect(
        resolveLocalSaveModeForRow(
          screenTrail: screenTrail,
          persistedLocalId: 'local-1-0',
          persisted: null,
        ),
        LocalSaveMode.networkUpdate,
      );
    });

    test('delegates to resolveLocalSaveMode on screenTrail when '
        'persistedLocalId is null -- the never-saved-anywhere case', () {
      final screenTrail = Trail.empty().copyWith(id: '', localId: null);

      expect(
        resolveLocalSaveModeForRow(
          screenTrail: screenTrail,
          persistedLocalId: null,
          persisted: null,
        ),
        LocalSaveMode.createLocal,
      );
    });

    test('returns updateLocal for an ordinary offline re-save with a persisted '
        'pending row', () {
      final screenTrail = Trail.empty().copyWith(
        id: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );
      final persisted = Trail.empty().copyWith(
        id: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );

      expect(
        resolveLocalSaveModeForRow(
          screenTrail: screenTrail,
          persistedLocalId: 'local-1-0',
          persisted: persisted,
        ),
        LocalSaveMode.updateLocal,
      );
    });

    test('returns networkUpdate when the persisted row already carries a '
        'server id and is synced -- delegation still honours '
        'resolveLocalSaveMode\'s own rule', () {
      final screenTrail = Trail.empty().copyWith(
        id: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );
      final persisted = Trail.empty().copyWith(
        id: 'server-1',
        localId: 'local-1-0',
        syncState: TrailSyncState.synced,
      );

      expect(
        resolveLocalSaveModeForRow(
          screenTrail: screenTrail,
          persistedLocalId: 'local-1-0',
          persisted: persisted,
        ),
        LocalSaveMode.networkUpdate,
      );
    });

    test('disagrees with resolveLocalSaveMode alone when persisted is null -- '
        'proving the substitution in the create screen is load-bearing, not '
        'cosmetic', () {
      final screenTrail = Trail.empty().copyWith(
        id: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );

      expect(resolveLocalSaveMode(screenTrail), LocalSaveMode.updateLocal);
      expect(
        resolveLocalSaveModeForRow(
          screenTrail: screenTrail,
          persistedLocalId: 'local-1-0',
          persisted: null,
        ),
        LocalSaveMode.networkUpdate,
      );
    });

    // A persisted row that already carries a real server id, even
    // though its syncState has not (yet) reached `synced`, must route to
    // the network -- this is the exact `alreadyUploaded` window
    // updateLocalTrail refuses. Getting this wrong (routing it to
    // updateLocal) is what let a network edit reach the server while the
    // local row silently kept its pre-edit values.
    test('returns networkUpdate for a persisted row with a non-empty server '
        'id whose syncState is still pending', () {
      final screenTrail = Trail.empty().copyWith(
        id: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );
      final persisted = Trail.empty().copyWith(
        id: 'server-1',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );

      expect(
        resolveLocalSaveModeForRow(
          screenTrail: screenTrail,
          persistedLocalId: 'local-1-0',
          persisted: persisted,
        ),
        LocalSaveMode.networkUpdate,
      );
    });

    test('returns networkUpdate for a persisted row with a non-empty server '
        'id whose syncState is failed (deterministic waypoint '
        'failure)', () {
      final screenTrail = Trail.empty().copyWith(
        id: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.failed,
      );
      final persisted = Trail.empty().copyWith(
        id: 'server-1',
        localId: 'local-1-0',
        syncState: TrailSyncState.failed,
      );

      expect(
        resolveLocalSaveModeForRow(
          screenTrail: screenTrail,
          persistedLocalId: 'local-1-0',
          persisted: persisted,
        ),
        LocalSaveMode.networkUpdate,
      );
    });

    // Control case: an ordinary unsynced re-save (empty id, still pending)
    // must stay local. This fails if the fix accidentally widens the
    // routing to also catch a trail that has never reached the server at
    // all (the offline-edit path).
    test('still returns updateLocal for a persisted row with an empty id '
        'and syncState pending -- an ordinary offline re-save', () {
      final screenTrail = Trail.empty().copyWith(
        id: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );
      final persisted = Trail.empty().copyWith(
        id: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );

      expect(
        resolveLocalSaveModeForRow(
          screenTrail: screenTrail,
          persistedLocalId: 'local-1-0',
          persisted: persisted,
        ),
        LocalSaveMode.updateLocal,
      );
    });

    test('still returns createLocal when persistedLocalId is null -- the '
        'first-save case', () {
      final screenTrail = Trail.empty().copyWith(id: '', localId: null);

      expect(
        resolveLocalSaveModeForRow(
          screenTrail: screenTrail,
          persistedLocalId: null,
          persisted: null,
        ),
        LocalSaveMode.createLocal,
      );
    });
  });

  group('trailHasServerId', () {
    test('is false for the blank id a still-local sentinel row reads as '
        '(TrailEntity.toModel() blanks it)', () {
      expect(trailHasServerId(''), isFalse);
    });

    test('is true for a real server id, regardless of syncState -- a '
        '`failed` row can carry one from a create that succeeded before a '
        'later waypoint upload failed', () {
      expect(trailHasServerId('server-1'), isTrue);
    });
  });

  group('resolveNetworkSaveTarget', () {
    test('a real screen id wins even when a retired id is also present', () {
      expect(
        resolveNetworkSaveTarget(
          screenTrailId: 'server-1',
          retiredServerId: 'server-2',
        ),
        'server-1',
      );
    });

    test('a blank screen id falls back to the retired id', () {
      expect(
        resolveNetworkSaveTarget(
          screenTrailId: '',
          retiredServerId: 'server-2',
        ),
        'server-2',
      );
    });

    test('a blank screen id with a null retired id returns null', () {
      expect(
        resolveNetworkSaveTarget(screenTrailId: '', retiredServerId: null),
        isNull,
      );
    });

    test('a blank screen id with an empty-string retired id returns null', () {
      expect(
        resolveNetworkSaveTarget(screenTrailId: '', retiredServerId: ''),
        isNull,
      );
    });
  });

  group('resolveServerDeleteOutcome', () {
    test('404 -- the server copy is already gone -- proceeds with the '
        'local delete', () {
      expect(
        resolveServerDeleteOutcome(statusCode: 404, connectionFailed: false),
        ServerDeleteOutcome.proceedWithLocalDelete,
      );
    });

    test('null status + connectionFailed: true -- the request never '
        'reached a server -- aborts needing a connection', () {
      expect(
        resolveServerDeleteOutcome(statusCode: null, connectionFailed: true),
        ServerDeleteOutcome.abortNeedsConnection,
      );
    });

    test('401 aborts and reports', () {
      expect(
        resolveServerDeleteOutcome(statusCode: 401, connectionFailed: false),
        ServerDeleteOutcome.abortAndReport,
      );
    });

    test('403 aborts and reports', () {
      expect(
        resolveServerDeleteOutcome(statusCode: 403, connectionFailed: false),
        ServerDeleteOutcome.abortAndReport,
      );
    });

    test('500 aborts and reports', () {
      expect(
        resolveServerDeleteOutcome(statusCode: 500, connectionFailed: false),
        ServerDeleteOutcome.abortAndReport,
      );
    });

    test('null status + connectionFailed: false aborts and reports -- '
        'there is no "delete on this device only" escape hatch', () {
      expect(
        resolveServerDeleteOutcome(statusCode: null, connectionFailed: false),
        ServerDeleteOutcome.abortAndReport,
      );
    });
  });

  group('TrailSyncState ordering', () {
    test('draft is appended last; synced stays at index 0', () {
      expect(TrailSyncState.draft.index, 4);
      expect(TrailSyncState.synced.index, 0);
      expect(TrailSyncState.values.last, TrailSyncState.draft);
    });

    test('a draft counts as unsynced', () {
      expect(isUnsyncedState(TrailSyncState.draft), isTrue);
    });
  });

  group('syncStateAfterLocalEdit', () {
    test('promotes draft to pending', () {
      expect(
        syncStateAfterLocalEdit(TrailSyncState.draft),
        TrailSyncState.pending,
      );
    });

    test('carries every other state forward unchanged', () {
      for (final state in [
        TrailSyncState.synced,
        TrailSyncState.pending,
        TrailSyncState.uploading,
        TrailSyncState.failed,
      ]) {
        expect(syncStateAfterLocalEdit(state), state);
      }
    });
  });

  group('persistDraftThenClearSession', () {
    test('calls writeDraft then clearSession and returns the localId', () {
      final log = <String>[];

      final localId = persistDraftThenClearSession(
        writeDraft: () {
          log.add('write');
          return 'local-9-0';
        },
        clearSession: () => log.add('clear'),
      );

      expect(log, ['write', 'clear']);
      expect(localId, 'local-9-0');
    });

    test('the draft survives a simulated restart and the session is gone', () {
      final durable = <String, TrailSyncState>{};
      var activeNavRowPresent = true;

      final localId = persistDraftThenClearSession(
        writeDraft: () {
          durable['local-9-0'] = TrailSyncState.draft;
          return 'local-9-0';
        },
        clearSession: () => activeNavRowPresent = false,
      );

      // A fresh process reads only what was durably stored.
      final afterRestart = Map<String, TrailSyncState>.of(durable);
      expect(afterRestart[localId], TrailSyncState.draft);
      expect(activeNavRowPresent, isFalse);
    });

    test('a throwing writeDraft rethrows and never clears the session', () {
      final durable = <String, TrailSyncState>{};
      var activeNavRowPresent = true;
      var clearCalled = false;

      expect(
        () => persistDraftThenClearSession(
          writeDraft: () => throw StateError('disk full'),
          clearSession: () {
            clearCalled = true;
            activeNavRowPresent = false;
          },
        ),
        throwsStateError,
      );

      expect(clearCalled, isFalse);
      expect(activeNavRowPresent, isTrue);
      expect(durable, isEmpty);
    });
  });

  group('isDrainDue', () {
    TrailEntity buildEntity({
      required TrailSyncState syncState,
      DateTime? syncNextAttemptAt,
    }) {
      final entity = TrailEntity(
        id: 'local-1-0',
        name: 'Test Trail',
        created: DateTime.now(),
        updated: DateTime.now(),
      );
      entity.syncState = syncState;
      entity.syncNextAttemptAt = syncNextAttemptAt;
      return entity;
    }

    test('is true for a pending row with a null syncNextAttemptAt', () {
      final entity = buildEntity(syncState: TrailSyncState.pending);

      expect(isDrainDue(entity, DateTime.now()), isTrue);
    });

    test('is false for a pending row whose syncNextAttemptAt is in the '
        'future, and true once now passes it', () {
      final now = DateTime.now();
      final entity = buildEntity(
        syncState: TrailSyncState.pending,
        syncNextAttemptAt: now.add(const Duration(minutes: 5)),
      );

      expect(isDrainDue(entity, now), isFalse);
      expect(isDrainDue(entity, now.add(const Duration(minutes: 10))), isTrue);
    });

    test('is false for a failed row even with a null syncNextAttemptAt when not on Wi-Fi', () {
      final entity = buildEntity(syncState: TrailSyncState.failed);

      expect(isDrainDue(entity, DateTime.now()), isFalse);
    });

    test('is true for a failed row once syncNextAttemptAt (24h) is reached or on Wi-Fi', () {
      final now = DateTime.utc(2026, 11, 20, 12);
      final entity = buildEntity(
        syncState: TrailSyncState.failed,
        syncNextAttemptAt: now.add(kParkedSyncRetryInterval),
      );

      expect(isDrainDue(entity, now.add(const Duration(hours: 1))), isFalse);
      expect(
        isDrainDue(entity, now.add(const Duration(hours: 1)), onWifi: true),
        isTrue,
      );
      expect(isDrainDue(entity, now.add(kParkedSyncRetryInterval)), isTrue);
    });

    test('is false for a synced row', () {
      final entity = buildEntity(syncState: TrailSyncState.synced);

      expect(isDrainDue(entity, DateTime.now()), isFalse);
    });

    test('is false for a draft row even with a null syncNextAttemptAt -- a '
        'draft must never upload before the user saves the form', () {
      final entity = buildEntity(syncState: TrailSyncState.draft);

      expect(isDrainDue(entity, DateTime.now()), isFalse);
    });
  });

  group('hasKeylessPendingWaypoint', () {
    test('is false for an empty list', () {
      expect(hasKeylessPendingWaypoint(const []), isFalse);
    });

    test('is false for a local-id waypoint with a non-null localKey', () {
      expect(
        hasKeylessPendingWaypoint(const [
          (id: 'local-1-0', localKey: 'local-2-0'),
        ]),
        isFalse,
      );
    });

    test('is true for a local-id waypoint with a null localKey -- the '
        'invariant break this guards against', () {
      expect(
        hasKeylessPendingWaypoint(const [(id: 'local-1-0', localKey: null)]),
        isTrue,
      );
    });

    test('is false for a REAL server id with a null localKey -- an '
        'already-created waypoint needs no key', () {
      expect(
        hasKeylessPendingWaypoint(const [(id: 'server-1', localKey: null)]),
        isFalse,
      );
    });

    test('is true for a mixed list containing one local-id/null-key entry', () {
      expect(
        hasKeylessPendingWaypoint(const [
          (id: 'server-1', localKey: 'k'),
          (id: 'local-1-0', localKey: null),
        ]),
        isTrue,
      );
    });
  });

  group('resolveDrainFailureOutcome', () {
    test('parks the row as failed with a 24h retry once the '
        'incremented attempt count reaches maxAttempts', () {
      final now = DateTime.now();

      final outcome = resolveDrainFailureOutcome(
        currentAttempts: 2,
        now: now,
        maxAttempts: 3,
        backoff: (attempts) => Duration(minutes: attempts),
      );

      expect(outcome.syncState, TrailSyncState.failed);
      expect(outcome.syncAttempts, 3);
      expect(outcome.syncNextAttemptAt, now.add(kParkedSyncRetryInterval));
    });

    test(
      'does not increment syncAttempts or park when consumeAttempt is false',
      () {
        final now = DateTime.now();

        final outcome = resolveDrainFailureOutcome(
          currentAttempts: 2,
          now: now,
          maxAttempts: 3,
          backoff: (attempts) => Duration(minutes: attempts),
          consumeAttempt: false,
        );

        expect(outcome.syncState, TrailSyncState.pending);
        expect(outcome.syncAttempts, 2);
        expect(outcome.syncNextAttemptAt, now.add(const Duration(minutes: 3)));
      },
    );

    test('a parked row hit by a non-consuming error stays parked until its '
        'next daily window', () {
      final now = DateTime.now();

      final outcome = resolveDrainFailureOutcome(
        currentAttempts: 4,
        currentState: TrailSyncState.failed,
        now: now,
        maxAttempts: 4,
        backoff: (attempts) => Duration(minutes: attempts),
        consumeAttempt: false,
      );

      expect(outcome.syncState, TrailSyncState.failed);
      expect(outcome.syncAttempts, 4);
      expect(outcome.syncNextAttemptAt, now.add(kParkedSyncRetryInterval));
    });

    test('stays pending with a backoff-scheduled retry below maxAttempts', () {
      final now = DateTime.now();

      final outcome = resolveDrainFailureOutcome(
        currentAttempts: 0,
        now: now,
        maxAttempts: 3,
        backoff: (attempts) => Duration(minutes: attempts * 5),
      );

      expect(outcome.syncState, TrailSyncState.pending);
      expect(outcome.syncAttempts, 1);
      expect(outcome.syncNextAttemptAt, now.add(const Duration(minutes: 5)));
    });
  });

  group('isLiveCaptureRow', () {
    TrailEntity buildEntity({
      String? owner,
      String? localId,
      required TrailSyncState syncState,
    }) {
      final entity = TrailEntity(
        id: 'server-id',
        name: 'Test Trail',
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
        owner: owner,
        localId: localId,
        syncState: syncState,
      );
      return entity;
    }

    test('returns false for a plain downloaded row (owner: null, localId: '
        'null, syncState: synced)', () {
      final entity = buildEntity(
        owner: null,
        localId: null,
        syncState: TrailSyncState.synced,
      );

      expect(isLiveCaptureRow(entity), isFalse);
    });

    test('returns true for a downloaded row that also carries another '
        "account's carry-forward -- the overlap row "
        '(TrailDownloadService.downloadTrail\'s shape)', () {
      final entity = buildEntity(
        owner: 'account-a',
        localId: 'local-1-0',
        syncState: TrailSyncState.failed,
      );

      expect(isLiveCaptureRow(entity), isTrue);
    });

    test('returns false for an owned, synced row', () {
      final entity = buildEntity(
        owner: 'account-a',
        localId: 'local-1-0',
        syncState: TrailSyncState.synced,
      );

      expect(isLiveCaptureRow(entity), isFalse);
    });

    test('returns false when owner is null even with a non-null localId and '
        'a pending syncState', () {
      final entity = buildEntity(
        owner: null,
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );

      expect(isLiveCaptureRow(entity), isFalse);
    });
  });

  group('isOwnDraft', () {
    TrailEntity buildEntity({
      String? owner,
      required TrailSyncState syncState,
    }) {
      return TrailEntity(
        id: 'server-id',
        name: 'Test Trail',
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
        owner: owner,
        localId: 'local-1-0',
        syncState: syncState,
      );
    }

    test('is false for a null entity', () {
      expect(isOwnDraft(null, accountId: 'a'), isFalse);
    });

    test("is true for the account's own draft", () {
      final entity = buildEntity(owner: 'a', syncState: TrailSyncState.draft);
      expect(isOwnDraft(entity, accountId: 'a'), isTrue);
    });

    for (final state in [
      TrailSyncState.pending,
      TrailSyncState.uploading,
      TrailSyncState.failed,
      TrailSyncState.synced,
    ]) {
      test('is false for an own ${state.name} row', () {
        final entity = buildEntity(owner: 'a', syncState: state);
        expect(isOwnDraft(entity, accountId: 'a'), isFalse);
      });
    }

    test("is false for another account's draft", () {
      final entity = buildEntity(owner: 'b', syncState: TrailSyncState.draft);
      expect(isOwnDraft(entity, accountId: 'a'), isFalse);
    });

    test('is false for an owner-less draft', () {
      final entity = buildEntity(owner: null, syncState: TrailSyncState.draft);
      expect(isOwnDraft(entity, accountId: 'a'), isFalse);
    });
  });

  group('releaseUnsyncedTrailEntitiesToGuest', () {
    TrailEntity buildEntity({
      required String id,
      String? owner,
      String? localId,
      required TrailSyncState syncState,
    }) {
      return TrailEntity(
        id: id,
        name: 'Trail $id',
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
        owner: owner,
        localId: localId,
        syncState: syncState,
      );
    }

    test(
      'sets owner = null on matching owner unsynced captures and returns count',
      () {
        final draft = buildEntity(
          id: 'local-1-0',
          owner: 'acct-a',
          localId: 'local-1-0',
          syncState: TrailSyncState.draft,
        );
        final pending = buildEntity(
          id: 'local-2-0',
          owner: 'acct-a',
          localId: 'local-2-0',
          syncState: TrailSyncState.pending,
        );
        final failed = buildEntity(
          id: 'server-3',
          owner: 'acct-a',
          localId: 'local-3-0',
          syncState: TrailSyncState.failed,
        );
        final synced = buildEntity(
          id: 'server-4',
          owner: 'acct-a',
          localId: 'local-4-0',
          syncState: TrailSyncState.synced,
        );
        final otherOwner = buildEntity(
          id: 'local-5-0',
          owner: 'acct-b',
          localId: 'local-5-0',
          syncState: TrailSyncState.pending,
        );
        final alreadyGuest = buildEntity(
          id: 'local-6-0',
          owner: null,
          localId: 'local-6-0',
          syncState: TrailSyncState.pending,
        );
        final nonLocal = buildEntity(
          id: 'server-7',
          owner: 'acct-a',
          localId: null,
          syncState: TrailSyncState.pending,
        );
        final invalidLocalId = buildEntity(
          id: 'server-8',
          owner: 'acct-a',
          localId: 'not-a-local-id',
          syncState: TrailSyncState.pending,
        );

        final updated = <TrailEntity>[];
        final count = releaseUnsyncedTrailEntitiesToGuest(
          [
            draft,
            pending,
            failed,
            synced,
            otherOwner,
            alreadyGuest,
            nonLocal,
            invalidLocalId,
          ],
          'acct-a',
          onUpdate: updated.add,
        );

        expect(count, 3);
        expect(updated, [draft, pending, failed]);
        expect(draft.owner, isNull);
        expect(draft.releasedFromAccountId, 'acct-a');
        expect(pending.owner, isNull);
        expect(pending.releasedFromAccountId, 'acct-a');
        expect(failed.owner, isNull);
        expect(failed.releasedFromAccountId, 'acct-a');
        expect(synced.owner, 'acct-a');
        expect(synced.releasedFromAccountId, isNull);
        expect(otherOwner.owner, 'acct-b');
        expect(otherOwner.releasedFromAccountId, isNull);
        expect(alreadyGuest.owner, isNull);
        expect(alreadyGuest.releasedFromAccountId, isNull);
        expect(nonLocal.owner, 'acct-a');
        expect(invalidLocalId.owner, 'acct-a');
      },
    );

    test('returns 0 when ownerAccountId is empty', () {
      final entity = buildEntity(
        id: 'local-1-0',
        owner: '',
        localId: 'local-1-0',
        syncState: TrailSyncState.pending,
      );
      final count = releaseUnsyncedTrailEntitiesToGuest([entity], '');
      expect(count, 0);
      expect(entity.owner, '');
    });
  });

  group('reassignGuestTrailEntitiesToAccount', () {
    TrailEntity buildEntity({
      required String id,
      String? owner,
      String? localId,
      required TrailSyncState syncState,
      List<String> localPhotos = const [],
      int syncAttempts = 0,
      DateTime? syncNextAttemptAt,
      String? originalGpxData,
    }) {
      final entity = TrailEntity(
        id: id,
        name: 'Trail $id',
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
        owner: owner,
        localId: localId,
        syncState: syncState,
        syncAttempts: syncAttempts,
        syncNextAttemptAt: syncNextAttemptAt,
      );
      entity.localPhotos = List<String>.from(localPhotos);
      entity.originalGpxData = originalGpxData;
      return entity;
    }

    test('keeps draft rows as draft (preserving originalGpxData) while '
        'promoting non-draft rows to pending without touching photo paths', () {
      final guestDraft = buildEntity(
        id: 'local-1-0',
        owner: null,
        localId: 'local-1-0',
        syncState: TrailSyncState.draft,
        localPhotos: ['/docs/unsynced/_guest/local-1-0/a.jpg'],
        originalGpxData: '<gpx/>',
      );
      guestDraft.trackFollowsRoads = true;
      guestDraft.trackHeightsRecalculated = true;

      final guestFailed = buildEntity(
        id: 'local-2-0',
        owner: null,
        localId: 'local-2-0',
        syncState: TrailSyncState.failed,
        localPhotos: ['/docs/unsynced/_guest/local-2-0/b.jpg'],
        syncAttempts: 4,
        syncNextAttemptAt: DateTime(2026, 1, 2),
        originalGpxData: '<raw/>',
      );
      final downloaded = buildEntity(
        id: 'server-3',
        owner: null,
        localId: null,
        syncState: TrailSyncState.synced,
      );
      final otherAccount = buildEntity(
        id: 'local-4-0',
        owner: 'other-acct',
        localId: 'local-4-0',
        syncState: TrailSyncState.pending,
      );

      final updated = <TrailEntity>[];
      final reassignedIds = reassignGuestTrailEntitiesToAccount(
        [guestDraft, guestFailed, downloaded, otherAccount],
        accountId: 'user-42',
        authorActorId: 'actor-42',
        onUpdate: updated.add,
      );

      expect(reassignedIds, ['local-1-0', 'local-2-0']);
      expect(updated, [guestDraft, guestFailed]);

      // Draft stays draft and preserves originalGpxData & transform flags.
      expect(guestDraft.owner, 'user-42');
      expect(guestDraft.authorRecordId, 'actor-42');
      expect(guestDraft.syncState, TrailSyncState.draft);
      expect(guestDraft.syncAttempts, 0);
      expect(guestDraft.syncNextAttemptAt, isNull);
      expect(guestDraft.originalGpxData, '<gpx/>');
      expect(guestDraft.trackFollowsRoads, isTrue);
      expect(guestDraft.trackHeightsRecalculated, isTrue);
      expect(guestDraft.localPhotos, ['/docs/unsynced/_guest/local-1-0/a.jpg']);

      // Non-draft unsynced row becomes pending with fresh attempt budget.
      expect(guestFailed.owner, 'user-42');
      expect(guestFailed.authorRecordId, 'actor-42');
      expect(guestFailed.syncState, TrailSyncState.pending);
      expect(guestFailed.syncAttempts, 0);
      expect(guestFailed.syncNextAttemptAt, isNull);
      expect(guestFailed.originalGpxData, isNull);
      expect(guestFailed.localPhotos, [
        '/docs/unsynced/_guest/local-2-0/b.jpg',
      ]);

      // Unrelated rows untouched.
      expect(downloaded.owner, isNull);
      expect(downloaded.syncState, TrailSyncState.synced);
      expect(otherAccount.owner, 'other-acct');
    });

    test('resets foreign server trail id and waypoint server ids to local ids '
        'so the drain creates them cleanly on the new server', () {
      final foreignRow = buildEntity(
        id: 'oldservertrail1',
        owner: null,
        localId: 'local-99-0',
        syncState: TrailSyncState.failed,
        localPhotos: ['/docs/unsynced/_guest/local-99-0/trail.jpg'],
        syncAttempts: 2,
      );
      foreignRow.photos = ['old_server_photo.jpg'];

      final wpWithKey = WaypointEntity(
        id: 'oldserverwp0001',
        localKey: 'local-99-1',
        name: 'Peak A',
        lat: 45.5,
        lon: 25.5,
        author: 'old-actor',
        photos: ['old_wp_photo.jpg'],
        localPhotos: [
          '/docs/unsynced/_guest/local-99-0/waypoints/local-99-1/w.jpg',
        ],
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
      );
      final wpWithoutKey = WaypointEntity(
        id: 'oldserverwp0002',
        localKey: null,
        name: 'Peak B',
        lat: 45.6,
        lon: 25.6,
        author: 'old-actor',
        photos: ['old_wp_photo2.jpg'],
        localPhotos: const [],
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
      );
      foreignRow.waypoints.addAll([wpWithKey, wpWithoutKey]);

      final updatedTrails = <TrailEntity>[];
      final updatedWaypoints = <WaypointEntity>[];

      final reassignedIds = reassignGuestTrailEntitiesToAccount(
        [foreignRow],
        accountId: 'user-new',
        authorActorId: 'actor-new',
        onUpdate: updatedTrails.add,
        onWaypointUpdate: updatedWaypoints.add,
      );

      expect(reassignedIds, ['local-99-0']);
      expect(updatedTrails, [foreignRow]);
      expect(foreignRow.id, 'local-99-0');
      expect(isLocalId(foreignRow.id), isTrue);
      expect(foreignRow.photos, isEmpty);
      expect(foreignRow.localPhotos, [
        '/docs/unsynced/_guest/local-99-0/trail.jpg',
      ]);
      expect(foreignRow.owner, 'user-new');
      expect(foreignRow.syncState, TrailSyncState.pending);

      expect(wpWithKey.id, 'local-99-1');
      expect(wpWithKey.localKey, 'local-99-1');
      expect(wpWithKey.photos, isEmpty);
      expect(wpWithKey.localPhotos, [
        '/docs/unsynced/_guest/local-99-0/waypoints/local-99-1/w.jpg',
      ]);

      expect(isLocalId(wpWithoutKey.id), isTrue);
      expect(wpWithoutKey.localKey, wpWithoutKey.id);
      expect(wpWithoutKey.photos, isEmpty);
      expect(updatedWaypoints, containsAll([wpWithKey, wpWithoutKey]));

      expect(
        hasKeylessPendingWaypoint(
          foreignRow.waypoints
              .map((w) => (id: w.id, localKey: w.localKey))
              .toList(),
        ),
        isFalse,
      );
    });

    test('localIdFilter reassigns only the targeted guest trail', () {
      final first = buildEntity(
        id: 'local-1-0',
        owner: null,
        localId: 'local-1-0',
        syncState: TrailSyncState.draft,
      );
      final second = buildEntity(
        id: 'local-2-0',
        owner: null,
        localId: 'local-2-0',
        syncState: TrailSyncState.pending,
      );

      final reassignedIds = reassignGuestTrailEntitiesToAccount(
        [first, second],
        accountId: 'user-42',
        authorActorId: 'actor-42',
        localIdFilter: 'local-2-0',
      );

      expect(reassignedIds, ['local-2-0']);
      expect(first.owner, isNull);
      expect(first.syncState, TrailSyncState.draft);
      expect(second.owner, 'user-42');
      expect(second.syncState, TrailSyncState.pending);
    });

    test('skips rows released from a different account while claiming null and same-account rows', () {
      final pureGuest = buildEntity(
        id: 'local-10-0',
        owner: null,
        localId: 'local-10-0',
        syncState: TrailSyncState.pending,
      );
      final fromSameAccount = buildEntity(
        id: 'local-11-0',
        owner: null,
        localId: 'local-11-0',
        syncState: TrailSyncState.pending,
      )..releasedFromAccountId = 'acct-a';
      final fromOtherAccount = buildEntity(
        id: 'local-12-0',
        owner: null,
        localId: 'local-12-0',
        syncState: TrailSyncState.pending,
      )..releasedFromAccountId = 'acct-b';

      final reassignedIds = reassignGuestTrailEntitiesToAccount(
        [pureGuest, fromSameAccount, fromOtherAccount],
        accountId: 'acct-a',
        authorActorId: 'actor-a',
      );

      expect(reassignedIds, ['local-10-0', 'local-11-0']);
      expect(pureGuest.owner, 'acct-a');
      expect(pureGuest.releasedFromAccountId, isNull);
      expect(fromSameAccount.owner, 'acct-a');
      expect(fromSameAccount.releasedFromAccountId, isNull);
      // Other account's released trail stays in "Ture fără cont" untouched.
      expect(fromOtherAccount.owner, isNull);
      expect(fromOtherAccount.releasedFromAccountId, 'acct-b');
    });

    test('preserves server trail and waypoint ids when same account reclaims a released row', () {
      final halfUploaded = buildEntity(
        id: 'serverTrailS123',
        owner: 'acct-a',
        localId: 'local-50-0',
        syncState: TrailSyncState.failed,
        syncAttempts: 2,
      )..photos = ['trail_photo_1.jpg'];

      final uploadedWp = WaypointEntity(
        id: 'serverWp0000001',
        localKey: 'local-50-1',
        name: 'Uploaded Refuge',
        lat: 45.5,
        lon: 25.5,
        author: 'actor-a',
        photos: ['wp_photo_1.jpg'],
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
      );
      final pendingWp = WaypointEntity(
        id: 'local-50-2',
        localKey: null,
        name: 'Pending Summit',
        lat: 45.6,
        lon: 25.6,
        author: 'actor-a',
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
      );
      halfUploaded.waypoints.addAll([uploadedWp, pendingWp]);

      // Release for acct-a (e.g. session expired).
      expect(releaseUnsyncedTrailEntitiesToGuest([halfUploaded], 'acct-a'), 1);
      expect(halfUploaded.owner, isNull);
      expect(halfUploaded.releasedFromAccountId, 'acct-a');

      // Different account acct-b must NOT reclaim it.
      expect(
        reassignGuestTrailEntitiesToAccount(
          [halfUploaded],
          accountId: 'acct-b',
          authorActorId: 'actor-b',
        ),
        isEmpty,
      );
      expect(halfUploaded.owner, isNull);
      expect(halfUploaded.id, 'serverTrailS123');

      // Same account acct-a signs back in and reclaims it -> keeps server ids.
      final updatedWaypoints = <WaypointEntity>[];
      final reassigned = reassignGuestTrailEntitiesToAccount(
        [halfUploaded],
        accountId: 'acct-a',
        authorActorId: 'actor-a',
        onWaypointUpdate: updatedWaypoints.add,
      );

      expect(reassigned, ['local-50-0']);
      expect(halfUploaded.owner, 'acct-a');
      expect(halfUploaded.releasedFromAccountId, isNull);
      expect(halfUploaded.id, 'serverTrailS123');
      expect(halfUploaded.photos, ['trail_photo_1.jpg']);
      expect(halfUploaded.syncState, TrailSyncState.pending);
      expect(halfUploaded.syncAttempts, 0);

      expect(uploadedWp.id, 'serverWp0000001');
      expect(uploadedWp.photos, ['wp_photo_1.jpg']);
      // Pending local waypoint still gets its localKey backfilled.
      expect(pendingWp.id, 'local-50-2');
      expect(pendingWp.localKey, 'local-50-2');
      expect(updatedWaypoints, [pendingWp]);
    });
  });

  group('PocketBase photo filename prefix matching (D2)', () {
    test('sanitizePocketBaseFileStem matches PocketBase inflector.Snakecase', () {
      expect(sanitizePocketBaseFileStem('/dir/IMG_1234.JPG'), 'img_1234');
      expect(sanitizePocketBaseFileStem('/dir/My Photo (1).jpeg'), 'my_photo_1');
      expect(sanitizePocketBaseFileStem('/dir/myTestPhoto.png'), 'my_test_photo');
      expect(sanitizePocketBaseFileStem('/dir/1_sunset.jpg'), '1_sunset');
      expect(sanitizePocketBaseFileStem('/dir/p1.jpg'), 'p1');
    });

    test('isLocalPhotoOnServer matches PocketBase _<random> suffix without '
        'false positives on numbered siblings', () {
      expect(
        isLocalPhotoOnServer(
          '/docs/unsynced/acct/local-1-1/IMG_1234.JPG',
          ['img_1234_a1b2c3d4e5.JPG'],
        ),
        isTrue,
      );
      expect(
        isLocalPhotoOnServer(
          '/docs/unsynced/acct/local-1-1/photo_1.jpg',
          ['photo_10_a1b2c3d4e5.jpg', 'photo_1_2_a1b2c3d4e5.jpg'],
        ),
        isFalse,
      );
      expect(
        isLocalPhotoOnServer(
          '/docs/unsynced/acct/local-1-1/photo_1.jpg',
          ['photo_10_a1b2c3d4e5.jpg', 'photo_1_a1b2c3d4e5.jpg'],
        ),
        isTrue,
      );
      // Short stem (< 3 chars) matches both mock `p1_<random>` and PocketBase's
      // 10-char padded `p1<10chars>_<10chars>`, but not `p10_<random>`.
      expect(
        isLocalPhotoOnServer('/dir/p1.jpg', ['p1_abc1234567.jpg']),
        isTrue,
      );
      expect(
        isLocalPhotoOnServer(
          '/dir/p1.jpg',
          ['p1abcdefghij_klmnopqrst.jpg'],
        ),
        isTrue,
      );
      expect(
        isLocalPhotoOnServer('/dir/p1.jpg', ['p10_abc1234567.jpg']),
        isFalse,
      );
    });
  });
}
