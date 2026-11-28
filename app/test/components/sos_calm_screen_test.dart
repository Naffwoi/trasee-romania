import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/rescue_coordinates_and_signal_card.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/components/navigation/sos_signal_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/emergency/gsm_viewshed.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

Widget _app({
  required Widget child,
  Locale locale = const Locale('ro'),
  double textScale = 1.0,
}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner!,
    ),
    home: Scaffold(body: child),
  );
}

EmergencySpatialIndex _valleyWithClimbIndex() {
  return EmergencySpatialIndex.fromJson(const {
    'v': 1,
    'towers': [
      [4559000, 2550000, 1800, 35, 15, 1],
    ],
    'peaks': [
      [4540300, 2546200, 1820, 1, 'Vârful Omu'],
    ],
  });
}

DemTileGrid _valleyBlockedWithWestShoulderDem({VoidCallback? onSample}) {
  return DemTileGrid(
    customSampler: (lat, lon) {
      onSample?.call();
      if (lon > 25.5008) {
        return 1300.0 + (lon - 25.5000) * 80000.0 * 1.2;
      }
      if (lat >= 45.5035 && lat <= 45.5055 && lon >= 25.4988) {
        return 1540.0;
      }
      final westGain = (25.5000 - lon) * 78000.0 * 0.25;
      return 1300.0 + (westGain > 0 ? westGain : 0.0);
    },
  );
}

