import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/surface_breakdown_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/route/route_surface_waytype_analyzer.dart';

/// Returns two coordinates separated by approximately [distanceMeters] northwards.
List<({double lat, double lon, double? ele})> _segmentPoints({
  required double distanceMeters,
  required double startEle,
  required double endEle,
}) {
  // ~111,320 m per degree latitude (exact SphericalGreatCircle is ~111,195 m).
  final dLat = distanceMeters / 111195.0;
  return [
    (lat: 45.4000, lon: 25.4000, ele: startEle),
    (lat: 45.4000 + dLat, lon: 25.4000, ele: endEle),
  ];
}

Widget _wrapWithLocale(Widget child, {Locale locale = const Locale('ro')}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData.light().copyWith(
      extensions: const [OutdoorTokens.light()],
    ),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  group('RouteSurfaceWaytypeAnalyzer.parseValhallaEdges', () {
    test('maps asphalt roads, forest tracks, alpine SAC paths, and MTB scales, merging adjacent identical spans', () {
      final json = <String, dynamic>{
        'edges': [
          {
            'surface': 'paved_smooth',
            'use': 'road',
            'length': 0.6,
          },
          {
            'surface': 'asphalt',
            'use': 'road',
            'length': 0.4,
          },
          {
            'surface': 'gravel',
            'use': 'track',
            'length': 1.2,
          },
          {
            'surface': 'compacted',
            'use': 'track',
            'length': 0.8,
          },
          {
            'surface': 'dirt',
            'use': 'hiking',
            'sac_scale': 'alpine_hiking',
            'length': 1.5,
          },
          {
            'surface': 'dirt',
            'use': 'path',
            'mtb_scale': 3,
            'length': 0.5,
          },
        ],
      };

      final spans = RouteSurfaceWaytypeAnalyzer.parseValhallaEdges(json);

      expect(spans, hasLength(4));

      // Merged paved_smooth/asphalt + road -> 1000 m
      expect(spans[0].startDistanceM, closeTo(0, 1e-6));
      expect(spans[0].endDistanceM, closeTo(1000, 1e-6));
      expect(spans[0].surface, RouteSurfaceKind.asphalt);
      expect(spans[0].wayType, RouteWayType.road);
      expect(spans[0].sacGrade, isNull);

      // Merged gravel/compacted + track -> 2000 m
      expect(spans[1].startDistanceM, closeTo(1000, 1e-6));
      expect(spans[1].endDistanceM, closeTo(3000, 1e-6));
      expect(spans[1].surface, RouteSurfaceKind.forestRoad);
      expect(spans[1].wayType, RouteWayType.forestTrack);

      // dirt + hiking + sac_scale: alpine_hiking -> alpinePath + t4
      expect(spans[2].startDistanceM, closeTo(3000, 1e-6));
      expect(spans[2].endDistanceM, closeTo(4500, 1e-6));
      expect(spans[2].surface, RouteSurfaceKind.alpinePath);
      expect(spans[2].wayType, RouteWayType.alpinePath);
      expect(spans[2].sacGrade, SacHikingGrade.t4);

      // mtb_scale: 3 -> s3
      expect(spans[3].startDistanceM, closeTo(4500, 1e-6));
      expect(spans[3].endDistanceM, closeTo(5000, 1e-6));
      expect(spans[3].surface, RouteSurfaceKind.singletrack);
      expect(spans[3].wayType, RouteWayType.hikingPath);
      expect(spans[3].mtbGrade, MtbSingletrackGrade.s3);
    });

    test('parses all six sac_scale grades and all six mtb_scale grades', () {
      const sacInputs = <String, SacHikingGrade>{
        'hiking': SacHikingGrade.t1,
        'mountain_hiking': SacHikingGrade.t2,
        'demanding_mountain_hiking': SacHikingGrade.t3,
        'alpine_hiking': SacHikingGrade.t4,
        'demanding_alpine_hiking': SacHikingGrade.t5,
        'difficult_alpine_hiking': SacHikingGrade.t6,
      };

      for (final entry in sacInputs.entries) {
        final spans = RouteSurfaceWaytypeAnalyzer.parseValhallaEdges({
          'edges': [
            {
              'surface': 'dirt',
              'use': 'path',
              'sac_scale': entry.key,
              'length': 0.5,
            },
          ],
        });
        expect(spans.single.sacGrade, entry.value, reason: entry.key);
      }

      for (var s = 0; s <= 5; s++) {
        final spans = RouteSurfaceWaytypeAnalyzer.parseValhallaEdges({
          'edges': [
            {
              'surface': 'dirt',
              'use': 'path',
              'mtb_scale': s,
              'length': 0.5,
            },
          ],
        }, isCycling: true);
        expect(spans.single.mtbGrade, MtbSingletrackGrade.values[s]);
      }
    });

    test('maps gravel on non-track road to gravel and paved + road to asphalt', () {
      final spans = RouteSurfaceWaytypeAnalyzer.parseValhallaEdges({
        'edges': [
          {'surface': 'paved', 'use': 'road', 'length': 0.5},
          {'surface': 'gravel', 'use': 'road', 'length': 0.5},
        ],
      });

      expect(spans, hasLength(2));
      expect(spans[0].surface, RouteSurfaceKind.asphalt);
      expect(spans[0].wayType, RouteWayType.road);
      expect(spans[1].surface, RouteSurfaceKind.gravel);
      expect(spans[1].wayType, RouteWayType.road);
    });

    test('maps bicycle_network > 0 to cycleway when cycling', () {
      final spans = RouteSurfaceWaytypeAnalyzer.parseValhallaEdges({
        'edges': [
          {
            'surface': 'asphalt',
            'use': 'road',
            'bicycle_network': 2,
            'length': 1.0,
          },
        ],
      }, isCycling: true);

      expect(spans.single.surface, RouteSurfaceKind.asphalt);
      expect(spans.single.wayType, RouteWayType.cycleway);
    });

    test('returns empty list when edges are missing or empty', () {
      expect(RouteSurfaceWaytypeAnalyzer.parseValhallaEdges({}), isEmpty);
      expect(
        RouteSurfaceWaytypeAnalyzer.parseValhallaEdges({'edges': <dynamic>[]}),
        isEmpty,
      );
    });
  });

  group('RouteSurfaceWaytypeAnalyzer.inferFromGeometry (offline fallback)', () {
    test('classifies high alpine steep section (1700m -> 2150m at 24% grade) as screeRock / alpinePath / T4', () {
      // 450 m climb at 24% grade => 1875 m horizontal distance
      final pts = _segmentPoints(
        distanceMeters: 1875,
        startEle: 1700,
        endEle: 2150,
      );

      final spans = RouteSurfaceWaytypeAnalyzer.inferFromGeometry(pts);

      expect(spans, hasLength(1));
      expect(spans.single.surface, RouteSurfaceKind.screeRock);
      expect(spans.single.wayType, RouteWayType.alpinePath);
      expect(spans.single.sacGrade, SacHikingGrade.t4);
    });

    test('classifies alpine moderate-steep section (>=1650m, >=14% grade) as alpinePath / mountainPath / T3', () {
      // 200 m climb over 1250 m => 16% grade
      final pts = _segmentPoints(
        distanceMeters: 1250,
        startEle: 1650,
        endEle: 1850,
      );

      final spans = RouteSurfaceWaytypeAnalyzer.inferFromGeometry(pts);

      expect(spans.single.surface, RouteSurfaceKind.alpinePath);
      expect(spans.single.wayType, RouteWayType.mountainPath);
      expect(spans.single.sacGrade, SacHikingGrade.t3);
    });

    test('classifies gentle low-elevation segment (4% grade under 1200m) as forestRoad / forestTrack / T1', () {
      // 40 m climb over 1000 m => 4% grade
      final pts = _segmentPoints(
        distanceMeters: 1000,
        startEle: 1100,
        endEle: 1140,
      );

      final spans = RouteSurfaceWaytypeAnalyzer.inferFromGeometry(pts);

      expect(spans.single.surface, RouteSurfaceKind.forestRoad);
      expect(spans.single.wayType, RouteWayType.forestTrack);
      expect(spans.single.sacGrade, SacHikingGrade.t1);
    });

    test('classifies default mountain trail and off-grid segments deterministically', () {
      // 10% grade at 1100m -> default mountain trail
      final trailPts = _segmentPoints(
        distanceMeters: 1000,
        startEle: 1100,
        endEle: 1200,
      );
      final trailSpans = RouteSurfaceWaytypeAnalyzer.inferFromGeometry(trailPts);
      expect(trailSpans.single.surface, RouteSurfaceKind.singletrack);
      expect(trailSpans.single.wayType, RouteWayType.hikingPath);
      expect(trailSpans.single.sacGrade, SacHikingGrade.t2);

      // offGrid overrides geometry thresholds
      final offGridSpans = RouteSurfaceWaytypeAnalyzer.inferFromGeometry(
        trailPts,
        isOffGrid: true,
      );
      expect(offGridSpans.single.surface, RouteSurfaceKind.offGrid);
      expect(offGridSpans.single.wayType, RouteWayType.offGrid);
      expect(offGridSpans.single.sacGrade, isNull);

      // Missing elevations default cleanly to mountain trail
      final nullEleSpans = RouteSurfaceWaytypeAnalyzer.inferFromGeometry([
        (lat: 45.4, lon: 25.4, ele: null),
        (lat: 45.41, lon: 25.4, ele: null),
      ]);
      expect(nullEleSpans.single.surface, RouteSurfaceKind.singletrack);
      expect(nullEleSpans.single.wayType, RouteWayType.hikingPath);
      expect(nullEleSpans.single.sacGrade, SacHikingGrade.t2);

      // Adjacent identical spans merge
      final dLat = 1000.0 / 111195.0;
      final multiForest = RouteSurfaceWaytypeAnalyzer.inferFromGeometry([
        (lat: 45.4, lon: 25.4, ele: 900.0),
        (lat: 45.4 + dLat, lon: 25.4, ele: 920.0),
        (lat: 45.4 + 2 * dLat, lon: 25.4, ele: 970.0),
      ]);
      expect(multiForest, hasLength(1));
      expect(multiForest.single.surface, RouteSurfaceKind.forestRoad);
    });
  });

  group('RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty', () {
    test('computes F1 / F2 / F3 from E = km + D+/100 and picks highest SAC or MTB grade', () {
      const spans = [
        RouteTypedSpan(
          startDistanceM: 0,
          endDistanceM: 4000,
          surface: RouteSurfaceKind.forestRoad,
          wayType: RouteWayType.forestTrack,
          sacGrade: SacHikingGrade.t1,
          mtbGrade: MtbSingletrackGrade.s0,
        ),
        RouteTypedSpan(
          startDistanceM: 4000,
          endDistanceM: 15000,
          surface: RouteSurfaceKind.screeRock,
          wayType: RouteWayType.alpinePath,
          sacGrade: SacHikingGrade.t4,
          mtbGrade: MtbSingletrackGrade.s3,
        ),
      ];

      // E = 8 + 3 = 11 < 14 -> F1
      final easy = RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty(
        distanceM: 8000,
        elevationGainM: 300,
        spans: spans,
      );
      expect(easy.fitnessLevel, FitnessEffortLevel.f1);
      expect(easy.maxSacGrade, SacHikingGrade.t4);
      expect(easy.maxMtbGrade, isNull);

      // E = 14 + 11.5 = 25.5 (14 <= E < 26) -> F2
      final mod = RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty(
        distanceM: 14000,
        elevationGainM: 1150,
        spans: spans,
      );
      expect(mod.fitnessLevel, FitnessEffortLevel.f2);

      // E = 15 + 11.5 = 26.5 >= 26 -> F3
      final hard = RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty(
        distanceM: 15000,
        elevationGainM: 1150,
        spans: spans,
      );
      expect(hard.fitnessLevel, FitnessEffortLevel.f3);
      expect(hard.maxSacGrade, SacHikingGrade.t4);

      // Boundary E = 14.0 -> F2; E = 26.0 -> F3
      expect(
        RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty(
          distanceM: 10000,
          elevationGainM: 400,
          spans: spans,
        ).fitnessLevel,
        FitnessEffortLevel.f2,
      );
      expect(
        RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty(
          distanceM: 14000,
          elevationGainM: 1200,
          spans: spans,
        ).fitnessLevel,
        FitnessEffortLevel.f3,
      );

      // Cycling selects maxMtbGrade instead of maxSacGrade
      final cycling = RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty(
        distanceM: 15000,
        elevationGainM: 1150,
        spans: spans,
        isCycling: true,
      );
      expect(cycling.fitnessLevel, FitnessEffortLevel.f3);
      expect(cycling.maxSacGrade, isNull);
      expect(cycling.maxMtbGrade, MtbSingletrackGrade.s3);
    });
  });

  group('SurfaceBreakdown.fromTypedSpans & WaytypeBreakdownBar', () {
    test('aggregates RouteTypedSpan proportions into trail/forestRoad/rock/asphalt with 100% rounded sum', () {
      const spans = [
        RouteTypedSpan(
          startDistanceM: 0,
          endDistanceM: 4000,
          surface: RouteSurfaceKind.singletrack,
          wayType: RouteWayType.hikingPath,
        ),
        RouteTypedSpan(
          startDistanceM: 4000,
          endDistanceM: 5000,
          surface: RouteSurfaceKind.alpinePath,
          wayType: RouteWayType.alpinePath,
        ),
        RouteTypedSpan(
          startDistanceM: 5000,
          endDistanceM: 7000,
          surface: RouteSurfaceKind.forestRoad,
          wayType: RouteWayType.forestTrack,
        ),
        RouteTypedSpan(
          startDistanceM: 7000,
          endDistanceM: 8333,
          surface: RouteSurfaceKind.screeRock,
          wayType: RouteWayType.alpinePath,
        ),
        RouteTypedSpan(
          startDistanceM: 8333,
          endDistanceM: 10000,
          surface: RouteSurfaceKind.asphalt,
          wayType: RouteWayType.road,
        ),
      ];

      final breakdown = SurfaceBreakdown.fromTypedSpans(spans);

      expect(breakdown.isEmpty, isFalse);
      expect(breakdown.totalDistanceM, closeTo(10000, 1e-6));
      expect(breakdown.fractionOf(TrailSurfaceKind.trail), closeTo(0.50, 1e-4));
      expect(breakdown.fractionOf(TrailSurfaceKind.forestRoad), closeTo(0.20, 1e-4));
      expect(breakdown.fractionOf(TrailSurfaceKind.rock), closeTo(0.1333, 1e-4));
      expect(breakdown.fractionOf(TrailSurfaceKind.asphalt), closeTo(0.1667, 1e-4));

      final pcts = breakdown.roundedPercentages();
      expect(pcts.values.fold<int>(0, math.max) > 0, isTrue);
      expect(pcts.values.fold<int>(0, (a, b) => a + b), 100);

      expect(SurfaceBreakdown.fromTypedSpans(const []).isEmpty, isTrue);
    });

    testWidgets('SurfaceBreakdownBar triggers onHighlightSurface when a legend item is tapped', (tester) async {
      TrailSurfaceKind? highlighted;
      final breakdown = SurfaceBreakdown.fromTypedSpans(const [
        RouteTypedSpan(
          startDistanceM: 0,
          endDistanceM: 3000,
          surface: RouteSurfaceKind.singletrack,
          wayType: RouteWayType.hikingPath,
        ),
        RouteTypedSpan(
          startDistanceM: 3000,
          endDistanceM: 4000,
          surface: RouteSurfaceKind.asphalt,
          wayType: RouteWayType.road,
        ),
      ]);

      await tester.pumpWidget(
        _wrapWithLocale(
          SizedBox(
            width: 300,
            child: SurfaceBreakdownBar(
              breakdown: breakdown,
              onHighlightSurface: (kind) => highlighted = kind,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Potecă'));
      expect(highlighted, TrailSurfaceKind.trail);

      // Re-rendering with highlightedSurface = trail and tapping again clears highlight
      await tester.pumpWidget(
        _wrapWithLocale(
          SizedBox(
            width: 300,
            child: SurfaceBreakdownBar(
              breakdown: breakdown,
              highlightedSurface: TrailSurfaceKind.trail,
              onHighlightSurface: (kind) => highlighted = kind,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Potecă'));
      expect(highlighted, isNull);
    });

    testWidgets('WaytypeBreakdownBar renders title, segments, percentages, tap highlight, English locale, and shrinks when empty', (tester) async {
      RouteWayType? highlightedWayType;
      const spans = [
        RouteTypedSpan(
          startDistanceM: 0,
          endDistanceM: 6000,
          surface: RouteSurfaceKind.singletrack,
          wayType: RouteWayType.hikingPath,
        ),
        RouteTypedSpan(
          startDistanceM: 6000,
          endDistanceM: 10000,
          surface: RouteSurfaceKind.forestRoad,
          wayType: RouteWayType.forestTrack,
        ),
      ];

      await tester.pumpWidget(
        _wrapWithLocale(
          SizedBox(
            width: 300,
            child: WaytypeBreakdownBar(
              spans: spans,
              onHighlightWayType: (wt) => highlightedWayType = wt,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tipuri de drum'), findsOneWidget);
      expect(find.byKey(const ValueKey('waytype-segment-hikingPath')), findsOneWidget);
      expect(find.byKey(const ValueKey('waytype-segment-forestTrack')), findsOneWidget);
      expect(find.textContaining('60%'), findsOneWidget);
      expect(find.textContaining('40%'), findsOneWidget);

      await tester.tap(find.textContaining('60%'));
      expect(highlightedWayType, RouteWayType.hikingPath);

      await tester.pumpWidget(
        _wrapWithLocale(
          SizedBox(
            width: 300,
            child: WaytypeBreakdownBar(
              spans: spans,
              highlightedWayType: RouteWayType.hikingPath,
              onHighlightWayType: (wt) => highlightedWayType = wt,
            ),
          ),
          locale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Way types'), findsOneWidget);
      expect(find.textContaining('Hiking path'), findsOneWidget);
      await tester.tap(find.textContaining('Hiking path'));
      expect(highlightedWayType, isNull);

      await tester.pumpWidget(
        _wrapWithLocale(const WaytypeBreakdownBar(spans: [])),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(WaytypeBreakdownBar)).height, 0);
    });
  });
}
