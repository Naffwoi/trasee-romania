import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/compass_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/theme/theme.dart';

void main() {
  Widget buildApp(
    Widget child, {
    ThemeData? theme,
    Locale locale = const Locale('ro'),
    double textScale = 1.0,
    bool disableAnimations = false,
    Stream<CompassHeadingReading?>? compassStream,
  }) {
    return ProviderScope(
      overrides: [
        if (compassStream != null)
          liveCompassProvider.overrideWithValue(compassStream),
      ],
      child: MaterialApp(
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
      ),
    );
  }

  group('computePeakBearingInfo', () {
    // Observer at Bușteni (45.4119, 25.5378), target due north and due east.
    test('computes bearing, cardinal, distance, and aligned cue within <= 8°', () {
      final north = computePeakBearingInfo(
        userLat: 45.40,
        userLon: 25.50,
        peakLat: 45.50,
        peakLon: 25.50,
        headingDeg: 5.0,
        localeCode: 'ro',
      );
      expect(north.bearingDeg, closeTo(0.0, 0.5));
      expect(north.cardinal, 'N');
      expect(north.distanceM, greaterThan(10000));
      expect(north.signedDeltaDeg, isNotNull);
      expect(north.signedDeltaDeg!, closeTo(-5.0, 0.5));
      expect(north.isAligned, isTrue);

      final exactBoundary = computePeakBearingInfo(
        userLat: 45.40,
        userLon: 25.50,
        peakLat: 45.50,
        peakLon: 25.50,
        headingDeg: 352.0,
      );
      expect(exactBoundary.signedDeltaDeg!, closeTo(8.0, 0.5));
      expect(exactBoundary.isAligned, isTrue);
    });

    test('computes signed turn-right (+) and turn-left (-) deltas across 0°/360° wrap', () {
      // Peak due East (~90°); user facing 30° -> turn right +60°.
      final turnRight = computePeakBearingInfo(
        userLat: 45.40,
        userLon: 25.50,
        peakLat: 45.40,
        peakLon: 25.65,
        headingDeg: 30.0,
      );
      expect(turnRight.bearingDeg, closeTo(90.0, 1.0));
      expect(turnRight.cardinal, 'E');
      expect(turnRight.signedDeltaDeg!, greaterThan(55.0));
      expect(turnRight.isAligned, isFalse);

      // Peak due West (~270°); user facing 10° -> turn left -100°.
      final turnLeft = computePeakBearingInfo(
        userLat: 45.40,
        userLon: 25.50,
        peakLat: 45.40,
        peakLon: 25.35,
        headingDeg: 10.0,
        localeCode: 'ro',
      );
      expect(turnLeft.bearingDeg, closeTo(270.0, 1.0));
      expect(turnLeft.cardinal, 'V');
      expect(turnLeft.signedDeltaDeg!, closeTo(-100.0, 1.5));
      expect(turnLeft.isAligned, isFalse);
    });

    test('handles null heading cleanly', () {
      final info = computePeakBearingInfo(
        userLat: 45.40,
        userLon: 25.50,
        peakLat: 45.50,
        peakLon: 25.50,
      );
      expect(info.signedDeltaDeg, isNull);
      expect(info.isAligned, isFalse);
    });
  });

  group('CompassSheet widget', () {
    testWidgets(
      'shows heading, peak bearing banner, turn-right / turn-left / aligned cues, and close tooltip',
      (tester) async {
        const peakEast = CompassPeakTarget(
          name: 'Vf. Omu',
          lat: 45.40,
          lon: 25.65,
          elevationM: 2505,
        );

        // Facing 30° toward ~90° peak -> turn right ~60°.
        await tester.pumpWidget(
          buildApp(
            const CompassSheet(
              headingOverride: 30.0,
              userLat: 45.40,
              userLon: 25.50,
              selectedPeak: peakEast,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('compass-sheet')), findsOneWidget);
        expect(find.text('Busolă'), findsOneWidget);
        expect(find.text('30° NE'), findsOneWidget);
        expect(find.textContaining('Direcție spre Vf. Omu:'), findsOneWidget);
        expect(find.textContaining('spre dreapta'), findsOneWidget);

        final closeBtn = tester.widget<IconButton>(
          find.byKey(const ValueKey('compass-sheet-close-btn')),
        );
        expect(closeBtn.tooltip, isNotNull);
        expect(closeBtn.tooltip!.trim(), isNotEmpty);

        // Facing 150° toward ~90° peak -> turn left ~60°.
        await tester.pumpWidget(
          buildApp(
            const CompassSheet(
              headingOverride: 150.0,
              userLat: 45.40,
              userLon: 25.50,
              selectedPeak: peakEast,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('spre stânga'), findsOneWidget);

        // Facing 88° toward ~90° peak -> aligned.
        await tester.pumpWidget(
          buildApp(
            const CompassSheet(
              headingOverride: 88.0,
              userLat: 45.40,
              userLon: 25.50,
              selectedPeak: peakEast,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ești aliniat cu vârful'), findsOneWidget);
      },
    );

    testWidgets('shows compass_no_sensor when sensor heading is unavailable', (
      tester,
    ) async {
      final controller = StreamController<CompassHeadingReading?>.broadcast(
        sync: true,
      );
      addTearDown(controller.close);

      await tester.pumpWidget(
        buildApp(
          const CompassSheet(),
          compassStream: controller.stream,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Busola nu este disponibilă pe acest dispozitiv.'),
        findsOneWidget,
      );

      // Emitting a heading reading switches immediately to live dial.
      controller.add(const CompassHeadingReading(heading: 180.0, accuracy: 8.0));
      await tester.pumpAndSettle();
      expect(find.text('180° S'), findsOneWidget);
      expect(
        find.text('Busola nu este disponibilă pe acest dispozitiv.'),
        findsNothing,
      );
    });

    testWidgets(
      'renders with zero overflow at 320x568 @ 1.3x in light/dark and respects disableAnimations',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const peak = CompassPeakTarget(
          name: 'Vf. Moldoveanu',
          lat: 45.5994,
          lon: 24.7364,
          elevationM: 2544,
        );

        for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
          await tester.pumpWidget(
            buildApp(
              const CompassSheet(
                headingOverride: 242.0,
                userLat: 45.4119,
                userLon: 25.5378,
                selectedPeak: peak,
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

    testWidgets('showCompassSheet opens modal sheet and closes cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showCompassSheet(
                context,
                headingOverride: 120.0,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('compass-sheet')), findsOneWidget);
      expect(find.text('120° SE'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('compass-sheet-close-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('compass-sheet')), findsNothing);
    });
  });
}
