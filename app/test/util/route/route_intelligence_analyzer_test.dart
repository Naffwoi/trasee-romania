import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/route/route_intelligence_analyzer.dart';

void main() {
  group('RouteIntelligenceAnalyzer (I4-1)', () {
    test(
      'detects sustained steep grade (>20% over >=400m), Naismith moving time, and alpine exposure (>1800m)',
      () {
        // Build a route:
        // - Flat 500 m approach at 1560 m
        // - Steep 1200 m climb +320 m (~26.7% grade, 1560 m -> 1880 m)
        // - High ridge 500 m staying at 1880 m (> 1800 m alpine exposure)
        const metersPerDegLat = 111320.0;
        const baseLat = 45.4000;
        const baseLon = 25.4500;

        ({double lat, double lon, double ele}) ptAt(double northM, double ele) {
          return (lat: baseLat + northM / metersPerDegLat, lon: baseLon, ele: ele);
        }

        final points = <({double lat, double lon, double? ele})>[
          ptAt(0, 1560),
          ptAt(500, 1560),
          // 1.2 km climb with +320 m elevation gain (26.67%) split into 300 m steps.
          ptAt(800, 1640),
          ptAt(1100, 1720),
          ptAt(1400, 1800),
          ptAt(1700, 1880),
          ptAt(2200, 1880),
        ];

        final report = RouteIntelligenceAnalyzer.analyzePoints(points);

        expect(report.totalDistanceM, closeTo(2200.0, 15.0));
        expect(report.elevationGainM, closeTo(320.0, 1.0));
        expect(report.maxElevationM, closeTo(1880.0, 0.5));
        expect(report.hasAlpineExposure, isTrue);

        expect(report.steepWarnings, hasLength(1));
        final w = report.steepWarnings.single;
        expect(w.startDistanceM, closeTo(500.0, 15.0));
        expect(w.endDistanceM, closeTo(1700.0, 20.0));
        expect(w.lengthM, closeTo(1200.0, 20.0));
        expect(w.avgGradePct, closeTo(26.67, 0.5));

        // Naismith: 2.2 km / 4.5 km/h (~1760s) + 320m climb / 600m/h (~1920s) ~ 3500-3900s.
        expect(report.estimatedDurationSeconds, inInclusiveRange(3000, 4500));
      },
    );

    test('short steep bump (<400m) does not emit a steep warning', () {
      const metersPerDegLat = 111320.0;
      const baseLat = 45.4000;
      const baseLon = 25.4500;
      final points = <({double lat, double lon, double? ele})>[
        (lat: baseLat, lon: baseLon, ele: 900.0),
        (
          lat: baseLat + 250.0 / metersPerDegLat,
          lon: baseLon,
          ele: 970.0, // 28% over 250 m (< 400 m)
        ),
        (
          lat: baseLat + 1500.0 / metersPerDegLat,
          lon: baseLon,
          ele: 1020.0, // ~4% gentle grade
        ),
      ];

      final report = RouteIntelligenceAnalyzer.analyzePoints(points);
      expect(report.steepWarnings, isEmpty);
      expect(report.hasAlpineExposure, isFalse);
      expect(report.maxElevationM, 1020.0);
    });

    test('handles <2 points gracefully', () {
      final emptyReport = RouteIntelligenceAnalyzer.analyzePoints(const []);
      expect(emptyReport.totalDistanceM, 0.0);
      expect(emptyReport.estimatedDurationSeconds, 0);
      expect(emptyReport.steepWarnings, isEmpty);
      expect(emptyReport.hasAlpineExposure, isFalse);
      expect(math.max(0, emptyReport.estimatedDurationSeconds), 0);
    });
  });
}
