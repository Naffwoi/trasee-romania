import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/navigation/nav_mini_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart'
    show DisplayPosition;
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show NavTrackPoint;

class _FakeHandle implements ActiveNavigationSessionHandle {
  final ValueNotifier<DisplayPosition?> pos = ValueNotifier(null);
  final ValueNotifier<double?> dist = ValueNotifier(null);

  @override
  ValueListenable<DisplayPosition?> get displayPosition => pos;

  @override
  ValueListenable<double?> get miniBarDistanceM => dist;

  @override
  Future<bool> switchToTrail({
    required String trailId,
    required String trailName,
    required List<NavTrackPoint> trailPoints,
  }) async => false;
}

class _SpyGps extends ForegroundPositionStream {
  int attached = 0;
  int detached = 0;
  final _ctrl = StreamController<LocationMarkerPosition?>.broadcast();

  @override
  Stream<LocationMarkerPosition?> build() {
    replaying = _ctrl.stream;
    ref.onDispose(_ctrl.close);
    return _ctrl.stream;
  }

  @override
  void attachNavigationFeed(ValueListenable<DisplayPosition?> feed) =>
      attached++;

  @override
  void detachNavigationFeed() => detached++;
}

Future<(GoRouter, ProviderContainer, _SpyGps)> _pump(
  WidgetTester tester, {
  bool sos = false,
}) async {
  final spy = _SpyGps();
  final router = GoRouter(
    initialLocation: '/other',
    routes: [
      GoRoute(
        path: '/map',
        builder: (_, _) => Scaffold(
          body: Builder(
            builder: (c) => Text('MAP pad=${MediaQuery.paddingOf(c).top}'),
          ),
        ),
      ),
      GoRoute(
        path: '/other',
        builder: (_, _) => const Scaffold(body: Text('OTHER')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        navHostGoRouterProvider.overrideWithValue(router),
        foregroundPositionStreamProvider.overrideWith(() => spy),
        navMiniBarSosActiveProvider.overrideWithValue(sos),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => ActiveNavigationHost(child: child!),
      ),
    ),
  );
  await tester.pump();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(ActiveNavigationHost)),
  );
  return (router, container, spy);
}

Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

const _trail = ActiveNavSession(
  trailId: 't1',
  trailName: 'Trail One',
  isRecordingOnly: false,
);

const _recording = ActiveNavSession(
  trailId: null,
  trailName: '',
  isRecordingOnly: true,
);

Widget _screen(BuildContext _) =>
    const Scaffold(body: Center(child: NavMinimiseMapButton()));

void main() {
  testWidgets('minimised: one line with trail, km left and the return label', (
    tester,
  ) async {
    final (_, container, spy) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    final handle = _FakeHandle()..dist.value = 3400;
    host.start(_trail, _screen);
    host.attach(handle);
    await _frames(tester);
    expect(find.byType(NavMiniBar), findsNothing); // visible: no bar

    host.minimise();
    await _frames(tester);

    expect(find.text('On a hike · Trail One · 3.4 km left'), findsOneWidget);
    expect(find.text('Back to the hike'), findsOneWidget);
    expect(spy.attached, 1);
    // The router content is pushed below the bar.
    expect(find.text('MAP pad=${kNavMiniBarHeight.toString()}'), findsOneWidget);

    handle.dist.value = 2100;
    await tester.pump();
    expect(find.text('On a hike · Trail One · 2.1 km left'), findsOneWidget);
  });

  testWidgets('a free recording shows the walked distance', (tester) async {
    final (_, container, _) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_recording, _screen);
    host.attach(_FakeHandle()..dist.value = 1260);
    host.minimise(openMainMap: false);
    await _frames(tester);

    expect(find.text('Recording · 1.3 km'), findsOneWidget);
  });

  testWidgets('no name and no distance yet: only the return label', (
    tester,
  ) async {
    final (_, container, _) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(
      const ActiveNavSession(
        trailId: 't1',
        trailName: '',
        isRecordingOnly: false,
      ),
      _screen,
    );
    host.minimise(openMainMap: false);
    await _frames(tester);

    expect(find.text('Back to the hike'), findsOneWidget);
    expect(find.textContaining('On a hike'), findsNothing);
  });

  testWidgets('an own active SOS turns the bar red with the SOS icon', (
    tester,
  ) async {
    final (_, container, _) = await _pump(tester, sos: true);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_trail, _screen);
    host.minimise(openMainMap: false);
    await _frames(tester);

    final material = tester.widget<Material>(
      find.byKey(const ValueKey('nav-mini-bar')),
    );
    expect(material.color, kNavMiniBarSosColor);
    expect(find.byIcon(Icons.sos), findsOneWidget);
  });

  testWidgets('tapping the bar brings the hike back', (tester) async {
    final (_, container, _) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_trail, _screen);
    host.minimise(openMainMap: false);
    await _frames(tester);

    await tester.tap(find.byKey(const ValueKey('nav-mini-bar')));
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.visible);
    expect(find.byType(NavMiniBar), findsNothing);
  });

  testWidgets('the map button minimises and opens the main map', (
    tester,
  ) async {
    final (_, container, _) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_trail, _screen);
    await _frames(tester);

    await tester.tap(find.byKey(const ValueKey('nav-minimise-btn')));
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.minimised);
    expect(find.textContaining('MAP pad='), findsOneWidget);
    expect(find.byType(NavMiniBar), findsOneWidget);
  });

  testWidgets('end detaches the position feed and removes the bar', (
    tester,
  ) async {
    final (_, container, spy) = await _pump(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_trail, _screen);
    host.attach(_FakeHandle());
    host.minimise(openMainMap: false);
    await _frames(tester);

    host.end();
    await _frames(tester);

    expect(spy.detached, 1);
    expect(find.byType(NavMiniBar), findsNothing);
    expect(find.text('OTHER'), findsOneWidget);
  });
}
