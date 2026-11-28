import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/components/trail/hike_recap_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';

Widget _wrapCard({
  required Widget child,
  Locale locale = const Locale('en'),
  double width = 260,
}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Center(
        child: SizedBox(width: width, child: child),
      ),
    ),
  );
}

void main() {
  // ~4 km track in Bucegi (45.4100 -> 45.4457 lat, ~3.97 km).
  const longWinterTrack = <(double lat, double lon, double? ele)>[
    (45.4100, 25.4560, 1400),
    (45.4190, 25.4561, 1650),
    (45.4280, 25.4562, 1950),
    (45.4370, 25.4562, 2250),
    (45.4457, 25.4563, 2505),
  ];
  const longWinterSpeeds = <double>[8.0, 22.0, 41.0, 61.4, 15.0];

  // ~670 m track (<= 1000 m total, so 500 m trim on each end -> empty).
  const shortUnofficialTrack = <(double lat, double lon, double? ele)>[
    (45.4100, 25.4560, 1400),
    (45.4130, 25.4560, 1450),
    (45.4160, 25.4560, 1500),
  ];
  const shortSpeeds = <double>[12.0, 35.0, 52.0];

  group('K3-4: Winter HikeRecapCard badges & localization', () {
    testWidgets(
      'renders all 3 winter badges in EN without overflow on 9:16 and compact 1:1',
      (tester) async {
        final data = HikeRecapData(
          trailName: 'Sinaia – Valea Dorului',
          massifName: 'Bucegi',
          date: DateTime.utc(2026, 2, 14),
          distanceM: 18400,
          elevationGainM: 420,
          duration: const Duration(hours: 3, minutes: 15),
          trackPoints: longWinterTrack,
          isOfficialTrail: false,
          isWinterActivity: true,
          runsCount: 6,
          verticalDropM: 1850,
          topSpeedKmh: 61.4,
          trackSpeedsKmh: longWinterSpeeds,
        );

        // 9:16 Story card
        await tester.pumpWidget(
          _wrapCard(
            locale: const Locale('en'),
            width: 250,
            child: HikeRecapCard(
              data: data,
              aspectRatio: HikeRecapAspectRatio.story9x16,
              style: HikeRecapStyle.slate,
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('6 runs'), findsOneWidget);
        expect(find.text('-1850 m vertical'), findsOneWidget);
        expect(find.text('61.4 km/h'), findsOneWidget);

        // Compact 1:1 Square card at narrow 220 px width
        await tester.pumpWidget(
          _wrapCard(
            locale: const Locale('en'),
            width: 220,
            child: HikeRecapCard(
              data: data,
              aspectRatio: HikeRecapAspectRatio.square1x1,
              style: HikeRecapStyle.dark,
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('6 runs'), findsOneWidget);
        expect(find.text('-1850 m vertical'), findsOneWidget);
        expect(find.text('61.4 km/h'), findsOneWidget);
      },
    );

    testWidgets(
      'renders all 3 winter badges in RO without overflow on compact card',
      (tester) async {
        final data = HikeRecapData(
          trailName: 'Postăvarul – Lupului',
          massifName: 'Postăvarul',
          date: DateTime.utc(2026, 1, 22),
          distanceM: 22100,
          elevationGainM: 110,
          duration: const Duration(hours: 4, minutes: 5),
          trackPoints: longWinterTrack,
          isWinterActivity: true,
          runsCount: 6,
          verticalDropM: 1850,
          topSpeedKmh: 61.4,
          trackSpeedsKmh: longWinterSpeeds,
        );

        await tester.pumpWidget(
          _wrapCard(
            locale: const Locale('ro'),
            width: 240,
            child: HikeRecapCard(
              data: data,
              aspectRatio: HikeRecapAspectRatio.square1x1,
              style: HikeRecapStyle.light,
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.text('6 coborâri'), findsOneWidget);
        expect(find.text('-1850 m D-'), findsOneWidget);
        expect(find.text('61,4 km/h'), findsOneWidget);
      },
    );

    testWidgets(
      'non-winter default HikeRecapData renders identically without winter badges',
      (tester) async {
        final data = HikeRecapData(
          trailName: 'Bușteni – Vârful Omu',
          date: DateTime.utc(2026, 8, 15),
          distanceM: 12400,
          elevationGainM: 1420,
          duration: const Duration(hours: 4, minutes: 30),
          trackPoints: longWinterTrack,
          isOfficialTrail: false,
        );

        expect(data.isWinterActivity, isFalse);
        expect(data.runsCount, isNull);
        expect(data.verticalDropM, isNull);
        expect(data.topSpeedKmh, isNull);
        expect(data.trackSpeedsKmh, isNull);

        await tester.pumpWidget(
          _wrapCard(
            locale: const Locale('en'),
            width: 260,
            child: HikeRecapCard(
              data: data,
              aspectRatio: HikeRecapAspectRatio.square1x1,
              style: HikeRecapStyle.dark,
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('winter-recap-badges')),
          findsNothing,
        );
        expect(find.text('12,4 km'), findsOneWidget);
        expect(find.text('+1 420 m'), findsOneWidget);
        expect(find.text('4 h 30'), findsOneWidget);
        expect(find.text('hiiko · Carpați'), findsOneWidget);
      },
    );

    testWidgets(
      'does not show winter badges when isWinterActivity is false even if winter metrics are provided',
      (tester) async {
        final data = HikeRecapData(
          trailName: 'Summer Ridge',
          date: DateTime.utc(2026, 7, 10),
          distanceM: 10200,
          elevationGainM: 800,
          duration: const Duration(hours: 3),
          trackPoints: longWinterTrack,
          isWinterActivity: false,
          runsCount: 6,
          verticalDropM: 1850,
          topSpeedKmh: 61.4,
        );

        await tester.pumpWidget(
          _wrapCard(
            locale: const Locale('en'),
            width: 260,
            child: HikeRecapCard(data: data),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('winter-recap-badges')),
          findsNothing,
        );
        expect(find.text('6 runs'), findsNothing);
      },
    );

    testWidgets(
      'renders only non-null winter badges when some winter metrics are null',
      (tester) async {
        final data = HikeRecapData(
          trailName: 'Azuga – Sorica',
          date: DateTime.utc(2026, 2, 1),
          distanceM: 9500,
          elevationGainM: 50,
          duration: const Duration(hours: 2),
          trackPoints: longWinterTrack,
          isWinterActivity: true,
          runsCount: 4,
          verticalDropM: null,
          topSpeedKmh: 52.3,
        );

        await tester.pumpWidget(
          _wrapCard(
            locale: const Locale('en'),
            width: 250,
            child: HikeRecapCard(data: data),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.text('4 runs'), findsOneWidget);
        expect(find.text('52.3 km/h'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('winter-recap-vertical-drop-badge')),
          findsNothing,
        );
      },
    );
  });

  group('K3-4: DI-14 privacy trim & speed alignment', () {
    test(
      'trimTrackEndsForPrivacy trims <= 1000 m unofficial track to empty even when trackSpeedsKmh is provided',
      () {
        expect(trimTrackEndsForPrivacy(shortUnofficialTrack, 500.0), isEmpty);

        final trimmed = trimTrackAndSpeedsForPrivacy(
          shortUnofficialTrack,
          500.0,
          trackSpeedsKmh: shortSpeeds,
        );
        expect(trimmed.points, isEmpty);
        expect(trimmed.speedsKmh, isEmpty);

        final data = HikeRecapData(
          trailName: 'Short Backyard Test',
          date: DateTime.utc(2026, 2, 10),
          distanceM: 670,
          elevationGainM: 100,
          duration: const Duration(minutes: 20),
          trackPoints: shortUnofficialTrack,
          isOfficialTrail: false,
          privacyTrimM: 500.0,
          isWinterActivity: true,
          runsCount: 1,
          verticalDropM: 100,
          topSpeedKmh: 52.0,
          trackSpeedsKmh: shortSpeeds,
        );

        expect(data.privacySafeSimplifiedTrack, isEmpty);
        final paired = data.privacySafeSimplifiedTrackWithSpeeds;
        expect(paired.points, isEmpty);
        expect(paired.speedsKmh, isEmpty);
      },
    );

    test(
      'keeps trimmed privacy core and aligned speeds on longer unofficial winter track',
      () {
        final data = HikeRecapData(
          trailName: 'Backcountry Bucegi',
          date: DateTime.utc(2026, 2, 14),
          distanceM: 4000,
          elevationGainM: 1105,
          duration: const Duration(hours: 2, minutes: 10),
          trackPoints: longWinterTrack,
          isOfficialTrail: false,
          privacyTrimM: 500.0,
          isWinterActivity: true,
          runsCount: 2,
          verticalDropM: 1105,
          topSpeedKmh: 61.4,
          trackSpeedsKmh: longWinterSpeeds,
        );

        final simplified = data.privacySafeSimplifiedTrack;
        final paired = data.privacySafeSimplifiedTrackWithSpeeds;

        expect(simplified.length, greaterThanOrEqualTo(2));
        expect(paired.points.length, equals(simplified.length));
        expect(paired.speedsKmh, isNotNull);
        expect(paired.speedsKmh!.length, equals(paired.points.length));

        // Verify start & end points are trimmed ~500 m from original endpoints.
        final startTrimDist = SphericalGreatCircle(
          Geographic(
            lat: longWinterTrack.first.$1,
            lon: longWinterTrack.first.$2,
          ),
        ).distanceTo(
          Geographic(lat: paired.points.first.$1, lon: paired.points.first.$2),
        );
        final endTrimDist = SphericalGreatCircle(
          Geographic(
            lat: longWinterTrack.last.$1,
            lon: longWinterTrack.last.$2,
          ),
        ).distanceTo(
          Geographic(lat: paired.points.last.$1, lon: paired.points.last.$2),
        );
        expect(startTrimDist, closeTo(500.0, 20.0));
        expect(endTrimDist, closeTo(500.0, 20.0));

        // Interpolated start speed between 8.0 and 22.0 (~halfway of 1000m seg).
        expect(paired.speedsKmh!.first, greaterThan(8.0));
        expect(paired.speedsKmh!.first, lessThan(22.0));
      },
    );
  });

  group('K3-4: Speed-colored track CustomPainter', () {
    test('winterSpeedHeatmapColor maps #22C55E -> #F59E0B -> #EF4444 -> #8B5CF6', () {
      expect(winterSpeedHeatmapColor(0.0), const Color(0xFF22C55E));
      expect(winterSpeedHeatmapColor(20.0), const Color(0xFFF59E0B));
      expect(winterSpeedHeatmapColor(40.0), const Color(0xFFEF4444));
      expect(winterSpeedHeatmapColor(60.0), const Color(0xFF8B5CF6));
      expect(winterSpeedHeatmapColor(85.0), const Color(0xFF8B5CF6));
    });

    testWidgets(
      'renders speed-colored track segments when trackSpeedsKmh is provided and monochrome when omitted',
      (tester) async {
        // Non-collinear track (> 8m lateral offset) so Douglas-Peucker keeps all vertices.
        const curvedWinterTrack = <(double lat, double lon, double? ele)>[
          (45.4100, 25.4520, 1400),
          (45.4190, 25.4590, 1650),
          (45.4280, 25.4510, 1950),
          (45.4370, 25.4600, 2250),
          (45.4457, 25.4540, 2505),
        ];
        final winterData = HikeRecapData(
          trailName: 'Speed Heatmap Track',
          date: DateTime.utc(2026, 2, 14),
          distanceM: 4000,
          elevationGainM: 1100,
          duration: const Duration(hours: 1, minutes: 30),
          trackPoints: curvedWinterTrack,
          isOfficialTrail: true,
          isWinterActivity: true,
          runsCount: 3,
          verticalDropM: 1100,
          topSpeedKmh: 61.4,
          trackSpeedsKmh: longWinterSpeeds,
        );

        await tester.pumpWidget(
          _wrapCard(
            child: HikeRecapCard(data: winterData),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        final trackPaintFinder = find.byKey(
          const ValueKey('hike-recap-track-paint'),
        );
        expect(trackPaintFinder, findsOneWidget);
        final speedPainter =
            tester.widget<CustomPaint>(trackPaintFinder).painter!;

        // Paint onto a PictureRecorder and verify speed-heatmap pixels appear.
        final speedHasRedOrPurple = await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          speedPainter.paint(canvas, const Size(200, 150));
          final picture = recorder.endRecording();
          final image = await picture.toImage(200, 150);
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          picture.dispose();
          if (bytes == null) return false;
          final data = bytes.buffer.asUint8List();
          for (var i = 0; i < data.length; i += 4) {
            final r = data[i];
            final g = data[i + 1];
            final b = data[i + 2];
            final a = data[i + 3];
            // High-speed segment (#EF4444 / #8B5CF6) has strong red/blue channel
            // and low green channel, unlike slate green accent (#34D399).
            if (a > 200 && r > 180 && g < 120 && (r > g + 60 || b > g + 60)) {
              return true;
            }
          }
          return false;
        });
        expect(speedHasRedOrPurple, isTrue);

        // Monochrome fallback when trackSpeedsKmh is omitted.
        final monoData = HikeRecapData(
          trailName: 'Monochrome Track',
          date: DateTime.utc(2026, 8, 15),
          distanceM: 4000,
          elevationGainM: 1100,
          duration: const Duration(hours: 1, minutes: 30),
          trackPoints: curvedWinterTrack,
          isOfficialTrail: true,
        );

        await tester.pumpWidget(
          _wrapCard(
            child: HikeRecapCard(data: monoData),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        final monoPainter =
            tester.widget<CustomPaint>(trackPaintFinder).painter!;
        expect(speedPainter.shouldRepaint(monoPainter), isTrue);

        final monoHasRedOrPurple = await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          monoPainter.paint(canvas, const Size(200, 150));
          final picture = recorder.endRecording();
          final image = await picture.toImage(200, 150);
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          picture.dispose();
          if (bytes == null) return false;
          final data = bytes.buffer.asUint8List();
          for (var i = 0; i < data.length; i += 4) {
            final r = data[i];
            final g = data[i + 1];
            final b = data[i + 2];
            final a = data[i + 3];
            if (a > 200 && r > 180 && g < 120 && (r > g + 60 || b > g + 60)) {
              return true;
            }
          }
          return false;
        });
        expect(monoHasRedOrPurple, isFalse);
      },
    );
  });
}
