import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/trail/elevation_profile.dart';
import 'package:hiiko/components/trail/surface_breakdown_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/theme.dart';

/// Builds a 3-point due-north track where 0.0045 deg latitude ≈ 500.38 m,
/// yielding points at ~0 m, ~500 m, and ~1000 m with linear elevation.
Gpx _threePointTrack() {
  return Gpx()
    ..trks = [
      Trk(
        trksegs: [
          Trkseg(
            trkpts: [
              Wpt(
                lat: 45.0000,
                lon: 25.0000,
                ele: 1000.0,
                time: DateTime.utc(2026, 11, 24, 8, 0),
              ),
              Wpt(
                lat: 45.0045,
                lon: 25.0040,
                ele: 1100.0,
                time: DateTime.utc(2026, 11, 24, 8, 15),
              ),
              Wpt(
                lat: 45.0090,
                lon: 25.0080,
                ele: 1300.0,
                time: DateTime.utc(2026, 11, 24, 8, 40),
              ),
            ],
          ),
        ],
      ),
    ];
}

Widget _wrap(Widget child) {
  return ProviderScope(
    overrides: [unitProvider.overrideWithValue('metric')],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('ElevationProfile bidirectional scrub <-> map sync', () {
    testWidgets('horizontal scrub at X=50% emits linearly interpolated lat/lon/elevation and null on release', (tester) async {
      final gpx = _threePointTrack();
      final raw = buildRawTrackPoints(gpx);
      final totalDist = raw.last.distanceM;
      final events = <ElevationScrubSample?>[];

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 454, // 54px left axis + 400px plotWidth
            height: 220,
            child: ElevationProfile(
              gpx: gpx,
              smoothingWindowSize: 1,
              enableLineTouch: true,
              onScrubChanged: events.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chartRect = tester.getRect(find.byType(LineChart));
      // Plot area starts at left + 54.0 and has width 400.0 -> 25% = +100px, 75% = +300px
      final quarterPlotX = chartRect.left + 54.0 + (chartRect.width - 54.0) * 0.25;
      final midPlotX = chartRect.left + 54.0 + (chartRect.width - 54.0) * 0.50;
      final threeQuarterPlotX = chartRect.left + 54.0 + (chartRect.width - 54.0) * 0.75;
      final centerY = chartRect.center.dy;

      final gesture = await tester.startGesture(Offset(quarterPlotX, centerY));
      await tester.pump();
      await gesture.moveTo(Offset(midPlotX, centerY));
      await tester.pump();

      final midSample = events.whereType<ElevationScrubSample>().last;
      expect(midSample.distanceM, closeTo(totalDist * 0.50, 5.0));
      expect(midSample.elevationM, closeTo(1100.0, 2.0));
      expect(midSample.lat, closeTo(45.0045, 0.0002));
      expect(midSample.lon, closeTo(25.0040, 0.0002));

      // Move to 75% along track (halfway between point 1 and point 2)
      // Verify exact linear interpolation strictly between vertices!
      await gesture.moveTo(Offset(threeQuarterPlotX, centerY));
      await tester.pump();

      final threeQuarterSample = events.whereType<ElevationScrubSample>().last;
      expect(threeQuarterSample.distanceM, closeTo(totalDist * 0.75, 5.0));
      expect(threeQuarterSample.elevationM, closeTo(1200.0, 2.0));
      expect(threeQuarterSample.lat, closeTo((45.0045 + 45.0090) / 2, 0.0002));
      expect(threeQuarterSample.lon, closeTo((25.0040 + 25.0080) / 2, 0.0002));

      await gesture.up();
      await tester.pump();

      expect(events.last, isNull);
    });

    testWidgets('vertical drag over ElevationProfile scrolls parent SingleChildScrollView without being stolen', (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 400,
            height: 300,
            child: SingleChildScrollView(
              controller: scrollController,
              child: Column(
                children: [
                  ElevationProfile(
                    gpx: _threePointTrack(),
                    smoothingWindowSize: 1,
                    enableLineTouch: true,
                    onScrubChanged: (_) {},
                  ),
                  const SizedBox(height: 600),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ElevationProfile), const Offset(0, -150));
      await tester.pumpAndSettle();

      expect(scrollController.offset, greaterThan(80));
    });

    testWidgets('externalHighlightedDistanceM = 750.0 renders vertical marker line on chart at 750 m', (tester) async {
      final gpx = _threePointTrack();

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 436,
            height: 220,
            child: ElevationProfile(
              gpx: gpx,
              smoothingWindowSize: 1,
              externalHighlightedDistanceM: 750.0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chartData = tester.widget<LineChart>(find.byType(LineChart)).data;
      expect(
        chartData.extraLinesData.verticalLines.any(
          (line) => (line.x - 750.0).abs() < 1e-6,
        ),
        isTrue,
      );
      // Also draws a marker dot bar at x = 750.0
      expect(
        chartData.lineBarsData.any(
          (bar) => bar.spots.length == 1 && (bar.spots.single.x - 750.0).abs() < 1e-6,
        ),
        isTrue,
      );
    });
  });

  group('SurfaceBreakdownBar', () {
    testWidgets('renders 60% / 30% / 10% proportional widths and tabular labels for [6km trail, 3km forest road, 1km asphalt]', (tester) async {
      final breakdown = SurfaceBreakdown.fromSegments(const [
        SurfaceSegment(kind: TrailSurfaceKind.trail, distanceM: 6000),
        SurfaceSegment(kind: TrailSurfaceKind.forestRoad, distanceM: 3000),
        SurfaceSegment(kind: TrailSurfaceKind.asphalt, distanceM: 1000),
      ]);

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 300,
            child: SurfaceBreakdownBar(breakdown: breakdown),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Suprafață estimată'), findsOneWidget);
      expect(find.textContaining('Potecă'), findsOneWidget);
      expect(find.textContaining('Drum forestier'), findsOneWidget);
      expect(find.textContaining('Asfalt'), findsOneWidget);
      expect(find.textContaining('60%'), findsOneWidget);
      expect(find.textContaining('30%'), findsOneWidget);
      expect(find.textContaining('10%'), findsOneWidget);

      final trailWidth = tester
          .getSize(find.byKey(const ValueKey('surface-segment-trail')))
          .width;
      final forestWidth = tester
          .getSize(find.byKey(const ValueKey('surface-segment-forestRoad')))
          .width;
      final asphaltWidth = tester
          .getSize(find.byKey(const ValueKey('surface-segment-asphalt')))
          .width;
      final totalWidth = trailWidth + forestWidth + asphaltWidth;

      expect(trailWidth / totalWidth, closeTo(0.60, 0.01));
      expect(forestWidth / totalWidth, closeTo(0.30, 0.01));
      expect(asphaltWidth / totalWidth, closeTo(0.10, 0.01));
    });

    testWidgets('returns SizedBox.shrink() with zero height when surface metadata is absent', (tester) async {
      await tester.pumpWidget(
        _wrap(
          SurfaceBreakdownBar(
            gpx: _threePointTrack(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Suprafață estimată'), findsNothing);
      expect(tester.getSize(find.byType(SurfaceBreakdownBar)).height, 0);
    });
  });
}
