import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/nav_session_hibernation_provider.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';

class _Counters {
  int created = 0;
  int disposed = 0;
  int mapsCreated = 0;
  int mapsDisposed = 0;
  int exitRequests = 0;
}

/// Stands in for NavigationScreen: same PopScope, a "map" that exists only
/// while the hike is visible, and a sheet opened on the root navigator.
class _FakeNavScreen extends ConsumerStatefulWidget {
  const _FakeNavScreen({required this.counters, this.label = 'NAV'});
  final _Counters counters;
  final String label;

  @override
  ConsumerState<_FakeNavScreen> createState() => _FakeNavScreenState();
}

class _FakeNavScreenState extends ConsumerState<_FakeNavScreen> {
  @override
  void initState() {
    super.initState();
    widget.counters.created++;
  }

  @override
  void dispose() {
    widget.counters.disposed++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = ref.watch(navScreenVisibleProvider);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.counters.exitRequests++;
      },
      child: Scaffold(
        body: Column(
          children: [
            Text(widget.label),
            if (visible) _FakeMap(counters: widget.counters),
            if (GoRouter.maybeOf(context) != null) const Text('HAS ROUTER'),
            ElevatedButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                builder: (_) => const SizedBox(height: 80, child: Text('SHEET')),
              ),
              child: const Text('OPEN SHEET'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FakeMap extends StatefulWidget {
  const _FakeMap({required this.counters});
  final _Counters counters;

  @override
  State<_FakeMap> createState() => _FakeMapState();
}

class _FakeMapState extends State<_FakeMap> {
  @override
  void initState() {
    super.initState();
    widget.counters.mapsCreated++;
  }

  @override
  void dispose() {
    widget.counters.mapsDisposed++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Text('FAKE MAP');
}

const _session = ActiveNavSession(
  trailId: 't1',
  trailName: 'Trail One',
  isRecordingOnly: false,
);

Future<(GoRouter, ProviderContainer)> _pumpApp(
  WidgetTester tester,
  _Counters handoffCounters,
) async {
  final router = GoRouter(
    initialLocation: '/map',
    routes: [
      GoRoute(
        path: '/map',
        pageBuilder: (_, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const Scaffold(body: Text('MAP')),
        ),
      ),
      GoRoute(
        path: '/other',
        pageBuilder: (_, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const Scaffold(body: Text('OTHER')),
        ),
      ),
      GoRoute(
        path: '/nav',
        pageBuilder: (context, state) => navigationHandoffPage(
          state,
          NavigationRouteHandoff(
            session: _session,
            screenBuilder: (_) => _FakeNavScreen(counters: handoffCounters),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [navHostGoRouterProvider.overrideWithValue(router)],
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
  return (router, container);
}

/// Three frames: state change, post-frame registrations, their rebuilds.
Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('start shows the hike over the router and hides the map tab', (
    tester,
  ) async {
    final c = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    container
        .read(activeNavigationHostProvider.notifier)
        .start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.visible);
    expect(container.read(navSessionActiveProvider), isTrue);
    expect(container.read(navScreenVisibleProvider), isTrue);
    expect(find.text('NAV'), findsOneWidget);
    expect(find.text('FAKE MAP'), findsOneWidget);
    expect(find.text('HAS ROUTER'), findsOneWidget);
    expect(find.text('MAP'), findsNothing); // router slot is offstage
    expect(find.text('MAP', skipOffstage: false), findsOneWidget);
  });

  testWidgets('minimise keeps the same State, drops the map, shows the tab', (
    tester,
  ) async {
    final c = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);
    final stateBefore = tester.state(find.byType(_FakeNavScreen));

    host.minimise(openMainMap: false);
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.minimised);
    expect(container.read(navSessionActiveProvider), isTrue);
    expect(container.read(navScreenVisibleProvider), isFalse);
    expect(find.text('MAP'), findsOneWidget);
    expect(find.text('NAV'), findsNothing);
    expect(
      tester.state(find.byType(_FakeNavScreen, skipOffstage: false)),
      same(stateBefore),
    );
    expect(c.created, 1);
    expect(c.disposed, 0);
    expect(c.mapsCreated, 1);
    expect(c.mapsDisposed, 1);

    host.show();
    await _frames(tester);

    expect(find.text('NAV'), findsOneWidget);
    expect(find.text('FAKE MAP'), findsOneWidget);
    expect(tester.state(find.byType(_FakeNavScreen)), same(stateBefore));
    expect(c.created, 1);
    expect(c.mapsCreated, 2);
  });

  testWidgets('minimise() with the default opens the main map', (tester) async {
    final c = _Counters();
    final (router, container) = await _pumpApp(tester, _Counters());
    router.go('/other');
    await _frames(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    host.minimise();
    await _frames(tester);

    expect(find.text('MAP'), findsOneWidget);
    expect(find.text('OTHER'), findsNothing);
  });

  testWidgets('end disposes the screen and clears both flags', (tester) async {
    final c = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    host.end();
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.none);
    expect(container.read(navSessionActiveProvider), isFalse);
    expect(container.read(navScreenVisibleProvider), isFalse);
    expect(host.session, isNull);
    expect(c.disposed, 1);
    expect(find.text('NAV', skipOffstage: false), findsNothing);
    expect(find.text('MAP'), findsOneWidget);
  });

  testWidgets('a second start while a hike exists only shows the first one', (
    tester,
  ) async {
    final first = _Counters();
    final second = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: first));
    await _frames(tester);
    host.minimise(openMainMap: false);
    await _frames(tester);

    host.start(
      _session,
      (_) => _FakeNavScreen(counters: second, label: 'SECOND'),
    );
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.visible);
    expect(find.text('NAV'), findsOneWidget);
    expect(find.text('SECOND', skipOffstage: false), findsNothing);
    expect(second.created, 0);
  });

  testWidgets('a start after end builds a fresh State', (tester) async {
    final first = _Counters();
    final second = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: first));
    await _frames(tester);
    host.end();
    await _frames(tester);

    host.start(_session, (_) => _FakeNavScreen(counters: second));
    await _frames(tester);

    expect(first.disposed, 1);
    expect(second.created, 1);
    expect(host.generation, 2);
  });

  testWidgets('back while visible hides the hike and opens the main map', (
    tester,
  ) async {
    final c = _Counters();
    final (router, container) = await _pumpApp(tester, _Counters());
    router.go('/other');
    await _frames(tester);
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    final handled = await tester.binding.handlePopRoute();
    await _frames(tester);

    expect(handled, isTrue);
    expect(c.exitRequests, 0); // „Termini tura?” is on the Stop button only
    expect(c.disposed, 0); // the hike keeps running
    expect(
      container.read(activeNavigationHostProvider),
      NavHostState.minimised,
    );
    expect(find.text('MAP'), findsOneWidget);
  });

  testWidgets('back while visible closes an open sheet first', (tester) async {
    final c = _Counters();
    final (_, container) = await _pumpApp(tester, _Counters());
    container
        .read(activeNavigationHostProvider.notifier)
        .start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    await tester.tap(find.text('OPEN SHEET'));
    await tester.pumpAndSettle();
    expect(find.text('SHEET'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('SHEET'), findsNothing);
    expect(c.exitRequests, 0);
  });

  testWidgets('back while minimised pops the router, then returns to the hike', (
    tester,
  ) async {
    final c = _Counters();
    final (router, container) = await _pumpApp(tester, _Counters());
    final host = container.read(activeNavigationHostProvider.notifier);
    host.start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);
    host.minimise(openMainMap: false);
    await _frames(tester);
    router.push('/other');
    await _frames(tester);

    await tester.binding.handlePopRoute();
    await _frames(tester);
    expect(find.text('MAP'), findsOneWidget);
    expect(container.read(activeNavigationHostProvider), NavHostState.minimised);

    await tester.binding.handlePopRoute();
    await _frames(tester);
    expect(container.read(activeNavigationHostProvider), NavHostState.visible);
    expect(find.text('NAV'), findsOneWidget);
  });

  testWidgets('a router push while the hike is visible minimises it', (
    tester,
  ) async {
    final c = _Counters();
    final (router, container) = await _pumpApp(tester, _Counters());
    container
        .read(activeNavigationHostProvider.notifier)
        .start(_session, (_) => _FakeNavScreen(counters: c));
    await _frames(tester);

    router.push('/other');
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.minimised);
    expect(find.text('OTHER'), findsOneWidget);
    expect(c.disposed, 0);
  });

  testWidgets('the navigate route hands the session to the host and pops', (
    tester,
  ) async {
    final handoff = _Counters();
    final (router, container) = await _pumpApp(tester, handoff);

    router.push('/nav');
    await _frames(tester);

    expect(container.read(activeNavigationHostProvider), NavHostState.visible);
    expect(handoff.created, 1);
    expect(router.canPop(), isFalse); // the handoff page removed itself
    expect(
      container.read(activeNavigationHostProvider.notifier).session?.trailId,
      't1',
    );

    container
        .read(activeNavigationHostProvider.notifier)
        .minimise(openMainMap: false);
    await _frames(tester);
    expect(find.text('MAP'), findsOneWidget);
  });
}
