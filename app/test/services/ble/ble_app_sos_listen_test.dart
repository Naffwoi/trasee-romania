import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test/ble_app_sos_listen');
  final recordedCalls = <MethodCall>[];

  setUp(() {
    recordedCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          recordedCalls.add(call);
          return true;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'AM-5: appSosListen starts the passive scan from idle and releases it',
    () {
      fakeAsync((async) {
        final events = StreamController<Object?>.broadcast(sync: true);
        final engine = BleMeshEngine(
          methodChannel: channel,
          eventStreamOverride: events.stream,
          isSupportedPlatform: true,
        );
        expect(engine.radioMode, BleRadioMode.idleOff);

        engine.retainFeature(BleRadioFeature.appSosListen);
        async.flushMicrotasks();
        expect(engine.radioMode, BleRadioMode.passiveTrailGuard);

        unawaited(engine.releaseFeature(BleRadioFeature.appSosListen));
        async.flushMicrotasks();
        expect(engine.radioMode, BleRadioMode.idleOff);

        unawaited(engine.dispose());
        unawaited(events.close());
        async.flushMicrotasks();
      });
    },
  );

  test(
    'releasing navigationMesh while appSosListen remains drops groupMeshNormal to passiveTrailGuard',
    () {
      fakeAsync((async) {
        final events = StreamController<Object?>.broadcast(sync: true);
        final engine = BleMeshEngine(
          methodChannel: channel,
          eventStreamOverride: events.stream,
          isSupportedPlatform: true,
        );

        engine.retainFeature(BleRadioFeature.appSosListen);
        engine.retainFeature(BleRadioFeature.navigationMesh);
        engine.configureGroupSession(
          groupCode: 'BUCEG7',
          selfMemberIdHex: '111111111111',
        );
        unawaited(engine.setRadioMode(BleRadioMode.groupMeshNormal));
        async.flushMicrotasks();
        expect(engine.radioMode, BleRadioMode.groupMeshNormal);

        recordedCalls.clear();
        unawaited(engine.releaseFeature(BleRadioFeature.navigationMesh));
        async.flushMicrotasks();

        expect(engine.radioMode, BleRadioMode.passiveTrailGuard);
        expect(
          recordedCalls.where((c) => c.method == 'stopDualRole'),
          isEmpty,
        );
        final updates = recordedCalls
            .where((c) => c.method == 'updateLocalPayloads')
            .toList();
        expect(updates, isNotEmpty);
        expect((updates.last.arguments as Map)['mode'], 'passive_guard');

        unawaited(engine.releaseFeature(BleRadioFeature.appSosListen));
        async.flushMicrotasks();
        expect(engine.radioMode, BleRadioMode.idleOff);

        unawaited(engine.dispose());
        unawaited(events.close());
        async.flushMicrotasks();
      });
    },
  );

  test(
    'releasing navigationMesh during sosEmergencyActive keeps sosEmergencyActive',
    () {
      fakeAsync((async) {
        final events = StreamController<Object?>.broadcast(sync: true);
        final engine = BleMeshEngine(
          methodChannel: channel,
          eventStreamOverride: events.stream,
          isSupportedPlatform: true,
        );

        engine.retainFeature(BleRadioFeature.appSosListen);
        engine.retainFeature(BleRadioFeature.navigationMesh);
        engine.retainFeature(BleRadioFeature.mySosAdvert);
        unawaited(engine.setRadioMode(BleRadioMode.sosEmergencyActive));
        async.flushMicrotasks();
        expect(engine.radioMode, BleRadioMode.sosEmergencyActive);

        unawaited(engine.releaseFeature(BleRadioFeature.navigationMesh));
        async.flushMicrotasks();
        expect(engine.radioMode, BleRadioMode.sosEmergencyActive);

        unawaited(engine.dispose());
        unawaited(events.close());
        async.flushMicrotasks();
      });
    },
  );
}
