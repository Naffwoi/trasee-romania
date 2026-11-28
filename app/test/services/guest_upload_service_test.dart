import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/services/guest_upload_service.dart';
import 'package:hiiko/util/app_config.dart';

class _FakeGuestTrailRecord {
  _FakeGuestTrailRecord({
    required this.trail,
    this.syncState = TrailSyncState.draft,
  }) : localPhotos = List<String>.from(trail.localPhotos);

  final Trail trail;
  final List<String> localPhotos;
  String? owner;
  String? authorActorId;
  TrailSyncState syncState;
  bool deleted = false;
}

class _FakeGuestTrailRepository implements GuestTrailRepository {
  _FakeGuestTrailRepository(List<Trail> initialTrails)
    : records = [
        for (final t in initialTrails)
          _FakeGuestTrailRecord(trail: t, syncState: t.syncState),
      ];

  final List<_FakeGuestTrailRecord> records;
  int drainTriggerCount = 0;

  @override
  Future<List<Trail>> findUnsyncedGuestTrails({String? forAccountId}) async {
    return records
        .where(
          (r) =>
              !r.deleted &&
              r.owner == null &&
              r.syncState != TrailSyncState.synced,
        )
        .map((r) => r.trail)
        .toList();
  }

  @override
  Future<List<String>> reassignAllToAccount({
    required String accountId,
    required String authorActorId,
  }) async {
    final reassigned = <String>[];
    for (final record in records) {
      if (record.deleted || record.owner != null) continue;
      if (record.syncState == TrailSyncState.synced) continue;
      final localId = record.trail.localId;
      if (localId == null || localId.isEmpty) continue;
      record.owner = accountId;
      record.authorActorId = authorActorId;
      if (record.syncState != TrailSyncState.draft) {
        record.syncState = TrailSyncState.pending;
      }
      reassigned.add(localId);
    }
    return reassigned;
  }

  @override
  Future<bool> reassignSingleToAccount({
    required String localId,
    required String accountId,
    required String authorActorId,
  }) async {
    for (final record in records) {
      if (record.deleted || record.owner != null) continue;
      if (record.trail.localId != localId) continue;
      record.owner = accountId;
      record.authorActorId = authorActorId;
      if (record.syncState != TrailSyncState.draft) {
        record.syncState = TrailSyncState.pending;
      }
      return true;
    }
    return false;
  }

  @override
  Future<void> triggerSyncDrain() async {
    drainTriggerCount++;
  }
}

class _SignedInStubAuth extends Auth {
  _SignedInStubAuth([this._userId = 'user-42']);
  final String _userId;

  @override
  UserEntity? build() => UserEntity(
    id: _userId,
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'actor-$_userId',
    username: 'drumeț',
    preferredUsername: 'drumet',
    email: 'drumet@trasee.skillfy.ro',
    iri: '$kDefaultServerUrl/u/drumet',
    serverUrl: kDefaultServerUrl,
    created: DateTime(2026, 1, 1),
    updated: DateTime(2026, 1, 1),
    avatar: null,
  );
}

Trail _guestTrail(
  int index, {
  TrailSyncState syncState = TrailSyncState.pending,
}) => Trail.empty().copyWith(
  id: '',
  localId: 'local-1700000000000-$index',
  name: 'Guest Hike $index',
  isLocal: true,
  syncState: syncState,
  localPhotos: ['/docs/unsynced/_guest/local-1700000000000-$index/photo.jpg'],
);

