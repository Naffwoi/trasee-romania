import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/route_planner/route_anchor_list_tab.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/route_anchor_provider.dart';
import 'package:hiiko/routes/multi_day_planner_screen.dart';
import 'package:hiiko/theme/outdoor_tokens.dart'
    show smartOutdoorPrefsStoreProvider;
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _SeededRouteAnchors extends RouteAnchors {
  _SeededRouteAnchors(this._anchors, this._segments);

  final List<RouteAnchor> _anchors;
  final List<RouteSegment> _segments;

  @override
  RouteAnchorsState build() {
    return RouteAnchorsState(
      anchors: _anchors,
      segments: _segments,
      autoRoutingEnabled: false,
      travelProfile: 'pedestrian',
      costingOptions: null,
      undoStack: const [],
      redoStack: const [],
    );
  }
}

class _MemorySmartOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  _MemorySmartOutdoorPrefsStore(this._stored);

  final SmartOutdoorPrefs _stored;

  @override
  Future<SmartOutdoorPrefs> load() async => _stored;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {}

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async => transform(_stored);
}

RouteSegment _buildSegment({
  required String beforeId,
  required String afterId,
  required double startLat,
  required double endLat,
  double lon = 25.4500,
  List<double>? elevations,
}) {
  final poly = [
    Geographic(lat: startLat, lon: lon),
    Geographic(lat: endLat, lon: lon),
  ];
  return RouteSegment(
    beforeAnchorId: beforeId,
    afterAnchorId: afterId,
    polyline: poly,
    state: SegmentState.routed,
    elevationProfile: elevations != null ? poly : null,
    elevations: elevations,
  );
}

