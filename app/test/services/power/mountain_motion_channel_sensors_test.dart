import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('attitude and barometer methods reach the native side', () async {
    final calls = <MethodCall>[];
    const methodChannel = MethodChannel(
      'ro.hiiko.app/mountain_motion_sensors_test',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (call) async {
          calls.add(call);
          return true;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, null);
    });
    final raw = StreamController<Object?>.broadcast();
    addTearDown(raw.close);
    final bridge = MountainMotionChannel(
      methodChannel: methodChannel,
      eventStreamOverride: raw.stream,
      isSupportedPlatformOverride: true,
    );

    expect(await bridge.startAttitude(), isTrue);
    expect(await bridge.startBarometer(), isTrue);
    await bridge.stopAttitude();
    await bridge.stopBarometer();
    await bridge.detach();

    expect(calls.map((c) => c.method).toList(), [
      'startAttitude',
      'startBarometer',
      'stopAttitude',
      'stopBarometer',
    ]);
    expect(calls.first.arguments, {'periodMs': 50});
    // detach never calls native `stop` (that would stop step monitoring).
    expect(calls.where((c) => c.method == 'stop'), isEmpty);
  });

  test('several instances share one native event subscription', () async {
    const eventChannel = EventChannel(
      'ro.hiiko.app/mountain_motion_shared_test/events',
    );
    const methodChannel = MethodChannel(
      'ro.hiiko.app/mountain_motion_shared_test',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (_) async => true);
    var nativeListens = 0;
    var nativeCancels = 0;
    MockStreamHandlerEventSink? sink;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          eventChannel,
          MockStreamHandler.inline(
            onListen: (_, events) {
              nativeListens++;
              sink = events;
            },
            onCancel: (_) => nativeCancels++,
          ),
        );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(methodChannel, null)
        ..setMockStreamHandler(eventChannel, null);
    });

    final a = MountainMotionChannel(
      methodChannel: methodChannel,
      eventChannel: eventChannel,
      isSupportedPlatformOverride: true,
    );
    final b = MountainMotionChannel(
      methodChannel: methodChannel,
      eventChannel: eventChannel,
      isSupportedPlatformOverride: true,
    );
    final gotA = <MountainMotionEvent>[];
    final gotB = <MountainMotionEvent>[];
    a.events.listen(gotA.add);
    b.events.listen(gotB.add);
    await a.startStepMonitoring();
    await b.startAttitude();
    await Future<void>.delayed(Duration.zero);
    expect(nativeListens, 1);

    sink!.success(<String, Object?>{
      'kind': 'motion_sample',
      'stepBandVariance': 0.5,
      'isMovingHardware': true,
    });
    await Future<void>.delayed(Duration.zero);
    expect(gotA, hasLength(1));
    expect(gotB, hasLength(1));

    await b.detach();
    sink!.success(<String, Object?>{
      'kind': 'motion_sample',
      'stepBandVariance': 0.5,
      'isMovingHardware': true,
    });
    await Future<void>.delayed(Duration.zero);
    expect(gotA, hasLength(2), reason: 'a keeps receiving after b detached');
    expect(nativeCancels, 0);

    await a.detach();
    await Future<void>.delayed(Duration.zero);
    expect(nativeCancels, 1);
  });
}
