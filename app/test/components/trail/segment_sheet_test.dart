import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/components/trail/segment_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/theme.dart';

void main() {
  // Synthetic ~8.89 km north-bound ridge trail:
  // 0.08 deg latitude ≈ 8.895 km (1 deg ≈ 111.195 km).
  // Climb 1000m -> 1600m over first half (+600m), descend 1600m -> 1300m over second half (-300m).
  final samplePoints = <Geographic>[
    const Geographic(lon: 25.50, lat: 45.40, elev: 1000),
    const Geographic(lon: 25.50, lat: 45.42, elev: 1300),
    const Geographic(lon: 25.50, lat: 45.44, elev: 1600),
    const Geographic(lon: 25.50, lat: 45.46, elev: 1450),
    const Geographic(lon: 25.50, lat: 45.48, elev: 1300),
  ];

  Widget buildApp(
    Widget child, {
    ThemeData? theme,
    Locale locale = const Locale('ro'),
    double textScale = 1.0,
  }) {
    return MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: inner!,
      ),
      home: Scaffold(body: child),
    );
  }

  group('computeTrailSegmentStats', () {
    test('calculates full trail distance, gain, loss, grade, and Naismith duration', () {
      final stats = computeTrailSegmentStats(samplePoints);

      expect(stats.totalDistanceM, closeTo(8895.0, 50.0));
      expect(stats.startKm, closeTo(0.0, 1e-6));
      expect(stats.endKm, closeTo(stats.totalDistanceM / 1000.0, 1e-6));
      expect(stats.segmentDistanceM, closeTo(stats.totalDistanceM, 1e-6));
      expect(stats.elevationGainM, closeTo(600.0, 0.5));
      expect(stats.elevationLossM, closeTo(300.0, 0.5));

      final expectedGrade = (300.0 / stats.segmentDistanceM) * 100.0;
      expect(stats.avgGradePercent, closeTo(expectedGrade, 0.05));

      final expectedMinutes =
          (((stats.segmentDistanceM / 1000.0) / 4.0) + (600.0 / 600.0)) * 60.0;
      expect(stats.estimatedDurationMinutes, closeTo(expectedMinutes, 1.0));
    });

    test('interpolates sub-segment cleanly between arbitrary startKm and endKm', () {
      final halfKm = computeTrailSegmentStats(samplePoints).totalDistanceM / 2000.0;
      // First half is a pure +600m climb.
      final climb = computeTrailSegmentStats(
        samplePoints,
        startKm: 0.0,
        endKm: halfKm,
      );
      expect(climb.elevationGainM, closeTo(600.0, 1.0));
      expect(climb.elevationLossM, closeTo(0.0, 0.5));
      expect(climb.avgGradePercent, greaterThan(10.0));

      // Middle slice from 1/4 to 1/2 of total distance => +300m gain, 0m loss.
      final midClimb = computeTrailSegmentStats(
        samplePoints,
        startKm: halfKm / 2.0,
        endKm: halfKm,
      );
      expect(midClimb.elevationGainM, closeTo(300.0, 1.5));
      expect(midClimb.elevationLossM, closeTo(0.0, 0.5));

      // Second half is a pure -300m descent.
      final descent = computeTrailSegmentStats(
        samplePoints,
        startKm: halfKm,
      );
      expect(descent.elevationGainM, closeTo(0.0, 0.5));
      expect(descent.elevationLossM, closeTo(300.0, 1.0));
      expect(descent.avgGradePercent, lessThan(-5.0));
    });

    test('handles empty, single-point, and 2D-without-elevation tracks safely', () {
      final empty = computeTrailSegmentStats(const []);
      expect(empty.segmentDistanceM, 0.0);
      expect(empty.estimatedDurationMinutes, 0);

      final flat2d = computeTrailSegmentStats(const [
        Geographic(lon: 25.50, lat: 45.40),
        Geographic(lon: 25.50, lat: 45.44),
      ]);
      expect(flat2d.elevationGainM, 0.0);
      expect(flat2d.elevationLossM, 0.0);
      expect(flat2d.segmentDistanceM, greaterThan(4000.0));
      expect(flat2d.estimatedDurationMinutes, greaterThan(60));
    });
  });

  group('SegmentSheet widget', () {
    testWidgets(
      'displays title, range, sparkline, 4 metric pills, tooltipped close button, and updates on slider change',
      (tester) async {
        TrailSegmentStats? lastStats;

        await tester.pumpWidget(
          buildApp(
            SegmentSheet(
              points: samplePoints,
              trailName: 'Bușteni – Vf. Omu',
              onSegmentChanged: (s) => lastStats = s,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('segment-sheet')), findsOneWidget);
        expect(find.text('Porțiune de traseu'), findsOneWidget);
        expect(find.byKey(const ValueKey('segment-sparkline')), findsOneWidget);
        expect(find.byKey(const ValueKey('segment-range-slider')), findsOneWidget);
        expect(find.byKey(const ValueKey('segment-metric-distance')), findsOneWidget);
        expect(find.byKey(const ValueKey('segment-metric-gain')), findsOneWidget);
        expect(find.byKey(const ValueKey('segment-metric-loss')), findsOneWidget);
        expect(find.byKey(const ValueKey('segment-metric-duration')), findsOneWidget);
        expect(find.text('+600 m'), findsOneWidget);
        expect(find.text('-300 m'), findsOneWidget);

        final closeBtn = tester.widget<IconButton>(
          find.byKey(const ValueKey('segment-sheet-close-btn')),
        );
        expect(closeBtn.tooltip, isNotNull);
        expect(closeBtn.tooltip!.trim(), isNotEmpty);

        // Drag start thumb right on the RangeSlider to narrow the segment.
        final sliderFinder = find.byKey(const ValueKey('segment-range-slider'));
        final topLeft = tester.getTopLeft(sliderFinder);
        final size = tester.getSize(sliderFinder);
        await tester.dragFrom(
          Offset(topLeft.dx + 24, topLeft.dy + size.height / 2),
          Offset(size.width * 0.35, 0),
        );
        await tester.pumpAndSettle();

        expect(lastStats, isNotNull);
        expect(lastStats!.startKm, greaterThan(0.5));
        expect(lastStats!.segmentDistanceM, lessThan(8500.0));
      },
    );

    testWidgets(
      'renders cleanly with zero overflow at 320x568 @ 1.3x in both light and dark modes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
          await tester.pumpWidget(
            buildApp(
              SegmentSheet(
                points: samplePoints,
                trailName: 'Bușteni – Cabana Babele – Vf. Omu',
              ),
              theme: theme,
              textScale: 1.3,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets('showSegmentSheet opens modal sheet and closes cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showSegmentSheet(
                context,
                points: samplePoints,
                trailName: 'Bușteni – Vf. Omu',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('segment-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('segment-sheet-close-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('segment-sheet')), findsNothing);
    });
  });
}
