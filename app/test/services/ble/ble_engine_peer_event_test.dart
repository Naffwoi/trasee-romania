import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart' show SosReason;
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test/ble_peer_events');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async => true);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('BleMeshEngine nearbyPeerCount', () {
    test(
      'via eventStreamOverride: 3 peerSeen events from 2 distinct ids -> 2, expires to 0 after 2 min',
      () {
        fakeAsync((async) {
          var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
          final events = StreamController<Object?>.broadcast(sync: true);
          final engine = BleMeshEngine(
            methodChannel: channel,
            eventStreamOverride: events.stream,
            isSupportedPlatform: true,
            clock: () => now,
          );

          final observedCounts = <int>[];
          engine.nearbyPeerCount.addListener(() {
            observedCounts.add(engine.nearbyPeerCount.value);
          });

          engine.retainFeature(BleRadioFeature.sosScreenScan);
          async.flushMicrotasks();
          expect(engine.nearbyPeerCount.value, 0);

          events.add(<String, Object?>{
            'type': 'peerSeen',
            'peerId': 'peer-alpha',
            'rssi': -68,
          });
          events.add(<String, Object?>{
            'type': 'peerSeen',
            'peerId': 'peer-beta',
            'rssi': -74,
          });
          events.add(<String, Object?>{
            'type': 'peerSeen',
            'peerId': 'peer-alpha',
            'rssi': -65,
          });
          async.flushMicrotasks();

          expect(engine.nearbyPeerCount.value, 2);
          expect(observedCounts, <int>[1, 2]);

          // Advance 2 minutes in 15s ticks so the periodic cleanup runs.
          for (var i = 0; i < 8; i++) {
            now = now.add(const Duration(seconds: 15));
            async.elapse(const Duration(seconds: 15));
          }

          expect(engine.nearbyPeerCount.value, 0);
          expect(observedCounts, <int>[1, 2, 0]);
          expect(async.periodicTimerCount, 0);

          unawaited(engine.dispose());
          unawaited(events.close());
          async.flushMicrotasks();
        });
      },
    );

    test(
      'feeds nearbyPeerCount from incoming frame and syncBuffer peerIds as well',
      () {
        fakeAsync((async) {
          var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
          final events = StreamController<Object?>.broadcast(sync: true);
          final engine = BleMeshEngine(
            methodChannel: channel,
            eventStreamOverride: events.stream,
            isSupportedPlatform: true,
            clock: () => now,
            nowEpochSec: () => now.millisecondsSinceEpoch ~/ 1000,
          );

          engine.retainFeature(BleRadioFeature.sosScreenScan);
          async.flushMicrotasks();

          final creds1 = SosOriginCredentials.mint(
            '1111111111111111111111111111111111111111111111111111111111111111',
            random: math.Random(1),
          );
          final creds2 = SosOriginCredentials.mint(
            '2222222222222222222222222222222222222222222222222222222222222222',
            random: math.Random(2),
          );

          final frameBytes = BleSosAlertPacket(
            clientSosId: creds1.clientSosId,
            sosClaimHash: creds1.sosClaimHash,
            reason: SosReason.lost,
            lat: 45.4,
            lon: 25.4,
            createdEpochSec: now.millisecondsSinceEpoch ~/ 1000,
            ttlRemaining: 0,
          ).encode();

          final syncBufBytes = packSyncBuffer(<Uint8List>[
            BleSosAlertPacket(
              clientSosId: creds2.clientSosId,
              sosClaimHash: creds2.sosClaimHash,
              reason: SosReason.injury,
              lat: 45.5,
              lon: 25.5,
              createdEpochSec: now.millisecondsSinceEpoch ~/ 1000,
              ttlRemaining: 0,
            ).encode(),
          ]);

          events.add(<String, Object?>{
            'type': 'frame',
            'bytes': frameBytes,
            'rssi': -70,
            'peerId': 'peer-frame-1',
          });
          events.add(<String, Object?>{
            'type': 'syncBuffer',
            'bytes': syncBufBytes,
            'rssi': -72,
            'peerId': 'peer-sync-2',
          });
          // Same peerId via peerSeen does not inflate count.
          events.add(<String, Object?>{
            'type': 'peerSeen',
            'peerId': 'peer-frame-1',
            'rssi': -69,
          });
          async.flushMicrotasks();

          expect(engine.nearbyPeerCount.value, 2);

          for (var i = 0; i < 8; i++) {
            now = now.add(const Duration(seconds: 15));
            async.elapse(const Duration(seconds: 15));
          }
          expect(engine.nearbyPeerCount.value, 0);

          unawaited(engine.dispose());
          unawaited(events.close());
          async.flushMicrotasks();
        });
      },
    );
  });
}
