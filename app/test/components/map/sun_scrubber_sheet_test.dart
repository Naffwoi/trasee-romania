import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/sun_scrubber_sheet.dart';
import 'package:hiiko/components/map/terrain_overlay_controls.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/map/terrain_3d.dart';
import 'package:hiiko/util/navigation/sun_calc.dart';

void main() {
  // Bușteni coordinates & summer evening timestamp specified by RD8-1.
  const busteniLat = 45.4119;
  const busteniLon = 25.5378;
  // 2026-07-15 20:30 Europe/Bucharest (EEST = UTC+3) => 17:30 UTC.
  const bucharestSummerOffset = Duration(hours: 3);
  final busteniEveningUtc = DateTime.utc(2026, 7, 15, 17, 30);

  const sampleStyle = '''
{
  "version": 8,
  "sources": {
    "hillshadeSource": {
      "type": "raster-dem",
      "url": "https://tiles.mapterhorn.com/tilejson.json"
    }
  },
  "layers": [
    {
      "id": "background",
      "type": "background",
      "paint": {"background-color": "#f1f3f0"}
    },
    {
      "id": "hillshade",
      "type": "hillshade",
      "source": "hillshadeSource",
      "paint": {
        "hillshade-exaggeration": 0.5
      }
    }
  ]
}
''';

  Widget buildApp(
    Widget child, {
    ThemeData? theme,
    Locale locale = const Locale('ro'),
    double textScale = 1.0,
    bool disableAnimations = false,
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
          disableAnimations: disableAnimations,
        ),
        child: inner!,
      ),
      home: Scaffold(body: child),
    );
  }

  group('terrain_3d withTerrainAndSun', () {
    test('kTerrain3dSupported remains false (MapLibre Native spike)', () {
      expect(kTerrain3dSupported, isFalse);
    });

    test(
      'writes normalized hillshade-illumination-direction and applies tilted hillshade exaggeration when on',
      () {
        final sun = getSunPosition(busteniEveningUtc, busteniLat, busteniLon);
        final out = withTerrainAndSun(
          sampleStyle,
          on: true,
          terrainSupported: kTerrain3dSupported,
          sunAzimuthDeg: sun.azimuthDeg,
        );
        final doc = jsonDecode(out) as Map<String, dynamic>;
        expect(doc.containsKey('terrain'), isFalse);

        final layers = (doc['layers'] as List).cast<Map<String, dynamic>>();
        final hillshade = layers.firstWhere((l) => l['id'] == 'hillshade');
        final paint = hillshade['paint'] as Map<String, dynamic>;
        expect(paint['hillshade-exaggeration'], 0.8);
        expect(
          (paint['hillshade-illumination-direction'] as num).toDouble(),
          closeTo(((sun.azimuthDeg % 360) + 360) % 360, 1e-6),
        );
      },
    );

    test('normalizes negative and >360 azimuth values cleanly', () {
      final negOut = withTerrainAndSun(
        sampleStyle,
        on: false,
        terrainSupported: false,
        sunAzimuthDeg: -30.0,
      );
      final negDoc = jsonDecode(negOut) as Map<String, dynamic>;
      final negLayer = (negDoc['layers'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((l) => l['id'] == 'hillshade');
      expect(
        (negLayer['paint'] as Map<String, dynamic>)['hillshade-illumination-direction'],
        closeTo(330.0, 1e-6),
      );
      expect(
        (negLayer['paint'] as Map<String, dynamic>)['hillshade-exaggeration'],
        0.5,
      );

      final wrapOut = withTerrainAndSun(
        sampleStyle,
        on: false,
        terrainSupported: false,
        sunAzimuthDeg: 405.0,
      );
      final wrapDoc = jsonDecode(wrapOut) as Map<String, dynamic>;
      final wrapLayer = (wrapDoc['layers'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((l) => l['id'] == 'hillshade');
      expect(
        (wrapLayer['paint'] as Map<String, dynamic>)['hillshade-illumination-direction'],
        closeTo(45.0, 1e-6),
      );
    });

    test('returns input unchanged when on is false and sunAzimuthDeg is null', () {
      expect(
        withTerrainAndSun(
          sampleStyle,
          on: false,
          terrainSupported: false,
        ),
        same(sampleStyle),
      );
    });
  });

  group('SunScrubberSheet — Bușteni 2026-07-15 20:30 local', () {
    testWidgets(
      'displays azimuth & altitude within 0.5° of getSunPosition, sunset from getSunTimes, and honest tilted note',
      (tester) async {
        final expectedSun = getSunPosition(
          busteniEveningUtc,
          busteniLat,
          busteniLon,
        );
        final expectedTimes = getSunTimes(
          busteniEveningUtc,
          busteniLat,
          busteniLon,
        );
        final expectedSunsetWall = expectedTimes.sunset!
            .toUtc()
            .add(bucharestSummerOffset);
        final expectedSunsetHhMm =
            '${expectedSunsetWall.hour.toString().padLeft(2, '0')}:${expectedSunsetWall.minute.toString().padLeft(2, '0')}';

        final snapshot = computeSunScrubberSnapshot(
          busteniEveningUtc,
          busteniLat,
          busteniLon,
          displayUtcOffset: bucharestSummerOffset,
        );
        expect(
          (snapshot.azimuthDeg - expectedSun.azimuthDeg).abs(),
          lessThanOrEqualTo(0.5),
        );
        expect(
          (snapshot.altitudeDeg - expectedSun.altitudeDeg).abs(),
          lessThanOrEqualTo(0.5),
        );
        expect(
          (snapshot.azimuthDeg.round() - expectedSun.azimuthDeg).abs(),
          lessThanOrEqualTo(0.5),
        );
        expect(
          (snapshot.altitudeDeg.round() - expectedSun.altitudeDeg).abs(),
          lessThanOrEqualTo(0.5),
        );
        expect(snapshot.timeLabel, '20:30');
        expect(snapshot.sunsetLabel, expectedSunsetHhMm);

        DateTime? lastTime;
        double? lastAzimuth;
        final fixedNow = DateTime.utc(2026, 7, 15, 9, 0); // 12:00 EEST

        await tester.pumpWidget(
          buildApp(
            SunScrubberSheet(
              lat: busteniLat,
              lon: busteniLon,
              initialTime: busteniEveningUtc,
              displayUtcOffset: bucharestSummerOffset,
              nowProvider: () => fixedNow,
              onTimeChanged: (dt) => lastTime = dt,
              onAzimuthChanged: (az) => lastAzimuth = az,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('sun-scrubber-sheet')), findsOneWidget);
        expect(find.text('Soarele pe hartă'), findsOneWidget);
        expect(find.text('20:30'), findsOneWidget);
        expect(
          find.text('Azimut ${expectedSun.azimuthDeg.round()}°'),
          findsOneWidget,
        );
        expect(
          find.text('Altitudine ${expectedSun.altitudeDeg.round()}°'),
          findsOneWidget,
        );
        expect(find.text('Apus $expectedSunsetHhMm'), findsOneWidget);
        expect(
          find.text('Relief înclinat (60°) cu direcția umbrelor după soare.'),
          findsOneWidget,
        );

        // Close IconButton must have a non-empty tooltip.
        final closeBtn = tester.widget<IconButton>(
          find.byKey(const ValueKey('sun-scrubber-close-btn')),
        );
        expect(closeBtn.tooltip, isNotNull);
        expect(closeBtn.tooltip!.trim(), isNotEmpty);

        // Tapping "Acum" resets to nowProvider (12:00 EEST) and emits azimuth.
        await tester.tap(find.byKey(const ValueKey('sun-scrubber-now-btn')));
        await tester.pumpAndSettle();
        expect(lastTime, fixedNow);
        expect(
          lastAzimuth,
          closeTo(getSunPosition(fixedNow, busteniLat, busteniLon).azimuthDeg, 0.5),
        );
        expect(find.text('12:00'), findsOneWidget);
      },
    );

    testWidgets(
      'scrubbing the slider updates displayed time and emits sun azimuth',
      (tester) async {
        DateTime? changedTime;
        double? changedAz;
        final localEvening = DateTime(2026, 7, 15, 20, 30);

        await tester.pumpWidget(
          buildApp(
            SunScrubberSheet(
              lat: busteniLat,
              lon: busteniLon,
              initialTime: localEvening,
              onTimeChanged: (dt) => changedTime = dt,
              onAzimuthChanged: (az) => changedAz = az,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final slider = find.byKey(const ValueKey('sun-scrubber-slider'));
        expect(slider, findsOneWidget);

        // Drag left toward morning.
        await tester.drag(slider, const Offset(-120, 0));
        await tester.pumpAndSettle();

        expect(changedTime, isNotNull);
        expect(changedAz, isNotNull);
        expect(
          changedAz!,
          closeTo(
            getSunPosition(changedTime!, busteniLat, busteniLon).azimuthDeg,
            0.5,
          ),
        );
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
              SunScrubberSheet(
                lat: busteniLat,
                lon: busteniLon,
                initialTime: busteniEveningUtc,
                displayUtcOffset: bucharestSummerOffset,
              ),
              theme: theme,
              textScale: 1.3,
              disableAnimations: true,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'SolarTimeScrubberCard preserves key, shows sunset label, and has zero overflow at 320x568 @ 1.3x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final localTime = DateTime(2026, 7, 15, 20, 30);
        final times = getSunTimes(localTime, busteniLat, busteniLon);
        final sunsetLocal = times.sunset!.toLocal();
        final sunsetHhMm =
            '${sunsetLocal.hour.toString().padLeft(2, '0')}:${sunsetLocal.minute.toString().padLeft(2, '0')}';

        DateTime? updated;
        await tester.pumpWidget(
          buildApp(
            Center(
              child: SolarTimeScrubberCard(
                lat: busteniLat,
                lon: busteniLon,
                simulatedTime: localTime,
                onChanged: (t) => updated = t,
              ),
            ),
            textScale: 1.3,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('solar-time-scrubber')),
          findsOneWidget,
        );
        expect(find.text('Apus $sunsetHhMm'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.drag(find.byType(Slider), const Offset(-40, 0));
        await tester.pump();
        expect(updated, isNotNull);
      },
    );

    testWidgets('showSunScrubberSheet opens modal sheet and closes cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showSunScrubberSheet(
                context,
                lat: busteniLat,
                lon: busteniLon,
                initialTime: busteniEveningUtc,
                displayUtcOffset: bucharestSummerOffset,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('sun-scrubber-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sun-scrubber-close-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sun-scrubber-sheet')), findsNothing);
    });
  });
}
