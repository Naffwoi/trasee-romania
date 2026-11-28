import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/sos/sos_sender.dart';

import 'sos_single_owner_test.dart' show Rig;

const _req = SosSendRequest(
  reason: SosReason.lost,
  message: 'm',
  requesterName: 'Ana',
  lat: 45.5,
  lon: 25.2,
  ele: 1800,
);

void _advance(Rig rig, Duration d) {
  rig.clock.now = rig.clock.now.add(d);
}

DioException _429({String? retryAfter}) {
  final ro = RequestOptions(path: '/live/sos');
  return DioException(
    requestOptions: ro,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(
      requestOptions: ro,
      statusCode: 429,
      headers: Headers.fromMap(<String, List<String>>{
        if (retryAfter != null) 'retry-after': <String>[retryAfter],
      }),
    ),
  );
}

void main() {
  group('owner packet stamp is sent on every create and position PATCH', () {
    test('the create carries the slot stamp', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      expect(
        rig.live.createPacketEpochSecs.single,
        rig.outbox.myPendingSos!.packetStampEpochSec,
      );
    });

    test('a create retry carries a stamp above the previous one', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      await rig.c.send(_req);
      final first = rig.live.createPacketEpochSecs.single!;
      rig.live.offline = false;
      _advance(rig, const Duration(seconds: 31));
      await rig.c.retryTick();
      expect(rig.live.createPacketEpochSecs.last, greaterThan(first));
    });

    test('reportPosition PATCH carries the Bluetooth packet stamp, strictly '
        'growing', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      await rig.c.reportPosition(lat: 45.6, lon: 25.3);
      await rig.c.reportPosition(lat: 45.7, lon: 25.4);
      final stamps = rig.live.updatePacketEpochSecs;
      expect(stamps, hasLength(2));
      expect(stamps.every((s) => s != null), isTrue);
      expect(stamps[1]!, greaterThan(stamps[0]!));
      expect(stamps[1], rig.radio.published.last.createdEpochSec);
    });

    test('a keepalive PATCH carries a stamp above the last one', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      await rig.c.reportPosition(lat: 45.6, lon: 25.3);
      final before = rig.live.updatePacketEpochSecs.last!;
      _advance(rig, const Duration(minutes: 40));
      await rig.c.retryTick();
      expect(rig.live.updatePacketEpochSecs.length, greaterThanOrEqualTo(2));
      expect(rig.live.updatePacketEpochSecs.last, greaterThan(before));
    });
  });

  group('create retry backs off on 429', () {
    test('honors Retry-After', () async {
      final rig = Rig.make();
      rig.live.createError = _429(retryAfter: '120');
      await rig.c.send(_req);
      final base = rig.live.count('create:');

      _advance(rig, const Duration(seconds: 30));
      await rig.c.retryTick();
      _advance(rig, const Duration(seconds: 30));
      await rig.c.retryTick();
      _advance(rig, const Duration(seconds: 30));
      await rig.c.retryTick();
      expect(rig.live.count('create:'), base, reason: 'still held back');

      _advance(rig, const Duration(seconds: 31));
      await rig.c.retryTick();
      expect(rig.live.count('create:'), base + 1, reason: '120 s are over');
    });

    test('a second 429 from a retry holds back again', () async {
      final rig = Rig.make();
      rig.live.createError = _429(retryAfter: '60');
      await rig.c.send(_req);
      final base = rig.live.count('create:');
      _advance(rig, const Duration(seconds: 61));
      await rig.c.retryTick();
      expect(rig.live.count('create:'), base + 1);
      _advance(rig, const Duration(seconds: 30));
      await rig.c.retryTick();
      expect(rig.live.count('create:'), base + 1);
    });

    test('Retry-After is capped at 5 minutes', () async {
      final rig = Rig.make();
      rig.live.createError = _429(retryAfter: '3600');
      await rig.c.send(_req);
      final base = rig.live.count('create:');
      _advance(rig, const Duration(minutes: 4, seconds: 50));
      await rig.c.retryTick();
      expect(rig.live.count('create:'), base);
      _advance(rig, const Duration(seconds: 20));
      await rig.c.retryTick();
      expect(rig.live.count('create:'), base + 1);
    });

    test('other errors are still retried on every tick', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      await rig.c.send(_req);
      final base = rig.live.count('create:');
      _advance(rig, const Duration(seconds: 30));
      await rig.c.retryTick();
      expect(rig.live.count('create:'), base + 1);
    });
  });
}
