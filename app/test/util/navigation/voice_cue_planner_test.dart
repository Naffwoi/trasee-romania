import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/routes/settings_notifications_screen.dart';
import 'package:hiiko/services/navigation/offline_voice_coach.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart';
import 'package:hiiko/util/navigation/off_trail_alert_gate.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/navigation/trail_maneuver_synthesizer.dart';
import 'package:hiiko/util/navigation/voice_cue_planner.dart';

class _FakeTtsDriver implements TtsDriver {
  _FakeTtsDriver({
    this.availableLanguages = const {'ro-RO', 'en-US'},
    this.throwOnSpeak = false,
  });

  final Set<String> availableLanguages;
  final bool throwOnSpeak;
  final List<String> spoken = <String>[];
  final List<String> setLanguages = <String>[];
  bool configuredAndroidDucking = false;
  bool configuredIosDucking = false;
  int stopCount = 0;

  @override
  Future<void> awaitSpeakCompletion(bool awaitCompletion) async {}

  @override
  Future<bool> isLanguageAvailable(String language) async =>
      availableLanguages.contains(language);

  @override
  Future<void> setAudioAttributesForNavigation() async {
    configuredAndroidDucking = true;
  }

  @override
  Future<void> setIosAudioCategory(
    IosTextToSpeechAudioCategory category,
    List<IosTextToSpeechAudioCategoryOptions> options, [
    IosTextToSpeechAudioMode mode = IosTextToSpeechAudioMode.defaultMode,
  ]) async {
    configuredIosDucking = true;
  }

  @override
  Future<void> setLanguage(String language) async {
    setLanguages.add(language);
  }

  @override
  Future<void> setPitch(double pitch) async {}

  @override
  Future<void> setSpeechRate(double rate) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> speak(String text) async {
    if (throwOnSpeak) throw StateError('TTS offline error');
    spoken.add(text);
  }

  @override
  Future<void> stop() async {
    stopCount++;
  }
}

class _InMemoryPrefsStore implements SmartOutdoorPrefsStore {
  SmartOutdoorPrefs stored = const SmartOutdoorPrefs();

  @override
  Future<SmartOutdoorPrefs> load() async => stored;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    stored = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    stored = transform(stored);
    return stored;
  }
}

