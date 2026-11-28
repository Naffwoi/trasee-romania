import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/nav_menu_sheet.dart';
import 'package:hiiko/components/navigation/nav_pause_overlay.dart';
import 'package:hiiko/components/navigation/nav_ready_card.dart';
import 'package:hiiko/components/navigation/nav_summit_card.dart';
import 'package:hiiko/components/navigation/nav_sunset_alert_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';

Widget _wrapRo(
  Widget child, {
  TargetPlatform platform = TargetPlatform.android,
  bool disableAnimations = false,
  Size size = const Size(375, 667),
  double textScale = 1.0,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      textScaler: TextScaler.linear(textScale),
      disableAnimations: disableAnimations,
    ),
    child: MaterialApp(
      theme: ThemeData(platform: platform),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('NavReadyCard & NavReadyTopBar (D01 Gata de plecare)', () {
    testWidgets('shows GPS pill, stats, trail card, real battery %, and 56dp Start CTA', (
      tester,
    ) async {
      var started = 0;
      var openedTrail = 0;
      var backed = 0;
      var layersTapped = 0;
      var requestedPerms = 0;

      await tester.pumpWidget(
        _wrapRo(
          Column(
            children: [
              NavReadyTopBar(
                hasGoodGps: true,
                onBack: () => backed++,
                onLayers: () => layersTapped++,
              ),
              const Spacer(),
              NavReadyCard(
                trailName: 'Bușteni – Vârful Omu',
                statsSummary: '12,4 km · ↑ 1 420 m · 6 h 10',
                gpsAccuracyM: 8,
                batteryPercent: 82,
                batteryHoursRemaining: 9.0,
                availableOffline: true,
                showPermissionsPrompt: true,
                onRequestPermissions: () => requestedPerms++,
                onOpenTrail: () => openedTrail++,
                onStart: () => started++,
              ),
            ],
          ),
        ),
      );

      expect(find.byKey(const ValueKey('nav-ready-back-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-ready-gps-pill')), findsOneWidget);
      expect(find.text('GPS bun'), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-ready-layers-btn')), findsOneWidget);
      expect(find.text('Gata de plecare'), findsNothing);
      expect(find.text('0:00'), findsOneWidget);
      expect(find.text('timp'), findsOneWidget);
      expect(find.text('0,0 km'), findsOneWidget);
      expect(find.text('distanță'), findsOneWidget);
      expect(find.text('Bușteni – Vârful Omu'), findsOneWidget);
      expect(find.text('12,4 km · ↑ 1 420 m · 6 h 10'), findsOneWidget);
      expect(find.text('Baterie 82% · ajunge pentru ~9 h'), findsOneWidget);

      final startBtn = find.byKey(const ValueKey('nav-ready-start-btn'));
      expect(find.text('Start'), findsOneWidget);
      expect(tester.getSize(startBtn).height, greaterThanOrEqualTo(56));

      await tester.tap(find.byKey(const ValueKey('nav-ready-back-btn')));
      await tester.tap(find.byKey(const ValueKey('nav-ready-layers-btn')));
      await tester.tap(find.byKey(const ValueKey('nav-ready-trail-card')));
      await tester.tap(find.byKey(const ValueKey('nav-ready-permissions-btn')));
      await tester.tap(startBtn);
      expect(backed, 1);
      expect(layersTapped, 1);
      expect(openedTrail, 1);
      expect(requestedPerms, 1);
      expect(started, 1);
    });

    testWidgets('omits battery pill when batteryPercent is null and fits 320x568@1.3x', (
      tester,
    ) async {
      for (final (size, scale) in const [
        (Size(320, 568), 1.3),
        (Size(375, 667), 1.0),
        (Size(430, 932), 1.0),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapRo(
            Column(
              children: [
                NavReadyTopBar(
                  hasGoodGps: false,
                  onBack: () {},
                  onLayers: () {},
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: SingleChildScrollView(
                      child: NavReadyCard(
                        trailName: 'Traseu de creastă lung în Munții Făgăraș',
                        statsSummary: '18,2 km · ↑ 1 650 m',
                        gpsAccuracyM: null,
                        batteryPercent: null,
                        onStart: () {},
                      ),
                    ),
                  ),
                ),
              ],
            ),
            size: size,
            textScale: scale,
          ),
        );

        expect(find.text('GPS slab'), findsOneWidget);
        expect(find.byKey(const ValueKey('nav-ready-battery-pill')), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('showNavMenuSheet / NavMenuSheet (D02 Meniul turei)', () {
    testWidgets('renders only provided callbacks, >=48dp rows, no X close btn, and closes on tap', (
      tester,
    ) async {
      var pauseTapped = 0;
      var gpsTapped = 0;
      var layersTapped = 0;

      await tester.pumpWidget(
        _wrapRo(
          Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () {
                  showNavMenuSheet(
                    ctx,
                    destinationName: 'Vf. Omu',
                    etaLabel: '16:15',
                    currentAltitudeM: 1840,
                    liveLocationValue: 'Pornită',
                    layers3dValue: '3D activ',
                    onTogglePause: () => pauseTapped++,
                    onLayersAnd3d: () => layersTapped++,
                    onGpsDetails: () => gpsTapped++,
                  );
                },
                child: const Text('open-menu'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open-menu'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('nav-menu-profile-card')), findsOneWidget);
      expect(find.text('Spre Vf. Omu · 16:15'), findsOneWidget);
      expect(find.text('acum 1 840 m'), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-menu-close-btn')), findsNothing);
      expect(find.byKey(const ValueKey('nav-menu-activity')), findsNothing);
      expect(find.byKey(const ValueKey('nav-menu-conditions')), findsNothing);
      expect(find.byKey(const ValueKey('nav-menu-layers-3d')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-menu-gps-details')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-menu-live-location')), findsNothing);
      expect(find.byKey(const ValueKey('nav-menu-group')), findsNothing);
      expect(find.byKey(const ValueKey('nav-menu-pause-btn')), findsOneWidget);
      expect(find.text('Pauză'), findsOneWidget);

      expect(
        tester
            .getSize(find.byKey(const ValueKey('nav-menu-gps-details')))
            .height,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('nav-menu-pause-btn'))).height,
        greaterThanOrEqualTo(52),
      );

      await tester.tap(find.byKey(const ValueKey('nav-menu-pause-btn')));
      await tester.pumpAndSettle();
      expect(pauseTapped, 1);

      await tester.tap(find.text('open-menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-menu-layers-3d')));
      await tester.pumpAndSettle();
      expect(layersTapped, 1);

      await tester.tap(find.text('open-menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-menu-gps-details')));
      await tester.pumpAndSettle();
      expect(gpsTapped, 1);
    });

    testWidgets('all 7 D02 rows fit 320x568@1.3x without overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapRo(
          NavMenuSheet(
            isPaused: true,
            destinationName: 'Vf. Omu',
            etaLabel: '16:15',
            currentAltitudeM: 1840,
            liveLocationValue: 'Pornită',
            groupValue: '3 pe hartă',
            alertsValue: 'Ieșire de pe potecă · Apus',
            layers3dValue: '3D activ',
            gpsDetailsValue: '±6 m',
            onTogglePause: () {},
            onLiveLocation: () {},
            onGroup: () {},
            onAlerts: () {},
            onSwitchTrail: () {},
            onAddWaypoint: () {},
            onLayersAnd3d: () {},
            onGpsDetails: () {},
          ),
          size: const Size(320, 568),
          textScale: 1.3,
        ),
      );

      expect(find.text('Locație live'), findsOneWidget);
      expect(find.text('Grupul'), findsOneWidget);
      expect(find.text('Alerte'), findsOneWidget);
      expect(find.text('Schimbă traseul'), findsOneWidget);
      expect(find.text('Adaugă un punct'), findsOneWidget);
      expect(find.text('Straturi și 3D'), findsOneWidget);
      expect(find.text('Detalii GPS'), findsOneWidget);
      expect(find.text('Continuă'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('right-aligns trailing value next to chevron and shows no duplicate start/end labels when omitted', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapRo(
          NavMenuSheet(
            isPaused: false,
            destinationName: 'Vf. Omu',
            etaLabel: '16:15',
            currentAltitudeM: 886,
            liveLocationValue: 'Oprită',
            onTogglePause: () {},
            onLiveLocation: () {},
            onGpsDetails: () {},
            gpsDetailsValue: '±15 m',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rowBox = tester.getRect(
        find.byKey(const ValueKey('nav-menu-live-location')),
      );
      final valueBox = tester.getRect(find.text('Oprită'));
      // Value sits right-aligned near the chevron on the right side of the row.
      expect(rowBox.right - valueBox.right, lessThan(44));
      expect(find.text('acum 886 m'), findsOneWidget);
    });
  });

  group('NavPauseOverlay (D04 Pauză)', () {
    testWidgets('renders top pill, dimmed stats, note, >=52dp buttons, and zero BackdropFilter', (
      tester,
    ) async {
      var resumed = 0;
      var finished = 0;

      await tester.pumpWidget(
        _wrapRo(
          NavPauseOverlay(
            pausedDuration: const Duration(minutes: 4, seconds: 5),
            elapsedDuration: const Duration(hours: 1, minutes: 12),
            distanceMeters: 4200,
            elevationGainMeters: 310,
            onResume: () => resumed++,
            onFinish: () => finished++,
          ),
          platform: TargetPlatform.android,
        ),
      );

      expect(find.byKey(const ValueKey('nav-pause-top-pill')), findsOneWidget);
      expect(find.text('Pauză · 4:05'), findsOneWidget);
      expect(
        find.text('Timpul e oprit. Locația live merge mai departe.'),
        findsOneWidget,
      );
      expect(find.text('timp'), findsOneWidget);
      expect(find.text('distanță'), findsOneWidget);
      expect(find.text('urcare'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);

      final resumeBtn = find.byKey(const ValueKey('nav-pause-resume-btn'));
      final finishBtn = find.byKey(const ValueKey('nav-pause-finish-btn'));
      expect(find.text('Continuă'), findsOneWidget);
      expect(find.text('Termină'), findsOneWidget);
      expect(tester.getSize(resumeBtn).height, greaterThanOrEqualTo(52));
      expect(tester.getSize(finishBtn).height, greaterThanOrEqualTo(52));

      await tester.tap(resumeBtn);
      await tester.tap(finishBtn);
      expect(resumed, 1);
      expect(finished, 1);
    });

    testWidgets('respects disableAnimations on iOS and fits 320x568@1.3x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapRo(
          NavPauseOverlay(
            pausedDuration: const Duration(hours: 1, minutes: 2, seconds: 3),
            onResume: () {},
            onFinish: () {},
          ),
          platform: TargetPlatform.iOS,
          disableAnimations: true,
          size: const Size(320, 568),
          textScale: 1.3,
        ),
      );

      expect(find.text('Pauză · 1:02:03'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('NavSunsetAlertCard (D06 Alertă apus)', () {
    testWidgets('pre-sunset bottom card shows single-source copy, advice box, and >=48dp actions', (
      tester,
    ) async {
      var showedDescent = 0;
      var snoozed = 0;

      await tester.pumpWidget(
        _wrapRo(
          Padding(
            padding: const EdgeInsets.all(12),
            child: NavSunsetAlertCard(
              sunsetTime: DateTime(2026, 10, 15, 18, 35),
              isAfterSunset: false,
              isRidgeSunset: false,
              timeUntilSunset: const Duration(hours: 1, minutes: 10),
              remainingDescentDuration: const Duration(hours: 2, minutes: 20),
              shortestDescentVia: 'Valea Cerbului',
              onShowDescent: () => showedDescent++,
              onDismiss: () {},
              onSnooze30m: () => snoozed++,
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('nav-sunset-alert-card')), findsOneWidget);
      expect(find.text('Apune în 1 h 10.'), findsOneWidget);
      expect(find.text('Până jos ai nevoie de 2 h 20.'), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-sunset-advice-box')), findsOneWidget);
      expect(
        find.text(
          'Întoarce-te acum sau coboară pe drumul cel mai scurt, prin Valea Cerbului.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('nav-sunset-ridge-pill')), findsNothing);

      final descentBtn = find.byKey(const ValueKey('nav-sunset-descent-btn'));
      final snoozeBtn = find.byKey(const ValueKey('nav-sunset-snooze-btn'));
      expect(find.text('Arată coborârea'), findsOneWidget);
      expect(find.text('Am lanternă, continui'), findsOneWidget);
      expect(tester.getSize(descentBtn).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(snoozeBtn).height, greaterThanOrEqualTo(48));

      await tester.tap(descentBtn);
      await tester.tap(snoozeBtn);
      expect(showedDescent, 1);
      expect(snoozed, 1);

      // After-sunset fallback at 320x568@1.3x
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapRo(
          SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: NavSunsetAlertCard(
              sunsetTime: DateTime(2026, 10, 15, 18, 35),
              isAfterSunset: true,
              isRidgeSunset: true,
              onDismiss: () {},
              onSnooze30m: () {},
            ),
          ),
          size: const Size(320, 568),
          textScale: 1.3,
        ),
      );

      expect(find.text('Soarele a apus.'), findsOneWidget);
      expect(
        find.text('Întoarce-te acum sau coboară pe drumul cel mai scurt.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('NavSummitCard & isWithinSummitRadius (D9 Vârf)', () {
    test('isWithinSummitRadius checks 30 m Haversine radius accurately', () {
      const summitLat = 45.4458;
      const summitLon = 25.4563;

      expect(
        isWithinSummitRadius(
          userLat: summitLat,
          userLon: summitLon,
          summitLat: summitLat,
          summitLon: summitLon,
        ),
        isTrue,
      );
      // ~20 m north (~0.00018 deg lat)
      expect(
        isWithinSummitRadius(
          userLat: summitLat + 0.00018,
          userLon: summitLon,
          summitLat: summitLat,
          summitLon: summitLon,
        ),
        isTrue,
      );
      // ~55 m north (~0.0005 deg lat)
      expect(
        isWithinSummitRadius(
          userLat: summitLat + 0.0005,
          userLon: summitLon,
          summitLat: summitLat,
          summitLon: summitLon,
        ),
        isFalse,
      );
      // Invalid inputs guard
      expect(
        isWithinSummitRadius(
          userLat: double.nan,
          userLon: summitLon,
          summitLat: summitLat,
          summitLon: summitLon,
        ),
        isFalse,
      );
    });

    testWidgets('renders summit title, elevation, >=48dp actions, and fits 320x568@1.3x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var tookPhoto = 0;
      var dismissed = 0;

      await tester.pumpWidget(
        _wrapRo(
          Padding(
            padding: const EdgeInsets.all(12),
            child: NavSummitCard(
              summitName: 'Vârful Omu',
              summitElevationM: 2505,
              onTakePhoto: () => tookPhoto++,
              onDismiss: () => dismissed++,
            ),
          ),
          size: const Size(320, 568),
          textScale: 1.3,
        ),
      );

      expect(find.byKey(const ValueKey('nav-summit-card')), findsOneWidget);
      expect(find.text('Ai ajuns pe vârf!'), findsOneWidget);
      expect(find.text('Vârful Omu · 2 505 m'), findsOneWidget);
      expect(find.text('Fă o poză'), findsOneWidget);

      final photoBtn = find.byKey(const ValueKey('nav-summit-photo-btn'));
      final closeBtn = find.byKey(const ValueKey('nav-summit-dismiss-btn'));
      expect(tester.getSize(photoBtn).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(closeBtn).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(closeBtn).height, greaterThanOrEqualTo(48));
      expect(tester.widget<IconButton>(closeBtn).tooltip, isNotEmpty);

      await tester.tap(photoBtn);
      await tester.tap(closeBtn);
      expect(tookPhoto, 1);
      expect(dismissed, 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('NavSunsetAlertCard (D06) & estimateReturnDescentDuration', () {
    testWidgets(
      'distinguishes sun still up vs sun already set and avoids summit ETA as descent duration',
      (tester) async {
        final nowUp = DateTime(2026, 11, 27, 16, 15);
        final sunsetLater = DateTime(2026, 11, 27, 16, 38);

        await tester.pumpWidget(
          _wrapRo(
            NavSunsetAlertCard(
              sunsetTime: sunsetLater,
              isAfterSunset: true,
              isRidgeSunset: true,
              clock: () => nowUp,
              onDismiss: () {},
              onSnooze30m: () {},
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Apune în 23 min.'), findsOneWidget);
        expect(find.text('Soarele a apus.'), findsNothing);

        final nowAfter = DateTime(2026, 11, 27, 17, 10);
        await tester.pumpWidget(
          _wrapRo(
            NavSunsetAlertCard(
              sunsetTime: sunsetLater,
              isAfterSunset: true,
              isRidgeSunset: true,
              remainingDescentDuration: const Duration(minutes: 95),
              clock: () => nowAfter,
              onDismiss: () {},
              onSnooze30m: () {},
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Soarele a apus.'), findsOneWidget);
        expect(find.text('Până jos ai nevoie de 1 h 35.'), findsOneWidget);
      },
    );

    test('estimateReturnDescentDuration returns null near start and Tobler downhill duration mid-trail', () {
      const pts = <NavTrackPoint>[
        NavTrackPoint(lat: 45.4116, lon: 25.5376, ele: 900, distanceM: 0, gradePct: 12),
        NavTrackPoint(lat: 45.4160, lon: 25.5300, ele: 1500, distanceM: 4000, gradePct: 15),
        NavTrackPoint(lat: 45.4200, lon: 25.5200, ele: 2000, distanceM: 8000, gradePct: 12.5),
      ];
      expect(estimateReturnDescentDuration(pts, 0), isNull);
      expect(estimateReturnDescentDuration(pts, 120), isNull);
      final descent = estimateReturnDescentDuration(pts, 4000);
      expect(descent, isNotNull);
      expect(descent!.inMinutes, inInclusiveRange(30, 80));
    });
  });
}
