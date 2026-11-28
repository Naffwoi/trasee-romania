import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

void main() {
  group('SmartOutdoorPrefs', () {
    test('has expected default values', () {
      const prefs = SmartOutdoorPrefs();
      expect(prefs.sunModeEnabled, isFalse);
      expect(prefs.voiceCoachEnabled, isFalse);
      expect(prefs.voiceMinIntervalSeconds, 20);
      expect(prefs.voiceAnnounceMarkings, isTrue);
      expect(prefs.peakFinderCompassOffsetDeg, isNull);
      expect(prefs.wifiAutoDownloadSaved, isFalse);
      expect(prefs.userWeightKg, 75.0);
      expect(prefs.packWeightKg, 6.0);
      expect(prefs.fitnessPaceLevel, FitnessPaceLevel.moderate);
      expect(prefs.maxSacGrade, isNull);
      expect(prefs.avoidSteepHills, isFalse);
      expect(prefs.screenTimeoutMode, ScreenTimeoutMode.systemDefault);
      expect(prefs.climbsAutoSwitchMode, ClimbsAutoSwitchMode.climbsOnly);
      expect(prefs.offlineIncludeDem, isTrue);
      expect(prefs.offlineIncludePhotos, isFalse);
      expect(prefs.offlineIncludeHighlights, isTrue);
      expect(prefs.preferredSportMode, ActivitySportMode.hiking);
      expect(prefs.replaySkipPausesAndLifts, isTrue);
      expect(prefs.offlineAutoUpdatePolicy, OfflineAutoUpdatePolicy.wifiOnly);
      expect(prefs.offlineLastAutoUpdateAtMs, isNull);
    });

    test('copyWith updates specified fields and preserves others', () {
      const original = SmartOutdoorPrefs();
      final updated = original.copyWith(
        sunModeEnabled: true,
        voiceCoachEnabled: true,
        voiceMinIntervalSeconds: 30,
        voiceAnnounceMarkings: false,
        peakFinderCompassOffsetDeg: 1.5,
        wifiAutoDownloadSaved: true,
        userWeightKg: 82.5,
        packWeightKg: 12.0,
        fitnessPaceLevel: FitnessPaceLevel.relaxed,
        maxSacGrade: SacHikingGrade.t3,
        avoidSteepHills: true,
        screenTimeoutMode: ScreenTimeoutMode.wakeForTurns,
        climbsAutoSwitchMode: ClimbsAutoSwitchMode.both,
        offlineIncludeDem: false,
        offlineIncludePhotos: true,
        offlineIncludeHighlights: false,
        preferredSportMode: ActivitySportMode.skiTouring,
        replaySkipPausesAndLifts: false,
        offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiAndCellular,
        offlineLastAutoUpdateAtMs: 1700000000000,
      );

      expect(updated.sunModeEnabled, isTrue);
      expect(updated.voiceCoachEnabled, isTrue);
      expect(updated.voiceMinIntervalSeconds, 30);
      expect(updated.voiceAnnounceMarkings, isFalse);
      expect(updated.peakFinderCompassOffsetDeg, 1.5);
      expect(updated.wifiAutoDownloadSaved, isTrue);
      expect(updated.userWeightKg, 82.5);
      expect(updated.packWeightKg, 12.0);
      expect(updated.fitnessPaceLevel, FitnessPaceLevel.relaxed);
      expect(updated.maxSacGrade, SacHikingGrade.t3);
      expect(updated.avoidSteepHills, isTrue);
      expect(updated.screenTimeoutMode, ScreenTimeoutMode.wakeForTurns);
      expect(updated.climbsAutoSwitchMode, ClimbsAutoSwitchMode.both);
      expect(updated.offlineIncludeDem, isFalse);
      expect(updated.offlineIncludePhotos, isTrue);
      expect(updated.offlineIncludeHighlights, isFalse);
      expect(updated.preferredSportMode, ActivitySportMode.skiTouring);
      expect(updated.replaySkipPausesAndLifts, isFalse);
      expect(updated.offlineAutoUpdatePolicy, OfflineAutoUpdatePolicy.wifiAndCellular);
      expect(updated.offlineLastAutoUpdateAtMs, 1700000000000);

      // Clear nullable fields
      final cleared = updated.copyWith(
        clearPeakFinderCompassOffsetDeg: true,
        clearUserWeightKg: true,
        clearPackWeightKg: true,
        clearMaxSacGrade: true,
        clearOfflineLastAutoUpdateAtMs: true,
      );
      expect(cleared.peakFinderCompassOffsetDeg, isNull);
      expect(cleared.userWeightKg, isNull);
      expect(cleared.packWeightKg, isNull);
      expect(cleared.maxSacGrade, isNull);
      expect(cleared.offlineLastAutoUpdateAtMs, isNull);
      expect(cleared.sunModeEnabled, isTrue);
      expect(cleared.fitnessPaceLevel, FitnessPaceLevel.relaxed);
      expect(cleared.preferredSportMode, ActivitySportMode.skiTouring);
    });

    test('JSON serialization round-trip, Wave I legacy map, and unknown enums', () {
      const original = SmartOutdoorPrefs(
        sunModeEnabled: true,
        voiceCoachEnabled: true,
        voiceMinIntervalSeconds: 45,
        voiceAnnounceMarkings: false,
        peakFinderCompassOffsetDeg: -3.2,
        wifiAutoDownloadSaved: true,
        userWeightKg: 68.0,
        packWeightKg: 8.5,
        fitnessPaceLevel: FitnessPaceLevel.fast,
        maxSacGrade: SacHikingGrade.t4,
        avoidSteepHills: true,
        screenTimeoutMode: ScreenTimeoutMode.wakeForTurns,
        climbsAutoSwitchMode: ClimbsAutoSwitchMode.off,
        offlineIncludeDem: false,
        offlineIncludePhotos: true,
        offlineIncludeHighlights: false,
        preferredSportMode: ActivitySportMode.snowboard,
        replaySkipPausesAndLifts: false,
        offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.manual,
        offlineLastAutoUpdateAtMs: 1730000000000,
      );

      final json = original.toJson();
      final parsed = SmartOutdoorPrefs.fromJson(json);
      expect(parsed, equals(original));
      expect(parsed.hashCode, equals(original.hashCode));

      // Defaults on empty json
      final fromEmpty = SmartOutdoorPrefs.fromJson(const {});
      expect(fromEmpty, equals(const SmartOutdoorPrefs()));

      // Legacy Wave I JSON without Wave J/K fields or invalid enum strings
      final fromWaveILegacy = SmartOutdoorPrefs.fromJson({
        'sunModeEnabled': true,
        'voiceMinIntervalSeconds': 25,
        'fitnessPaceLevel': 'unknown_future_tier',
        'maxSacGrade': 't99',
        'screenTimeoutMode': 123,
        'preferredSportMode': 'unknown_sport',
        'offlineAutoUpdatePolicy': 'invalid_policy',
      });
      expect(fromWaveILegacy.sunModeEnabled, isTrue);
      expect(fromWaveILegacy.voiceMinIntervalSeconds, 25);
      expect(fromWaveILegacy.fitnessPaceLevel, FitnessPaceLevel.moderate);
      expect(fromWaveILegacy.maxSacGrade, isNull);
      expect(fromWaveILegacy.screenTimeoutMode, ScreenTimeoutMode.systemDefault);
      expect(fromWaveILegacy.climbsAutoSwitchMode, ClimbsAutoSwitchMode.climbsOnly);
      expect(fromWaveILegacy.offlineIncludeDem, isTrue);
      expect(fromWaveILegacy.preferredSportMode, ActivitySportMode.hiking);
      expect(fromWaveILegacy.replaySkipPausesAndLifts, isTrue);
      expect(fromWaveILegacy.offlineAutoUpdatePolicy, OfflineAutoUpdatePolicy.wifiOnly);
      expect(fromWaveILegacy.offlineLastAutoUpdateAtMs, isNull);
    });
  });

  group('SmartOutdoorPrefsStore', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('smart_outdoor_prefs'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('missing file loads default SmartOutdoorPrefs', () async {
      final store = SmartOutdoorPrefsStore(directory: () async => dir);
      final loaded = await store.load();
      expect(loaded, equals(const SmartOutdoorPrefs()));
    });

    test('corrupt JSON or non-map JSON gracefully falls back to default', () async {
      final store = SmartOutdoorPrefsStore(directory: () async => dir);
      final file = File('${dir.path}/${SmartOutdoorPrefsStore.fileName}');

      // Malformed JSON syntax
      await file.writeAsString('{not valid json:');
      expect(await store.load(), equals(const SmartOutdoorPrefs()));

      // JSON array instead of object
      await file.writeAsString('[1, 2, 3]');
      expect(await store.load(), equals(const SmartOutdoorPrefs()));

      // Primitive string
      await file.writeAsString('"just a string"');
      expect(await store.load(), equals(const SmartOutdoorPrefs()));
    });

    test('save then load round-trips atomically', () async {
      final store = SmartOutdoorPrefsStore(directory: () async => dir);
      const custom = SmartOutdoorPrefs(
        sunModeEnabled: true,
        voiceCoachEnabled: true,
        voiceMinIntervalSeconds: 15,
        voiceAnnounceMarkings: false,
        peakFinderCompassOffsetDeg: 2.1,
        wifiAutoDownloadSaved: true,
        userWeightKg: 78.0,
        packWeightKg: 7.5,
      );

      await store.save(custom);

      final file = File('${dir.path}/${SmartOutdoorPrefsStore.fileName}');
      expect(await file.exists(), isTrue);

      final tmpFile = File('${dir.path}/${SmartOutdoorPrefsStore.fileName}.tmp');
      expect(await tmpFile.exists(), isFalse);

      final loaded = await store.load();
      expect(loaded, equals(custom));
    });

    test('save creates target directory if missing', () async {
      final subDir = Directory('${dir.path}/nested/prefs');
      final store = SmartOutdoorPrefsStore(directory: () async => subDir);

      await store.save(const SmartOutdoorPrefs(sunModeEnabled: true));
      final loaded = await store.load();
      expect(loaded.sunModeEnabled, isTrue);
    });

    test('parallel update() calls touching different fields both land', () async {
      final store = SmartOutdoorPrefsStore(directory: () async => dir);
      await store.save(const SmartOutdoorPrefs());

      final results = await Future.wait([
        store.update((p) => p.copyWith(sunModeEnabled: true)),
        store.update((p) => p.copyWith(voiceCoachEnabled: true)),
        store.update((p) => p.copyWith(peakFinderCompassOffsetDeg: 4.25)),
        store.update(
          (p) => p.copyWith(screenTimeoutMode: ScreenTimeoutMode.wakeForTurns),
        ),
      ]);

      final loaded = await store.load();
      expect(loaded.sunModeEnabled, isTrue);
      expect(loaded.voiceCoachEnabled, isTrue);
      expect(loaded.peakFinderCompassOffsetDeg, 4.25);
      expect(loaded.screenTimeoutMode, ScreenTimeoutMode.wakeForTurns);
      expect(results.last, equals(loaded));

      // No leftover temporary files from atomic writes.
      final leftovers = dir
          .listSync()
          .where((e) => e.path.contains('.tmp'))
          .toList();
      expect(leftovers, isEmpty);
    });
  });
}