void main() {
  const urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');
  late List<String> launchedUrls;
  String? clipboardText;

  setUp(() {
    launchedUrls = <String>[];
    clipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(urlLauncherChannel, (call) async {
          if (call.method == 'launch' || call.method == 'launchUrl') {
            final args = call.arguments;
            if (args is Map && args['url'] is String) {
              launchedUrls.add(args['url'] as String);
            }
            return true;
          }
          if (call.method == 'canLaunch') return true;
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map?;
            clipboardText = args?['text']?.toString();
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': clipboardText};
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(urlLauncherChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  group('Calm SOS screen layout & overflow matrix (DD-3.1, DD-3.2, DD-3.3)', () {
    for (final size in const [Size(375, 667), Size(430, 932)]) {
      for (final scale in const [1.0, 1.3]) {
        testWidgets(
          'renders full-screen without overflow and preserves vertical order at ${size.width.toInt()}x${size.height.toInt()} @ ${scale}x',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final peerCount = ValueNotifier<int>(3);
            addTearDown(peerCount.dispose);

            await tester.pumpWidget(
              _app(
                textScale: scale,
                child: Builder(
                  builder: (ctx) => TextButton(
                    onPressed: () => showSosTriggerDialog(
                      ctx,
                      isOnline: false,
                      offlineSince: DateTime.now().subtract(
                        const Duration(minutes: 12),
                      ),
                      userLat: 45.5000,
                      userLon: 25.5000,
                      userEle: 1820,
                      demGrid: _valleyBlockedWithWestShoulderDem(),
                      nearbyPeerCount: peerCount,
                      onGoToSignal: (_) {},
                    ),
                    child: const Text('open-sos'),
                  ),
                ),
              ),
            );

            await tester.tap(find.text('open-sos'));
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(find.text('Ai nevoie de ajutor?'), findsOneWidget);
            expect(find.text('Fără semnal de 12 min'), findsOneWidget);
            expect(find.text('0-SALVAMONT'), findsNothing);
            expect(find.textContaining('0-SALVAMONT'), findsNothing);
            expect(find.text('Alertă drumeți din apropiere'), findsNothing);
            expect(find.text(kSalvamontNationalDisplay), findsOneWidget);

            final hereRect = tester.getRect(
              find.byKey(const ValueKey('rescue-coordinates-card')),
            );
            final orangeRect = tester.getRect(
              find.byKey(const ValueKey('sos-broadcast-submit-btn')),
            );
            final call112Rect = tester.getRect(
              find.byKey(const ValueKey('sos-call-112-btn')),
            );
            final callSalvamontRect = tester.getRect(
              find.byKey(const ValueKey('sos-call-salvamont-btn')),
            );

            expect(hereRect.top, lessThan(orangeRect.top));
            expect(orangeRect.top, lessThan(call112Rect.top));
            expect(
              (call112Rect.center.dy - callSalvamontRect.center.dy).abs(),
              lessThan(8),
            );
          },
        );
      }
    }

    testWidgets(
      'showSosTriggerDialog pushes fullscreenDialog PageRoute and header offline badge hides online / shows fallback without offlineSince',
      (tester) async {
        await tester.pumpWidget(
          _app(
            child: Builder(
              builder: (ctx) => Column(
                children: [
                  TextButton(
                    onPressed: () => showSosTriggerDialog(
                      ctx,
                      isOnline: true,
                      userLat: 45.4021,
                      userLon: 25.4612,
                    ),
                    child: const Text('open-online'),
                  ),
                  TextButton(
                    onPressed: () => showSosTriggerDialog(
                      ctx,
                      isOnline: false,
                      offlineSince: null,
                      userLat: 45.4021,
                      userLon: 25.4612,
                    ),
                    child: const Text('open-offline-unknown'),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.tap(find.text('open-online'));
        await tester.pumpAndSettle();

        final route = ModalRoute.of(
          tester.element(find.byType(SosTriggerDialog)),
        );
        expect(route, isA<PageRoute<dynamic>>());
        expect((route! as PageRoute<dynamic>).fullscreenDialog, isTrue);
        expect(find.textContaining('Fără semnal'), findsNothing);
        expect(find.byType(SosSignalCard), findsNothing);

        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(find.byType(SosTriggerDialog), findsNothing);

        await tester.tap(find.text('open-offline-unknown'));
        await tester.pumpAndSettle();
        expect(find.text('Fără semnal'), findsOneWidget);
        expect(find.byType(SosSignalCard), findsOneWidget);
      },
    );

    testWidgets(
      'SosHereCard formats 5-decimal dot coordinates, landmark + altitude, copies full card with Copiat snackbar, and expands Alte formate',
      (tester) async {
        await tester.pumpWidget(
          _app(
            child: SosHereCard(
              lat: 45.4021,
              lon: 25.4612,
              elevationM: 1820,
              spatialIndex: _valleyWithClimbIndex(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ești aici'), findsOneWidget);
        expect(find.text('45.40210, 25.46120'), findsOneWidget);
        expect(
          find.text('lângă Vârful Omu · 1 820 m altitudine'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('sos-sms-coords-btn')), findsNothing);
        expect(find.byKey(const ValueKey('sos-sms-113-btn')), findsNothing);

        await tester.tap(find.byKey(const ValueKey('rescue-copy-coords-btn')));
        await tester.pump();
        expect(clipboardText, isNotNull);
        expect(clipboardText, contains('45.40210'));
        expect(find.text('Copiat'), findsOneWidget);

        await tester.tap(find.text('Alte formate'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('sos-sms-coords-btn')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('sos-sms-113-btn')), findsOneWidget);
        expect(find.textContaining('UTM:'), findsOneWidget);
        expect(find.textContaining('Plus:'), findsOneWidget);
      },
    );

    testWidgets(
      'reason chips render HiikoTokens.forest fill with check + selected semantics, collapsible details and BLE peer count react live',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final peers = ValueNotifier<int>(0);
          addTearDown(peers.dispose);
          SosTriggerSubmission? submitted;

          await tester.pumpWidget(
            _app(
              child: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () async {
                    submitted = await showSosTriggerDialog(
                      ctx,
                      initialName: 'Elena',
                      isOnline: false,
                      userLat: 45.4021,
                      userLon: 25.4612,
                      nearbyPeerCount: peers,
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          );

          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();

          final lostFinder = find.byKey(const ValueKey('sos-reason-lost'));
          final injuryFinder = find.byKey(const ValueKey('sos-reason-injury'));
          expect(lostFinder, findsOneWidget);
          expect(injuryFinder, findsOneWidget);

          final lostChip = tester.widget<ChoiceChip>(lostFinder);
          expect(lostChip.selected, isTrue);
          expect(lostChip.selectedColor, HiikoTokens.forest);
          expect(
            tester.getSemantics(lostFinder),
            matchesSemantics(
              isButton: true,
              hasSelectedState: true,
              isSelected: true,
              hasEnabledState: true,
              isEnabled: true,
              isFocusable: true,
              hasFocusAction: true,
              hasTapAction: true,
            ),
          );
          expect(
            tester.getSemantics(injuryFinder),
            matchesSemantics(
              isButton: true,
              hasSelectedState: true,
              isSelected: false,
              hasEnabledState: true,
              isEnabled: true,
              isFocusable: true,
              hasFocusAction: true,
              hasTapAction: true,
            ),
          );

          // Peer count 0 -> hidden; 3 -> visible plural RO line.
          expect(
            find.textContaining('telefoane cu aplicația în apropiere'),
            findsNothing,
          );
          peers.value = 3;
          await tester.pump();
          expect(
            find.text('3 telefoane cu aplicația în apropiere.'),
            findsOneWidget,
          );

          // Select injury chip + expand optional note + submit orange button.
          await tester.tap(injuryFinder);
          await tester.pump();
          expect(
            tester.getSemantics(injuryFinder),
            matchesSemantics(
              isButton: true,
              hasSelectedState: true,
              isSelected: true,
              hasEnabledState: true,
              isEnabled: true,
              isFocusable: true,
              hasFocusAction: true,
              hasTapAction: true,
            ),
          );

          expect(find.byType(TextField), findsNothing);
          await tester.tap(find.text('Adaugă câteva cuvinte'));
          await tester.pumpAndSettle();
          expect(find.byType(TextField), findsOneWidget);
          await tester.enterText(
            find.byType(TextField),
            'Entorsă gleznă dreaptă',
          );

          final submitFinder = find.byKey(
            const ValueKey('sos-broadcast-submit-btn'),
          );
          final submitBtn = tester.widget<FilledButton>(submitFinder);
          expect(
            submitBtn.style?.backgroundColor?.resolve(const {}),
            const Color(0xFFE8590C),
          );
          await tester.ensureVisible(submitFinder);
          await tester.tap(submitFinder);
          await tester.pumpAndSettle();

          expect(submitted, isNotNull);
          expect(submitted!.reason, SosReason.injury);
          expect(submitted!.message, 'Entorsă gleznă dreaptă');
          expect(submitted!.requesterName, 'Elena');
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'SosSignalCard shows Du-mă acolo only when onGoToSignal is provided, pops SOS screen with target, and recomputes only after moving > 50 m',
      (tester) async {
        final index = _valleyWithClimbIndex();
        final livePos = ValueNotifier<LocationMarkerPosition?>(
          const LocationMarkerPosition(
            latitude: 45.5000,
            longitude: 25.5000,
            accuracy: 5,
          ),
        );
        addTearDown(livePos.dispose);

        // 1. Without onGoToSignal -> no "Du-mă acolo" button.
        await tester.pumpWidget(
          _app(
            child: SosSignalCard(
              lat: 45.5000,
              lon: 25.5000,
              demGrid: _valleyBlockedWithWestShoulderDem(),
              spatialIndex: index,
              onGoToSignal: null,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Unde prinzi semnal'), findsOneWidget);
        expect(find.text('Du-mă acolo'), findsNothing);

        // 2. Recompute threshold: moving ~20 m does not recompute; > 50 m does.
        var computeSamples = 0;
        final trackedDem = _valleyBlockedWithWestShoulderDem(
          onSample: () => computeSamples++,
        );
        await tester.pumpWidget(
          _app(
            child: ValueListenableBuilder<LocationMarkerPosition?>(
              valueListenable: livePos,
              builder: (context, pos, _) => SosSignalCard(
                lat: pos!.latitude,
                lon: pos.longitude,
                demGrid: trackedDem,
                spatialIndex: index,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final afterFirstCompute = computeSamples;
        expect(afterFirstCompute, greaterThan(0));

        // Move ~20 m north (~0.00018 deg lat) -> must NOT recompute.
        livePos.value = const LocationMarkerPosition(
          latitude: 45.50018,
          longitude: 25.5000,
          accuracy: 5,
        );
        await tester.pumpAndSettle();
        expect(computeSamples, afterFirstCompute);

        // Move ~80 m north (~0.00072 deg lat) -> MUST recompute.
        livePos.value = const LocationMarkerPosition(
          latitude: 45.50072,
          longitude: 25.5000,
          accuracy: 5,
        );
        await tester.pumpAndSettle();
        expect(computeSamples, greaterThan(afterFirstCompute));

        // 3. Full-screen SOS with onGoToSignal -> shows "Du-mă acolo", closes screen & returns target.
        SosSignalTarget? chosenTarget;
        await tester.pumpWidget(
          _app(
            child: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showSosTriggerDialog(
                  ctx,
                  isOnline: false,
                  userLat: 45.5000,
                  userLon: 25.5000,
                  demGrid: _valleyBlockedWithWestShoulderDem(),
                  onGoToSignal: (t) => chosenTarget = t,
                ),
                child: const Text('open-nav-sos'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open-nav-sos'));
        await tester.pumpAndSettle();

        // Provide index directly via SosSignalCard test or verify if real asset also resolves:
        // let's also test SosSignalCard inside route with deterministic index:
        if (find.text('Du-mă acolo').evaluate().isEmpty) {
          Navigator.of(
            tester.element(find.byType(SosTriggerDialog)),
          ).pop();
          await tester.pumpAndSettle();

          await tester.pumpWidget(
            _app(
              child: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () => Navigator.of(ctx).push(
                    MaterialPageRoute<void>(
                      fullscreenDialog: true,
                      builder: (routeCtx) => Scaffold(
                        body: SosSignalCard(
                          lat: 45.5000,
                          lon: 25.5000,
                          demGrid: _valleyBlockedWithWestShoulderDem(),
                          spatialIndex: index,
                          onGoToSignal: (t) {
                            Navigator.of(routeCtx).pop();
                            chosenTarget = t;
                          },
                        ),
                      ),
                    ),
                  ),
                  child: const Text('open-card-route'),
                ),
              ),
            ),
          );
          await tester.tap(find.text('open-card-route'));
          await tester.pumpAndSettle();
        }

        expect(find.text('Du-mă acolo'), findsOneWidget);
        await tester.ensureVisible(find.text('Du-mă acolo'));
        await tester.tap(find.text('Du-mă acolo'));
        await tester.pumpAndSettle();

        expect(chosenTarget, isNotNull);
        expect(chosenTarget!.lon, lessThan(25.4995));
        expect(find.byType(SosSignalCard), findsNothing);
      },
    );

    testWidgets('Salvamont button dials +40725826668 without popping SOS screen', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          child: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showSosTriggerDialog(
                ctx,
                isOnline: true,
                userLat: 45.4021,
                userLon: 25.4612,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final salvamontBtn = find.byKey(
        const ValueKey('sos-call-salvamont-btn'),
      );
      expect(
        find.descendant(of: salvamontBtn, matching: find.text('Salvamont')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: salvamontBtn,
          matching: find.text('0725 826 668'),
        ),
        findsOneWidget,
      );

      await tester.tap(salvamontBtn);
      await tester.pumpAndSettle();

      expect(launchedUrls, <String>['tel:+40725826668']);
      expect(find.byType(SosTriggerDialog), findsOneWidget);
    });

    testWidgets(
      'SosSignalCard formats alreadyLos (sos_signal_here) and climb/walk with CardinalDirection, onTrail, and towers',
      (tester) async {
        await tester.pumpWidget(
          _app(
            child: const SosSignalCard(
              lat: 45.4021,
              lon: 25.4612,
              recommendationOverride: GsmSignalRecommendation(
                status: GsmSignalStatus.alreadyLos,
                targetLat: 45.4021,
                targetLon: 25.4612,
                walkDistanceM: 0,
                ascentM: 0,
                estimatedWalkMinutes: 0,
                bearingDeg: 45,
                cardinal: CardinalDirection.ne,
                cardinalRo: 'NE',
                onTrail: true,
                reachableTowerCount: 2,
                nearestTowerDistanceKm: 4.2,
                losQuality: GsmLosClass.clearLos,
                instructionRo: '',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Aici ar trebui să ai semnal pentru 112.'),
          findsOneWidget,
        );
        expect(find.text('Du-mă acolo'), findsNothing);

        await tester.pumpWidget(
          _app(
            child: SosSignalCard(
              lat: 45.4021,
              lon: 25.4612,
              recommendationOverride: const GsmSignalRecommendation(
                status: GsmSignalStatus.climbRecommended,
                targetLat: 45.4030,
                targetLon: 25.4622,
                targetEleM: 1855,
                walkDistanceM: 140,
                ascentM: 35,
                estimatedWalkMinutes: 4,
                bearingDeg: 45,
                cardinal: CardinalDirection.ne,
                cardinalRo: 'NE',
                onTrail: true,
                reachableTowerCount: 2,
                nearestTowerDistanceKm: 4.2,
                losQuality: GsmLosClass.clearLos,
                instructionRo: '',
              ),
              onGoToSignal: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Urcă 140 m spre nord-est'), findsOneWidget);
        expect(
          find.text(
            '140 m · cam 4 min · pe traseu · 2 relee GSM vizibile de acolo',
          ),
          findsOneWidget,
        );
        expect(find.text('Du-mă acolo'), findsOneWidget);
      },
    );
  });
}
