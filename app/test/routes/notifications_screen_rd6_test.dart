import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/app_notification.dart';
import 'package:hiiko/provider/notifications/notification_providers.dart';
import 'package:hiiko/routes/notifications_screen.dart';
import 'package:hiiko/theme/theme.dart';

class _StubNotificationsNotifier extends NotificationsNotifier {
  _StubNotificationsNotifier(this._state);
  final NotificationsState _state;

  @override
  Future<NotificationsState> build() async => _state;

  @override
  Future<void> markFirstPageSeen() async {}

  @override
  Future<void> refresh() async {
    state = AsyncData(_state);
  }
}

void main() {
  final fixedNow = DateTime(2026, 11, 26, 15, 0);

  AppNotification makeNotif({
    required String id,
    required AppNotificationType type,
    required String author,
    required DateTime created,
    bool seen = false,
  }) => AppNotification(
    id: id,
    type: type,
    authorName: author,
    authorHandle: '@${author.toLowerCase()}',
    authorAvatar: null,
    metadata: const {'trail_id': 'trail-1', 'trail_name': 'Vf. Negoiu'},
    seen: seen,
    created: created,
  );

  group('classifyNotificationDate & groupNotificationsByDate', () {
    test('buckets today, thisWeek (1..6 days ago), and earlier (7+ days ago)', () {
      expect(
        classifyNotificationDate(
          DateTime(2026, 11, 26, 0, 5),
          now: fixedNow,
        ),
        NotificationDateBucket.today,
      );
      expect(
        classifyNotificationDate(
          DateTime(2026, 11, 25, 23, 50),
          now: fixedNow,
        ),
        NotificationDateBucket.thisWeek,
      );
      expect(
        classifyNotificationDate(
          DateTime(2026, 11, 20, 8, 0),
          now: fixedNow,
        ),
        NotificationDateBucket.thisWeek,
      );
      expect(
        classifyNotificationDate(
          DateTime(2026, 11, 19, 23, 59),
          now: fixedNow,
        ),
        NotificationDateBucket.earlier,
      );
    });

    test('omits empty sections and preserves order inside each section', () {
      final items = [
        makeNotif(
          id: 't1',
          type: AppNotificationType.trailLike,
          author: 'Ana',
          created: DateTime(2026, 11, 26, 14, 0),
        ),
        makeNotif(
          id: 'e1',
          type: AppNotificationType.newFollower,
          author: 'Dan',
          created: DateTime(2026, 11, 10, 12, 0),
        ),
      ];
      final sections = groupNotificationsByDate(items, now: fixedNow);
      expect(sections.map((s) => s.bucket).toList(), [
        NotificationDateBucket.today,
        NotificationDateBucket.earlier,
      ]);
      expect(sections[0].items.map((e) => e.id), ['t1']);
      expect(sections[1].items.map((e) => e.id), ['e1']);
    });
  });

  group('NotificationsScreen E11 restyle & date grouping', () {
    Widget wrap({
      required List<AppNotification> items,
      ThemeMode themeMode = ThemeMode.light,
      double textScale = 1.0,
    }) {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => NotificationsScreen(now: () => fixedNow),
          ),
          GoRoute(
            path: '/trail/:id',
            builder: (_, state) =>
                Scaffold(body: Text('trail-${state.pathParameters['id']}')),
          ),
        ],
      );
      return ProviderScope(
        overrides: [
          notificationsProvider.overrideWith(
            () => _StubNotificationsNotifier(NotificationsState(items: items)),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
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

    testWidgets(
      'groups notifications under Astăzi, Săptămâna aceasta, and Mai devreme with back button tooltip',
      (tester) async {
        await tester.pumpWidget(
          wrap(
            items: [
              makeNotif(
                id: 'n-today',
                type: AppNotificationType.trailLike,
                author: 'Ana',
                created: DateTime(2026, 11, 26, 14, 30),
                seen: false,
              ),
              makeNotif(
                id: 'n-week',
                type: AppNotificationType.trailComment,
                author: 'Radu',
                created: DateTime(2026, 11, 23, 10, 0),
                seen: true,
              ),
              makeNotif(
                id: 'n-earlier',
                type: AppNotificationType.newFollower,
                author: 'Elena',
                created: DateTime(2026, 11, 1, 9, 0),
                seen: true,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final backBtn = find.byKey(const Key('notifications-back-btn'));
        expect(backBtn, findsOneWidget);
        expect(
          tester.widget<IconButton>(
            find.descendant(of: backBtn, matching: find.byType(IconButton)),
          ).tooltip,
          'Înapoi',
        );

        expect(find.byKey(const Key('notifications-group-today')), findsOneWidget);
        expect(find.byKey(const Key('notifications-group-week')), findsOneWidget);
        expect(find.byKey(const Key('notifications-group-earlier')), findsOneWidget);
        expect(find.text('Astăzi'), findsOneWidget);
        expect(find.text('Săptămâna aceasta'), findsOneWidget);
        expect(find.text('Mai devreme'), findsOneWidget);

        // Verify vertical ordering: Astăzi above Săptămâna aceasta above Mai devreme.
        final yToday = tester.getTopLeft(find.text('Astăzi')).dy;
        final yWeek = tester.getTopLeft(find.text('Săptămâna aceasta')).dy;
        final yEarlier = tester.getTopLeft(find.text('Mai devreme')).dy;
        expect(yToday, lessThan(yWeek));
        expect(yWeek, lessThan(yEarlier));
      },
    );

    testWidgets(
      'renders cleanly at 320x568 @ 1.3x in both light and dark modes without overflow',
      (tester) async {
        const smallSize = Size(320, 568);
        tester.view.physicalSize = smallSize;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final sampleItems = [
          makeNotif(
            id: 'n-1',
            type: AppNotificationType.trailLike,
            author: 'Alexandru Popescu',
            created: DateTime(2026, 11, 26, 14, 0),
          ),
          makeNotif(
            id: 'n-2',
            type: AppNotificationType.summitLogCreate,
            author: 'Maria Ionescu',
            created: DateTime(2026, 11, 24, 12, 0),
            seen: true,
          ),
          makeNotif(
            id: 'n-3',
            type: AppNotificationType.newFollower,
            author: 'Cristian',
            created: DateTime(2026, 10, 15, 9, 0),
            seen: true,
          ),
        ];

        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            wrap(
              items: sampleItems,
              themeMode: mode,
              textScale: 1.3,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
