import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/navigation/off_trail_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/navigation/backtrack_route.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/off_trail_side.dart';

BacktrackRoute _sampleBacktrack() => const BacktrackRoute(
  points: <Geographic>[
    Geographic(lat: 45.0020, lon: 25.0012),
    Geographic(lat: 45.0010, lon: 25.0000),
  ],
  offTrailPoints: <OffTrailPoint>[
    OffTrailPoint(lat: 45.0020, lon: 25.0012, ele: 1120, distanceM: 0, gradePct: 0),
    OffTrailPoint(lat: 45.0010, lon: 25.0000, ele: 1140, distanceM: 180, gradePct: 11),
  ],
  rejoinPoint: Geographic(lat: 45.0010, lon: 25.0000),
  distanceM: 180,
  estimatedSeconds: 240,
  ascentM: 20,
  descentM: 0,
  maxSlopeDeg: 8,
  initialBearingDeg: 225,
);

OffTrailRerouteResult _sampleTerrain(OffTrailMode mode, {
  required double distM,
  required int sec,
  required double ascentM,
  required double slopeDeg,
}) => OffTrailRerouteResult(
  mode: mode,
  points: const <OffTrailPoint>[
    OffTrailPoint(lat: 45.0020, lon: 25.0012, ele: 1120, distanceM: 0, gradePct: 0),
    OffTrailPoint(lat: 45.0025, lon: 25.0000, ele: 1150, distanceM: 120, gradePct: 15),
  ],
  rejoinPoint: const Geographic(lat: 45.0025, lon: 25.0000),
  rejoinAlongTrackM: 280,
  rejoinEleM: 1150,
  distanceM: distM,
  estimatedSeconds: sec,
  ascentM: ascentM,
  descentM: 0,
  maxSlopeDeg: slopeDeg,
  avoidedSteepHazard: false,
  initialBearingDeg: 300,
  instruction: '',
  slopeAdvice: '',
);

