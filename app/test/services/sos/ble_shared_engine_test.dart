import 'dart:async';

import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/sos/sos_ble_broadcaster.dart';

/// A fake native BLE plugin that keeps the real state (running / advertising).
class _Native {
  bool adapterOn = true;
  bool granted = true;
  bool running = false;
  bool advertising = false;

  /// An older native side that does not report `advertising` at all.
  bool reportsAdvertising = true;

  /// Last advertiser failure code, as native `getState` reports it.
  int? advertiseError;

  /// When false the native advertiser never comes up although it "runs".
  bool advertiserWorks = true;
  final List<String> calls = <String>[];

  /// Holds `requestPermissions` (a permission prompt on screen) until completed.
  Completer<void>? permissionPrompt;

  int count(String m) => calls.where((c) => c == m).length;

  Future<Object?> handle(MethodCall call) async {
    calls.add(call.method);
    switch (call.method) {
      case 'getState':
        return <Object?, Object?>{
          'supported': true,
          'adapterOn': adapterOn,
          'permissionsGranted': granted,
          'running': running,
          if (reportsAdvertising) 'advertising': advertising,
          if (advertiseError != null) 'advertiseError': advertiseError,
        };
      case 'checkPermissions':
        return granted;
      case 'requestPermissions':
        if (permissionPrompt != null) {
          await permissionPrompt!.future;
          granted = true;
        }
        return granted;
      case 'startDualRole':
        if (!granted) return false;
        running = true;
        advertising = adapterOn && advertiserWorks;
        return true;
      case 'updateLocalPayloads':
        return true;
      case 'stopDualRole':
        running = false;
        advertising = false;
        return true;
    }
    return null;
  }
}

const _alert = BleSosAlertPacketSeed();

class BleSosAlertPacketSeed {
  const BleSosAlertPacketSeed();
  BleSosAlertPacket build() => BleSosAlertPacket(
    clientSosId: '0123456789abcdef',
    sosClaimHash: 'fedcba9876543210',
    reason: SosReason.lost,
    isStationary: false,
    lat: 45.5,
    lon: 25.2,
    eleM: 1000,
    createdEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    shortMsg: 'x',
  );
}

