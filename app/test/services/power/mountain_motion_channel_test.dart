import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('MountainMotionChannel invokes native modes and parses wake/variance/battery events', () async {
    final calls = <String>[];
    const methodChannel = MethodChannel('ro.hiiko.app/mountain_motion_test');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (call) async {
      calls.add(call.method);
      if (call.method == 'getBatterySnapshot') {
        return <String, Object?>{
          'batteryPercent': 18,
          'osLowPowerMode': true,
        };
      }
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, null);
    });

    final rawEvents = StreamController<Object?>.broadcast();
    addTearDown(rawEvents.close);

    final bridge = MountainMotionChannel(
      methodChannel: methodChannel,
      eventStreamOverride: rawEvents.stream,
      isSupportedPlatformOverride: true,
    );
    addTearDown(bridge.dispose);

    final received = <MountainMotionEvent>[];
    final sub = bridge.events.listen(received.add);
    addTearDown(sub.cancel);

    await bridge.startStepMonitoring();
    await bridge.armStationaryWakeTrigger();
    final battery = await bridge.getBatterySnapshot();

    expect(calls, ['startStepMonitoring', 'armStationaryWakeTrigger', 'getBatterySnapshot']);
    expect(battery.batteryPercent, 18);
    expect(battery.osLowPowerMode, isTrue);

    rawEvents.add(<String, Object?>{
      'kind': 'motion_sample',
      'stepBandVariance': 0.004,
      'isMovingHardware': false,
    });
    rawEvents.add(<String, Object?>{
      'kind': 'step_wake',
      'stepBandVariance': 1.45,
      'isMovingHardware': true,
    });
    await Future<void>.delayed(Duration.zero);

    expect(received, hasLength(2));
    expect(received[0].kind, MountainMotionEventKind.motionSample);
    expect(received[0].isMovingHardware, isFalse);
    expect(received[1].kind, MountainMotionEventKind.stepWake);
    expect(received[1].isMovingHardware, isTrue);
  });

  test('parses steps, baro and rot events and drops malformed ones', () async {
    final rawEvents = StreamController<Object?>.broadcast();
    addTearDown(rawEvents.close);
    final bridge = MountainMotionChannel(
      methodChannel: const MethodChannel('mountain_motion_parse_test'),
      eventStreamOverride: rawEvents.stream,
      isSupportedPlatformOverride: true,
    );
    addTearDown(bridge.dispose);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('mountain_motion_parse_test'),
          (call) async => true,
        );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('mountain_motion_parse_test'),
            null,
          );
    });

    final received = <MountainMotionEvent>[];
    final sub = bridge.events.listen(received.add);
    addTearDown(sub.cancel);
    await bridge.startStepMonitoring(); // starts listening

    final t = DateTime.utc(2026, 11, 21, 9).millisecondsSinceEpoch;
    rawEvents
      ..add(<String, Object?>{'kind': 'steps', 'total': 42, 't': t})
      ..add(<String, Object?>{'kind': 'steps', 'total': double.nan, 't': t})
      ..add(<String, Object?>{'kind': 'steps', 'total': -1, 't': t})
      ..add(<String, Object?>{'kind': 'baro', 'relM': -3.5, 't': t})
      ..add(<String, Object?>{'kind': 'baro', 't': t})
      ..add(<String, Object?>{
        'kind': 'rot',
        'm': <double>[1, 0, 0, 0, 1, 0, 0, 0, 1],
        'accuracyDeg': 12.5,
        'disp': 90,
        't': t,
      })
      ..add(<String, Object?>{
        'kind': 'rot',
        'm': <double>[1, 0, 0, 0, 1, 0, 0, 0, 1],
        'accuracyDeg': -1,
      })
      ..add(<String, Object?>{'kind': 'rot', 'm': <double>[1, 0, 0], 't': t})
      ..add(<String, Object?>{
        'kind': 'rot',
        'm': <double>[1, 0, 0, 0, double.infinity, 0, 0, 0, 1],
        't': t,
      });
    await Future<void>.delayed(Duration.zero);

    expect(received.map((e) => e.kind), [
      MountainMotionEventKind.steps,
      MountainMotionEventKind.baro,
      MountainMotionEventKind.rot,
      MountainMotionEventKind.rot,
    ]);
    expect(received[0].stepsTotal, 42);
    expect(received[0].at, DateTime.fromMillisecondsSinceEpoch(t));
    expect(received[1].baroRelM, -3.5);
    expect(received[2].rotationMatrix, hasLength(9));
    expect(received[2].headingAccuracyDeg, 12.5);
    expect(received[2].displayRotationDeg, 90);
    expect(received[3].headingAccuracyDeg, isNull);
    expect(received[3].displayRotationDeg, isNull);
    expect(received[3].at, isNotNull); // no `t` → now
  });

  test('step permission methods map to the native calls', () async {
    const channel = MethodChannel('mountain_motion_perm_test');
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return call.method == 'requestStepPermission' ||
              call.method == 'canRequestStepPermission';
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    final bridge = MountainMotionChannel(
      methodChannel: channel,
      eventStreamOverride: const Stream<Object?>.empty(),
      isSupportedPlatformOverride: true,
    );
    addTearDown(bridge.dispose);

    expect(await bridge.hasStepPermission(), isFalse);
    expect(await bridge.canRequestStepPermission(), isTrue);
    expect(await bridge.requestStepPermission(), isTrue);
    expect(calls, [
      'hasStepPermission',
      'canRequestStepPermission',
      'requestStepPermission',
    ]);
  });
}
