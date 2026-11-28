import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/group_session_store.dart';

Widget _wrap(LiveGroupSheet sheet) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('ro'),
  home: Scaffold(body: SingleChildScrollView(child: sheet)),
);

AppLocalizations _ro() => lookupAppLocalizations(const Locale('ro'));

void main() {
  group('LiveGroupSheet Wave F (B2)', () {
    testWidgets('join 404 shows "group ended" and creates no Bluetooth group', (
      tester,
    ) async {
      final session = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            initialDisplayName: 'Grigore',
            onCreateGroup: (_) async => null,
            onJoinGroup: (_, _) async =>
                throw const GroupActionException(GroupErrorKind.expired),
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('group-code-input')),
        'K7P42X9M',
      );
      await tester.tap(find.byKey(const ValueKey('group-join-btn')));
      await tester.pumpAndSettle();

      expect(session.value, isNull);
      expect(find.text(_ro().group_expired), findsOneWidget);
      expect(find.text('K7P42X9M'), findsOneWidget, reason: 'input kept');
    });

    testWidgets('a raw 404 DioException is classified the same way', (
      tester,
    ) async {
      final session = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(session.dispose);
      final ro = RequestOptions(path: '/live/groups/K7P42X9M/join');
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            initialDisplayName: 'Grigore',
            onCreateGroup: (_) async => null,
            onJoinGroup: (_, _) async => throw DioException(
              requestOptions: ro,
              type: DioExceptionType.badResponse,
              response: Response<Object?>(requestOptions: ro, statusCode: 404),
            ),
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('group-code-input')),
        'K7P42X9M',
      );
      await tester.tap(find.byKey(const ValueKey('group-join-btn')));
      await tester.pumpAndSettle();
      expect(session.value, isNull);
      expect(find.text(_ro().group_expired), findsOneWidget);
    });

    testWidgets('create failing with a server error shows an error, no group', (
      tester,
    ) async {
      final session = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            initialDisplayName: 'Grigore',
            onBeforeCreateGroup: (_) async => true,
            onCreateGroup: (_) async =>
                throw const GroupActionException(GroupErrorKind.other),
            onJoinGroup: (_, _) async => null,
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('group-create-btn')));
      await tester.pumpAndSettle();

      expect(session.value, isNull);
      expect(find.byKey(const ValueKey('group-create-error')), findsOneWidget);
      expect(find.text(_ro().something_went_wrong), findsOneWidget);
    });

    testWidgets('a Bluetooth-only result says so', (tester) async {
      final session = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            initialDisplayName: 'Grigore',
            onBeforeCreateGroup: (_) async => true,
            onCreateGroup: (_) async {
              const s = GroupSessionModel(
                code: 'K7P42X9M',
                selfMemberId: 'a1b2c3d4e5f6',
                isOfflineBleGroup: true,
              );
              session.value = s;
              return s;
            },
            onJoinGroup: (_, _) async => null,
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('group-create-btn')));
      await tester.pumpAndSettle();
      expect(find.text(_ro().group_offline_fallback), findsOneWidget);
    });

    testWidgets('rejoin button joins the last group with one tap', (
      tester,
    ) async {
      final session = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(session.dispose);
      String? joined;
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            initialDisplayName: 'Grigore',
            rejoinCode: 'C7QU5H47',
            onCreateGroup: (_) async => null,
            onJoinGroup: (code, _) async {
              joined = code;
              final s = GroupSessionModel(
                code: code,
                selfMemberId: 'a1b2c3d4e5f6',
              );
              session.value = s;
              return s;
            },
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('group-rejoin-last-btn'));
      expect(btn, findsOneWidget);
      expect(find.text(_ro().group_rejoin_last('C7QU 5H47')), findsOneWidget);
      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(joined, 'C7QU5H47');
      expect(btn, findsNothing);
    });

    testWidgets('waiting for network is shown on the code card', (tester) async {
      final session = ValueNotifier<GroupSessionModel?>(
        const GroupSessionModel(
          code: 'K7P42X9M',
          selfMemberId: 'a1b2c3d4e5f6',
          hasMembersSnapshot: false,
        ),
      );
      final waiting = ValueNotifier<bool>(true);
      addTearDown(session.dispose);
      addTearDown(waiting.dispose);
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            waitingForNetworkListenable: waiting,
            onCreateGroup: (_) async => null,
            onJoinGroup: (_, _) async => null,
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('group-waiting-network')), findsOneWidget);
      expect(find.text(_ro().group_waiting_network), findsOneWidget);

      waiting.value = false;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('group-waiting-network')), findsNothing);
    });
  });

  group('LiveGroupSheet last seen (B3)', () {
    testWidgets('a member not seen for 7 min is grey with "văzut acum 7 min"', (
      tester,
    ) async {
      final now = DateTime.utc(2026, 11, 21, 12, 20);
      final session = ValueNotifier<GroupSessionModel?>(
        GroupSessionModel(
          code: 'K7P42X9M',
          selfMemberId: 'a1b2c3d4e5f6',
          members: <GroupMemberModel>[
            GroupMemberModel(
              memberId: 'b1b2c3d4e5f6',
              displayName: 'Maria',
              lat: 45.4401,
              lon: 25.55,
              updatedAt: now.subtract(const Duration(minutes: 7)),
            ),
            GroupMemberModel(
              memberId: 'c1b2c3d4e5f6',
              displayName: 'Vlad',
              lat: 45.4401,
              lon: 25.55,
              updatedAt: now.subtract(const Duration(minutes: 1)),
            ),
          ],
        ),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            clock: () => now,
            onCreateGroup: (_) async => null,
            onJoinGroup: (_, _) async => null,
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining(_ro().group_member_last_seen(7)),
        findsOneWidget,
      );
      final grey = tester.widget<Opacity>(
        find.byKey(const ValueKey('group-member-b1b2c3d4e5f6')),
      );
      expect(grey.opacity, 0.5);
      final fresh = tester.widget<Opacity>(
        find.byKey(const ValueKey('group-member-c1b2c3d4e5f6')),
      );
      expect(fresh.opacity, 1.0);
    });
  });
}
