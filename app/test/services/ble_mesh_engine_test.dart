import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart'
    show MethodCall, MethodChannel, PlatformException, StandardMethodCodec;
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart' show SosReason;
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const eventsControlChannel = MethodChannel(
    'ro.hiiko.app/ble_proximity/events',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final recordedCalls = <MethodCall>[];

  void mockBleChannels(
    Future<Object?> Function(MethodCall call) methodHandler,
  ) {
    messenger.setMockMethodCallHandler(bleProximityMethodChannel, (call) {
      recordedCalls.add(call);
      return methodHandler(call);
    });
    messenger.setMockMethodCallHandler(eventsControlChannel, (call) async {
      return null;
    });
  }

  Future<void> emitNativeEvent(Map<String, Object?> event) {
    final byteData = const StandardMethodCodec().encodeSuccessEnvelope(event);
    final completer = Completer<void>();
    messenger.handlePlatformMessage(
      bleProximityEventChannel.name,
      byteData,
      (_) => completer.complete(),
    );
    return completer.future;
  }

  setUp(() {
    recordedCalls.clear();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(bleProximityMethodChannel, null);
    messenger.setMockMethodCallHandler(eventsControlChannel, null);
  });

  group('Platform guard & permissions', () {
    test('isSupportedPlatform: false is a complete no-op with 0 channel calls', () async {
      mockBleChannels((_) async => true);
      final engine = BleMeshEngine(isSupportedPlatform: false);
      addTearDown(engine.dispose);

      final state = await engine.getState();
      expect(state.supported, isFalse);
      expect(await engine.checkPermissions(), isFalse);
      expect(await engine.requestPermissions(), isFalse);
      expect(await engine.setRadioMode(BleRadioMode.passiveTrailGuard), isFalse);
      expect(recordedCalls, isEmpty);
    });

    test('getState, checkPermissions, requestPermissions, and PlatformException safety', () async {
      mockBleChannels((call) async {
        switch (call.method) {
          case 'getState':
            return <String, Object?>{
              'supported': true,
              'adapterOn': true,
              'permissionsGranted': true,
              'running': false,
            };
          case 'checkPermissions':
            return true;
          case 'requestPermissions':
            return true;
          default:
            return true;
        }
      });

      final engine = BleMeshEngine(isSupportedPlatform: true);
      addTearDown(engine.dispose);

      final st = await engine.getState();
      expect(st.supported, isTrue);
      expect(st.adapterOn, isTrue);
      expect(st.permissionsGranted, isTrue);
      expect(engine.adapterOnListenable.value, isTrue);
      expect(await engine.checkPermissions(), isTrue);
      expect(await engine.requestPermissions(), isTrue);

      // PlatformException is caught gracefully without crashing.
      mockBleChannels((_) async => throw PlatformException(code: 'ble_err'));
      final fallbackState = await engine.getState();
      expect(fallbackState.supported, isFalse);
      expect(await engine.checkPermissions(), isFalse);
    });
  });

  group('Adaptive radio modes & 3-min burst -> sustained survival curve', () {
    test('transitions across passive_guard, group_normal, sos_emergency burst -> sustained, and idleOff', () async {
      mockBleChannels((_) async => true);

      final engine = BleMeshEngine(
        isSupportedPlatform: true,
        sosBurstDuration: const Duration(milliseconds: 50),
        sosProximityReburstDuration: const Duration(milliseconds: 60),
        random: math.Random(1),
      );
      addTearDown(engine.dispose);

      // 1. Passive guard starts dual role with empty [0] buffer.
      expect(await engine.setRadioMode(BleRadioMode.passiveTrailGuard), isTrue);
      expect(recordedCalls.last.method, 'startDualRole');
      final startArgs = Map<String, Object?>.from(
        recordedCalls.last.arguments as Map,
      );
      expect(startArgs['mode'], 'passive_guard');
      expect((startArgs['syncDigest'] as Uint8List).length, 8);
      expect(startArgs['syncBuffer'], Uint8List.fromList(const <int>[0]));

      // 2. Group mode updates to group_normal.
      expect(await engine.setRadioMode(BleRadioMode.groupMeshNormal), isTrue);
      expect(recordedCalls.last.method, 'updateLocalPayloads');
      expect(
        (recordedCalls.last.arguments as Map)['mode'],
        'group_normal',
      );

      // 3. Emergency mode enters burstLowLatency ('sos_emergency').
      expect(
        await engine.setRadioMode(BleRadioMode.sosEmergencyActive),
        isTrue,
      );
      expect(engine.sosPowerPhase, BleSosPowerPhase.burstLowLatency);
      expect(
        (recordedCalls.last.arguments as Map)['mode'],
        'sos_emergency',
      );

      // 4. After burst timer elapses, steps down to sustainedSurvival ('sos_sustained').
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);
      expect(recordedCalls.last.method, 'updateLocalPayloads');
      expect(
        (recordedCalls.last.arguments as Map)['mode'],
        'sos_sustained',
      );

      // 5. Peer frame detection boosts back to burstLowLatency ('sos_emergency')!
      final peerCreds = SosOriginCredentials.mint(
        '4444444444444444444444444444444444444444444444444444444444444444',
        random: math.Random(9),
      );
      final ackFromPeer = BleSosAckPacket(
        clientSosId: peerCreds.clientSosId,
        responderIdHex: '123456abcdef',
        comingToHelp: true,
        ackEpochSec: 1795000000,
        ttlRemaining: 0, // ttl=0 so no relay timer interferes
      ).encode();

      await emitNativeEvent(<String, Object?>{
        'type': 'frame',
        'bytes': ackFromPeer,
        'rssi': -72,
        'peerId': 'ios-peer-uuid',
      });
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(engine.sosPowerPhase, BleSosPowerPhase.burstLowLatency);
      expect(
        (recordedCalls.last.arguments as Map)['mode'],
        'sos_emergency',
      );

      // 6. Returning to idleOff calls stopDualRole and cancels timers cleanly.
      await engine.setRadioMode(BleRadioMode.idleOff);
      expect(engine.radioMode, BleRadioMode.idleOff);
      expect(engine.sosPowerPhase, BleSosPowerPhase.inactive);
      expect(recordedCalls.last.method, 'stopDualRole');
    });

    test(
      'peerSeen during sustained phase re-enters sos_emergency burst for 60s, throttled against crowds',
      () {
        fakeAsync((async) {
          mockBleChannels((_) async => true);

          var now = DateTime.utc(2026, 11, 20, 12, 0, 0);
          final events = StreamController<Object?>.broadcast(sync: true);
          final engine = BleMeshEngine(
            isSupportedPlatform: true,
            eventStreamOverride: events.stream,
            clock: () => now,
            random: math.Random(2),
          );

          unawaited(engine.setRadioMode(BleRadioMode.sosEmergencyActive));
          async.flushMicrotasks();
          expect(engine.sosPowerPhase, BleSosPowerPhase.burstLowLatency);
          expect(
            (recordedCalls.last.arguments as Map)['mode'],
            'sos_emergency',
          );

          // Initial 3-minute burst ends -> enters sos_sustained.
          now = now.add(const Duration(minutes: 3));
          async.elapse(const Duration(minutes: 3));
          expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);
          expect(
            (recordedCalls.last.arguments as Map)['mode'],
            'sos_sustained',
          );

          // peerSeen during sustained phase re-enters burst (sos_emergency) for 60s.
          events.add(<String, Object?>{
            'type': 'peerSeen',
            'peerId': 'hiker-1',
            'rssi': -68,
          });
          async.flushMicrotasks();
          expect(engine.sosPowerPhase, BleSosPowerPhase.burstLowLatency);
          expect(
            (recordedCalls.last.arguments as Map)['mode'],
            'sos_emergency',
          );

          // Still in burst at 59s.
          now = now.add(const Duration(seconds: 59));
          async.elapse(const Duration(seconds: 59));
          expect(engine.sosPowerPhase, BleSosPowerPhase.burstLowLatency);

          // At 60s, steps back down to sustainedSurvival (sos_sustained).
          now = now.add(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
          expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);
          expect(
            (recordedCalls.last.arguments as Map)['mode'],
            'sos_sustained',
          );

          // Another peerSeen 10s later (crowd) is throttled (< 30s cooldown).
          now = now.add(const Duration(seconds: 10));
          async.elapse(const Duration(seconds: 10));
          events.add(<String, Object?>{
            'type': 'peerSeen',
            'peerId': 'hiker-2',
            'rssi': -71,
          });
          async.flushMicrotasks();
          expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);
          expect(
            (recordedCalls.last.arguments as Map)['mode'],
            'sos_sustained',
          );

          // Once the 30s throttle elapses, peerSeen can re-enter burst again.
          now = now.add(const Duration(seconds: 20));
          async.elapse(const Duration(seconds: 20));
          events.add(<String, Object?>{
            'type': 'peerSeen',
            'peerId': 'hiker-3',
            'rssi': -66,
          });
          async.flushMicrotasks();
          expect(engine.sosPowerPhase, BleSosPowerPhase.burstLowLatency);
          expect(
            (recordedCalls.last.arguments as Map)['mode'],
            'sos_emergency',
          );

          unawaited(engine.dispose());
          unawaited(events.close());
          async.flushMicrotasks();
        });
      },
    );

    group('every new SOS starts with the burst', () {
      void mockRunning() {
        mockBleChannels((call) async {
          if (call.method == 'getState') {
            return <String, Object?>{
              'supported': true,
              'adapterOn': true,
              'permissionsGranted': true,
              'running': true,
              'advertising': true,
            };
          }
          return true;
        });
      }

      BleSosAlertPacket alertFor(String hex, int seed) {
        final creds = SosOriginCredentials.mint(
          hex,
          random: math.Random(seed),
        );
        return BleSosAlertPacket(
          clientSosId: creds.clientSosId,
          sosClaimHash: creds.sosClaimHash,
          reason: SosReason.lost,
          lat: 45.4,
          lon: 25.4,
          createdEpochSec: 1795000000,
        );
      }

      BleSosResolvedPacket resolvedFor(String hex, int seed) {
        final creds = SosOriginCredentials.mint(
          hex,
          random: math.Random(seed),
        );
        return BleSosResolvedPacket.fromHexSecret(
          clientSosId: creds.clientSosId,
          resolvedEpochSec: 1795000060,
          sosClaimSecretHex: creds.sosClaimSecret,
        );
      }

      const hexA =
          'b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1';
      const hexB =
          'c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2';

      test(
        'new SOS with another clientSosId 10s after a cancel re-enters sos_emergency with the full burst',
        () {
          fakeAsync((async) {
            mockRunning();
            var now = DateTime.utc(2026, 11, 20, 12, 0, 0);
            final engine = BleMeshEngine(
              isSupportedPlatform: true,
              clock: () => now,
              sosBurstDuration: const Duration(seconds: 20),
              random: math.Random(21),
            );
            void tick(Duration d) {
              now = now.add(d);
              async.elapse(d);
            }

            unawaited(engine.publishLocalSosAlert(alertFor(hexA, 22)));
            async.flushMicrotasks();
            tick(const Duration(seconds: 21));
            expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);

            unawaited(engine.publishLocalSosResolved(resolvedFor(hexA, 22)));
            async.flushMicrotasks();
            tick(const Duration(seconds: 10));
            expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);

            recordedCalls.clear();
            unawaited(engine.publishLocalSosAlert(alertFor(hexB, 23)));
            async.flushMicrotasks();
            expect(engine.radioMode, BleRadioMode.sosEmergencyActive);
            expect(engine.sosPowerPhase, BleSosPowerPhase.burstLowLatency);
            expect(
              recordedCalls
                  .where((c) => c.arguments is Map)
                  .map((c) => (c.arguments as Map)['mode']),
              contains('sos_emergency'),
            );

            tick(const Duration(seconds: 19));
            expect(engine.sosPowerPhase, BleSosPowerPhase.burstLowLatency);
            tick(const Duration(seconds: 2));
            expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);

            unawaited(engine.dispose());
            async.flushMicrotasks();
          });
        },
      );

      test(
        'peerSeen re-burst of a new SOS is not blocked by the cooldown of the previous alert',
        () {
          fakeAsync((async) {
            mockRunning();
            var now = DateTime.utc(2026, 11, 20, 12, 0, 0);
            final events = StreamController<Object?>.broadcast(sync: true);
            final engine = BleMeshEngine(
              isSupportedPlatform: true,
              eventStreamOverride: events.stream,
              clock: () => now,
              sosBurstDuration: const Duration(seconds: 20),
              random: math.Random(24),
            );
            void tick(Duration d) {
              now = now.add(d);
              async.elapse(d);
            }

            void peer(String id) {
              events.add(<String, Object?>{
                'type': 'peerSeen',
                'peerId': id,
                'rssi': -70,
              });
              async.flushMicrotasks();
            }

            unawaited(engine.publishLocalSosAlert(alertFor(hexA, 25)));
            async.flushMicrotasks();
            tick(const Duration(seconds: 21));
            expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);
            // Peer re-burst of alert A: 60 s burst, cooldown until +90 s.
            peer('p1');
            expect(engine.sosPowerPhase, BleSosPowerPhase.burstLowLatency);
            tick(const Duration(seconds: 61));
            expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);

            unawaited(engine.publishLocalSosResolved(resolvedFor(hexA, 25)));
            async.flushMicrotasks();
            tick(const Duration(seconds: 3));
            unawaited(engine.publishLocalSosAlert(alertFor(hexB, 26)));
            async.flushMicrotasks();
            tick(const Duration(seconds: 21));
            expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);

            // Still inside the old cooldown (peer 1 at +21 s, now at +86 s).
            peer('p2');
            expect(engine.sosPowerPhase, BleSosPowerPhase.burstLowLatency);

            unawaited(engine.dispose());
            unawaited(events.close());
            async.flushMicrotasks();
          });
        },
      );

      test(
        'periodic re-publish of the same clientSosId does not restart the burst',
        () {
          fakeAsync((async) {
            mockRunning();
            var now = DateTime.utc(2026, 11, 20, 12, 0, 0);
            final engine = BleMeshEngine(
              isSupportedPlatform: true,
              clock: () => now,
              sosBurstDuration: const Duration(seconds: 20),
              random: math.Random(27),
            );
            final alert = alertFor(hexA, 28);
            unawaited(engine.publishLocalSosAlert(alert));
            async.flushMicrotasks();
            now = now.add(const Duration(seconds: 21));
            async.elapse(const Duration(seconds: 21));
            expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);

            unawaited(engine.publishLocalSosAlert(alert));
            async.flushMicrotasks();
            expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);

            unawaited(engine.dispose());
            async.flushMicrotasks();
          });
        },
      );

      test(
        'setRadioMode(idleOff) during a cancel broadcast stops the radio at once',
        () async {
          mockRunning();
          final engine = BleMeshEngine(
            isSupportedPlatform: true,
            sosBurstDuration: const Duration(milliseconds: 40),
            random: math.Random(29),
          );
          addTearDown(engine.dispose);
          expect(await engine.publishLocalSosAlert(alertFor(hexA, 30)), isTrue);
          await engine.publishLocalSosResolved(
            resolvedFor(hexA, 30),
            broadcastDuration: const Duration(seconds: 30),
          );

          expect(await engine.setRadioMode(BleRadioMode.idleOff), isTrue);
          expect(engine.radioMode, BleRadioMode.idleOff);
          expect(engine.sosPowerPhase, BleSosPowerPhase.inactive);
          expect(recordedCalls.last.method, 'stopDualRole');
        },
      );
    });

    test(
      'setRadioMode(passiveTrailGuard) during SOS resolved broadcast keeps sos_sustained until broadcast ends, then goes passive',
      () async {
        mockBleChannels((call) async {
          if (call.method == 'getState') {
            return <String, Object?>{
              'supported': true,
              'adapterOn': true,
              'permissionsGranted': true,
              'running': true,
              'advertising': true,
            };
          }
          return true;
        });

        final engine = BleMeshEngine(
          isSupportedPlatform: true,
          sosBurstDuration: const Duration(milliseconds: 40),
          random: math.Random(3),
        );
        addTearDown(engine.dispose);

        final creds = SosOriginCredentials.mint(
          '3333333333333333333333333333333333333333333333333333333333333333',
          random: math.Random(4),
        );
        final alert = BleSosAlertPacket(
          clientSosId: creds.clientSosId,
          sosClaimHash: creds.sosClaimHash,
          reason: SosReason.lost,
          lat: 45.4,
          lon: 25.4,
          createdEpochSec: 1795000000,
        );
        expect(await engine.publishLocalSosAlert(alert), isTrue);

        // Wait for sustained phase, then publish cancel/resolved frame.
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);

        final resolved = BleSosResolvedPacket.fromHexSecret(
          clientSosId: creds.clientSosId,
          resolvedEpochSec: 1795000060,
          sosClaimSecretHex: creds.sosClaimSecret,
        );
        await engine.publishLocalSosResolved(
          resolved,
          broadcastDuration: const Duration(milliseconds: 120),
        );
        expect((recordedCalls.last.arguments as Map)['mode'], 'sos_sustained');

        // Navigation asks to drop to passiveTrailGuard while cancel is still broadcasting.
        expect(
          await engine.setRadioMode(BleRadioMode.passiveTrailGuard),
          isTrue,
        );
        expect(engine.radioMode, BleRadioMode.sosEmergencyActive);
        expect(engine.sosPowerPhase, BleSosPowerPhase.sustainedSurvival);
        final payloadModesWhileBroadcasting = recordedCalls
            .where((c) => c.method == 'updateLocalPayloads')
            .map((c) => (c.arguments as Map)['mode'])
            .toList();
        expect(payloadModesWhileBroadcasting.last, 'sos_sustained');
        expect(payloadModesWhileBroadcasting, isNot(contains('passive_guard')));

        // Once the resolved broadcast timer finishes, the deferred passive mode applies.
        await Future<void>.delayed(const Duration(milliseconds: 160));
        expect(engine.radioMode, BleRadioMode.passiveTrailGuard);
        expect(engine.sosPowerPhase, BleSosPowerPhase.inactive);
        expect(recordedCalls.last.method, 'updateLocalPayloads');
        expect((recordedCalls.last.arguments as Map)['mode'], 'passive_guard');
      },
    );

    test(
      'publishLocalSosAlert returns true when native advertiseState {advertising: true} arrives 3s after start',
      () async {
        mockBleChannels((call) async {
          if (call.method == 'getState') {
            return <String, Object?>{
              'supported': true,
              'adapterOn': true,
              'permissionsGranted': true,
              'running': true,
              'advertising': false,
            };
          }
          return true;
        });

        final engine = BleMeshEngine(
          isSupportedPlatform: true,
          random: math.Random(5),
        );
        addTearDown(engine.dispose);

        final creds = SosOriginCredentials.mint(
          '6666666666666666666666666666666666666666666666666666666666666666',
          random: math.Random(6),
        );
        final alert = BleSosAlertPacket(
          clientSosId: creds.clientSosId,
          sosClaimHash: creds.sosClaimHash,
          reason: SosReason.injury,
          lat: 45.45,
          lon: 25.45,
          createdEpochSec: 1795000000,
        );

        final emitTimer = Timer(const Duration(seconds: 3), () {
          unawaited(
            emitNativeEvent(<String, Object?>{
              'type': 'advertiseState',
              'advertising': true,
            }),
          );
        });
        addTearDown(emitTimer.cancel);

        expect(await engine.publishLocalSosAlert(alert), isTrue);
      },
    );

    test(
      'publishLocalSosAlert returns false promptly on advertiseState {advertising: false} or error event',
      () async {
        mockBleChannels((call) async {
          if (call.method == 'getState') {
            return <String, Object?>{
              'supported': true,
              'adapterOn': true,
              'permissionsGranted': true,
              'running': true,
              'advertising': false,
            };
          }
          return true;
        });

        final engine = BleMeshEngine(
          isSupportedPlatform: true,
          random: math.Random(8),
        );
        addTearDown(engine.dispose);

        final creds1 = SosOriginCredentials.mint(
          '9999999999999999999999999999999999999999999999999999999999999999',
          random: math.Random(10),
        );
        final alert1 = BleSosAlertPacket(
          clientSosId: creds1.clientSosId,
          sosClaimHash: creds1.sosClaimHash,
          reason: SosReason.lost,
          lat: 45.45,
          lon: 25.45,
          createdEpochSec: 1795000000,
        );

        final sw1 = Stopwatch()..start();
        final t1 = Timer(const Duration(milliseconds: 50), () {
          unawaited(
            emitNativeEvent(<String, Object?>{
              'type': 'advertiseState',
              'advertising': false,
              'errorCode': 3,
            }),
          );
        });
        addTearDown(t1.cancel);

        expect(await engine.publishLocalSosAlert(alert1), isFalse);
        expect(sw1.elapsed, lessThan(const Duration(seconds: 1)));

        final creds2 = SosOriginCredentials.mint(
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
          random: math.Random(11),
        );
        final alert2 = BleSosAlertPacket(
          clientSosId: creds2.clientSosId,
          sosClaimHash: creds2.sosClaimHash,
          reason: SosReason.lost,
          lat: 45.46,
          lon: 25.46,
          createdEpochSec: 1795000000,
        );

        final sw2 = Stopwatch()..start();
        final t2 = Timer(const Duration(milliseconds: 50), () {
          unawaited(
            emitNativeEvent(<String, Object?>{
              'type': 'error',
              'message': 'advertiser error',
            }),
          );
        });
        addTearDown(t2.cancel);

        expect(await engine.publishLocalSosAlert(alert2), isFalse);
        expect(sw2.elapsed, lessThan(const Duration(seconds: 1)));
      },
    );
  });

  group('Packet reception, deduplication, and jittered multi-hop relaying', () {
    test('decodes syncBuffer (Group + SOS), filters self-echo, and schedules jittered relays', () async {
      mockBleChannels((_) async => true);

      const nowSec = 1795100000;
      final engine = BleMeshEngine(
        isSupportedPlatform: true,
        random: math.Random(7),
        nowEpochSec: () => nowSec,
      );
      addTearDown(engine.dispose);

      final receivedGroups = <BleGroupPosPacket>[];
      final receivedSos = <BleSosAlertPacket>[];
      final subGrp = engine.onGroupPosReceived.listen(receivedGroups.add);
      final subSos = engine.onSosAlertReceived.listen(receivedSos.add);
      addTearDown(subGrp.cancel);
      addTearDown(subSos.cancel);

      engine.configureGroupSession(
        groupCode: 'BUCEG7',
        selfMemberIdHex: '111111111111',
      );
      await engine.setRadioMode(BleRadioMode.groupMeshNormal);
      recordedCalls.clear();

      final cipher = GroupBleCipher.fromGroupCode('BUCEG7');
      final selfEchoFrame = BleGroupPosPacket(
        memberIdHex: '111111111111',
        lat: 45.40,
        lon: 25.45,
        displayName: 'Eu',
        timestampSec: nowSec,
        nonceSalt: 10,
      ).encode(cipher);

      final peerGroupFrame = BleGroupPosPacket(
        memberIdHex: '222222222222',
        lat: 45.41,
        lon: 25.46,
        eleM: 2120,
        displayName: 'Elena',
        timestampSec: nowSec,
        nonceSalt: 20,
        ttlRemaining: 3,
      ).encode(cipher);

      final sosCreds = SosOriginCredentials.mint(
        '5555555555555555555555555555555555555555555555555555555555555555',
        random: math.Random(12),
      );
      final sosAlertFrame = BleSosAlertPacket(
        clientSosId: sosCreds.clientSosId,
        sosClaimHash: sosCreds.sosClaimHash,
        reason: SosReason.injury,
        lat: 45.42,
        lon: 25.47,
        eleM: 2210,
        createdEpochSec: nowSec,
        shortMsg: 'Mihai: Picior luxat',
        ttlRemaining: 5,
      ).encode();

      final syncBuf = packSyncBuffer(<Uint8List>[
        selfEchoFrame,
        peerGroupFrame,
        sosAlertFrame,
      ]);

      await emitNativeEvent(<String, Object?>{
        'type': 'syncBuffer',
        'bytes': syncBuf,
        'rssi': -64,
        'peerId': 'AA:BB:CC:DD:EE:FF',
      });
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Self-echo ignored; peer group & SOS alert delivered once with RSSI/peerId.
      expect(receivedGroups, hasLength(1));
      expect(receivedGroups.single.memberIdHex, '222222222222');
      expect(receivedGroups.single.displayName, 'Elena');
      expect(receivedGroups.single.rssi, -64);
      expect(receivedGroups.single.peerId, 'AA:BB:CC:DD:EE:FF');

      expect(receivedSos, hasLength(1));
      expect(receivedSos.single.clientSosId, sosCreds.clientSosId);
      expect(receivedSos.single.hopCount, 0);
      expect(receivedSos.single.ttlRemaining, 5);

      // Re-emitting exact same syncBuffer immediately -> deduplicated (0 duplicates).
      await emitNativeEvent(<String, Object?>{
        'type': 'syncBuffer',
        'bytes': syncBuf,
        'rssi': -66,
        'peerId': 'AA:BB:CC:DD:EE:FF',
      });
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(receivedGroups, hasLength(1));
      expect(receivedSos, hasLength(1));

      // Wait for both SOS jitter (80..350ms) and Group jitter (250..800ms) to complete.
      await Future<void>.delayed(const Duration(milliseconds: 850));

      final relayCalls = recordedCalls
          .where((c) => c.method == 'updateLocalPayloads')
          .toList();
      expect(relayCalls.length, greaterThanOrEqualTo(2));

      final pushedFrames = relayCalls
          .map((c) => (c.arguments as Map)['pushFrame'])
          .whereType<Uint8List>()
          .toList();
      expect(pushedFrames, hasLength(2));

      // Verify SOS relay decremented TTL from (hop=0, ttl=5) -> (hop=1, ttl=4).
      final relayedSos = pushedFrames.firstWhere(
        (f) => f[1] == BlePacketType.sosAlert.wireValue,
      );
      final decodedRelayedSos = BleSosAlertPacket.decode(relayedSos)!;
      expect(decodedRelayedSos.hopCount, 1);
      expect(decodedRelayedSos.ttlRemaining, 4);

      // Verify Group relay decremented TTL from (hop=0, ttl=3) -> (hop=1, ttl=2).
      final relayedGrp = pushedFrames.firstWhere(
        (f) => f[1] == BlePacketType.groupPos.wireValue,
      );
      final decodedRelayedGrp = BleGroupPosPacket.decode(
        relayedGrp,
        cipher: cipher,
      )!;
      expect(decodedRelayedGrp.hopCount, 1);
      expect(decodedRelayedGrp.ttlRemaining, 2);

      // Stop engine before tearDown so all state is clean.
      await engine.stop();
    });

    test('verifies Lamport preimage on incoming BleSosResolvedPacket and updates adapterState', () async {
      mockBleChannels((_) async => true);

      const nowSec = 1795200000;
      final engine = BleMeshEngine(
        isSupportedPlatform: true,
        random: math.Random(21),
        nowEpochSec: () => nowSec,
      );
      addTearDown(engine.dispose);

      final alerts = <BleSosAlertPacket>[];
      final resolvedList = <BleSosResolvedPacket>[];
      final subA = engine.onSosAlertReceived.listen(alerts.add);
      final subR = engine.onSosResolvedReceived.listen(resolvedList.add);
      addTearDown(subA.cancel);
      addTearDown(subR.cancel);

      await engine.setRadioMode(BleRadioMode.passiveTrailGuard);

      // Adapter state event updates adapterOnListenable.
      await emitNativeEvent(<String, Object?>{
        'type': 'adapterState',
        'adapterOn': true,
      });
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(engine.adapterOnListenable.value, isTrue);

      final victim = SosOriginCredentials.mint(
        '7777777777777777777777777777777777777777777777777777777777777777',
        random: math.Random(33),
      );
      final rogue = SosOriginCredentials.mint(
        '8888888888888888888888888888888888888888888888888888888888888888',
        random: math.Random(34),
      );

      // 1. Receive active SOS alert (ttl=0 to skip relay timer in this test).
      await emitNativeEvent(<String, Object?>{
        'type': 'frame',
        'bytes': BleSosAlertPacket(
          clientSosId: victim.clientSosId,
          sosClaimHash: victim.sosClaimHash,
          reason: SosReason.lost,
          lat: 45.5,
          lon: 25.3,
          createdEpochSec: nowSec,
          ttlRemaining: 0,
        ).encode(),
        'rssi': -70,
        'peerId': 'peer-sos',
      });
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(alerts, hasLength(1));

      // 2. Forged SOS_RESOLVED with rogue's secret is rejected!
      await emitNativeEvent(<String, Object?>{
        'type': 'frame',
        'bytes': BleSosResolvedPacket.fromHexSecret(
          clientSosId: victim.clientSosId,
          resolvedEpochSec: nowSec + 20,
          sosClaimSecretHex: rogue.sosClaimSecret,
          ttlRemaining: 0,
        ).encode(),
        'rssi': -70,
        'peerId': 'peer-rogue',
      });
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(resolvedList, isEmpty);

      // 3. Authentic SOS_RESOLVED with victim's Lamport preimage succeeds!
      await emitNativeEvent(<String, Object?>{
        'type': 'frame',
        'bytes': BleSosResolvedPacket.fromHexSecret(
          clientSosId: victim.clientSosId,
          resolvedEpochSec: nowSec + 25,
          sosClaimSecretHex: victim.sosClaimSecret,
          ttlRemaining: 0,
        ).encode(),
        'rssi': -69,
        'peerId': 'peer-victim',
      });
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(resolvedList, hasLength(1));
      expect(resolvedList.single.clientSosId, victim.clientSosId);
      expect(resolvedList.single.sosRevealTokenHex, victim.sosClaimSecret);

      await engine.stop();
    });
  });
}
