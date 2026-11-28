import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final screenSrc = File('lib/routes/navigation_screen.dart').readAsStringSync();
  final lifecycleSrc = File(
    'lib/services/navigation/nav_session_lifecycle_coordinator.dart',
  ).readAsStringSync();
  final coordsSrc = File(
    'lib/services/navigation/nav_screen_coordinators.dart',
  ).readAsStringSync();

  String method(String source, String signature) {
    final start = source.indexOf(signature);
    expect(start, isNot(-1), reason: 'missing $signature');
    final end = source.indexOf('\n  }\n', start);
    return source.substring(start, end);
  }

  test('resume defers map work to the sequencer', () {
    final body = method(
      lifecycleSrc,
      'void didChangeAppLifecycleState(AppLifecycleState state)',
    );
    final resumed = body.substring(
      body.indexOf('case AppLifecycleState.resumed:'),
      body.indexOf('case AppLifecycleState.inactive:'),
    );
    expect(resumed, contains('resumeSequencer.run('));
    expect(resumed, contains('catchUpCamera: catchUpCameraAfterResume'));
    expect(resumed, contains('pushSources: pushSourcesAfterResume'));
    expect(resumed, isNot(contains('pushBreadcrumbSources')));
    expect(resumed, isNot(contains('pushOffTrail')));
    expect(resumed, isNot(contains('pushRescueSource')));
    expect(resumed, contains("reason: 'app_resumed'"));
  });

  test(
    'background cancels the sequence, trims memory, keeps SSE disconnect',
    () {
      final body = method(
        lifecycleSrc,
        'void didChangeAppLifecycleState(AppLifecycleState state)',
      );
      final bg = body.substring(body.indexOf('case AppLifecycleState.paused:'));
      expect(bg, contains('resumeSequencer.cancel();'));
      expect(bg, contains('trimMemoryForBackground();'));
      expect(bg, contains('_liveSync.disconnectLiveSse();'));
    },
  );

  test(
    'sources are pushed only from the deferred helper, which re-checks visibility',
    () {
      final body = method(lifecycleSrc, 'void pushSourcesAfterResume()');
      expect(body, contains('if (!_isMounted() || !uiVisible) return;'));
      expect(body, contains('_mapSources.pushBreadcrumbSources('));
      expect(body, contains('_mapSources.pushRescueSource(_rescueRoute());'));
      expect(body, contains('_onOpenOffTrailSheet()'));
    },
  );

  test('camera catch-up jumps when far, uses safe calls only', () {
    final body = method(lifecycleSrc, 'void catchUpCameraAfterResume()');
    expect(body, contains('kResumeJumpThresholdM'));
    expect(body, contains('safeMoveCamera('));
    expect(body, contains("tag: 'nav_resume'"));
    expect(body, isNot(contains('.moveCamera(')));
  });

  test('follow callbacks respect the resume hold', () {
    final start = coordsSrc.indexOf('onMoveCamera: (lat, lon, bearing) {');
    final cb = coordsSrc.substring(
      start,
      coordsSrc.indexOf('onFollowStateChanged:', start),
    );
    expect('resumeSequencer.holdCamera'.allMatches(cb), hasLength(2));
  });

  test('memory pressure trims too', () {
    expect(
      method(screenSrc, 'void didHaveMemoryPressure()'),
      contains('trimMemoryForBackground();'),
    );
    final trim = method(lifecycleSrc, 'void trimMemoryForBackground()');
    expect(trim, contains('_demGrid.trimMemory()'));
    expect(trim, contains('_tileProxyServer()?.trimMemory()'));
  });
}
