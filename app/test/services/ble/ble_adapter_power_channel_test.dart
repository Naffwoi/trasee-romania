import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart'
    show MethodCall, MissingPluginException, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final recordedCalls = <MethodCall>[];
  Future<Object?> Function(MethodCall call)? handler;

  setUp(() {
    recordedCalls.clear();
    handler = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bleProximityMethodChannel, (
          MethodCall call,
        ) async {
          recordedCalls.add(call);
          final current = handler;
          if (current == null) return null;
          return current(call);
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bleProximityMethodChannel, null);
  });

  group('BleMeshEngine.getAdapterPower', () {
    test('maps native string states to AdapterPower values', () async {
      final engine = BleMeshEngine(isSupportedPlatform: true);
      addTearDown(engine.dispose);

      handler = (call) async {
        expect(call.method, 'getAdapterPower');
        return 'on';
      };
      expect(await engine.getAdapterPower(), AdapterPower.on);

      handler = (_) async => 'off';
      expect(await engine.getAdapterPower(), AdapterPower.off);

      handler = (_) async => 'unsupported';
      expect(await engine.getAdapterPower(), AdapterPower.unsupported);

      handler = (_) async => 'unknown';
      expect(await engine.getAdapterPower(), AdapterPower.unknown);
    });

    test(
      'returns AdapterPower.unknown on null, unrecognized value, or exceptions',
      () async {
        final engine = BleMeshEngine(isSupportedPlatform: true);
        addTearDown(engine.dispose);

        handler = (_) async => null;
        expect(await engine.getAdapterPower(), AdapterPower.unknown);

        handler = (_) async => 'unexpected_state';
        expect(await engine.getAdapterPower(), AdapterPower.unknown);

        handler = (_) async => throw PlatformException(code: 'BLE_ERR');
        expect(await engine.getAdapterPower(), AdapterPower.unknown);

        handler = (_) async => throw MissingPluginException('missing');
        expect(await engine.getAdapterPower(), AdapterPower.unknown);
      },
    );

    test(
      'returns AdapterPower.unsupported when platform is unsupported or engine disposed',
      () async {
        final unsupportedEngine = BleMeshEngine(isSupportedPlatform: false);
        addTearDown(unsupportedEngine.dispose);
        expect(
          await unsupportedEngine.getAdapterPower(),
          AdapterPower.unsupported,
        );
        expect(recordedCalls, isEmpty);

        final disposedEngine = BleMeshEngine(isSupportedPlatform: true);
        await disposedEngine.dispose();
        expect(await disposedEngine.getAdapterPower(), AdapterPower.unsupported);
      },
    );

    test('times out after 3 seconds and returns AdapterPower.unknown', () {
      fakeAsync((async) {
        final completer = Completer<String>();
        handler = (_) => completer.future;

        final engine = BleMeshEngine(isSupportedPlatform: true);
        AdapterPower? result;
        unawaited(
          engine.getAdapterPower().then((value) {
            result = value;
          }),
        );

        async.elapse(const Duration(seconds: 2));
        expect(result, isNull);

        async.elapse(const Duration(seconds: 2));
        expect(result, AdapterPower.unknown);

        unawaited(engine.dispose());
        async.flushMicrotasks();
      });
    });
  });

  group('BleMeshEngine.requestEnableAdapter', () {
    test('returns true only when native handler returns true', () async {
      final engine = BleMeshEngine(isSupportedPlatform: true);
      addTearDown(engine.dispose);

      handler = (call) async {
        expect(call.method, 'requestEnableAdapter');
        return true;
      };
      expect(await engine.requestEnableAdapter(), isTrue);

      handler = (_) async => false;
      expect(await engine.requestEnableAdapter(), isFalse);

      handler = (_) async => null;
      expect(await engine.requestEnableAdapter(), isFalse);

      handler = (_) async => throw PlatformException(code: 'DENIED');
      expect(await engine.requestEnableAdapter(), isFalse);

      handler = (_) async => throw MissingPluginException('missing');
      expect(await engine.requestEnableAdapter(), isFalse);
    });

    test(
      'returns false when platform is unsupported or engine disposed',
      () async {
        final unsupportedEngine = BleMeshEngine(isSupportedPlatform: false);
        addTearDown(unsupportedEngine.dispose);
        expect(await unsupportedEngine.requestEnableAdapter(), isFalse);
        expect(recordedCalls, isEmpty);

        final disposedEngine = BleMeshEngine(isSupportedPlatform: true);
        await disposedEngine.dispose();
        expect(await disposedEngine.requestEnableAdapter(), isFalse);
      },
    );

    test('waits up to 60 seconds before timing out to false', () {
      fakeAsync((async) {
        final completer = Completer<bool>();
        handler = (_) => completer.future;

        final engine = BleMeshEngine(isSupportedPlatform: true);
        bool? result;
        unawaited(
          engine.requestEnableAdapter().then((value) {
            result = value;
          }),
        );

        async.elapse(const Duration(seconds: 59));
        expect(result, isNull);

        async.elapse(const Duration(seconds: 2));
        expect(result, isFalse);

        unawaited(engine.dispose());
        async.flushMicrotasks();
      });
    });
  });
}
