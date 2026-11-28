import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/routes/incoming_sos_screen.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubLiveOutbox extends LiveOutboxNotifier {
  @override
  LiveOutboxState build() => const LiveOutboxState();
}

class _FakeAlarm implements SosAlarm {
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> setLockScreen(bool show) async {}
  @override
  Future<void> requestDismissKeyguard() async {}
  @override
  Future<bool> canUseFullScreenIntent() async => true;
}

const _incomingAna = IncomingSos(
  id: 'csos:0123456789abcdef',
  name: 'Ana',
  lat: 45.4900,
  lon: 25.5900,
  source: IncomingSosSource.server,
  reason: 'injury',
  distanceM: 1250,
  message: 'glezna',
);

GoRouter _buildShellRouter({VoidCallback? onUnderlyingTap}) {
  return GoRouter(
    initialLocation: '/map',
    routes: [
      ShellRoute(
        builder: (context, state, child) => HiikoLayout(child: child),
        routes: [
          GoRoute(
            path: '/map',
            builder: (context, state) => Center(
              child: ElevatedButton(
                key: const ValueKey('underlying-map-btn'),
                onPressed: onUnderlyingTap,
                child: const Text('Map Body'),
              ),
            ),
          ),
          GoRoute(
            path: '/community',
            builder: (context, state) => const Center(
              child: Text('Community Body'),
            ),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const Center(
              child: Text('Profile Body'),
            ),
          ),
        ],
      ),
      GoRoute(
        path: IncomingSosScreen.routePath,
        builder: buildIncomingSosRoute,
      ),
    ],
  );
}

Future<void> _pumpShell(
  WidgetTester tester, {
  required IncomingSosBus bus,
  required GoRouter router,
  DevicePosition? userPos,
  double textScale = 1.0,
  TargetPlatform platform = TargetPlatform.android,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        routerProvider.overrideWithValue(router),
        authProvider.overrideWith(_StubAuth.new),
        onlineStatusProvider.overrideWith(_StubOnline.new),
        liveOutboxProvider.overrideWith(_StubLiveOutbox.new),
        incomingSosBusProvider.overrideWithValue(bus),
        incomingSosLastPositionProvider.overrideWithValue(() async => userPos),
        sosAlarmProvider.overrideWithValue(_FakeAlarm()),
        sosNotificationCancellerProvider.overrideWithValue((_) async {}),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: ThemeData(platform: platform),
        locale: const Locale('ro'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, inner) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: inner!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('IncomingSosMapPopup in HiikoLayout (RD5-2)', () {
    testWidgets(
      'appears non-modal on incoming SOS, shows distance + direction, survives tab switches, and is ONLY dismissed by Nu pot ajuta acum',
      (tester) async {
        var underlyingTaps = 0;
        final bus = IncomingSosBus();
        addTearDown(bus.dispose);
        final router = _buildShellRouter(
          onUnderlyingTap: () => underlyingTaps++,
        );
        addTearDown(router.dispose);

        await _pumpShell(
          tester,
          bus: bus,
          router: router,
          userPos: (lat: 45.4800, lon: 25.5800), // NE towards 45.49, 25.59
        );

        expect(find.byKey(const ValueKey('incoming-sos-map-popup')), findsNothing);

        // Emit incoming SOS on the bus.
        bus.add(_incomingAna);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('incoming-sos-map-popup')),
          findsOneWidget,
        );
        expect(find.text('Alertă SOS în apropiere'), findsOneWidget);
        expect(find.textContaining('Ana'), findsOneWidget);
        expect(find.textContaining('M-am accidentat'), findsOneWidget);
        expect(find.textContaining('NE'), findsOneWidget);

        // Zero BackdropFilter on Android!
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('incoming-sos-map-popup')),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        // All 3 buttons >= 48dp height.
        for (final key in const [
          ValueKey('incoming-sos-popup-map-btn'),
          ValueKey('incoming-sos-popup-help-btn'),
          ValueKey('incoming-sos-popup-dismiss-btn'),
        ]) {
          expect(find.byKey(key), findsOneWidget);
          expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(48));
        }

        // Non-modal: tapping underlying map button works and does NOT dismiss popup.
        await tester.tap(find.byKey(const ValueKey('underlying-map-btn')));
        await tester.pumpAndSettle();
        expect(underlyingTaps, 1);
        expect(
          find.byKey(const ValueKey('incoming-sos-map-popup')),
          findsOneWidget,
        );

        // Survives switching tabs (Hartă -> Comunitate -> Eu -> Hartă).
        await tester.tap(find.byKey(const ValueKey('nav-tab-community')));
        await tester.pumpAndSettle();
        expect(find.text('Community Body'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('incoming-sos-map-popup')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('nav-tab-me')));
        await tester.pumpAndSettle();
        expect(find.text('Profile Body'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('incoming-sos-map-popup')),
          findsOneWidget,
        );

        // Only dismissed by tapping "Nu pot ajuta acum".
        await tester.tap(
          find.byKey(const ValueKey('incoming-sos-popup-dismiss-btn')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('incoming-sos-map-popup')), findsNothing);
        expect(bus.current, isNull);
      },
    );

    testWidgets('tapping Pot ajuta opens IncomingSosScreen', (tester) async {
      final bus = IncomingSosBus();
      addTearDown(bus.dispose);
      final router = _buildShellRouter();
      addTearDown(router.dispose);

      await _pumpShell(tester, bus: bus, router: router);
      bus.add(_incomingAna);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('incoming-sos-popup-help-btn')));
      await tester.pumpAndSettle();

      expect(find.byType(IncomingSosScreen), findsOneWidget);
      expect(find.text('Ana are nevoie de ajutor'), findsOneWidget);
    });

    testWidgets('tapping Vezi pe hartă opens IncomingSosScreen', (
      tester,
    ) async {
      final bus = IncomingSosBus();
      addTearDown(bus.dispose);
      final router = _buildShellRouter();
      addTearDown(router.dispose);

      await _pumpShell(tester, bus: bus, router: router);
      bus.add(_incomingAna);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('incoming-sos-popup-map-btn')));
      await tester.pumpAndSettle();

      expect(find.byType(IncomingSosScreen), findsOneWidget);
    });

    for (final entry in const [
      (Size(320, 568), 1.3),
      (Size(375, 667), 1.0),
      (Size(430, 932), 1.0),
    ]) {
      testWidgets(
        'zero overflow at ${entry.$1.width.toInt()}x${entry.$1.height.toInt()} @ ${entry.$2}x',
        (tester) async {
          tester.view.physicalSize = entry.$1;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final bus = IncomingSosBus()..add(_incomingAna);
          addTearDown(bus.dispose);
          final router = _buildShellRouter();
          addTearDown(router.dispose);

          await _pumpShell(
            tester,
            bus: bus,
            router: router,
            userPos: (lat: 45.4800, lon: 25.5800),
            textScale: entry.$2,
          );
          expect(
            find.byKey(const ValueKey('incoming-sos-map-popup')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
