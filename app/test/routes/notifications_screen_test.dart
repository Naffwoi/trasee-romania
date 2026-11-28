import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/notifications/notification_bell.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/app_notification.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/notifications/notification_providers.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/routes/notifications_screen.dart';
import 'package:hiiko/util/account_gate.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  UserEntity? build() => _user;
}

class _StubPendingConsents extends PendingConsentsNotifier {
  _StubPendingConsents(this._pending);
  final List<String> _pending;

  @override
  List<String> build() => _pending;
}

class _StubUnreadCount extends UnreadNotificationCountNotifier {
  _StubUnreadCount(this._count);
  final int _count;

  @override
  Future<int> build() async => _count;
}

class _StubNotificationsNotifier extends NotificationsNotifier {
  _StubNotificationsNotifier(this._state);
  final NotificationsState _state;
  int markSeenCalls = 0;
  int refreshCalls = 0;

  @override
  Future<NotificationsState> build() async => _state;

  @override
  Future<void> markFirstPageSeen() async {
    markSeenCalls++;
  }

  @override
  Future<void> refresh() async {
    refreshCalls++;
    state = AsyncData(_state);
  }
}

UserEntity _signedInUser() => UserEntity(
  id: 'user-1',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-1',
  username: 'ion',
  preferredUsername: 'ion',
  email: 'ion@example.ro',
  iri: 'https://trasee.skillfy.ro/u/ion',
  serverUrl: 'https://trasee.skillfy.ro',
  created: DateTime(2026),
  updated: DateTime(2026),
);

Widget _wrapRouter({
  required GoRouter router,
  required UserEntity? user,
  int unreadCount = 0,
  List<String> pendingConsents = const [],
  AccountGateFn? accountGate,
  NotificationsNotifier Function()? notificationsBuilder,
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      authProvider.overrideWith(() => _StubAuth(user)),
      pendingConsentsProvider.overrideWith(
        () => _StubPendingConsents(pendingConsents),
      ),
      unreadNotificationCountProvider.overrideWith(
        () => _StubUnreadCount(unreadCount),
      ),
      if (notificationsBuilder != null)
        notificationsProvider.overrideWith(notificationsBuilder),
      routerProvider.overrideWithValue(router),
      if (accountGate != null) accountGateProvider.overrideWithValue(accountGate),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
    ),
  );
}