BleSosResolvedPacket _resolved() => BleSosResolvedPacket.fromHexSecret(
  clientSosId: '0123456789abcdef',
  resolvedEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
  sosClaimSecretHex: '00112233445566778899aabbccddeeff',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/ble_shared');

  late _Native native;
  late BleMeshEngine engine;

  setUp(() {
    native = _Native();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, native.handle);
    engine = BleMeshEngine(
      methodChannel: channel,
      isSupportedPlatform: true,
      eventStreamOverride: const Stream<Object?>.empty(),
      advertConfirmWait: const Duration(milliseconds: 120),
      advertConfirmPoll: const Duration(milliseconds: 20),
    );
  });

  tearDown(() async {
    await engine.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('one engine, reference-counted radio', () {
    test(
      'the cancel timer of the map never kills navigation\'s radio',
      () async {
        final broadcaster = SosBleBroadcaster(
          engineFactory: () => engine,
          cancelAdvertDuration: const Duration(milliseconds: 60),
        );
        addTearDown(broadcaster.dispose);

        // SOS sent and cancelled from the map: the cancel is broadcast.
        expect(await broadcaster.publish(_alert.build()), isTrue);
        await broadcaster.publishResolved(_resolved());
        expect(native.running, isTrue, reason: 'cancel packet is on the air');

        // The person opens navigation: it retains the radio for its mesh.
        engine.retainFeature(BleRadioFeature.navigationMesh);
        await engine.setRadioMode(BleRadioMode.passiveTrailGuard);

        // The broadcaster's cancel timer fires.
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(native.count('stopDualRole'), 0);
        expect(native.running, isTrue);
        expect(engine.isFeatureHeld(BleRadioFeature.cancelAdvert), isFalse);
        expect(engine.isFeatureHeld(BleRadioFeature.navigationMesh), isTrue);

        // Only when navigation lets go too is the radio switched off.
        await engine.releaseFeature(BleRadioFeature.navigationMesh);
        expect(native.running, isFalse);
      },
    );

    test('navigation closing does not stop an active SOS advert', () async {
      final broadcaster = SosBleBroadcaster(engineFactory: () => engine);
      addTearDown(broadcaster.dispose);
      engine.retainFeature(BleRadioFeature.navigationMesh);
      await engine.setRadioMode(BleRadioMode.passiveTrailGuard);
      expect(await broadcaster.publish(_alert.build()), isTrue);
      await engine.releaseFeature(BleRadioFeature.navigationMesh);
      expect(native.running, isTrue);
      expect(engine.hasLocalSosAlertFrame, isTrue);
      await broadcaster.stopAlert('0123456789abcdef');
      expect(native.running, isFalse);
    });

    test(
      'item 3: an early cancel leaves no hold behind once its window ends',
      () async {
        final broadcaster = SosBleBroadcaster(
          engineFactory: () => engine,
          cancelAdvertDuration: const Duration(milliseconds: 60),
        );
        addTearDown(broadcaster.dispose);
        // The cancel ran before the alert's radio start even began.
        await broadcaster.publishResolved(_resolved());
        expect(await broadcaster.publish(_alert.build()), isFalse);
        expect(
          engine.isFeatureHeld(BleRadioFeature.mySosAdvert),
          isFalse,
          reason: 'the engine refused the cancelled id: nothing to hold',
        );
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(engine.isFeatureHeld(BleRadioFeature.cancelAdvert), isFalse);
        expect(engine.isFeatureHeld(BleRadioFeature.mySosAdvert), isFalse);
        expect(native.running, isFalse, reason: 'radio is off again');
      },
    );

    test(
      'item 3: a publish that wakes up after the cancel releases its hold',
      () async {
        final broadcaster = SosBleBroadcaster(
          engineFactory: () => engine,
          cancelAdvertDuration: const Duration(milliseconds: 60),
        );
        addTearDown(broadcaster.dispose);
        native
          ..granted = false
          ..permissionPrompt = Completer<void>();
        final publishing = broadcaster.publish(_alert.build());
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await broadcaster.publishResolved(_resolved());
        native.permissionPrompt!.complete();
        expect(await publishing, isFalse);
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(engine.isFeatureHeld(BleRadioFeature.mySosAdvert), isFalse);
        expect(engine.isFeatureHeld(BleRadioFeature.cancelAdvert), isFalse);
        expect(native.running, isFalse);
      },
    );

    test('item 4: a dead id still waiting on the permission prompt can not '
        'replace the fresh id on the air', () async {
      final broadcaster = SosBleBroadcaster(engineFactory: () => engine);
      addTearDown(broadcaster.dispose);
      native
        ..granted = false
        ..permissionPrompt = Completer<void>();
      final dead = broadcaster.publish(_alert.build());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final fresh = BleSosAlertPacket(
        clientSosId: 'aaaaaaaaaaaaaaaa',
        sosClaimHash: 'bbbbbbbbbbbbbbbb',
        reason: SosReason.lost,
        isStationary: false,
        lat: 45.5,
        lon: 25.2,
        eleM: 1000,
        createdEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        shortMsg: 'x',
      );
      final freshFuture = broadcaster.publish(fresh);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      native.permissionPrompt!.complete();
      expect(await dead, isFalse);
      expect(await freshFuture, isTrue);
      expect(engine.hasLocalSosAlertFrame, isTrue);
      expect(await broadcaster.publish(fresh), isTrue);
      await broadcaster.stopAlert('0123456789abcdef');
      expect(
        engine.hasLocalSosAlertFrame,
        isTrue,
        reason: 'the fresh alert survives the dead one',
      );
    });

    test('holds are counted per feature', () async {
      engine.retainFeature(BleRadioFeature.navigationMesh);
      engine.retainFeature(BleRadioFeature.navigationMesh);
      await engine.setRadioMode(BleRadioMode.passiveTrailGuard);
      await engine.releaseFeature(BleRadioFeature.navigationMesh);
      expect(native.running, isTrue);
      await engine.releaseFeature(BleRadioFeature.navigationMesh);
      expect(native.running, isFalse);
    });
  });

  group('item 1 - advertising is never assumed', () {
    test('a native side that does not report advertising -> false', () async {
      native.reportsAdvertising = false;
      expect(await engine.publishLocalSosAlert(_alert.build()), isFalse);
    });

    test('getState exposes the last advertiser failure code', () async {
      native.advertiserWorks = false;
      native.advertiseError = 3;
      await engine.publishLocalSosAlert(_alert.build());
      final st = await engine.getState();
      expect(st.advertising, isFalse);
      expect(st.advertiseError, 3);
      expect(
        BleNativeState.fromMap(<Object?, Object?>{}).advertiseError,
        isNull,
      );
    });
  });

  group('item 2 - the engine reports when the air goes silent', () {
    test('adapter off / advert failure -> false, adapter on -> true', () async {
      final seen = <bool>[];
      final sub = engine.sosAirStateStream.listen(seen.add);
      addTearDown(sub.cancel);
      engine.handleRawNativeEventForTest(<Object?, Object?>{
        'type': 'adapterState',
        'adapterOn': false,
      });
      engine.handleRawNativeEventForTest(<Object?, Object?>{
        'type': 'advertiseState',
        'advertising': false,
        'errorCode': 3,
      });
      engine.handleRawNativeEventForTest(<Object?, Object?>{
        'type': 'adapterState',
        'adapterOn': true,
      });
      // A successful advertiser start is not news (it must not trigger a
      // republish of an old position).
      engine.handleRawNativeEventForTest(<Object?, Object?>{
        'type': 'advertiseState',
        'advertising': true,
      });
      await Future<void>.delayed(Duration.zero);
      expect(seen, [false, false, true]);
    });
  });

  group('item 4 - a cancelled alert is never re-published', () {
    test(
      'publishLocalSosAlert after publishLocalSosResolved is a no-op',
      () async {
        expect(await engine.publishLocalSosAlert(_alert.build()), isTrue);
        await engine.publishLocalSosResolved(_resolved());
        expect(engine.hasLocalSosAlertFrame, isFalse);
        final callsBefore = native.calls.length;
        // The late position republish of the same id.
        expect(await engine.publishLocalSosAlert(_alert.build()), isFalse);
        expect(engine.hasLocalSosAlertFrame, isFalse);
        expect(
          native.calls.length,
          callsBefore,
          reason:
              'nothing may reach the native side (it would swap the cancel '
              'frame for the alert again)',
        );
      },
    );
  });

  group('publishLocalSosAlert reports the truth', () {
    test('adapter off -> false', () async {
      native.adapterOn = false;
      expect(await engine.publishLocalSosAlert(_alert.build()), isFalse);
    });

    test(
      'radio switched off underneath the engine -> restarted, true',
      () async {
        expect(await engine.publishLocalSosAlert(_alert.build()), isTrue);
        native.running = false; // something stopped the native side
        native.advertising = false;
        expect(await engine.publishLocalSosAlert(_alert.build()), isTrue);
        expect(native.running, isTrue);
        expect(native.count('startDualRole'), 2);
      },
    );

    test('native running but the advertiser never comes up -> false', () async {
      native.advertiserWorks = false;
      expect(await engine.publishLocalSosAlert(_alert.build()), isFalse);
    });

    test('an advertiser that comes up a moment later -> true', () async {
      native.advertiserWorks = false;
      unawaited(
        Future<void>.delayed(
          const Duration(milliseconds: 50),
          () => native.advertising = true,
        ),
      );
      expect(await engine.publishLocalSosAlert(_alert.build()), isTrue);
    });

    test('the broadcaster says false while the radio is off', () async {
      native.adapterOn = false;
      final b = SosBleBroadcaster(engineFactory: () => engine);
      addTearDown(b.dispose);
      expect(await b.publish(_alert.build()), isFalse);
    });
  });
}
