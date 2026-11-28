import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// NavigationScreen is too heavy to pump; these guard the wiring decisions of
/// the Wave D3 audit fixes at source level.
void main() {
  final screenSrc = File('lib/routes/navigation_screen.dart').readAsStringSync();
  final alertsSrc = File(
    'lib/services/navigation/nav_alerts_weather_coordinator.dart',
  ).readAsStringSync();
  final lifecycleSrc = File(
    'lib/services/navigation/nav_session_lifecycle_coordinator.dart',
  ).readAsStringSync();
  final offTrailVoiceSrc = File(
    'lib/services/navigation/nav_off_trail_and_voice_helper.dart',
  ).readAsStringSync();
  final mapInteractionSrc = File(
    'lib/services/navigation/nav_map_interaction_coordinator.dart',
  ).readAsStringSync();
  final initFlowsSrc = File(
    'lib/services/navigation/nav_screen_init_flows.dart',
  ).readAsStringSync();
  final topBannersSrc = File(
    'lib/components/navigation/nav_top_banners_overlay.dart',
  ).readAsStringSync();
  final overlaysHostSrc = File(
    'lib/components/navigation/nav_screen_overlays_host.dart',
  ).readAsStringSync();
  final sosSrc = File(
    'lib/services/navigation/nav_sos_coordinator.dart',
  ).readAsStringSync();

  String method(String src, String signature) {
    final start = src.indexOf(signature);
    expect(start, greaterThanOrEqualTo(0), reason: signature);
    final next = src.indexOf('\n  }\n', start);
    return src.substring(start, next);
  }

  test('teammate alerts use their own notification, not the off-trail one', () {
    final body = method(alertsSrc, 'void handleGroupAlert(');
    expect(body, contains('showGroupAlert'));
    expect(body, isNot(contains('showOffTrail(')));
  });

  test('finished notification is posted only from the real finish flow', () {
    expect(
      RegExp(r'notifyLockScreenFinished\(\)').allMatches(alertsSrc).length,
      1, // declaration only in alertsWeather
    );
    expect(
      method(screenSrc, 'void dispose()'),
      isNot(contains('notifyLockScreenFinished')),
    );
    expect(
      method(lifecycleSrc, 'Future<void> saveRecordedTrack('),
      contains('_onNotifyLockScreenFinished'),
    );
  });

  test('offlineSince is tracked from navigation start', () {
    expect(
      method(screenSrc, 'void initState()'),
      contains('ref.read(offlineSinceProvider)'),
    );
  });

  test('lock-screen presenter receives the locale', () {
    expect(
      initFlowsSrc,
      contains('locale: c.alertsWeather.resolveLockScreenLocale()'),
    );
  });

  test('off-trail notification actions are wired; help never auto-sends', () {
    final body = method(
      offTrailVoiceSrc,
      'void onOffTrailNotificationAction(',
    );
    expect(body, contains('snoozeOffTrail'));
    expect(body, contains('_onSosButtonPressed'));
    expect(body, isNot(contains('.send(')));
  });

  test('S0-15: report button shows waiting-for-position feedback when no GPS fix', () {
    final body = method(mapInteractionSrc, 'Future<void> openWazeReportSheet(');
    expect(body, contains('if (pos == null)'));
    expect(body, contains('nav_waiting_for_position'));
  });

  test('S0-16: background hazard notification filters to ahead hazards only', () {
    final body = method(alertsSrc, 'void onNearbyPromptChanged()');
    expect(body, contains('isAheadHazardForNotification'));
  });

  test('S0-17: navigation screen mounts NavEnvHazardBanner for live env hazards', () {
    expect(topBannersSrc, contains('NavEnvHazardBanner('));
    expect(overlaysHostSrc, contains('c.liveSync.liveEnvHazards'));
  });

  test('S0-2 / VF2-6a: SOS in navigation uses startSosFromScreen (no early fail, no SosTriggerDialog)', () {
    final body = method(sosSrc, 'Future<void> onSosButtonPressed(');
    expect(body, isNot(contains('sosController.reportFailure()')));
    expect(body, isNot(contains('showSosTriggerDialog(')));
    expect(body, contains('triggerNavigationSosFlow('));
    expect(sosSrc, contains('startSosFromScreen('));
  });
}