Widget _wrapRo(Widget home, {Size size = const Size(390, 844), double scale = 1.0}) {
  return MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      locale: const Locale('ro'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

void main() {
  group('OffTrailSheet (DD-3.9 Abatere)', () {
    testWidgets(
      'shows red side banner, 3 rows, default backtrack selected with safest badge',
      (tester) async {
        for (final size in const [
          Size(320, 568),
          Size(375, 667),
          Size(430, 932),
        ]) {
          for (final scale in const [1.0, 1.3]) {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final options = ValueNotifier<OffTrailOptionsSnapshot>(
              OffTrailOptionsSnapshot(
                backtrack: _sampleBacktrack(),
                shortest: _sampleTerrain(
                  OffTrailMode.shortestSafe,
                  distM: 110,
                  sec: 180,
                  ascentM: 35,
                  slopeDeg: 22,
                ),
                minClimb: _sampleTerrain(
                  OffTrailMode.minClimb,
                  distM: 210,
                  sec: 260,
                  ascentM: 8,
                  slopeDeg: 11,
                ),
                crossTrackMeters: 95,
                side: OffTrailSide.left,
              ),
            );
            addTearDown(options.dispose);

            await tester.pumpWidget(
              _wrapRo(
                Scaffold(
                  body: OffTrailSheet(optionsListenable: options),
                ),
                size: size,
                scale: scale,
              ),
            );
            await tester.pumpAndSettle();

            expect(find.text('Ai ieșit de pe traseu'), findsOneWidget);
            expect(
              find.text('Ești la 95 m · Poteca e spre stânga'),
              findsOneWidget,
            );
            expect(find.text('Cum te întorci?'), findsOneWidget);
            expect(find.text('Du-mă înapoi'), findsOneWidget);
            expect(find.text('Știu, merg așa'), findsOneWidget);
            expect(tester.takeException(), isNull);

            // All 3 rows present.
            expect(find.byKey(const ValueKey('offtrail-opt-back')), findsOneWidget);
            expect(find.byKey(const ValueKey('offtrail-opt-short')), findsOneWidget);
            expect(find.byKey(const ValueKey('offtrail-opt-flat')), findsOneWidget);
            expect(find.text('Pe unde ai venit'), findsOneWidget);
            expect(find.text('Cel mai scurt'), findsOneWidget);
            expect(find.text('Fără urcare'), findsOneWidget);
            expect(find.text('cel mai sigur'), findsOneWidget);

            // Backtrack is selected by default.
            expect(
              tester.getSemantics(find.byKey(const ValueKey('offtrail-opt-back'))),
              matchesSemantics(
                isButton: true,
                isFocusable: true,
                isSelected: true,
                hasSelectedState: true,
                hasTapAction: true,
                hasFocusAction: true,
              ),
            );
          }
        }
      },
    );

    testWidgets(
      'hides backtrack option when null and defaults to shortest',
      (tester) async {
        final options = ValueNotifier<OffTrailOptionsSnapshot>(
          OffTrailOptionsSnapshot(
            backtrack: null,
            shortest: _sampleTerrain(
              OffTrailMode.shortestSafe,
              distM: 120,
              sec: 180,
              ascentM: 30,
              slopeDeg: 19,
            ),
            minClimb: _sampleTerrain(
              OffTrailMode.minClimb,
              distM: 200,
              sec: 240,
              ascentM: 6,
              slopeDeg: 9,
            ),
            crossTrackMeters: 120,
            side: OffTrailSide.right,
          ),
        );
        addTearDown(options.dispose);

        OffTrailSheetResult? returned;
        await tester.pumpWidget(
          _wrapRo(
            Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const ValueKey('open-sheet'),
                    onPressed: () async {
                      returned = await showOffTrailSheet(
                        ctx,
                        optionsListenable: options,
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const ValueKey('open-sheet')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('offtrail-opt-back')), findsNothing);
        expect(find.text('Pe unde ai venit'), findsNothing);
        expect(find.text('cel mai sigur'), findsNothing);
        expect(find.byKey(const ValueKey('offtrail-opt-short')), findsOneWidget);
        expect(find.byKey(const ValueKey('offtrail-opt-flat')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('offtrail-show-route-btn')));
        await tester.pumpAndSettle();

        expect(returned, isNotNull);
        expect(returned!.snoozed, isFalse);
        expect(returned!.choice, OffTrailReturnChoice.shortest);
      },
    );

    testWidgets(
      'selecting an option and tapping Arată-mi drumul returns the choice; snooze returns snoozed',
      (tester) async {
        final options = ValueNotifier<OffTrailOptionsSnapshot>(
          OffTrailOptionsSnapshot(
            backtrack: _sampleBacktrack(),
            shortest: _sampleTerrain(
              OffTrailMode.shortestSafe,
              distM: 120,
              sec: 180,
              ascentM: 30,
              slopeDeg: 19,
            ),
            minClimb: _sampleTerrain(
              OffTrailMode.minClimb,
              distM: 200,
              sec: 240,
              ascentM: 6,
              slopeDeg: 9,
            ),
            crossTrackMeters: 85,
            side: OffTrailSide.left,
          ),
        );
        addTearDown(options.dispose);

        OffTrailSheetResult? returned;
        await tester.pumpWidget(
          _wrapRo(
            Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const ValueKey('open-sheet'),
                    onPressed: () async {
                      returned = await showOffTrailSheet(
                        ctx,
                        optionsListenable: options,
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        // 1. Pick Fără urcare -> Arată-mi drumul.
        await tester.tap(find.byKey(const ValueKey('open-sheet')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('offtrail-opt-flat')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('offtrail-show-route-btn')));
        await tester.pumpAndSettle();

        expect(returned?.snoozed, isFalse);
        expect(returned?.choice, OffTrailReturnChoice.minClimb);

        // 2. Open again -> tap Snooze ("Știu, merg așa" / "fără alerte 15 min").
        await tester.tap(find.byKey(const ValueKey('open-sheet')));
        await tester.pumpAndSettle();

        expect(find.textContaining('Știu, merg așa'), findsOneWidget);
        expect(find.textContaining('fără alerte 15 min'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('offtrail-sheet-snooze-btn')));
        await tester.pumpAndSettle();

        expect(returned?.snoozed, isTrue);
        expect(returned?.choice, isNull);
      },
    );

    testWidgets(
      'optional onSosPressed shows >=48dp SOS button and invokes callback',
      (tester) async {
        final options = ValueNotifier<OffTrailOptionsSnapshot>(
          OffTrailOptionsSnapshot(
            backtrack: _sampleBacktrack(),
            crossTrackMeters: 110,
            side: OffTrailSide.right,
          ),
        );
        addTearDown(options.dispose);
        var sosTapped = 0;

        await tester.pumpWidget(
          _wrapRo(
            Scaffold(
              body: OffTrailSheet(
                optionsListenable: options,
                onSosPressed: () => sosTapped++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final sosBtn = find.byKey(const ValueKey('offtrail-sos-btn'));
        expect(sosBtn, findsOneWidget);
        expect(tester.getSize(sosBtn).height, greaterThanOrEqualTo(48));
        await tester.ensureVisible(sosBtn);
        await tester.tap(sosBtn);
        expect(sosTapped, 1);
      },
    );

    testWidgets(
      'check-in dialog returns ok or needHelp',
      (tester) async {
        OffTrailCheckInAction? action;
        await tester.pumpWidget(
          _wrapRo(
            Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const ValueKey('open-checkin'),
                    onPressed: () async {
                      action = await showOffTrailCheckInDialog(
                        ctx,
                        crossTrackMeters: 520,
                        side: OffTrailSide.right,
                      );
                    },
                    child: const Text('CheckIn'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const ValueKey('open-checkin')));
        await tester.pumpAndSettle();
        expect(find.text('E totul bine?'), findsOneWidget);
        expect(find.text('Da, sunt bine'), findsOneWidget);
        expect(find.text('Am nevoie de ajutor'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('offtrail-checkin-ok-btn')));
        await tester.pumpAndSettle();
        expect(action, OffTrailCheckInAction.ok);

        await tester.tap(find.byKey(const ValueKey('open-checkin')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('offtrail-checkin-help-btn')));
        await tester.pumpAndSettle();
        expect(action, OffTrailCheckInAction.needHelp);
      },
    );
  });
}