void main() {
  setUp(resetGuestUploadPromptState);

  group('GuestUploadService reassignment (unit)', () {
    test('reassigns all N guest rows to owner + pending, deletes nothing, '
        'keeps photo paths, and triggers trailSyncProvider drain', () async {
      final repo = _FakeGuestTrailRepository([
        _guestTrail(1),
        _guestTrail(2),
        _guestTrail(3),
      ]);
      final service = GuestUploadService(repo);

      int? promptedCount;
      final result = await service.promptAndUpload(
        accountId: 'user-42',
        authorActorId: 'actor-42',
        confirmUpload: (count) async {
          promptedCount = count;
          return true;
        },
      );

      expect(promptedCount, 3);
      expect(result.prompted, isTrue);
      expect(result.accepted, isTrue);
      expect(result.totalFound, 3);
      expect(result.uploadedCount, 3);
      expect(result.failedCount, 0);
      expect(repo.drainTriggerCount, 1);

      for (var i = 0; i < repo.records.length; i++) {
        final record = repo.records[i];
        expect(record.deleted, isFalse);
        expect(record.owner, 'user-42');
        expect(record.authorActorId, 'actor-42');
        expect(record.syncState, TrailSyncState.pending);
        expect(record.localPhotos, [
          '/docs/unsynced/_guest/local-1700000000000-${i + 1}/photo.jpg',
        ]);
      }
      expect(await service.findGuestTrails(), isEmpty);
    });

    test(
      'leaves trails untouched and skips drain when user picks Later',
      () async {
        final repo = _FakeGuestTrailRepository([
          _guestTrail(1),
          _guestTrail(2),
        ]);
        final service = GuestUploadService(repo);

        final result = await service.promptAndUpload(
          accountId: 'user-42',
          authorActorId: 'actor-42',
          confirmUpload: (_) async => false,
        );

        expect(result.prompted, isTrue);
        expect(result.accepted, isFalse);
        expect(result.totalFound, 2);
        expect(result.uploadedCount, 0);
        expect(result.failedCount, 0);
        expect(repo.drainTriggerCount, 0);
        expect(
          repo.records.every(
            (r) =>
                !r.deleted &&
                r.owner == null &&
                r.syncState == TrailSyncState.pending,
          ),
          isTrue,
        );
      },
    );

    test('does not prompt or drain when 0 guest trails exist', () async {
      final repo = _FakeGuestTrailRepository(const []);
      final service = GuestUploadService(repo);
      var promptCalled = false;

      final result = await service.promptAndUpload(
        accountId: 'user-42',
        authorActorId: 'actor-42',
        confirmUpload: (_) async {
          promptCalled = true;
          return true;
        },
      );

      expect(promptCalled, isFalse);
      expect(result.prompted, isFalse);
      expect(result.totalFound, 0);
      expect(result.uploadedCount, 0);
      expect(repo.drainTriggerCount, 0);
    });

    test(
      'uploadSingle reassigns only the targeted localId and triggers drain',
      () async {
        final repo = _FakeGuestTrailRepository([
          _guestTrail(1),
          _guestTrail(2),
        ]);
        final service = GuestUploadService(repo);

        final ok = await service.uploadSingle(
          localId: 'local-1700000000000-2',
          accountId: 'user-42',
          authorActorId: 'actor-42',
        );

        expect(ok, isTrue);
        expect(repo.drainTriggerCount, 1);
        expect(repo.records[0].owner, isNull);
        expect(repo.records[0].syncState, TrailSyncState.pending);
        expect(repo.records[1].owner, 'user-42');
        expect(repo.records[1].syncState, TrailSyncState.pending);
        expect(repo.records[1].deleted, isFalse);
      },
    );

    test(
      'preserves draft state on draft guest rows during uploadAll',
      () async {
        final repo = _FakeGuestTrailRepository([
          _guestTrail(1, syncState: TrailSyncState.draft),
          _guestTrail(2, syncState: TrailSyncState.failed),
        ]);
        final service = GuestUploadService(repo);

        final result = await service.uploadAll(
          accountId: 'user-42',
          authorActorId: 'actor-42',
        );

        expect(result.uploadedCount, 2);
        expect(repo.records[0].owner, 'user-42');
        expect(repo.records[0].syncState, TrailSyncState.draft);
        expect(repo.records[1].owner, 'user-42');
        expect(repo.records[1].syncState, TrailSyncState.pending);
      },
    );
  });

  group('promptAndUploadGuestTrails dialog (widget)', () {
    testWidgets('shows pluralized prompt and reassigns + drains on Save them', (
      tester,
    ) async {
      final repo = _FakeGuestTrailRepository([_guestTrail(1), _guestTrail(2)]);
      final service = GuestUploadService(repo);
      GuestUploadResult? capturedResult;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_SignedInStubAuth.new),
            guestUploadServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () async {
                    capturedResult = await promptAndUploadGuestTrails(
                      context,
                      ref,
                      force: true,
                    );
                  },
                  child: const Text('Trigger'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Trigger'));
      await tester.pumpAndSettle();

      expect(find.text('Save your hikes to your account?'), findsOneWidget);
      expect(
        find.text('You recorded 2 hikes without an account.'),
        findsOneWidget,
      );
      expect(find.text('Save them'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('guest-upload-yes-btn')));
      await tester.pumpAndSettle();

      expect(capturedResult?.uploadedCount, 2);
      expect(repo.drainTriggerCount, 1);
      expect(
        repo.records.every(
          (r) => r.owner == 'user-42' && r.syncState == TrailSyncState.pending,
        ),
        isTrue,
      );
    });

    testWidgets('tapping Later closes dialog and leaves trails untouched', (
      tester,
    ) async {
      final repo = _FakeGuestTrailRepository([_guestTrail(1)]);
      final service = GuestUploadService(repo);
      GuestUploadResult? capturedResult;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_SignedInStubAuth.new),
            guestUploadServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () async {
                    capturedResult = await promptAndUploadGuestTrails(
                      context,
                      ref,
                      force: true,
                    );
                  },
                  child: const Text('Trigger'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Trigger'));
      await tester.pumpAndSettle();

      expect(
        find.text('You recorded 1 hike without an account.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('guest-upload-later-btn')));
      await tester.pumpAndSettle();

      expect(capturedResult?.prompted, isTrue);
      expect(capturedResult?.accepted, isFalse);
      expect(capturedResult?.uploadedCount, 0);
      expect(repo.drainTriggerCount, 0);
      expect(repo.records.single.owner, isNull);
    });

    testWidgets(
      'tapping Later persists guestUploadDismissedFor and suppresses prompt on next launch for that account, but still prompts for another account or after upload',
      (tester) async {
        final dismissalStore = InMemoryGuestUploadDismissalStore();
        final repo = _FakeGuestTrailRepository([_guestTrail(1)]);
        final service = GuestUploadService(repo);
        GuestUploadResult? capturedResult;

        Future<void> pumpHarness(String userId) async {
          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [
                authProvider.overrideWith(() => _SignedInStubAuth(userId)),
                guestUploadServiceProvider.overrideWithValue(service),
                guestUploadDismissalStoreProvider.overrideWithValue(
                  dismissalStore,
                ),
              ],
              child: MaterialApp(
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                home: Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => Column(
                      children: [
                        ElevatedButton(
                          onPressed: () async {
                            capturedResult = await promptAndUploadGuestTrails(
                              context,
                              ref,
                            );
                          },
                          child: const Text('Trigger'),
                        ),
                        ElevatedButton(
                          onPressed: () async {
                            await uploadAllGuestTrailsForCurrentUser(ref);
                          },
                          child: const Text('UploadFromLibrary'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        // First launch as user-42: dialog appears, tap Later.
        await pumpHarness('user-42');
        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();
        expect(find.text('Save your hikes to your account?'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('guest-upload-later-btn')));
        await tester.pumpAndSettle();
        expect(dismissalStore.readDismissedAccountId(), 'user-42');

        // Simulate next app launch (clear in-memory guard, rebuild ProviderScope).
        resetGuestUploadPromptState();
        await pumpHarness('user-42');
        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();
        expect(find.text('Save your hikes to your account?'), findsNothing);
        expect(capturedResult?.prompted, isFalse);

        // Different account (user-99): prompt IS offered.
        resetGuestUploadPromptState();
        await pumpHarness('user-99');
        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();
        expect(find.text('Save your hikes to your account?'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('guest-upload-later-btn')));
        await tester.pumpAndSettle();
        expect(dismissalStore.readDismissedAccountId(), 'user-99');

        // Upload from library for user-99 clears dismissal for user-99.
        await tester.tap(find.text('UploadFromLibrary'));
        await tester.pumpAndSettle();
        expect(dismissalStore.readDismissedAccountId(), isNull);
      },
    );

    test('mapOverlaysJson helper reads and writes guestUploadDismissedFor without clobbering other overlay keys', () {
      const initial = '{"satelliteDate":"2026-01-01","salvamont":true}';
      final updated = withGuestUploadDismissedForJson(initial, 'acct-42');
      expect(readGuestUploadDismissedForJson(updated), 'acct-42');
      expect(updated, contains('"satelliteDate":"2026-01-01"'));
      expect(updated, contains('"salvamont":true'));

      final cleared = withGuestUploadDismissedForJson(updated, null);
      expect(readGuestUploadDismissedForJson(cleared), isNull);
      expect(cleared, contains('"satelliteDate":"2026-01-01"'));
    });

    testWidgets(
      'does not save dismissal or mark handled when context unmounts before dialog shows',
      (tester) async {
        final dismissalStore = InMemoryGuestUploadDismissalStore();
        final gate = Completer<void>();
        final repo = _GatedGuestTrailRepository([_guestTrail(1)], gate);
        final service = GuestUploadService(repo);
        GuestUploadResult? firstResult;

        final showChild = ValueNotifier<bool>(true);
        addTearDown(showChild.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_SignedInStubAuth.new),
              guestUploadServiceProvider.overrideWithValue(service),
              guestUploadDismissalStoreProvider.overrideWithValue(
                dismissalStore,
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: Scaffold(
                body: ValueListenableBuilder<bool>(
                  valueListenable: showChild,
                  builder: (context, visible, _) {
                    if (!visible) return const SizedBox.shrink();
                    return Consumer(
                      builder: (childCtx, ref, _) => ElevatedButton(
                        onPressed: () async {
                          firstResult = await promptAndUploadGuestTrails(
                            childCtx,
                            ref,
                          );
                        },
                        child: const Text('Trigger'),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Start prompt (blocked inside findUnsyncedGuestTrails).
        await tester.tap(find.text('Trigger'));
        await tester.pump();

        // Unmount the child context BEFORE the async lookup completes.
        showChild.value = false;
        await tester.pump();

        // Release the lookup: confirmUpload sees !context.mounted and never shows a dialog.
        gate.complete();
        await tester.pumpAndSettle();

        expect(firstResult?.prompted, isFalse);
        expect(dismissalStore.readDismissedAccountId(), isNull);

        // Re-mount and trigger again: dialog MUST still appear because user never answered.
        showChild.value = true;
        await tester.pumpAndSettle();
        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();

        expect(find.text('Save your hikes to your account?'), findsOneWidget);
      },
    );

    testWidgets(
      'dismissing dialog via barrier tap without answering does not persist Later dismissal',
      (tester) async {
        final dismissalStore = InMemoryGuestUploadDismissalStore();
        final repo = _FakeGuestTrailRepository([_guestTrail(1)]);
        final service = GuestUploadService(repo);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_SignedInStubAuth.new),
              guestUploadServiceProvider.overrideWithValue(service),
              guestUploadDismissalStoreProvider.overrideWithValue(
                dismissalStore,
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    onPressed: () async {
                      await promptAndUploadGuestTrails(context, ref);
                    },
                    child: const Text('Trigger'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();
        expect(find.text('Save your hikes to your account?'), findsOneWidget);

        // Tap outside dialog (barrier) so showDialog resolves to null.
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();

        expect(find.text('Save your hikes to your account?'), findsNothing);
        expect(dismissalStore.readDismissedAccountId(), isNull);
      },
    );
  });
}

class _GatedGuestTrailRepository extends _FakeGuestTrailRepository {
  _GatedGuestTrailRepository(super.initialTrails, this._gate);
  final Completer<void> _gate;

  @override
  Future<List<Trail>> findUnsyncedGuestTrails({String? forAccountId}) async {
    await _gate.future;
    return super.findUnsyncedGuestTrails(forAccountId: forAccountId);
  }
}
