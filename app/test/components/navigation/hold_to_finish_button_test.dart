import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/gps_diagnostics_sheet.dart';
import 'package:hiiko/components/navigation/hold_to_finish_button.dart';
import 'package:hiiko/components/navigation/nav_status_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _MemoryOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  SmartOutdoorPrefs current = const SmartOutdoorPrefs();

  @override
  Future<SmartOutdoorPrefs> load() async => current;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    current = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    final next = transform(current);
    await save(next);
    return next;
  }
}

Widget _wrap(
  Widget child, {
  bool accessibleNavigation = false,
  List<dynamic> overrides = const [],
}) {
  return ProviderScope(
    overrides: overrides.cast(),
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
      builder: (context, navigator) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(accessibleNavigation: accessibleNavigation),
          child: navigator!,
        );
      },
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  group('HoldToFinishButton', () {
    testWidgets(
      'short tap (100ms) on rec-stop-btn does NOT complete and shows hudHoldToFinishHint',
      (tester) async {
        var completedCount = 0;

        await tester.pumpWidget(
          _wrap(
            HoldToFinishButton(
              key: const ValueKey('rec-stop-btn'),
              onCompleted: () => completedCount++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final btnFinder = find.byKey(const ValueKey('rec-stop-btn'));
        final gesture = await tester.startGesture(tester.getCenter(btnFinder));
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.up();
        await tester.pump();

        expect(completedCount, 0);
        expect(
          find.text('Ține apăsat 1.5s pentru a opri'),
          findsOneWidget,
        );

        // Settles cleanly with zero pending timers.
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'continuous hold >= 1500ms reaches progress 1.0, emits HapticFeedback, and calls onCompleted once',
      (tester) async {
        var completedCount = 0;
        final hapticCalls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'HapticFeedback.vibrate') {
                hapticCalls.add(call.arguments.toString());
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        await tester.pumpWidget(
          _wrap(
            HoldToFinishButton(
              key: const ValueKey('rec-stop-btn'),
              onCompleted: () => completedCount++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final btnFinder = find.byKey(const ValueKey('rec-stop-btn'));
        final gesture = await tester.startGesture(tester.getCenter(btnFinder));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 750));

        final midIndicator = tester.widget<CircularProgressIndicator>(
          find.descendant(
            of: btnFinder,
            matching: find.byType(CircularProgressIndicator),
          ),
        );
        expect(midIndicator.value, closeTo(0.5, 0.08));
        expect(completedCount, 0);

        await tester.pump(const Duration(milliseconds: 800)); // 1550ms total
        expect(completedCount, 1);
        expect(hapticCalls, isNotEmpty);

        // Releasing after completion does not fire a second time.
        await gesture.up();
        await tester.pumpAndSettle();
        expect(completedCount, 1);
      },
    );

    testWidgets(
      'releasing at 800ms cancels animation and resets progress to 0.0 without stopping',
      (tester) async {
        var completedCount = 0;

        await tester.pumpWidget(
          _wrap(
            HoldToFinishButton(
              key: const ValueKey('rec-stop-btn'),
              onCompleted: () => completedCount++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final btnFinder = find.byKey(const ValueKey('rec-stop-btn'));
        final gesture = await tester.startGesture(tester.getCenter(btnFinder));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 800));
        expect(completedCount, 0);
        final activeIndicator = tester.widget<CircularProgressIndicator>(
          find.descendant(
            of: btnFinder,
            matching: find.byType(CircularProgressIndicator),
          ),
        );
        expect(activeIndicator.value, greaterThan(0.4));

        await gesture.up();
        await tester.pump();

        expect(completedCount, 0);
        final resetIndicator = tester.widget<CircularProgressIndicator>(
          find.descendant(
            of: btnFinder,
            matching: find.byType(CircularProgressIndicator),
          ),
        );
        expect(resetIndicator.value, 0.0);
      },
    );

    testWidgets(
      'accessibleNavigation mode allows single-tap confirmation fallback',
      (tester) async {
        var completedCount = 0;

        await tester.pumpWidget(
          _wrap(
            HoldToFinishButton(
              key: const ValueKey('rec-stop-btn'),
              onCompleted: () => completedCount++,
            ),
            accessibleNavigation: true,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('rec-stop-btn')));
        await tester.pumpAndSettle();

        expect(completedCount, 1);
      },
    );
  });

  group('GpsDiagnosticsSheet', () {
    testWidgets(
      'renders GpsHealthSnapshot metrics, unrestricted battery CTA, and toggles Sun Mode',
      (tester) async {
        var requestedBatteryIgnore = false;
        final notifier = ValueNotifier<GpsHealthSnapshot>(
          const GpsHealthSnapshot(
            issue: GpsHealthIssueKind.batterySaverBlocking,
            autoRecoveryAttempts: 2,
            lastAccuracyM: 8.4,
            isPowerSaveMode: true,
            isIgnoringBatteryOptimizations: false,
          ),
        );
        addTearDown(notifier.dispose);

        final store = _MemoryOutdoorPrefsStore();

        await tester.pumpWidget(
          _wrap(
            GpsDiagnosticsSheet(
              snapshotListenable: notifier,
              verticalAccuracyM: 12.0,
              barometerActive: true,
              motionChannel: MountainMotionChannel(
                isSupportedPlatformOverride: false,
              ),
              onRequestIgnoreBatteryOptimizations: () async {
                requestedBatteryIgnore = true;
                return true;
              },
            ),
            overrides: [
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Stare senzor GPS & Barometru'), findsOneWidget);
        expect(find.textContaining('2 / 3'), findsOneWidget);
        expect(find.text('Permite rulare fără limite'), findsOneWidget);

        await tester.tap(find.text('Permite rulare fără limite'));
        await tester.pumpAndSettle();
        expect(requestedBatteryIgnore, isTrue);

        expect(find.text('Mod Soare (contrast maxim)'), findsOneWidget);
        await tester.tap(find.text('Mod Soare (contrast maxim)'));
        await tester.pumpAndSettle();
        expect(store.current.sunModeEnabled, isTrue);
      },
    );

    testWidgets(
      'tapping NavStatusStrip GPS accuracy chip opens GpsDiagnosticsSheet',
      (tester) async {
        final store = _MemoryOutdoorPrefsStore();
        final power = ValueNotifier(MountainPowerState.movingActive);
        final farDist = ValueNotifier<double?>(null);
        final offTrail = ValueNotifier<OffTrailRerouteResult?>(null);
        final sig = ValueNotifier(GpsSignalState.good);
        final acc = ValueNotifier<double>(6.8);
        final loading = ValueNotifier<bool>(false);
        addTearDown(() {
          power.dispose();
          farDist.dispose();
          offTrail.dispose();
          sig.dispose();
          acc.dispose();
          loading.dispose();
        });

        await tester.pumpWidget(
          _wrap(
            NavStatusStrip(
              powerStateListenable: power,
              farPreviewDistanceListenable: farDist,
              offTrailListenable: offTrail,
              gpsSignalStateListenable: sig,
              effectiveGpsAccuracyListenable: acc,
              accessRouteLoadingListenable: loading,
              showingAccessRoute: false,
              unit: 'metric',
              isRo: true,
              onToggleAccessRoute: () {},
              onSnoozeOffTrail: () {},
            ),
            overrides: [
              expeditionBatteryModeProvider.overrideWith((_) => false),
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('nav-gps-status-chip')), findsOneWidget);
        expect(find.text('±7m'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('nav-gps-status-chip')));
        await tester.pumpAndSettle();

        expect(find.byType(GpsDiagnosticsSheet), findsOneWidget);
        expect(find.text('Stare senzor GPS & Barometru'), findsOneWidget);
      },
    );
  });
}
