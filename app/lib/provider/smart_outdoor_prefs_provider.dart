import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

/// Injectable [SmartOutdoorPrefsStore] provider for outdoor preferences.
final smartOutdoorPrefsStoreProvider = Provider<SmartOutdoorPrefsStore>(
  (ref) => SmartOutdoorPrefsStore(),
);

/// Optional pre-loaded [SmartOutdoorPrefs] injected via `ProviderScope.overrides`
/// in `main.dart` before `runApp` (matching `WelcomeSeenStore`) so frame 1 —
/// notably Sun Mode — renders synchronously without flashing the default theme.
final initialSmartOutdoorPrefsProvider = Provider<SmartOutdoorPrefs?>(
  (ref) => null,
);

/// Single Riverpod 3 [Notifier] managing [SmartOutdoorPrefs] persisted
/// atomically via [SmartOutdoorPrefsStore.update].
///
/// All outdoor preference slices (`sunModeProvider`, `fitnessPaceProvider`,
/// `wifiAutoDownloadSavedProvider`, `maxSacGradeProvider`,
/// `avoidSteepHillsProvider`) derive from this provider via `.select(...)` and
/// route mutations through [update] so sibling consumers never drift or
/// overwrite each other's fields.
class SmartOutdoorPrefsNotifier extends Notifier<SmartOutdoorPrefs> {
  int _mutationEpoch = 0;
  Future<void> _writeChain = Future<void>.value();

  @override
  SmartOutdoorPrefs build() {
    final store = ref.watch(smartOutdoorPrefsStoreProvider);
    final preloaded = ref.watch(initialSmartOutdoorPrefsProvider);
    final epochAtStart = _mutationEpoch;
    if (preloaded != null) {
      return preloaded;
    }
    unawaited(_hydrate(store, epochAtStart));
    return const SmartOutdoorPrefs();
  }

  Future<void> _hydrate(SmartOutdoorPrefsStore store, int epochAtStart) async {
    final prefs = await store.load();
    if (!ref.mounted || _mutationEpoch != epochAtStart) return;
    if (state != prefs) {
      state = prefs;
    }
  }

  /// Atomically applies [transform] to both in-memory state (optimistically)
  /// and on-disk preferences via [SmartOutdoorPrefsStore.update].
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) {
    final myEpoch = ++_mutationEpoch;
    state = transform(state);
    final store = ref.read(smartOutdoorPrefsStoreProvider);
    final next = _writeChain.then((_) async {
      final persisted = await store.update(transform);
      if (ref.mounted && _mutationEpoch == myEpoch && state != persisted) {
        state = persisted;
      }
      return persisted;
    });
    _writeChain = next.then((_) {}, onError: (_) {});
    return next;
  }

  /// Re-reads preferences from [smartOutdoorPrefsStoreProvider] and updates
  /// state if no newer mutation started in the meantime.
  Future<SmartOutdoorPrefs> reload() async {
    final epochAtStart = _mutationEpoch;
    final loaded = await ref.read(smartOutdoorPrefsStoreProvider).load();
    if (ref.mounted && _mutationEpoch == epochAtStart && state != loaded) {
      state = loaded;
    }
    return loaded;
  }

  Future<SmartOutdoorPrefs> setSunModeEnabled(bool enabled) =>
      update((p) => p.copyWith(sunModeEnabled: enabled));

  Future<SmartOutdoorPrefs> toggleSunMode() =>
      setSunModeEnabled(!state.sunModeEnabled);

  Future<SmartOutdoorPrefs> setFitnessPaceLevel(FitnessPaceLevel level) =>
      update((p) => p.copyWith(fitnessPaceLevel: level));

  Future<SmartOutdoorPrefs> setMaxSacGrade(SacHikingGrade? grade) => update(
    (p) => grade == null
        ? p.copyWith(clearMaxSacGrade: true)
        : p.copyWith(maxSacGrade: grade),
  );

  Future<SmartOutdoorPrefs> setAvoidSteepHills(bool avoid) =>
      update((p) => p.copyWith(avoidSteepHills: avoid));

  Future<SmartOutdoorPrefs> setWifiAutoDownloadSaved(bool enabled) =>
      update((p) => p.copyWith(wifiAutoDownloadSaved: enabled));

  Future<SmartOutdoorPrefs> setPreferredSportMode(ActivitySportMode mode) =>
      update((p) => p.copyWith(preferredSportMode: mode));

  Future<SmartOutdoorPrefs> setReplaySkipPausesAndLifts(bool skip) =>
      update((p) => p.copyWith(replaySkipPausesAndLifts: skip));

  Future<SmartOutdoorPrefs> setOfflineAutoUpdatePolicy(
    OfflineAutoUpdatePolicy policy,
  ) => update((p) => p.copyWith(offlineAutoUpdatePolicy: policy));

  Future<SmartOutdoorPrefs> setOfflineLastAutoUpdateAtMs(int? epochMs) =>
      update(
        (p) => epochMs == null
            ? p.copyWith(clearOfflineLastAutoUpdateAtMs: true)
            : p.copyWith(offlineLastAutoUpdateAtMs: epochMs),
      );
}