void main() {
  group('TrailManeuverSynthesizer voice marking formatter', () {
    test('formats Romanian and English markings cleanly', () {
      expect(
        TrailManeuverSynthesizer.formatMarkingForVoice('banda_rosie'),
        'Bandă Roșie',
      );
      expect(
        TrailManeuverSynthesizer.formatMarkingForVoice('triunghi_galben'),
        'Triunghi Galben',
      );
      expect(
        TrailManeuverSynthesizer.formatMarkingForVoice('cruce_albastra'),
        'Cruce Albastră',
      );
      expect(
        TrailManeuverSynthesizer.formatMarkingForVoice('punct_rosu'),
        'Punct Roșu',
      );
      expect(
        TrailManeuverSynthesizer.formatMarkingForVoice(
          'banda_rosie',
          localeCode: 'en',
        ),
        'Red Stripe',
      );
    });
  });

  group('VoiceCuePlanner', () {
    const enabledPrefs = SmartOutdoorPrefs(
      voiceCoachEnabled: true,
      voiceMinIntervalSeconds: 20,
      voiceAnnounceMarkings: true,
    );

    const route500mTurn = NavigateResponse(
      maneuvers: [
        NavigateManeuver(
          instruction: 'Pornește pe traseu',
          length: 0.5, // 500m to maneuver 1
          beginShapeIndex: 0,
          type: 1,
        ),
        NavigateManeuver(
          instruction: 'Virează la dreapta',
          length: 0.5, // 500m to maneuver 2
          beginShapeIndex: 1,
          type: 10,
        ),
        NavigateManeuver(
          instruction: 'Ai ajuns la destinație',
          length: 0.0,
          beginShapeIndex: 2,
          type: 4,
        ),
      ],
      shape: [],
    );

    test('triggers turnApproach at <=150m and turnNow at <=35m without duplicates', () {
      final planner = VoiceCuePlanner(localeCode: 'ro');
      var now = DateTime.utc(2026, 11, 24, 10, 0, 0);

      // 345m -> 155m remaining (> 150m): silent.
      expect(
        planner.plan(
          alongTrackM: 345.0,
          response: route500mTurn,
          prefs: enabledPrefs,
          trailMarkingLabel: 'Bandă Roșie',
          now: now,
        ),
        isEmpty,
      );

      // 355m -> 145m remaining: emits turnApproach.
      now = now.add(const Duration(seconds: 10));
      final approach = planner.plan(
        alongTrackM: 355.0,
        response: route500mTurn,
        prefs: enabledPrefs,
        trailMarkingLabel: 'Bandă Roșie',
        now: now,
      );
      expect(approach, hasLength(1));
      expect(approach.single.kind, VoiceCueKind.turnApproach);
      expect(approach.single.priority, 2);
      expect(approach.single.spokenText, contains('150'));
      expect(approach.single.spokenText.toLowerCase(), contains('dreapta'));

      // 365m -> same maneuver, must NOT repeat turnApproach.
      now = now.add(const Duration(seconds: 30));
      expect(
        planner.plan(
          alongTrackM: 365.0,
          response: route500mTurn,
          prefs: enabledPrefs,
          trailMarkingLabel: 'Bandă Roșie',
          now: now,
        ),
        isEmpty,
      );

      // 470m -> 30m remaining: emits turnNow with trail marking suffix.
      now = now.add(const Duration(seconds: 60));
      final turnNow = planner.plan(
        alongTrackM: 470.0,
        response: route500mTurn,
        prefs: enabledPrefs,
        trailMarkingLabel: 'Bandă Roșie',
        now: now,
      );
      expect(turnNow, hasLength(1));
      expect(turnNow.single.kind, VoiceCueKind.turnNow);
      expect(turnNow.single.spokenText, contains('Acum'));
      expect(turnNow.single.spokenText, contains('Bandă Roșie'));
    });

    test('priority 3 safety cues bypass 20s cooldown while priority 2 respects it', () {
      final planner = VoiceCuePlanner(localeCode: 'ro');
      var now = DateTime.utc(2026, 11, 24, 10, 0, 0);

      const multiTurn = NavigateResponse(
        maneuvers: [
          NavigateManeuver(
            instruction: 'Start',
            length: 0.5,
            beginShapeIndex: 0,
            type: 1,
          ),
          NavigateManeuver(
            instruction: 'Virează la dreapta',
            length: 0.4,
            beginShapeIndex: 1,
            type: 10,
          ),
          NavigateManeuver(
            instruction: 'Virează la stânga',
            length: 0.4,
            beginShapeIndex: 2,
            type: 15,
          ),
        ],
        shape: [],
      );

      // t=0s: turnApproach for maneuver 1 (priority 2).
      final first = planner.plan(
        alongTrackM: 360.0,
        response: multiTurn,
        prefs: enabledPrefs,
        now: now,
      );
      expect(first.single.kind, VoiceCueKind.turnApproach);

      // t=1s: offTrailAlert.leftTrail (priority 3) MUST speak immediately despite 20s cooldown!
      now = now.add(const Duration(seconds: 1));
      final offTrail = planner.plan(
        alongTrackM: 365.0,
        response: multiTurn,
        offTrailAlert: OffTrailAlert.leftTrail,
        prefs: enabledPrefs,
        now: now,
      );
      expect(offTrail, hasLength(1));
      expect(offTrail.single.kind, VoiceCueKind.offTrailWarning);
      expect(offTrail.single.priority, 3);

      // t=6s: another turnApproach (maneuver 2 at 900m, alongTrack=760m -> 140m left)
      // within 20s cooldown -> MUST wait!
      now = now.add(const Duration(seconds: 5));
      expect(
        planner.plan(
          alongTrackM: 760.0,
          response: multiTurn,
          prefs: enabledPrefs,
          now: now,
        ),
        isEmpty,
      );

      // t=22s (> 20s after last spoken): now turnApproach speaks.
      now = now.add(const Duration(seconds: 16));
      final secondTurn = planner.plan(
        alongTrackM: 765.0,
        response: multiTurn,
        prefs: enabledPrefs,
        now: now,
      );
      expect(secondTurn, hasLength(1));
      expect(secondTurn.single.kind, VoiceCueKind.turnApproach);
    });

    test('solarWarning fires once per session when ridge sunset < 60 minutes', () {
      final planner = VoiceCuePlanner(localeCode: 'ro');
      var now = DateTime.utc(2026, 11, 24, 15, 30, 0);

      final first = planner.plan(
        alongTrackM: 100.0,
        response: route500mTurn,
        minutesToRidgeSunset: 45,
        prefs: enabledPrefs,
        now: now,
      );
      expect(first, hasLength(1));
      expect(first.single.kind, VoiceCueKind.solarWarning);
      expect(first.single.priority, 3);

      now = now.add(const Duration(minutes: 5));
      final second = planner.plan(
        alongTrackM: 200.0,
        response: route500mTurn,
        minutesToRidgeSunset: 40,
        prefs: enabledPrefs,
        now: now,
      );
      expect(second, isEmpty);
    });

    test('is completely silent when voiceCoachEnabled is false', () {
      final planner = VoiceCuePlanner(localeCode: 'ro');
      final now = DateTime.utc(2026, 11, 24, 10, 0, 0);
      const disabledPrefs = SmartOutdoorPrefs(voiceCoachEnabled: false);

      expect(
        planner.plan(
          alongTrackM: 470.0,
          response: route500mTurn,
          offTrailAlert: OffTrailAlert.leftTrail,
          minutesToRidgeSunset: 25,
          gpsHealthIssue: GpsHealthIssueKind.noLocation,
          prefs: disabledPrefs,
          now: now,
        ),
        isEmpty,
      );
    });
  });

  group('OfflineVoiceCoach', () {
    test('falls back from ro-RO to en-US gracefully when Romanian TTS voice is missing', () async {
      final driver = _FakeTtsDriver(availableLanguages: {'en-US'});
      final coach = OfflineVoiceCoach(driver: driver);
      await coach.init(localeCode: 'ro');

      expect(coach.isAvailable, isTrue);
      expect(coach.missingPreferredVoice, isTrue);
      expect(driver.setLanguages, ['en-US']);

      final spoke = await coach.speak('Test message');
      expect(spoke, isTrue);
      expect(driver.spoken, ['Test message']);
    });

    test('handles missing voices and TTS errors offline without throwing', () async {
      final driver = _FakeTtsDriver(
        availableLanguages: const {},
        throwOnSpeak: true,
      );
      final coach = OfflineVoiceCoach(driver: driver);
      await coach.init(localeCode: 'ro');

      expect(coach.isAvailable, isFalse);
      expect(coach.missingPreferredVoice, isTrue);
      expect(await coach.speak('Hello'), isFalse);
      await coach.stop();
      expect(driver.stopCount, 1);
    });
  });

  group('SettingsNotificationsScreen voice coach controls', () {
    testWidgets('persists voice toggles and speaks test sample offline', (
      tester,
    ) async {
      final store = _InMemoryPrefsStore();
      final driver = _FakeTtsDriver(availableLanguages: {'ro-RO', 'en-US'});
      final coach = OfflineVoiceCoach(driver: driver);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWithValue(const Settings(id: '1')),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: SettingsNotificationsScreen(
              prefsStore: store,
              voiceCoach: coach,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('voice-coach-toggle')));
      await tester.pumpAndSettle();
      expect(store.stored.voiceCoachEnabled, isTrue);

      await tester.tap(find.byKey(const ValueKey('voice-coach-markings-toggle')));
      await tester.pumpAndSettle();
      expect(store.stored.voiceAnnounceMarkings, isFalse);

      await tester.tap(find.byKey(const ValueKey('voice-coach-test-btn')));
      await tester.pumpAndSettle();
      expect(driver.spoken, ['Traseu verificat. Urmează Bandă Roșie.']);
    });
  });
}