Future<GoRouter> _pumpAnchorListTab(
  WidgetTester tester, {
  required List<RouteAnchor> anchors,
  required List<RouteSegment> segments,
  FitnessPaceLevel fitnessPace = FitnessPaceLevel.moderate,
  Locale locale = const Locale('en'),
  void Function(GoRouterState state)? onPushMultiDay,
}) async {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: RouteAnchorListTab()),
      ),
      GoRoute(
        path: '/planner/multi-day',
        builder: (_, state) {
          onPushMultiDay?.call(state);
          return const Scaffold(body: Text('MULTI_DAY_PLANNER_DEST'));
        },
      ),
    ],
  );

  final container = ProviderContainer(
    overrides: [
      unitProvider.overrideWithValue('metric'),
      routeAnchorsProvider.overrideWith(
        () => _SeededRouteAnchors(anchors, segments),
      ),
      smartOutdoorPrefsStoreProvider.overrideWithValue(
        _MemorySmartOutdoorPrefsStore(
          SmartOutdoorPrefs(fitnessPaceLevel: fitnessPace),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  group('RouteAnchorListTab multi-day chip', () {
    testWidgets(
      'hides multi-day chip when route has < 18 km AND < 1400 m D+',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('en'));

        // ~11.1 km and +800 m D+ (below both thresholds).
        final shortSeg = _buildSegment(
          beforeId: 'a',
          afterId: 'b',
          startLat: 45.4000,
          endLat: 45.5000,
          elevations: const [700.0, 1500.0],
        );
        expect(shortSeg.distanceMeters, lessThan(18000.0));
        expect(shortSeg.elevationGainMeters, lessThan(1400.0));

        await _pumpAnchorListTab(
          tester,
          anchors: const [
            RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4500),
            RouteAnchor(id: 'b', lat: 45.5000, lon: 25.4500),
          ],
          segments: [shortSeg],
        );

        expect(find.text(l10n.multiDayOpenPlannerButton), findsNothing);
        expect(
          find.byKey(const ValueKey('planner-multi-day-chip')),
          findsNothing,
        );
        // Existing chips remain rendered.
        expect(
          find.byKey(const ValueKey('planner-close-loop-chip')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'hides multi-day chip just below thresholds (~17.2 km and +1399 m D+)',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('en'));

        final nearBoundarySeg = _buildSegment(
          beforeId: 'a',
          afterId: 'b',
          startLat: 45.4000,
          endLat: 45.5550,
          elevations: const [600.0, 1999.0],
        );
        expect(nearBoundarySeg.distanceMeters, lessThan(18000.0));
        expect(nearBoundarySeg.elevationGainMeters, lessThan(1400.0));

        await _pumpAnchorListTab(
          tester,
          anchors: const [
            RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4500),
            RouteAnchor(id: 'b', lat: 45.5550, lon: 25.4500),
          ],
          segments: [nearBoundarySeg],
        );

        expect(find.text(l10n.multiDayOpenPlannerButton), findsNothing);
      },
    );

    testWidgets(
      'displays ActionChip when route distance >= 18000 m even with 0 m D+',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('en'));

        // ~18.9 km flat route across two segments (9.45 km + 9.45 km).
        final seg1 = _buildSegment(
          beforeId: 'a',
          afterId: 'b',
          startLat: 45.4000,
          endLat: 45.4850,
        );
        final seg2 = _buildSegment(
          beforeId: 'b',
          afterId: 'c',
          startLat: 45.4850,
          endLat: 45.5700,
        );
        expect(
          seg1.distanceMeters + seg2.distanceMeters,
          greaterThanOrEqualTo(18000.0),
        );

        await _pumpAnchorListTab(
          tester,
          anchors: const [
            RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4500),
            RouteAnchor(id: 'b', lat: 45.4850, lon: 25.4500),
            RouteAnchor(id: 'c', lat: 45.5700, lon: 25.4500),
          ],
          segments: [seg1, seg2],
        );

        final chipFinder = find.widgetWithText(
          ActionChip,
          l10n.multiDayOpenPlannerButton,
        );
        expect(chipFinder, findsOneWidget);
        expect(tester.widget<ActionChip>(chipFinder).onPressed, isNotNull);
      },
    );

    testWidgets(
      'displays ActionChip when elevation gain >= 1400 m even if distance < 18 km',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('en'));

        // ~5.56 km steep climb with exact +1400 m D+.
        final steepSeg = _buildSegment(
          beforeId: 'a',
          afterId: 'b',
          startLat: 45.4000,
          endLat: 45.4500,
          elevations: const [600.0, 2000.0],
        );
        expect(steepSeg.distanceMeters, lessThan(18000.0));
        expect(steepSeg.elevationGainMeters, greaterThanOrEqualTo(1400.0));

        await _pumpAnchorListTab(
          tester,
          anchors: const [
            RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4500),
            RouteAnchor(id: 'b', lat: 45.4500, lon: 25.4500),
          ],
          segments: [steepSeg],
        );

        final chipFinder = find.widgetWithText(
          ActionChip,
          l10n.multiDayOpenPlannerButton,
        );
        expect(chipFinder, findsOneWidget);
        expect(tester.widget<ActionChip>(chipFinder).onPressed, isNotNull);
      },
    );

    testWidgets(
      'tapping multi-day chip pushes /planner/multi-day with segments, fitnessPace, and localized title',
      (tester) async {
        final roL10n = lookupAppLocalizations(const Locale('ro'));
        final seg1 = _buildSegment(
          beforeId: 'a',
          afterId: 'b',
          startLat: 45.4000,
          endLat: 45.5000,
          elevations: const [800.0, 1500.0],
        );
        final seg2 = _buildSegment(
          beforeId: 'b',
          afterId: 'c',
          startLat: 45.5000,
          endLat: 45.6000,
          elevations: const [1500.0, 2300.0],
        );

        GoRouterState? capturedState;
        final router = await _pumpAnchorListTab(
          tester,
          anchors: const [
            RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4500),
            RouteAnchor(id: 'b', lat: 45.5000, lon: 25.4500),
            RouteAnchor(id: 'c', lat: 45.6000, lon: 25.4500),
          ],
          segments: [seg1, seg2],
          fitnessPace: FitnessPaceLevel.fast,
          locale: const Locale('ro'),
          onPushMultiDay: (state) => capturedState = state,
        );

        final chipFinder = find.widgetWithText(
          ActionChip,
          roL10n.multiDayOpenPlannerButton,
        );
        expect(chipFinder, findsOneWidget);

        await tester.ensureVisible(chipFinder);
        await tester.tap(chipFinder);
        await tester.pumpAndSettle();

        expect(find.text('MULTI_DAY_PLANNER_DEST'), findsOneWidget);
        expect(router.state.uri.path, '/planner/multi-day');
        expect(capturedState?.extra, isA<MultiDayItinerarySeed>());

        final seed = capturedState!.extra! as MultiDayItinerarySeed;
        expect(seed.title, roL10n.multiDayTitle);
        expect(seed.segments, equals([seg1, seg2]));
        expect(seed.fitnessPace, FitnessPaceLevel.fast);
      },
    );
  });
}