final smartOutdoorPrefsProvider =
    NotifierProvider<SmartOutdoorPrefsNotifier, SmartOutdoorPrefs>(
      SmartOutdoorPrefsNotifier.new,
    );

/// Derived Riverpod 3 [Notifier] exposing high-contrast Sun Mode from
/// [smartOutdoorPrefsProvider].
class SunModeNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(smartOutdoorPrefsProvider.select((p) => p.sunModeEnabled));

  Future<void> setEnabled(bool enabled) async {
    await ref
        .read(smartOutdoorPrefsProvider.notifier)
        .setSunModeEnabled(enabled);
  }

  Future<void> toggle() async {
    await ref.read(smartOutdoorPrefsProvider.notifier).toggleSunMode();
  }
}

final sunModeProvider = NotifierProvider<SunModeNotifier, bool>(
  SunModeNotifier.new,
);

/// Derived Riverpod 3 [Notifier] exposing the user's [FitnessPaceLevel] from
/// [smartOutdoorPrefsProvider].
class FitnessPaceNotifier extends Notifier<FitnessPaceLevel> {
  @override
  FitnessPaceLevel build() =>
      ref.watch(smartOutdoorPrefsProvider.select((p) => p.fitnessPaceLevel));

  Future<void> setPaceLevel(FitnessPaceLevel level) async {
    await ref
        .read(smartOutdoorPrefsProvider.notifier)
        .setFitnessPaceLevel(level);
  }
}

final fitnessPaceProvider =
    NotifierProvider<FitnessPaceNotifier, FitnessPaceLevel>(
      FitnessPaceNotifier.new,
    );

/// Derived Riverpod 3 [Notifier] exposing `wifiAutoDownloadSaved` from
/// [smartOutdoorPrefsProvider].
class WifiAutoDownloadSavedNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(
    smartOutdoorPrefsProvider.select((p) => p.wifiAutoDownloadSaved),
  );

  Future<void> setEnabled(bool enabled) async {
    await ref
        .read(smartOutdoorPrefsProvider.notifier)
        .setWifiAutoDownloadSaved(enabled);
  }
}

final wifiAutoDownloadSavedProvider =
    NotifierProvider<WifiAutoDownloadSavedNotifier, bool>(
      WifiAutoDownloadSavedNotifier.new,
    );

final maxSacGradeProvider = Provider<SacHikingGrade?>(
  (ref) => ref.watch(smartOutdoorPrefsProvider.select((p) => p.maxSacGrade)),
);

final avoidSteepHillsProvider = Provider<bool>(
  (ref) =>
      ref.watch(smartOutdoorPrefsProvider.select((p) => p.avoidSteepHills)),
);

final preferredSportModeProvider = Provider<ActivitySportMode>(
  (ref) =>
      ref.watch(smartOutdoorPrefsProvider.select((p) => p.preferredSportMode)),
);

final replaySkipPausesAndLiftsProvider = Provider<bool>(
  (ref) => ref.watch(
    smartOutdoorPrefsProvider.select((p) => p.replaySkipPausesAndLifts),
  ),
);

final offlineAutoUpdatePolicyProvider = Provider<OfflineAutoUpdatePolicy>(
  (ref) => ref.watch(
    smartOutdoorPrefsProvider.select((p) => p.offlineAutoUpdatePolicy),
  ),
);
