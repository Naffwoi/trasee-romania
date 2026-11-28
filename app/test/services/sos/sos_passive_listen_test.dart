import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/sos/sos_passive_listen.dart';

void main() {
  late int retains;
  late int releases;
  late bool granted;

  SosPassiveListen build({Future<bool> Function()? hasPermission}) =>
      SosPassiveListen(
        hasPermission: hasPermission ?? () async => granted,
        retain: () => retains++,
        release: () async => releases++,
      );

  setUp(() {
    retains = 0;
    releases = 0;
    granted = true;
  });

  test('resumed with the permission holds the radio once', () async {
    final l = build();
    await l.onLifecycle(AppLifecycleState.resumed);
    await l.onLifecycle(AppLifecycleState.resumed);
    expect(retains, 1);
    expect(l.isHeld, isTrue);
  });

  test('without the permission nothing is held', () async {
    granted = false;
    final l = build();
    await l.onLifecycle(AppLifecycleState.resumed);
    expect(retains, 0);
    expect(l.isHeld, isFalse);
  });

  test(
    'the permission granted later is picked up on the next resume',
    () async {
      granted = false;
      final l = build();
      await l.onLifecycle(AppLifecycleState.resumed);
      granted = true;
      await l.onLifecycle(AppLifecycleState.paused);
      await l.onLifecycle(AppLifecycleState.resumed);
      expect(retains, 1);
    },
  );

  test('paused releases, inactive does not', () async {
    final l = build();
    await l.onLifecycle(AppLifecycleState.resumed);
    await l.onLifecycle(AppLifecycleState.inactive);
    expect(releases, 0);
    await l.onLifecycle(AppLifecycleState.paused);
    expect(releases, 1);
    await l.onLifecycle(AppLifecycleState.paused);
    expect(releases, 1);
    expect(l.isHeld, isFalse);
  });

  test(
    'leaving the foreground during the permission check holds nothing',
    () async {
      final gate = Completer<bool>();
      final l = build(hasPermission: () => gate.future);
      final resume = l.onLifecycle(AppLifecycleState.resumed);
      await l.onLifecycle(AppLifecycleState.paused);
      gate.complete(true);
      await resume;
      expect(retains, 0);
      expect(releases, 0);
    },
  );

  test('dispose releases a held radio', () async {
    final l = build();
    await l.onLifecycle(AppLifecycleState.resumed);
    await l.dispose();
    expect(releases, 1);
  });
}
