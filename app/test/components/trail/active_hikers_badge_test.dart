import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/selected_trail_map_card.dart';
import 'package:hiiko/components/trail/active_hikers_badge.dart';
import 'package:hiiko/components/trail/trail_list_item.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/route/root_route_observer.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _CountingSummaryAdapter implements HttpClientAdapter {
  _CountingSummaryAdapter(this._counts);

  final List<int> _counts;
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final idx = requestCount < _counts.length
        ? requestCount
        : _counts.length - 1;
    requestCount++;
    return ResponseBody.fromString(
      jsonEncode(<String, Object?>{
        'trailId': 'trail-1',
        'activeHikers30m': _counts[idx],
        'reports': const <Object?>[],
        'sosAlerts': const <Object?>[],
      }),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

TrailLiveService _makeService(_CountingSummaryAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
    ..httpClientAdapter = adapter;
  return TrailLiveService(
    dio: dio,
    tokenLoader: () async =>
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
  );
}

Widget _app({
  required Widget child,
  Locale locale = const Locale('ro'),
  bool includeAppLocalizations = true,
  List overrides = const [],
}) {
  return ProviderScope(
    overrides: overrides.cast(),
    child: MaterialApp(
      localizationsDelegates: [
        if (includeAppLocalizations) AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: child),
    ),
  );
}

/// Fake-async advances timers but not [DateTime.now]; this clock moves with
/// the test's own pumps.
class _FakeClock {
  DateTime now = DateTime(2026, 11, 19, 12);
  Future<void> pump(WidgetTester tester, Duration d) async {
    now = now.add(d);
    await tester.pump(d);
  }
}

void main() {
  group('ActiveHikersBadge (H1 BC)', () {
    testWidgets('shows Nimeni acum when count is 0 and showWhenZero is true', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          locale: const Locale('ro'),
          child: const ActiveHikersBadge(countOverride: 0, showWhenZero: true),
        ),
      );
      expect(find.byKey(const ValueKey('active-hikers-badge')), findsOneWidget);
      expect(find.text('Nimeni acum'), findsOneWidget);

      await tester.pumpWidget(
        _app(
          locale: const Locale('en'),
          child: const ActiveHikersBadge(countOverride: 0, showWhenZero: true),
        ),
      );
      expect(find.text('Nobody right now'), findsOneWidget);
    });

    testWidgets('hides when count is 0 and showWhenZero is false', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          child: const ActiveHikersBadge(countOverride: 0, showWhenZero: false),
        ),
      );
      expect(find.byKey(const ValueKey('active-hikers-badge')), findsNothing);
    });

    testWidgets('renders localized hiker count without 30 min copy', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          locale: const Locale('ro'),
          child: const ActiveHikersBadge(countOverride: 1),
        ),
      );
      expect(find.text('1 drumeț pe traseu acum'), findsOneWidget);
      expect(find.textContaining('30 min'), findsNothing);

      await tester.pumpWidget(
        _app(
          locale: const Locale('ro'),
          child: const ActiveHikersBadge(countOverride: 3),
        ),
      );
      expect(find.text('3 drumeți pe traseu acum'), findsOneWidget);
      expect(find.textContaining('30 min'), findsNothing);

      await tester.pumpWidget(
        _app(
          locale: const Locale('en'),
          child: const ActiveHikersBadge(countOverride: 1),
        ),
      );
      expect(find.text('1 hiker on trail now'), findsOneWidget);

      await tester.pumpWidget(
        _app(
          locale: const Locale('en'),
          child: const ActiveHikersBadge(countOverride: 3),
        ),
      );
      expect(find.text('3 hikers on trail now'), findsOneWidget);
    });

    testWidgets('falls back gracefully when AppLocalizations is absent', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          locale: const Locale('ro'),
          includeAppLocalizations: false,
          child: const ActiveHikersBadge(countOverride: 0, showWhenZero: true),
        ),
      );
      expect(find.text('Nimeni acum'), findsOneWidget);
    });

    testWidgets('a plain badge fetches once and never polls (list rows)', (
      tester,
    ) async {
      final adapter = _CountingSummaryAdapter([2, 5]);
      await tester.pumpWidget(
        _app(
          locale: const Locale('ro'),
          overrides: [
            trailLiveServiceProvider.overrideWithValue(_makeService(adapter)),
          ],
          child: const ActiveHikersBadge(
            trailId: 'trail-1',
            lat: 45.4,
            lon: 25.5,
            showWhenZero: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 1);
      expect(find.text('2 drumeți pe traseu acum'), findsOneWidget);

      await tester.pump(const Duration(seconds: 180));
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 1, reason: 'no timer on a list row');
    });

    testWidgets('a polling badge refreshes every 60s and stops on dispose', (
      tester,
    ) async {
      final adapter = _CountingSummaryAdapter([2, 5]);
      final clock = _FakeClock();
      await tester.pumpWidget(
        _app(
          locale: const Locale('ro'),
          overrides: [
            trailLiveServiceProvider.overrideWithValue(_makeService(adapter)),
            trailLiveClockProvider.overrideWithValue(() => clock.now),
          ],
          child: const ActiveHikersBadge(
            trailId: 'trail-1',
            lat: 45.4,
            lon: 25.5,
            showWhenZero: true,
            poll: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 1);
      expect(find.text('2 drumeți pe traseu acum'), findsOneWidget);

      await clock.pump(tester, const Duration(seconds: 60));
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 2);
      expect(find.text('5 drumeți pe traseu acum'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 120));
      expect(adapter.requestCount, 2);
    });

    testWidgets('several polling badges of one trail share one request/min', (
      tester,
    ) async {
      final adapter = _CountingSummaryAdapter([1, 2, 3]);
      final clock = _FakeClock();
      await tester.pumpWidget(
        _app(
          overrides: [
            trailLiveServiceProvider.overrideWithValue(_makeService(adapter)),
            trailLiveClockProvider.overrideWithValue(() => clock.now),
          ],
          child: const Column(
            children: [
              ActiveHikersBadge(
                trailId: 'trail-1',
                showWhenZero: true,
                poll: true,
              ),
              ActiveHikersBadge(
                trailId: 'trail-1',
                showWhenZero: true,
                poll: true,
              ),
              ActiveHikersBadge(trailId: 'trail-1', showWhenZero: true),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 1);
      await clock.pump(tester, const Duration(seconds: 60));
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 2);
    });

    testWidgets('pauses while another route covers it and in the background', (
      tester,
    ) async {
      final adapter = _CountingSummaryAdapter([1, 2, 3, 4, 5, 6]);
      final clock = _FakeClock();
      await tester.pumpWidget(
        _app(
          overrides: [
            trailLiveServiceProvider.overrideWithValue(_makeService(adapter)),
            trailLiveClockProvider.overrideWithValue(() => clock.now),
          ],
          child: const ActiveHikersBadge(
            trailId: 'trail-1',
            showWhenZero: true,
            poll: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 1);

      // Covered by a pushed route: no polling however long it stays.
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
      );
      await tester.pumpAndSettle();
      await clock.pump(tester, const Duration(seconds: 300));
      expect(adapter.requestCount, 1);

      // Back on top: refreshes right away because the value went stale.
      nav.pop();
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 2);

      // Background: paused; foreground again after a minute: catches up.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await clock.pump(tester, const Duration(seconds: 300));
      expect(adapter.requestCount, 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 3);
    });

    testWidgets('pauses while a ROOT route covers a nested-navigator page', (
      tester,
    ) async {
      final adapter = _CountingSummaryAdapter([1, 2, 3, 4, 5, 6]);
      final clock = _FakeClock();
      final rootKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            trailLiveServiceProvider.overrideWithValue(_makeService(adapter)),
            trailLiveClockProvider.overrideWithValue(() => clock.now),
          ],
          child: MaterialApp(
            navigatorKey: rootKey,
            navigatorObservers: [rootRouteChangeObserver],
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              // Like the ShellRoute: the page lives in its own navigator.
              body: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => const ActiveHikersBadge(
                    trailId: 'trail-1',
                    showWhenZero: true,
                    poll: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 1);

      unawaited(
        rootKey.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        ),
      );
      await tester.pumpAndSettle();
      await clock.pump(tester, const Duration(seconds: 300));
      expect(adapter.requestCount, 1);

      rootKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 2);
    });

    testWidgets('local and placeholder trail ids are never requested', (
      tester,
    ) async {
      final adapter = _CountingSummaryAdapter([1]);
      await tester.pumpWidget(
        _app(
          overrides: [
            trailLiveServiceProvider.overrideWithValue(_makeService(adapter)),
          ],
          child: const Column(
            children: [
              ActiveHikersBadge(
                trailId: 'mock-trail-id',
                showWhenZero: true,
                poll: true,
              ),
              ActiveHikersBadge(
                trailId: 'local-abc123',
                showWhenZero: true,
                poll: true,
              ),
              ActiveHikersBadge(trailId: '', showWhenZero: true, poll: true),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 120));
      expect(adapter.requestCount, 0);
    });
  });

  group('ActiveHikersBadge in SelectedTrailMapCard and TrailListItem', () {
    final trail = TrailSearchResult.mock().copyWith(
      id: 'trail-card-1',
      name: 'Bucegi - Omu',
      thumbnail: '',
      categoryId: null,
      geo: const GeoLocation(lat: 45.44, lng: 25.45),
    );

    testWidgets(
      'SelectedTrailMapCard shows badge when count > 0 and hides at 0',
      (tester) async {
        final adapterNonZero = _CountingSummaryAdapter([3]);
        await tester.pumpWidget(
          _app(
            locale: const Locale('ro'),
            overrides: [
              authProvider.overrideWith(_StubAuth.new),
              unitProvider.overrideWithValue('metric'),
              localeProvider.overrideWithValue(const Locale('ro')),
              trailLiveServiceProvider.overrideWithValue(
                _makeService(adapterNonZero),
              ),
            ],
            child: SelectedTrailMapCard(
              trail: trail,
              onOpenDetail: () {},
              onDismiss: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('3 drumeți pe traseu acum'), findsOneWidget);

        final adapterZero = _CountingSummaryAdapter([0]);
        await tester.pumpWidget(
          _app(
            locale: const Locale('ro'),
            overrides: [
              authProvider.overrideWith(_StubAuth.new),
              unitProvider.overrideWithValue('metric'),
              localeProvider.overrideWithValue(const Locale('ro')),
              trailLiveServiceProvider.overrideWithValue(
                _makeService(adapterZero),
              ),
            ],
            child: SelectedTrailMapCard(
              key: const ValueKey('card-zero'),
              trail: trail,
              onOpenDetail: () {},
              onDismiss: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('active-hikers-badge')), findsNothing);
        expect(find.text('Nimeni acum'), findsNothing);
      },
    );

    testWidgets('TrailListItem shows badge when count > 0 and hides at 0', (
      tester,
    ) async {
      final adapterNonZero = _CountingSummaryAdapter([4]);
      await tester.pumpWidget(
        _app(
          locale: const Locale('ro'),
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            unitProvider.overrideWithValue('metric'),
            trailLiveServiceProvider.overrideWithValue(
              _makeService(adapterNonZero),
            ),
          ],
          child: TrailListItem(trail: trail),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4 drumeți pe traseu acum'), findsOneWidget);

      final adapterZero = _CountingSummaryAdapter([0]);
      await tester.pumpWidget(
        _app(
          locale: const Locale('ro'),
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            unitProvider.overrideWithValue('metric'),
            trailLiveServiceProvider.overrideWithValue(
              _makeService(adapterZero),
            ),
          ],
          child: TrailListItem(key: const ValueKey('item-zero'), trail: trail),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('active-hikers-badge')), findsNothing);
      expect(find.text('Nimeni acum'), findsNothing);
    });
  });
}
