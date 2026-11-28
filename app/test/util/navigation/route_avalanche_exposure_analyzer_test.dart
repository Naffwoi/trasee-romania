import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/components/map/terrain_overlay_controls.dart';
import 'package:hiiko/components/trail/avalanche_exposure_summary_banner.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/route_avalanche_exposure_analyzer.dart';

const double _degToRad = math.pi / 180.0;
const double _earthRadiusM = 6371000.0;

Geographic _offsetEast(Geographic origin, double metersEast) {
  final metersPerDegLon =
      _degToRad * _earthRadiusM * math.cos(origin.lat * _degToRad);
  return Geographic(
    lat: origin.lat,
    lon: origin.lon + metersEast / metersPerDegLon,
  );
}

double _metersEast(Geographic origin, double lon) {
  final metersPerDegLon =
      _degToRad * _earthRadiusM * math.cos(origin.lat * _degToRad);
  return (lon - origin.lon) * metersPerDegLon;
}

double _metersNorth(Geographic origin, double lat) {
  const metersPerDegLat = _degToRad * _earthRadiusM;
  return (lat - origin.lat) * metersPerDegLat;
}

Widget _wrapBanner(
  RouteAvalancheExposureReport report, {
  Locale locale = const Locale('en'),
  double width = 320,
  double textScale = 1.0,
}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    theme: ThemeData.light().copyWith(
      extensions: const [OutdoorTokens.light()],
    ),
    builder: (context, child) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      );
    },
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: SingleChildScrollView(
            child: AvalancheExposureSummaryBanner(report: report),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('RouteAvalancheExposureAnalyzer', () {
    test(
      'detects 600 m at 35 deg facing N followed by 1400 m at 8 deg',
      () {
        const origin = Geographic(lat: 45.5, lon: 25.5);
        final tan35 = math.tan(35.0 * _degToRad);
        final tan8 = math.tan(8.0 * _degToRad);

        final dem = DemTileGrid(
          customSampler: (lat, lon) {
            final eastM = _metersEast(origin, lon);
            final northM = _metersNorth(origin, lat);
            // Along northM = 0 both sectors share elevation 2000 m;
            // going North (northM > 0) elevation decreases -> slope faces N.
            final slopeTan = eastM < 600.0 ? tan35 : tan8;
            return 2000.0 - northM * slopeTan;
          },
        );

        final polyline = <Geographic>[
          origin,
          _offsetEast(origin, 600.0),
          _offsetEast(origin, 2000.0),
        ];

        final report = RouteAvalancheExposureAnalyzer.analyze(
          polyline,
          demTileGrid: dem,
        );

        expect(report.hasDemCoverage, isTrue);
        expect(report.totalDistanceM, closeTo(2000.0, 5.0));
        expect(report.metersIn30PlusDeg, closeTo(600.0, 50.0));
        expect(report.maxSlopeDeg, closeTo(35.0, 0.5));
        expect(report.dominantHighExposureAspect, 'N');
      },
    );

    test(
      'returns hasDemCoverage == false cleanly when demTileGrid is null',
      () {
        const origin = Geographic(lat: 45.5, lon: 25.5);
        final polyline = <Geographic>[
          origin,
          _offsetEast(origin, 500.0),
        ];

        final report = RouteAvalancheExposureAnalyzer.analyze(
          polyline,
          demTileGrid: null,
        );

        expect(report.hasDemCoverage, isFalse);
        expect(report.totalDistanceM, closeTo(500.0, 2.0));
        expect(report.meters27To29Deg, 0.0);
        expect(report.meters30To34Deg, 0.0);
        expect(report.meters35To44Deg, 0.0);
        expect(report.meters45PlusDeg, 0.0);
        expect(report.metersIn30PlusDeg, 0.0);
        expect(report.maxSlopeDeg, 0.0);
        expect(report.dominantHighExposureAspect, isNull);
      },
    );

    test(
      'returns hasDemCoverage == false when DEM sampler returns null everywhere',
      () {
        const origin = Geographic(lat: 45.5, lon: 25.5);
        final dem = DemTileGrid(customSampler: (_, _) => null);
        final polyline = <Geographic>[
          origin,
          _offsetEast(origin, 300.0),
        ];

        final report = RouteAvalancheExposureAnalyzer.analyze(
          polyline,
          demTileGrid: dem,
        );

        expect(report.hasDemCoverage, isFalse);
        expect(report.metersIn30PlusDeg, 0.0);
        expect(report.dominantHighExposureAspect, isNull);
      },
    );

    test(
      'resamples long 2-point segments at <= 25 m and separates 27-29 and 35-44 bands',
      () {
        const origin = Geographic(lat: 45.5, lon: 25.5);
        final tan40 = math.tan(40.0 * _degToRad);
        final tan28 = math.tan(28.0 * _degToRad);

        // Continuous piecewise-linear terrain sloping down toward East:
        // [0, 200) -> 28 deg, [200, 400) -> 40 deg, [400, 600] -> 28 deg.
        final dem = DemTileGrid(
          customSampler: (lat, lon) {
            final eastM = _metersEast(origin, lon);
            if (eastM < 200.0) {
              return 2500.0 - eastM * tan28;
            }
            final e200 = 2500.0 - 200.0 * tan28;
            if (eastM < 400.0) {
              return e200 - (eastM - 200.0) * tan40;
            }
            final e400 = e200 - 200.0 * tan40;
            return e400 - (eastM - 400.0) * tan28;
          },
        );

        // Single 600 m segment with only 2 vertices.
        final polyline = <Geographic>[
          origin,
          _offsetEast(origin, 600.0),
        ];

        final report = RouteAvalancheExposureAnalyzer.analyze(
          polyline,
          demTileGrid: dem,
        );

        final expectedTotal =
            SphericalGreatCircle(polyline[0]).distanceTo(polyline[1]);
        expect(report.hasDemCoverage, isTrue);
        expect(report.totalDistanceM, closeTo(expectedTotal, 1.0));
        expect(report.meters35To44Deg, closeTo(200.0, 50.0));
        expect(report.meters27To29Deg, closeTo(400.0, 60.0));
        expect(report.maxSlopeDeg, closeTo(40.0, 0.5));
        expect(report.dominantHighExposureAspect, 'E');
      },
    );

    test(
      'classifies 30-34 and 45+ bands and all 8 downslope compass aspects accurately',
      () {
        const origin = Geographic(lat: 45.5, lon: 25.5);
        final polyline = <Geographic>[origin, _offsetEast(origin, 200.0)];

        final expectedWinds = <(double azimuthDeg, String wind)>[
          (0.0, 'N'),
          (45.0, 'NE'),
          (90.0, 'E'),
          (135.0, 'SE'),
          (180.0, 'S'),
          (225.0, 'SW'),
          (270.0, 'W'),
          (315.0, 'NW'),
        ];

        final tan32 = math.tan(32.0 * _degToRad);
        for (final (azDeg, wind) in expectedWinds) {
          final azRad = azDeg * _degToRad;
          final downEast = math.sin(azRad);
          final downNorth = math.cos(azRad);

          final dem = DemTileGrid(
            customSampler: (lat, lon) {
              final eastM = _metersEast(origin, lon);
              final northM = _metersNorth(origin, lat);
              // Elevation decreases along (downEast, downNorth).
              return 2000.0 - (eastM * downEast + northM * downNorth) * tan32;
            },
          );

          final report = RouteAvalancheExposureAnalyzer.analyze(
            polyline,
            demTileGrid: dem,
          );
          expect(report.dominantHighExposureAspect, wind, reason: 'az=$azDeg');
          expect(report.meters30To34Deg, closeTo(200.0, 2.0));
        }

        // Verify 45+ band.
        final tan48 = math.tan(48.0 * _degToRad);
        final steepDem = DemTileGrid(
          customSampler: (lat, lon) =>
              2000.0 - _metersNorth(origin, lat) * tan48,
        );
        final steepReport = RouteAvalancheExposureAnalyzer.analyze(
          polyline,
          demTileGrid: steepDem,
        );
        expect(steepReport.meters45PlusDeg, closeTo(200.0, 2.0));
        expect(steepReport.maxSlopeDeg, closeTo(48.0, 0.5));
        expect(steepReport.dominantHighExposureAspect, 'N');
      },
    );

    test('handles empty or single-point polylines without throwing', () {
      final dem = DemTileGrid(customSampler: (_, _) => 1500.0);

      final empty = RouteAvalancheExposureAnalyzer.analyze(
        const <Geographic>[],
        demTileGrid: dem,
      );
      expect(empty.hasDemCoverage, isFalse);
      expect(empty.totalDistanceM, 0.0);

      final single = RouteAvalancheExposureAnalyzer.analyze(
        const <Geographic>[Geographic(lat: 45.5, lon: 25.5)],
        demTileGrid: dem,
      );
      expect(single.hasDemCoverage, isFalse);
      expect(single.totalDistanceM, 0.0);
    });
  });

  group('AvalancheExposureSummaryBanner', () {
    testWidgets(
      'renders offline hint cleanly without overflow at 320px when hasDemCoverage is false',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const report = RouteAvalancheExposureReport(
          totalDistanceM: 1200,
          meters27To29Deg: 0,
          meters30To34Deg: 0,
          meters35To44Deg: 0,
          meters45PlusDeg: 0,
          maxSlopeDeg: 0,
          dominantHighExposureAspect: null,
          hasDemCoverage: false,
        );

        await tester.pumpWidget(_wrapBanner(report, width: 320));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Slopes over 30°'), findsOneWidget);
        expect(
          find.text('Download DEM terrain for slope exposure analysis here.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'renders safe low-angle copy when maxSlopeDeg < 30 without overflow at 320px',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const report = RouteAvalancheExposureReport(
          totalDistanceM: 2000,
          meters27To29Deg: 180,
          meters30To34Deg: 0,
          meters35To44Deg: 0,
          meters45PlusDeg: 0,
          maxSlopeDeg: 28.4,
          dominantHighExposureAspect: null,
          hasDemCoverage: true,
        );

        await tester.pumpWidget(
          _wrapBanner(report, width: 320, textScale: 1.3),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Slopes over 30°'), findsOneWidget);
        expect(
          find.text('No sectors >= 30° along route (max 28°)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'renders steep summary, dominant aspect, and slope bands without overflow at 320px',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const report = RouteAvalancheExposureReport(
          totalDistanceM: 2000,
          meters27To29Deg: 120,
          meters30To34Deg: 150,
          meters35To44Deg: 400,
          meters45PlusDeg: 50,
          maxSlopeDeg: 47.2,
          dominantHighExposureAspect: 'N',
          hasDemCoverage: true,
        );

        await tester.pumpWidget(
          _wrapBanner(report, width: 320, textScale: 1.3),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Slopes over 30°'), findsOneWidget);
        expect(
          find.text('600 m over slopes >= 30° (max 47°)'),
          findsOneWidget,
        );
        expect(find.text('Dominant aspect: N'), findsOneWidget);
      },
    );

    testWidgets(
      'AvalancheExposureSummaryBanner shows disclaimer and opens ANM nivology bulletin URL',
      (tester) async {
        Uri? launched;
        const report = RouteAvalancheExposureReport(
          totalDistanceM: 2000,
          meters27To29Deg: 0,
          meters30To34Deg: 150,
          meters35To44Deg: 0,
          meters45PlusDeg: 0,
          maxSlopeDeg: 33.0,
          dominantHighExposureAspect: 'N',
          hasDemCoverage: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            theme: ThemeData.light().copyWith(
              extensions: const [OutdoorTokens.light()],
            ),
            home: Scaffold(
              body: AvalancheExposureSummaryBanner(
                report: report,
                urlLauncher: (uri, {mode = LaunchMode.platformDefault}) async {
                  launched = uri;
                  return true;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pante peste 30°'), findsOneWidget);
        expect(find.text('Nu e prognoză de avalanșă.'), findsOneWidget);
        final anmFinder = find.byKey(const ValueKey('avalanche-banner-anm-link'));
        expect(anmFinder, findsOneWidget);
        expect(find.text('Buletinul nivologic ANM'), findsOneWidget);
        await tester.tap(anmFinder);
        await tester.pumpAndSettle();
        expect(
          launched.toString(),
          'https://www.meteoromania.ro/avertizari/buletin-nivometeorologic/',
        );
      },
    );

    testWidgets(
      'SlopeLegendPill shows Pante peste 30°, disclaimer, and ANM bulletin link',
      (tester) async {
        Uri? launched;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: SlopeLegendPill(
                urlLauncher: (uri, {mode = LaunchMode.platformDefault}) async {
                  launched = uri;
                  return true;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pante peste 30°'), findsOneWidget);
        expect(find.text('Nu e prognoză de avalanșă.'), findsOneWidget);
        final anmFinder = find.byKey(const ValueKey('slope-anm-bulletin-link'));
        expect(anmFinder, findsOneWidget);
        expect(find.text('Buletinul nivologic ANM'), findsOneWidget);
        await tester.tap(anmFinder);
        await tester.pumpAndSettle();
        expect(
          launched.toString(),
          'https://www.meteoromania.ro/avertizari/buletin-nivometeorologic/',
        );
      },
    );
  });
}
