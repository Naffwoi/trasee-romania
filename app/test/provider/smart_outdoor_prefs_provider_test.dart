import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _RecordingPrefsStore extends SmartOutdoorPrefsStore {
  _RecordingPrefsStore([this.stored = const SmartOutdoorPrefs()]);

  SmartOutdoorPrefs stored;
  int loadCalls = 0;
  int saveCalls = 0;
  int updateCalls = 0;

  @override
  Future<SmartOutdoorPrefs> load() async {
    loadCalls++;
    return stored;
  }

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    saveCalls++;
    stored = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    updateCalls++;
    stored = transform(stored);
    return stored;
  }
}

void main() {
  group('CORE-14: single SmartOutdoorPrefsProvider source of truth', () {
    test(
      'updating via smartOutdoorPrefsProvider updates derived .select providers and persists via store.update',
      () async {
        final store = _RecordingPrefsStore(
          const SmartOutdoorPrefs(
            sunModeEnabled: false,
            fitnessPaceLevel: FitnessPaceLevel.moderate,
            wifiAutoDownloadSaved: false,
            voiceCoachEnabled: false,
            peakFinderCompassOffsetDeg: 7.5,
          ),
        );

        final container = ProviderContainer(
          overrides: [smartOutdoorPrefsStoreProvider.overrideWithValue(store)],
        );
        addTearDown(container.dispose);

        final sunValues = <bool>[];
        final paceValues = <FitnessPaceLevel>[];
        final wifiValues = <bool>[];
        final sacValues = <SacHikingGrade?>[];
        final steepValues = <bool>[];

        final subSun = container.listen<bool>(
          sunModeProvider,
          (_, next) => sunValues.add(next),
          fireImmediately: true,
        );
        final subPace = container.listen<FitnessPaceLevel>(
          fitnessPaceProvider,
          (_, next) => paceValues.add(next),
          fireImmediately: true,
        );
        final subWifi = container.listen<bool>(
          wifiAutoDownloadSavedProvider,
          (_, next) => wifiValues.add(next),
          fireImmediately: true,
        );
        final subSac = container.listen<SacHikingGrade?>(
          maxSacGradeProvider,
          (_, next) => sacValues.add(next),
          fireImmediately: true,
        );
        final subSteep = container.listen<bool>(
          avoidSteepHillsProvider,
          (_, next) => steepValues.add(next),
          fireImmediately: true,
        );
        addTearDown(() {
          subSun.close();
          subPace.close();
          subWifi.close();
          subSac.close();
          subSteep.close();
        });

        await Future<void>.delayed(Duration.zero);

        await container
            .read(smartOutdoorPrefsProvider.notifier)
            .update(
              (p) => p.copyWith(
                sunModeEnabled: true,
                fitnessPaceLevel: FitnessPaceLevel.fast,
                wifiAutoDownloadSaved: true,
                maxSacGrade: SacHikingGrade.t3,
                avoidSteepHills: true,
              ),
            );

        expect(container.read(sunModeProvider), isTrue);
        expect(container.read(fitnessPaceProvider), FitnessPaceLevel.fast);
        expect(container.read(wifiAutoDownloadSavedProvider), isTrue);
        expect(container.read(maxSacGradeProvider), SacHikingGrade.t3);
        expect(container.read(avoidSteepHillsProvider), isTrue);

        expect(store.updateCalls, 1);
        expect(store.saveCalls, 0);
        expect(store.stored.sunModeEnabled, isTrue);
        expect(store.stored.fitnessPaceLevel, FitnessPaceLevel.fast);
        expect(store.stored.wifiAutoDownloadSaved, isTrue);
        expect(store.stored.maxSacGrade, SacHikingGrade.t3);
        expect(store.stored.avoidSteepHills, isTrue);
        // Unrelated field preserved.
        expect(store.stored.peakFinderCompassOffsetDeg, 7.5);

        // Unrelated update must NOT notify .select providers for unchanged fields.
        final sunCountBefore = sunValues.length;
        final paceCountBefore = paceValues.length;
        final wifiCountBefore = wifiValues.length;

        await container
            .read(smartOutdoorPrefsProvider.notifier)
            .update((p) => p.copyWith(voiceCoachEnabled: true));

        expect(container.read(smartOutdoorPrefsProvider).voiceCoachEnabled, isTrue);
        expect(sunValues.length, sunCountBefore);
        expect(paceValues.length, paceCountBefore);
        expect(wifiValues.length, wifiCountBefore);
        expect(store.updateCalls, 2);
      },
    );

    test(
      'derived notifiers mutate smartOutdoorPrefsProvider and persist atomically via store.update without clobbering siblings',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'smart_outdoor_prefs_provider_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final store = SmartOutdoorPrefsStore(directory: () async => tempDir);
        await store.save(
          const SmartOutdoorPrefs(
            voiceMinIntervalSeconds: 45,
            userWeightKg: 81.0,
          ),
        );

        final container = ProviderContainer(
          overrides: [smartOutdoorPrefsStoreProvider.overrideWithValue(store)],
        );
        addTearDown(container.dispose);

        // Kick off hydration and wait for it to finish.
        container.read(smartOutdoorPrefsProvider);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // Rapid concurrent writes across sibling derived notifiers.
        await Future.wait([
          container.read(sunModeProvider.notifier).setEnabled(true),
          container
              .read(fitnessPaceProvider.notifier)
              .setPaceLevel(FitnessPaceLevel.relaxed),
          container
              .read(wifiAutoDownloadSavedProvider.notifier)
              .setEnabled(true),
          container
              .read(smartOutdoorPrefsProvider.notifier)
              .update(
                (p) => p.copyWith(
                  voiceCoachEnabled: true,
                  screenTimeoutMode: ScreenTimeoutMode.wakeForTurns,
                ),
              ),
        ]);

        final state = container.read(smartOutdoorPrefsProvider);
        expect(state.sunModeEnabled, isTrue);
        expect(state.fitnessPaceLevel, FitnessPaceLevel.relaxed);
        expect(state.wifiAutoDownloadSaved, isTrue);
        expect(state.voiceCoachEnabled, isTrue);
        expect(state.screenTimeoutMode, ScreenTimeoutMode.wakeForTurns);
        expect(state.voiceMinIntervalSeconds, 45);
        expect(state.userWeightKg, 81.0);

        final onDisk = await store.load();
        expect(onDisk, equals(state));
      },
    );
  });

  group('CORE-03: Sun Mode cold-start synchronous pre-hydration', () {
    test(
      'pre-hydrated SmartOutdoorPrefs(sunModeEnabled: true) yields sunModeProvider == true synchronously on first read',
      () {
        final container = ProviderContainer(
          overrides: [
            initialSmartOutdoorPrefsProvider.overrideWithValue(
              const SmartOutdoorPrefs(sunModeEnabled: true),
            ),
          ],
        );
        addTearDown(container.dispose);

        // Synchronous read on tick 0 — no await, no async hydration gap.
        expect(container.read(sunModeProvider), isTrue);
        expect(
          container.read(smartOutdoorPrefsProvider).sunModeEnabled,
          isTrue,
        );
      },
    );

    testWidgets(
      'first widget build renders Sun Mode theme synchronously without flashing default theme',
      (tester) async {
        final observedSunModes = <bool>[];
        final observedBrightnesses = <Brightness>[];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              themeModeProvider.overrideWithValue(ThemeMode.dark),
              initialSmartOutdoorPrefsProvider.overrideWithValue(
                const SmartOutdoorPrefs(sunModeEnabled: true),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                final configuredThemeMode = ref.watch(themeModeProvider);
                final sunMode = ref.watch(sunModeProvider);
                return MaterialApp(
                  theme: AppTheme.createTheme(
                    Brightness.light,
                    sunMode: sunMode,
                  ),
                  darkTheme: sunMode
                      ? AppTheme.sunTheme
                      : AppTheme.createTheme(Brightness.dark),
                  themeMode: sunMode ? ThemeMode.light : configuredThemeMode,
                  home: Builder(
                    builder: (innerCtx) {
                      observedSunModes.add(OutdoorTokens.of(innerCtx).isSunMode);
                      observedBrightnesses.add(Theme.of(innerCtx).brightness);
                      return const SizedBox.shrink();
                    },
                  ),
                );
              },
            ),
          ),
        );

        // Checked immediately after the VERY FIRST frame (no pumpAndSettle).
        expect(observedSunModes, isNotEmpty);
        expect(observedSunModes.first, isTrue);
        expect(observedBrightnesses.first, Brightness.light);
      },
    );

    test(
      'main.dart pre-loads SmartOutdoorPrefsStore before runApp and injects ProviderScope overrides',
      () {
        final mainSrc = File('lib/main.dart').readAsStringSync();
        final runAppIndex = mainSrc.indexOf('runApp(');
        expect(runAppIndex, greaterThan(0));
        final beforeRunApp = mainSrc.substring(0, runAppIndex);
        expect(beforeRunApp, contains('SmartOutdoorPrefsStore('));
        expect(beforeRunApp, contains('.load()'));
        expect(
          mainSrc,
          contains('smartOutdoorPrefsStoreProvider.overrideWithValue('),
        );
        expect(
          mainSrc,
          contains('initialSmartOutdoorPrefsProvider.overrideWithValue('),
        );
      },
    );
  });
}
