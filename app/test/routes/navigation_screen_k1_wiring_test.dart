import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final pipelineSrc = File(
    'lib/services/navigation/nav_position_pipeline_coordinator.dart',
  ).readAsStringSync();
  final alertsSrc = File(
    'lib/services/navigation/nav_alerts_weather_coordinator.dart',
  ).readAsStringSync();
  final climbsSrc = File(
    'lib/services/navigation/nav_climbs_and_motion_helper.dart',
  ).readAsStringSync();
  final initFlowsSrc = File(
    'lib/services/navigation/nav_screen_init_flows.dart',
  ).readAsStringSync();
  final bannersSrc = File(
    'lib/components/navigation/nav_gps_health_banners.dart',
  ).readAsStringSync();
  final screenSrc = File('lib/routes/navigation_screen.dart').readAsStringSync();
  final hostSrc = File(
    'lib/components/navigation/nav_screen_overlays_host.dart',
  ).readAsStringSync();

  String method(String src, String signature) {
    final start = src.indexOf(signature);
    expect(start, greaterThanOrEqualTo(0), reason: 'missing: $signature');
    final parenOpen = src.indexOf('(', start);
    var parenDepth = 0;
    var afterParams = start;
    for (var i = parenOpen; i < src.length; i++) {
      if (src[i] == '(') parenDepth++;
      if (src[i] == ')') {
        parenDepth--;
        if (parenDepth == 0) {
          afterParams = i + 1;
          break;
        }
      }
    }
    final open = src.indexOf('{', afterParams);
    var depth = 0;
    for (var i = open; i < src.length; i++) {
      if (src[i] == '{') depth++;
      if (src[i] == '}') {
        depth--;
        if (depth == 0) return src.substring(start, i + 1);
      }
    }
    fail('unbalanced braces after $signature');
  }

  test('DriveAwayReminderDetector is wired into GPS stream, banner, background notification, and dispose', () {
    expect(alertsSrc, contains('DriveAwayReminderDetector()'));
    final gpsSub = method(pipelineSrc, 'void subscribeToPositionStream(');
    expect(gpsSub, contains('pos.speed.isFinite && pos.speed >= 0'));
    expect(gpsSub, contains('evaluateDriveAway('));

    final evalBody = method(alertsSrc, 'void evaluateDriveAway(');
    expect(evalBody, contains('shouldPromptStopRecording'));
    expect(evalBody, contains('driveAwayReminderVisible.value = true'));
    expect(evalBody, contains('!_isAppForeground()'));
    expect(evalBody, contains('showDriveAwayReminder('));

    expect(bannersSrc, contains('class NavDriveAwayBanner'));
    expect(bannersSrc, contains('l10n.driveAwayReminderTitle'));
    expect(bannersSrc, contains('l10n.driveAwayReminderBody'));
    expect(hostSrc, contains('driveAwayDetector.dismiss()'));
    expect(hostSrc, contains('c.lifecycle.confirmExit(context, localizations)'));

    final initBody = method(initFlowsSrc, 'void initSmartOutdoorFeatures(');
    expect(initBody, contains('driveAwayDetector.reset()'));

    final disposeBody = method(alertsSrc, 'void dispose(');
    expect(disposeBody, contains('driveAwayDetector.reset()'));
    expect(disposeBody, contains('driveAwayReminderVisible.dispose()'));
  });

  test('Winter live ActivitySegmentSummary is throttled, passed to NavStatsSheet, and disposed', () {
    expect(screenSrc, contains('ref.watch(preferredSportModeProvider)'));
    expect(hostSrc, contains('sportMode: sportMode'));
    expect(hostSrc, contains('winterSummaryListenable: c.climbs.winterSummaryNotifier'));
    expect(hostSrc, contains('onLiftListenable: c.climbs.onLiftNotifier'));

    final refreshBody = method(climbsSrc, 'void refreshWinterSummary(');
    expect(refreshBody, contains('ActivitySegmentClassifier.classify('));
    expect(refreshBody, contains('ActivitySegmentKind.lift'));
    expect(refreshBody, contains('pointDelta < 5'));
    expect(refreshBody, contains('Duration(seconds: 5)'));

    final disposeBody = method(climbsSrc, 'void dispose(');
    expect(disposeBody, contains('winterSummaryNotifier.dispose()'));
    expect(disposeBody, contains('onLiftNotifier.dispose()'));
  });
}