void main() {
  group('NotificationBell', () {
    testWidgets('hides dot when unread == 0 and shows 9px dot when unread > 0', (
      tester,
    ) async {
      final routerZero = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: NotificationBell()),
          ),
        ],
      );
      await tester.pumpWidget(
        _wrapRouter(router: routerZero, user: _signedInUser(), unreadCount: 0),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('notification-bell-dot')), findsNothing);
      expect(find.bySemanticsLabel('Notificări'), findsOneWidget);

      final routerUnread = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: NotificationBell()),
          ),
        ],
      );
      await tester.pumpWidget(
        _wrapRouter(
          router: routerUnread,
          user: _signedInUser(),
          unreadCount: 3,
        ),
      );
      await tester.pumpAndSettle();

      final dotFinder = find.byKey(const ValueKey('notification-bell-dot'));
      expect(dotFinder, findsOneWidget);
      expect(tester.getSize(dotFinder), const Size(9, 9));
      expect(find.bySemanticsLabel('Notificări (3)'), findsOneWidget);
    });

    testWidgets(
      'guest tap runs accountGate(AccountReason.community) and pushes /notifications only when allowed',
      (tester) async {
        final pushed = <String>[];
        AccountReason? capturedReason;
        var allowGate = false;

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: NotificationBell()),
            ),
            GoRoute(
              path: '/notifications',
              builder: (_, _) {
                pushed.add('/notifications');
                return const Scaffold(body: Text('Notif Dest'));
              },
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapRouter(
            router: router,
            user: null,
            accountGate: (context, ref, reason) async {
              capturedReason = reason;
              return allowGate;
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(NotificationBell));
        await tester.pumpAndSettle();
        expect(capturedReason, AccountReason.community);
        expect(pushed, isEmpty);

        allowGate = true;
        await tester.tap(find.byType(NotificationBell));
        await tester.pumpAndSettle();
        expect(pushed, ['/notifications']);
      },
    );

    testWidgets(
      'signed-in ready tap pushes /notifications directly without accountGate',
      (tester) async {
        var gateCalls = 0;
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: NotificationBell()),
            ),
            GoRoute(
              path: '/notifications',
              builder: (_, _) => const Scaffold(body: Text('Notif Dest')),
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapRouter(
            router: router,
            user: _signedInUser(),
            accountGate: (context, ref, reason) async {
              gateCalls++;
              return true;
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(NotificationBell));
        await tester.pumpAndSettle();

        expect(gateCalls, 0);
        expect(find.text('Notif Dest'), findsOneWidget);
      },
    );

    testWidgets(
      'signed-in with pending consents calls accountGate(AccountReason.community)',
      (tester) async {
        AccountReason? capturedReason;
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: NotificationBell()),
            ),
            GoRoute(
              path: '/notifications',
              builder: (_, _) => const Scaffold(body: Text('Notif Dest')),
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapRouter(
            router: router,
            user: _signedInUser(),
            pendingConsents: const ['privacy'],
            accountGate: (context, ref, reason) async {
              capturedReason = reason;
              return false;
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(NotificationBell));
        await tester.pumpAndSettle();

        expect(capturedReason, AccountReason.community);
        expect(find.text('Notif Dest'), findsNothing);
      },
    );
  });

  group('NotificationsScreen', () {
    testWidgets('shows Notificări title and empty state when items is empty', (
      tester,
    ) async {
      final stub = _StubNotificationsNotifier(const NotificationsState());
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const NotificationsScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapRouter(
          router: router,
          user: _signedInUser(),
          notificationsBuilder: () => stub,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Notificări'), findsOneWidget);
      expect(find.text('Nimic nou deocamdată.'), findsOneWidget);
      expect(stub.markSeenCalls, 0);
    });

    testWidgets(
      'renders rows with bold unread text, calls markFirstPageSeen on first frame, and tapping trail_like pushes /trail/abc',
      (tester) async {
        final stub = _StubNotificationsNotifier(
          NotificationsState(
            items: [
              AppNotification(
                id: 'n-1',
                type: AppNotificationType.trailLike,
                authorName: 'Ana',
                authorHandle: '@ana',
                authorAvatar: null,
                metadata: const {'trail_id': 'abc', 'trail_name': 'Vf. Omu'},
                seen: false,
                created: DateTime.now().subtract(const Duration(minutes: 5)),
              ),
              AppNotification(
                id: 'n-2',
                type: AppNotificationType.newFollower,
                authorName: 'Mihai',
                authorHandle: '@mihai',
                authorAvatar: null,
                metadata: const {'follower': '@mihai'},
                seen: true,
                created: DateTime.now().subtract(const Duration(hours: 2)),
              ),
            ],
          ),
        );

        String? pushedTrailId;
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const NotificationsScreen(),
            ),
            GoRoute(
              path: '/trail/:id',
              builder: (_, state) {
                pushedTrailId = state.pathParameters['id'];
                return Scaffold(body: Text('Trail $pushedTrailId'));
              },
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapRouter(
            router: router,
            user: _signedInUser(),
            notificationsBuilder: () => stub,
          ),
        );
        await tester.pumpAndSettle();

        expect(stub.markSeenCalls, 1);

        final unreadText = tester.widget<Text>(
          find.text('Ana ți-a dat Bravo la Vf. Omu'),
        );
        expect(unreadText.style?.fontWeight, FontWeight.bold);

        final seenText = tester.widget<Text>(
          find.text('Mihai te urmărește acum'),
        );
        expect(seenText.style?.fontWeight, isNot(FontWeight.bold));

        await tester.tap(find.text('Ana ți-a dat Bravo la Vf. Omu'));
        await tester.pumpAndSettle();

        expect(pushedTrailId, 'abc');
        expect(find.text('Trail abc'), findsOneWidget);
      },
    );

    testWidgets('pull-to-refresh triggers refresh() and markFirstPageSeen()', (
      tester,
    ) async {
      final stub = _StubNotificationsNotifier(
        NotificationsState(
          items: [
            AppNotification(
              id: 'n-1',
              type: AppNotificationType.trailComment,
              authorName: 'Ana',
              authorHandle: '@ana',
              authorAvatar: null,
              metadata: const {'trail_id': 't-1', 'trail_name': 'Făgăraș'},
              seen: false,
              created: DateTime.now().subtract(const Duration(minutes: 10)),
            ),
          ],
        ),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const NotificationsScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapRouter(
          router: router,
          user: _signedInUser(),
          notificationsBuilder: () => stub,
        ),
      );
      await tester.pumpAndSettle();
      expect(stub.markSeenCalls, 1);

      await tester.fling(
        find.text('Ana a scris la Făgăraș'),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();

      expect(stub.refreshCalls, 1);
      expect(stub.markSeenCalls, 2);
    });
  });
}
