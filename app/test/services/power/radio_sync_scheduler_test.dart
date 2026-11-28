import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/power/radio_sync_scheduler.dart';
import 'package:hiiko/services/trail_live_service.dart';

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('TrailLiveService shared wire protocol', () {
    test('sendHeartbeat sends stationary + stateHash and preserves unchanged delta response', () async {
      final adapter = _RecordingAdapter((options) {
        return ResponseBody.fromString(
          jsonEncode(<String, Object?>{
            'unchanged': true,
            'stateHash': 'h_abc123',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>['application/json'],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://hiiko.example/api/v1'))
        ..httpClientAdapter = adapter;
      final service = TrailLiveService(
        dio: dio,
        tokenLoader: () async => 'a' * 64,
      );

      final res = await service.sendHeartbeat(
        trailId: 'trail_bucegi',
        lat: 45.4081,
        lon: 25.4742,
        ele: 2025.0,
        inNavigation: true,
        stationary: true,
        stateHash: 'h_abc123',
      );

      expect(res, isNotNull);
      expect(res!.unchanged, isTrue);
      expect(res.stateHash, 'h_abc123');

      final sentBody = adapter.requests.single.data as Map<String, Object?>;
      expect(sentBody['stationary'], isTrue);
      expect(sentBody['stateHash'], 'h_abc123');
    });

    test('pingGroup sends ?ack=1 + stationary and flags hasMembersSnapshot=false on {ok:true}', () async {
      final adapter = _RecordingAdapter((options) {
        return ResponseBody.fromString(
          jsonEncode(<String, Object?>{'ok': true}),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>['application/json'],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://hiiko.example/api/v1'))
        ..httpClientAdapter = adapter;
      final service = TrailLiveService(
        dio: dio,
        tokenLoader: () async => 'b' * 64,
      );

      final session = await service.pingGroup(
        code: 'caban1',
        lat: 45.41,
        lon: 25.48,
        accuracy: 8.0,
        ackOnly: true,
        stationary: true,
      );

      expect(adapter.requests.single.queryParameters['ack'], '1');
      final body = adapter.requests.single.data as Map<String, Object?>;
      expect(body['stationary'], isTrue);
      expect(session.hasMembersSnapshot, isFalse);
      expect(session.code, 'CABAN1');
    });

    test('connectStream forwards Last-Event-ID header and parses id: sequence lines', () async {
      final adapter = _RecordingAdapter((options) {
        const ssePayload =
            'id: 42\n'
            'event: group_member_update\n'
            'data: {"member":{"memberId":"m2","displayName":"Ana","lat":45.42,"lon":25.49,"stationary":true}}\n\n';
        return ResponseBody(
          Stream<Uint8List>.fromIterable(<Uint8List>[
            Uint8List.fromList(utf8.encode(ssePayload)),
          ]),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>['text/event-stream'],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://hiiko.example/api/v1'))
        ..httpClientAdapter = adapter;
      final service = TrailLiveService(
        dio: dio,
        tokenLoader: () async => 'c' * 64,
      );

      final events = await service
          .connectStream(
            lat: 45.41,
            lon: 25.48,
            groupCode: 'caban1',
            lastEventId: '41',
          )
          .toList();

      expect(adapter.requests.single.headers['Last-Event-ID'], '41');
      expect(events, hasLength(1));
      expect(events.single.eventId, '42');
      expect(events.single.groupMember?.isStationary, isTrue);
    });
  });

  group('RadioSyncScheduler RRC coalescing & dead-zone backoff', () {
    test('selects 15s fg group, 30s bg group, 60s fg solo, 180s bg solo, 300s stationary', () {
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: false,
          isStationary: false,
          hasActiveGroup: true,
          uiForeground: true,
          expeditionMode: false,
        ),
        const Duration(seconds: 15),
      );
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: false,
          isStationary: false,
          hasActiveGroup: true,
          uiForeground: false,
          expeditionMode: false,
        ),
        const Duration(seconds: 30),
      );
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: false,
          isStationary: false,
          hasActiveGroup: false,
          uiForeground: true,
          expeditionMode: false,
        ),
        const Duration(seconds: 60),
      );
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: false,
          isStationary: false,
          hasActiveGroup: false,
          uiForeground: false,
          expeditionMode: false,
        ),
        const Duration(seconds: 180),
      );
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: false,
          isStationary: true,
          hasActiveGroup: true,
          uiForeground: true,
          expeditionMode: false,
        ),
        const Duration(seconds: 60),
      );
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: false,
          isStationary: true,
          hasActiveGroup: true,
          uiForeground: true,
          expeditionMode: true,
        ),
        const Duration(seconds: 300),
        reason: 'expedition keeps the long stationary interval',
      );
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: false,
          isStationary: true,
          hasActiveGroup: false,
          uiForeground: true,
          expeditionMode: false,
        ),
        const Duration(seconds: 300),
        reason: 'no group: nobody needs our position',
      );
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: true,
          isStationary: true,
          hasActiveGroup: false,
          uiForeground: false,
          expeditionMode: true,
        ),
        const Duration(seconds: 10),
      );
    });

    test('backs off exponentially in dead zone instead of hammering every 6s and flushes immediately on SOS', () async {
      final firedReasons = <String>[];
      final scheduler = RadioSyncScheduler(
        jitterFactor: 0.0,
        onCoalescedBurst: (ctx) async {
          firedReasons.add(ctx.reason);
          return false; // simulate offline failure
        },
      );
      addTearDown(scheduler.dispose);

      expect(scheduler.offlineProbeDelayForFailure(1), const Duration(seconds: 15));
      expect(scheduler.offlineProbeDelayForFailure(2), const Duration(seconds: 30));
      expect(scheduler.offlineProbeDelayForFailure(3), const Duration(seconds: 60));
      expect(scheduler.offlineProbeDelayForFailure(4), const Duration(seconds: 180));
      expect(scheduler.offlineProbeDelayForFailure(9), const Duration(seconds: 180));

      await scheduler.triggerImmediateBurst(reason: 'sos_emergency');
      expect(firedReasons, contains('sos_emergency'));
    });

    test(
      'H.1-9c: null burst result is neutral (no backoff increase, no fake heartbeat stamp); false backs off and true resets',
      () {
        fakeAsync((async) {
          final baseTime = DateTime.utc(2026, 11, 23, 12, 0, 0);
          final seenContexts = <RadioBurstContext>[];
          final responses = <bool?>[
            null, // t=15s: neutral -> failures stay 0, _lastHeartbeatAt stays null
            null, // t=30s: neutral -> still 15s interval, includeHeartbeat still true
            null, // t=45s: neutral -> still 15s interval, includeHeartbeat still true
            true, // t=60s: success -> _lastHeartbeatAt stamped at t=60s
            null, // t=75s: neutral -> includeHeartbeat false (<55s gap), failures stay 0
            false, // t=90s: failure #1 -> next in 15s
            false, // t=105s: failure #2 -> next in 30s
            null, // t=135s: neutral -> failures MUST stay 2 (next STILL 30s, not 60s or 15s)
            true, // t=165s: success -> failures reset to 0 (next back to 15s)
            true, // t=180s: verify back to 15s base interval
          ];
          var callIdx = 0;

          final scheduler = RadioSyncScheduler(
            jitterFactor: 0.0,
            clock: () => baseTime.add(async.elapsed),
            onCoalescedBurst: (ctx) async {
              seenContexts.add(ctx);
              return responses[callIdx++];
            },
          );
          addTearDown(scheduler.dispose);

          scheduler.updateState(
            isOnline: true,
            uiForeground: true,
            hasActiveGroup: true,
          );
          scheduler.start();

          // 3 consecutive null bursts stay on the 15s base interval and never
          // suppress includeHeartbeat (proving _lastHeartbeatAt was not stamped).
          async.elapse(const Duration(seconds: 15));
          expect(seenContexts, hasLength(1));
          expect(seenContexts[0].includeHeartbeat, isTrue);

          async.elapse(const Duration(seconds: 15));
          expect(seenContexts, hasLength(2));
          expect(seenContexts[1].includeHeartbeat, isTrue);

          async.elapse(const Duration(seconds: 15));
          expect(seenContexts, hasLength(3));
          expect(seenContexts[2].includeHeartbeat, isTrue);

          // Returning true at t=60s stamps _lastHeartbeatAt.
          async.elapse(const Duration(seconds: 15));
          expect(seenContexts, hasLength(4));
          expect(seenContexts[3].includeHeartbeat, isTrue);

          // At t=75s (15s after true heartbeat), includeHeartbeat is false;
          // returning null keeps failure count at 0 (next in 15s).
          async.elapse(const Duration(seconds: 15));
          expect(seenContexts, hasLength(5));
          expect(seenContexts[4].includeHeartbeat, isFalse);

          // Failure #1 at t=90s -> 15s probe delay.
          async.elapse(const Duration(seconds: 15));
          expect(seenContexts, hasLength(6));

          // Failure #2 at t=105s -> 30s probe delay.
          async.elapse(const Duration(seconds: 15));
          expect(seenContexts, hasLength(7));

          // Must not fire before 30s; fires at +30s (t=135s) and returns null.
          async.elapse(const Duration(seconds: 29));
          expect(seenContexts, hasLength(7));
          async.elapse(const Duration(seconds: 1));
          expect(seenContexts, hasLength(8));
          // Since t=135s is 75s after t=60s (>=55s), includeHeartbeat was true,
          // and returning null must NOT stamp _lastHeartbeatAt and must leave
          // _consecutiveFailures at 2 (next delay STILL 30s, not 15s and not 60s).
          expect(seenContexts[7].includeHeartbeat, isTrue);

          async.elapse(const Duration(seconds: 29));
          expect(
            seenContexts,
            hasLength(8),
            reason: 'null must not reset failure backoff from 30s to 15s',
          );
          async.elapse(const Duration(seconds: 1));
          expect(
            seenContexts,
            hasLength(9),
            reason: 'null must not increment failure backoff from 30s to 60s',
          );
          expect(
            seenContexts[8].includeHeartbeat,
            isTrue,
            reason: 'previous null burst must not have stamped _lastHeartbeatAt',
          );

          // Burst #9 returned true -> resets failures to 0 -> next fires in 15s.
          async.elapse(const Duration(seconds: 15));
          expect(seenContexts, hasLength(10));
        });
      },
    );

    test(
      'H.1-9c: solo mode null burst keeps 60s base interval instead of entering 15s failure probe',
      () {
        fakeAsync((async) {
          final baseTime = DateTime.utc(2026, 11, 23, 12, 0, 0);
          var calls = 0;

          final scheduler = RadioSyncScheduler(
            jitterFactor: 0.0,
            clock: () => baseTime.add(async.elapsed),
            onCoalescedBurst: (_) async {
              calls++;
              return null;
            },
          );
          addTearDown(scheduler.dispose);

          scheduler.updateState(
            isOnline: true,
            uiForeground: true,
            hasActiveGroup: false,
          );
          scheduler.start();

          // First burst fires at 60s (solo fg base interval).
          async.elapse(const Duration(seconds: 60));
          expect(calls, 1);

          // If null had incremented _consecutiveFailures to 1, next would fire in 15s.
          // Instead it must stay on the 60s base interval.
          async.elapse(const Duration(seconds: 59));
          expect(calls, 1);
          async.elapse(const Duration(seconds: 1));
          expect(calls, 2);
        });
      },
    );
  });
}
