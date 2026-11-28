import 'dart:async';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const eventsControlChannel = MethodChannel(
    'ro.hiiko.app/ble_proximity/events',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];

  tearDown(() {
    messenger.setMockMethodCallHandler(bleProximityMethodChannel, null);
    messenger.setMockMethodCallHandler(eventsControlChannel, null);
    calls.clear();
  });

  void mock(Completer<bool> startGate) {
    messenger.setMockMethodCallHandler(bleProximityMethodChannel, (call) async {
      calls.add(call.method);
      if (call.method == 'startDualRole') return startGate.future;
      return true;
    });
    messenger.setMockMethodCallHandler(eventsControlChannel, (_) async => null);
  }

  test(
    'stop() while the native start is in flight still stops the radio',
    () async {
      final gate = Completer<bool>();
      mock(gate);
      final engine = BleMeshEngine(isSupportedPlatform: true);
      addTearDown(engine.dispose);

      engine.retainFeature(BleRadioFeature.sosScreenScan);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(calls, contains('startDualRole'));

      final stopped = engine.releaseFeature(BleRadioFeature.sosScreenScan);
      gate.complete(true);
      await stopped;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls.last, 'stopDualRole');
    },
  );

  test(
    'stop() when the native start times out still sends stopDualRole',
    () async {
      final gate = Completer<bool>();
      mock(gate);
      final engine = BleMeshEngine(
        isSupportedPlatform: true,
        channelTimeout: const Duration(milliseconds: 50),
      );
      addTearDown(engine.dispose);

      engine.retainFeature(BleRadioFeature.sosScreenScan);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final stopped = engine.releaseFeature(BleRadioFeature.sosScreenScan);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await stopped;
      gate.complete(true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls, contains('stopDualRole'));
    },
  );
}
