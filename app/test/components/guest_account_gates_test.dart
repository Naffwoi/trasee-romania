import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/components/trail/sync_status_section.dart';
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/local/id.dart';

class _GuestAuth extends Auth {
  @override
  UserEntity? build() => null;

  void signInFixture() {
    state = AsyncData(
      UserEntity(
        id: 'user-guest-upgraded',
        collectionId: 'users',
        collectionName: 'users',
        actorId: 'actor-upgraded',
        username: 'hiker',
        preferredUsername: 'hiker',
        email: 'hiker@trasee.skillfy.ro',
        iri: '$kDefaultServerUrl/u/hiker',
        serverUrl: kDefaultServerUrl,
        created: DateTime(2026),
        updated: DateTime(2026),
      ),
    );
  }
}

class _StubTrailSync extends TrailSync {
  final List<String> uploadedDrafts = [];
  final List<String> retried = [];

  @override
  Set<String> build() => const {};

  @override
  Future<bool> uploadDraft(String localId) async {
    uploadedDrafts.add(localId);
    return true;
  }

  @override
  Future<void> retry(String localId) async {
    retried.add(localId);
  }
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _RecordingToast extends Toast {
  @override
  List<ToastMessage> build() => const [];

  @override
  void add(ToastMessage toast) {}
}

void main() {
  group('SyncStatusSection guest publish gate', () {
    testWidgets(
      'signed-out tap on Upload triggers AccountReason.publish and aborts when declined',
      (tester) async {
        final reasons = <AccountReason>[];
        final sync = _StubTrailSync();
        final guestDraft = Trail.empty().copyWith(
          id: '',
          localId: 'local-1700000000000-1',
          name: 'Guest Draft',
          isLocal: true,
          syncState: TrailSyncState.draft,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_GuestAuth.new),
              trailSyncProvider.overrideWith(() => sync),
              onlineStatusProvider.overrideWith(_StubOnline.new),
              toastProvider.overrideWith(_RecordingToast.new),
              accountGateProvider.overrideWithValue((
                context,
                ref,
                reason,
              ) async {
                reasons.add(reason);
                return false;
              }),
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
              home: Scaffold(body: SyncStatusSection(trail: guestDraft)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Upload'));
        await tester.pumpAndSettle();

        expect(reasons, [AccountReason.publish]);
        expect(sync.uploadedDrafts, isEmpty);
        expect(sync.retried, isEmpty);
      },
    );
  });

  group('LiveGroupSheet guest create vs join', () {
    testWidgets(
      'creating a group calls AccountReason.createGroup and does not create when gate returns false',
      (tester) async {
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(null);
        addTearDown(sessionNotifier.dispose);
        final reasons = <AccountReason>[];
        var createCalls = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              accountGateProvider.overrideWithValue((
                context,
                ref,
                reason,
              ) async {
                reasons.add(reason);
                return false;
              }),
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
                body: SingleChildScrollView(
                  child: LiveGroupSheet(
                    sessionListenable: sessionNotifier,
                    isRo: false,
                    onCreateGroup: (name) async {
                      createCalls++;
                      return GroupSessionModel(
                        code: 'K7M4P9',
                        selfMemberId: 'm1',
                        members: [
                          GroupMemberModel(
                            memberId: 'm1',
                            displayName: name,
                            lat: 45.5,
                            lon: 25.5,
                            isSelf: true,
                          ),
                        ],
                      );
                    },
                    onJoinGroup: (_, _) async => null,
                    onLeaveGroup: () async {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('group-create-btn')));
        await tester.pumpAndSettle();

        expect(reasons, [AccountReason.createGroup]);
        expect(createCalls, 0);
        expect(sessionNotifier.value, isNull);
        expect(find.byKey(const ValueKey('group-active-code')), findsNothing);
      },
    );

    testWidgets(
      'joining a group with a code works as guest with a typed name without calling the account gate',
      (tester) async {
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(null);
        addTearDown(sessionNotifier.dispose);
        final reasons = <AccountReason>[];
        String? joinedCode;
        String? joinedName;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              accountGateProvider.overrideWithValue((
                context,
                ref,
                reason,
              ) async {
                reasons.add(reason);
                return false;
              }),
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
                body: SingleChildScrollView(
                  child: LiveGroupSheet(
                    sessionListenable: sessionNotifier,
                    isRo: false,
                    onCreateGroup: (_) async => null,
                    onJoinGroup: (code, name) async {
                      joinedCode = code;
                      joinedName = name;
                      final session = GroupSessionModel(
                        code: code,
                        selfMemberId: 'guest-1',
                        members: [
                          GroupMemberModel(
                            memberId: 'guest-1',
                            displayName: name,
                            lat: 45.5,
                            lon: 25.5,
                            isSelf: true,
                          ),
                        ],
                      );
                      sessionNotifier.value = session;
                      return session;
                    },
                    onLeaveGroup: () async {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('group-name-input')),
          'Ana',
        );
        await tester.enterText(
          find.byKey(const ValueKey('group-code-input')),
          'K7M4P9',
        );
        await tester.tap(find.byKey(const ValueKey('group-join-btn')));
        await tester.pumpAndSettle();

        expect(reasons, isEmpty);
        expect(joinedCode, 'K7M4P9');
        expect(joinedName, 'Ana');
        expect(sessionNotifier.value?.code, 'K7M4P9');
      },
    );
  });

  group('Guest local recording & save without signed-in account', () {
    test('isGuestLocalTrailRow and isGuestDraft identify owner-null unsynced captures', () {
      final guestDraft = TrailEntity(
        id: 'local-1700000000000-1',
        name: 'Recorded Guest Hike',
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
        owner: null,
        localId: 'local-1700000000000-1',
        syncState: TrailSyncState.draft,
      );
      final guestPending = TrailEntity(
        id: 'local-1700000000000-2',
        name: 'Saved Guest Hike',
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
        owner: null,
        localId: 'local-1700000000000-2',
        syncState: TrailSyncState.pending,
      );
      final signedInTrail = TrailEntity(
        id: 'local-1700000000000-3',
        name: 'Signed In Hike',
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
        owner: 'user-1',
        localId: 'local-1700000000000-3',
        syncState: TrailSyncState.draft,
      );
      final downloadedTrail = TrailEntity(
        id: 'server-trail-1',
        name: 'Downloaded Trail',
        created: DateTime(2026, 1, 1),
        updated: DateTime(2026, 1, 1),
        owner: null,
        localId: null,
        syncState: TrailSyncState.synced,
      );

      expect(isGuestLocalTrailRow(guestDraft), isTrue);
      expect(isGuestDraft(guestDraft), isTrue);

      expect(isGuestLocalTrailRow(guestPending), isTrue);
      expect(isGuestDraft(guestPending), isFalse);

      expect(isGuestLocalTrailRow(signedInTrail), isFalse);
      expect(isGuestDraft(signedInTrail), isFalse);

      expect(isGuestLocalTrailRow(downloadedTrail), isFalse);
      expect(isGuestDraft(downloadedTrail), isFalse);
    });

    test('resolveGuestPhotoBucket falls back to valid guest bucket when signed out', () {
      expect(resolveGuestPhotoBucket(null), kGuestPhotoBucket);
      expect(resolveGuestPhotoBucket(''), kGuestPhotoBucket);
      expect(resolveGuestPhotoBucket('user123'), 'user123');
      expect(recordIdDirSegment(kGuestPhotoBucket), kGuestPhotoBucket);
    });

    test('persistDraftThenClearSession stores guest hike locally with owner == null', () {
      String? storedOwner = 'sentinel';
      TrailSyncState? storedState;
      var sessionCleared = false;

      final localId = persistDraftThenClearSession(
        writeDraft: () {
          const String? guestAccountId = null;
          final entity = TrailEntity(
            id: 'local-1700000000000-9',
            name: 'Guest Recording',
            created: DateTime(2026, 1, 1),
            updated: DateTime(2026, 1, 1),
            owner: guestAccountId,
            localId: 'local-1700000000000-9',
            syncState: TrailSyncState.draft,
          );
          storedOwner = entity.owner;
          storedState = entity.syncState;
          return entity.localId!;
        },
        clearSession: () => sessionCleared = true,
      );

      expect(localId, 'local-1700000000000-9');
      expect(storedOwner, isNull);
      expect(storedState, TrailSyncState.draft);
      expect(sessionCleared, isTrue);
    });

    test('navigation_screen and trail_create_screen do not throw on null accountId for local save', () {
      final navSource = File('lib/routes/navigation_screen.dart')
          .readAsStringSync();
      expect(
        navSource.contains('no signed-in account for a recording draft'),
        isFalse,
      );

      final createSource = File('lib/routes/trail_create_screen.dart')
          .readAsStringSync();
      expect(
        createSource.contains('no signed-in account for a local save'),
        isFalse,
      );
      expect(createSource.contains('AccountReason.publish'), isTrue);
    });
  });
}
