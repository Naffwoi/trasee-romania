import 'dart:io';

import 'package:dio/dio.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/sos/sos_sender.dart';

import 'sos_single_owner_test.dart' show FakeLive, Rig;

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

void main() {
  group('stationary hiker: BLE keep-alive every 10 min', () {
    test('re-stamps and republishes the packet without movement', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      await rig.c.send(_req);
      await rig.c.retryTick();
      final base = rig.radio.published.length;
      final firstStamp = rig.radio.published.last.createdEpochSec;

      _advance(rig, const Duration(minutes: 5));
      await rig.c.retryTick();
      expect(rig.radio.published.length, base, reason: 'not due yet');

      _advance(rig, const Duration(minutes: 5, seconds: 1));
      await rig.c.retryTick();
      expect(rig.radio.published.length, base + 1);
      final p = rig.radio.published.last;
      expect(p.createdEpochSec, greaterThanOrEqualTo(firstStamp + 31));
      expect(p.lat, closeTo(45.5, 1e-6));
      expect(p.lon, closeTo(25.2, 1e-6));

      await rig.c.retryTick();
      expect(rig.radio.published.length, base + 1, reason: 'once per 10 min');

      _advance(rig, const Duration(minutes: 10));
      await rig.c.retryTick();
      expect(rig.radio.published.length, base + 2);
      expect(
        rig.radio.published.last.createdEpochSec,
        greaterThan(p.createdEpochSec),
      );
    });

    test('uses the last reported position', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      await rig.c.send(_req);
      await rig.c.reportPosition(lat: 45.9, lon: 25.9);
      _advance(rig, const Duration(minutes: 11));
      final before = rig.radio.published.length;
      await rig.c.retryTick();
      expect(rig.radio.published.length, before + 1);
      expect(rig.radio.published.last.lat, closeTo(45.9, 1e-6));
      expect(rig.radio.published.last.isStationary, isTrue);
    });

    test('keeps going while the server says expired', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      rig.live.records[sent.clientSosId]!.status = 'expired';
      await rig.c.retryTick(forcePoll: true);
      expect(rig.state.serverExpired, isTrue);
      final before = rig.radio.published.length;
      _advance(rig, const Duration(minutes: 11));
      await rig.c.retryTick();
      expect(rig.radio.published.length, before + 1);
    });

    test('also for an alert the server refused for good (403)', () async {
      final rig = Rig.make();
      rig.live.createError = DioException(
        requestOptions: RequestOptions(path: '/x'),
        type: DioExceptionType.badResponse,
        response: Response<Object?>(
          requestOptions: RequestOptions(path: '/x'),
          statusCode: 403,
        ),
      );
      await rig.c.send(_req);
      await rig.c.retryTick();
      final before = rig.radio.published.length;
      _advance(rig, const Duration(minutes: 11));
      await rig.c.retryTick();
      expect(rig.radio.published.length, greaterThan(before));
    });

    test('never after a cancel', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      await rig.c.cancel();
      final before = rig.radio.published.length;
      _advance(rig, const Duration(minutes: 30));
      await rig.c.retryTick();
      expect(rig.radio.published.length, before);
    });
  });

  group('owner keep-alive PATCH backs off on failure', () {
    test('30 s, 60 s, ... capped at 5 min between attempts', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      await rig.c.retryTick();
      rig.live.updateError = StateError('net');
      _advance(rig, const Duration(minutes: 26));
      final base = rig.live.count('update:');
      await rig.c.retryTick();
      expect(rig.live.count('update:'), base + 1, reason: 'first failure');

      var attempts = base + 1;
      for (final gap in [30, 60, 120, 240, 300, 300]) {
        _advance(rig, Duration(seconds: gap - 1));
        await rig.c.retryTick();
        expect(rig.live.count('update:'), attempts, reason: 'too early $gap');
        _advance(rig, const Duration(seconds: 2));
        await rig.c.retryTick();
        attempts++;
        expect(rig.live.count('update:'), attempts, reason: 'due after $gap');
      }
      // Success resets the backoff and the 25 min cadence resumes.
      rig.live.updateError = null;
      _advance(rig, const Duration(minutes: 5, seconds: 1));
      await rig.c.retryTick();
      attempts++;
      expect(rig.live.count('update:'), attempts);
      _advance(rig, const Duration(seconds: 31));
      await rig.c.retryTick();
      expect(rig.live.count('update:'), attempts, reason: 'next in 25 min');
    });
  });

  group('resend intent and expired state survive an app kill', () {
    test('resend tapped offline: pending state, persisted, restored, then '
        'retried until the server takes it', () async {
      final dir = Directory.systemTemp.createTempSync('sos_resend');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/outbox.json');
      final live = FakeLive();
      final a = Rig.make(file: file, live: live);
      final sent = await a.c.send(_req);
      live.records[sent.clientSosId]!.status = 'expired';
      await a.c.retryTick(forcePoll: true);
      expect(a.state.serverExpired, isTrue);
      expect(a.state.resendPending, isFalse);

      live.offline = true;
      await a.c.resend();
      expect(a.state.serverExpired, isTrue);
      expect(a.state.resendPending, isTrue);
      expect(a.outbox.myPendingSos!.resendWanted, isTrue);
      expect(a.outbox.myPendingSos!.serverExpired, isTrue);
      a.container.dispose();

      live.offline = false;
      final b = Rig.make(file: file, live: live);
      await b.c.ready;
      expect(b.state.active!.status, 'expired', reason: 'not active again');
      expect(b.state.resendPending, isTrue);
      await b.c.retryTick();
      expect(b.state.serverExpired, isFalse);
      expect(b.state.resendPending, isFalse);
      expect(b.outbox.myPendingSos!.resendWanted, isFalse);
      expect(b.outbox.myPendingSos!.serverExpired, isFalse);
    });

    test('an expired slot restores as expired and is not re-created', () async {
      final dir = Directory.systemTemp.createTempSync('sos_expired');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/outbox.json');
      final live = FakeLive();
      final a = Rig.make(file: file, live: live);
      final sent = await a.c.send(_req);
      live.records[sent.clientSosId]!.status = 'expired';
      await a.c.retryTick(forcePoll: true);
      a.container.dispose();

      final creates = live.count('create:');
      final b = Rig.make(file: file, live: live);
      await b.c.ready;
      expect(b.state.serverExpired, isTrue);
      expect(b.state.resendPending, isFalse);
      await b.c.retryTick();
      expect(live.count('create:'), creates);
    });

    test('cancel clears the resend intent', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      rig.live.records[sent.clientSosId]!.status = 'expired';
      await rig.c.retryTick(forcePoll: true);
      rig.live.offline = true;
      await rig.c.resend();
      expect(rig.state.resendPending, isTrue);
      await rig.c.cancel();
      expect(rig.state.resendPending, isFalse);
    });
  });

  group('owner create never changes local state because of age', () {
    test('an `expired` create answer only shows the Resend card', () async {
      final rig = Rig.make();
      rig.live.createExpired = true;
      await rig.c.send(_req);
      expect(rig.state.serverExpired, isTrue);
      expect(rig.state.failed, isFalse);
      expect(rig.state.resendPending, isFalse);
      expect(rig.outbox.myPendingSos, isNotNull);
      expect(rig.radio.stopped, isEmpty);
    });
  });
}
