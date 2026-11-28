import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

/// Guards M1-6 / XDUP-07 + CORE-02 + M3-1 / NAV-08:
/// `_toggleVoiceCoach` and `_toggleScreenTimeoutMode` in `NavigationScreen`
/// must route through `smartOutdoorPrefsProvider.notifier.update(...)` (which
/// persists atomically via `SmartOutdoorPrefsStore.update(...)`) instead of
/// overwriting disk with a stale in-memory `_outdoorPrefs` copy or leaving
/// `smartOutdoorPrefsProvider` stale.
void main() {
  String methodBody(String source, String signature) {
    final start = source.indexOf(signature);
    expect(start, greaterThanOrEqualTo(0), reason: 'missing $signature');
    final open = source.indexOf('{', start);
    var depth = 0;
    for (var i = open; i < source.length; i++) {
      if (source[i] == '{') depth++;
      if (source[i] == '}') {
        depth--;
        if (depth == 0) return source.substring(start, i + 1);
      }
    }
    fail('unbalanced braces for $signature');
  }

  group('NavigationScreen prefs toggle wiring (NAV-08)', () {
    final src = File(
      'lib/services/navigation/nav_off_trail_and_voice_helper.dart',
    ).readAsStringSync();
    final initSrc = File(
      'lib/services/navigation/nav_screen_init_flows.dart',
    ).readAsStringSync();

    test(
      'toggleVoiceCoach routes through smartOutdoorPrefsProvider.notifier.update, not direct save',
      () {
        final body = methodBody(src, 'Future<void> toggleVoiceCoach()');
        expect(body, contains('smartOutdoorPrefsProvider.notifier'));
        expect(body, contains('.update('));
        expect(body, isNot(contains('.save(')));
      },
    );

    test(
      'toggleScreenTimeoutMode routes through smartOutdoorPrefsProvider.notifier.update, not direct save',
      () {
        final body = methodBody(src, 'Future<void> toggleScreenTimeoutMode()');
        expect(body, contains('smartOutdoorPrefsProvider.notifier'));
        expect(body, contains('.update('));
        expect(body, isNot(contains('.save(')));
      },
    );

    test('initState does not perform duplicate _loadOutdoorPrefs()', () {
      expect(src, isNot(contains('_loadOutdoorPrefs')));
      expect(initSrc, isNot(contains('_loadOutdoorPrefs')));
    });
  });

  group('Navigation prefs toggle preserves concurrent store updates', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('nav_prefs_toggle'));
    tearDown(() => dir.deleteSync(recursive: true));

    test(
      'toggling voice coach or screen timeout updates smartOutdoorPrefsProvider and preserves concurrent sunModeEnabled and peakFinderCompassOffsetDeg',
      () async {
        final store = SmartOutdoorPrefsStore(directory: () async => dir);
        await store.save(const SmartOutdoorPrefs());

        final container = ProviderContainer(
          overrides: [smartOutdoorPrefsStoreProvider.overrideWithValue(store)],
        );
        addTearDown(container.dispose);

        container.read(smartOutdoorPrefsProvider);
        await Future<void>.delayed(const Duration(milliseconds: 30));

        // Concurrent external updates (e.g. Sun Mode & Peak Finder calibration).
        await store.update(
          (p) => p.copyWith(
            sunModeEnabled: true,
            peakFinderCompassOffsetDeg: 12.5,
          ),
        );

        // Navigation toggles route through smartOutdoorPrefsProvider.notifier.update.
        final afterVoice = await container
            .read(smartOutdoorPrefsProvider.notifier)
            .update((p) => p.copyWith(voiceCoachEnabled: true));
        expect(afterVoice.voiceCoachEnabled, isTrue);
        expect(afterVoice.sunModeEnabled, isTrue);
        expect(afterVoice.peakFinderCompassOffsetDeg, 12.5);
        expect(container.read(smartOutdoorPrefsProvider).voiceCoachEnabled, isTrue);
        expect(container.read(sunModeProvider), isTrue);

        final afterTimeout = await container
            .read(smartOutdoorPrefsProvider.notifier)
            .update(
              (p) => p.copyWith(screenTimeoutMode: ScreenTimeoutMode.wakeForTurns),
            );
        expect(afterTimeout.screenTimeoutMode, ScreenTimeoutMode.wakeForTurns);
        expect(afterTimeout.voiceCoachEnabled, isTrue);
        expect(afterTimeout.sunModeEnabled, isTrue);
        expect(afterTimeout.peakFinderCompassOffsetDeg, 12.5);
        expect(
          container.read(smartOutdoorPrefsProvider).screenTimeoutMode,
          ScreenTimeoutMode.wakeForTurns,
        );

        final onDisk = await store.load();
        expect(onDisk, equals(afterTimeout));
      },
    );
  });
}
