// A phone's wall clock can be hours wrong or jump when the network corrects
// it. It must never decide that a genuine SOS is over: these tests pin that.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/sos/sos_sender.dart';
import 'package:hiiko/services/trail_live_service.dart';

import 'sos_single_owner_test.dart' show FakeClock, FakeLive, Rig;

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

const _req = SosSendRequest(
  reason: SosReason.lost,
  message: 'm',
  requesterName: 'Ana',
  lat: 45.5,
  lon: 25.2,
  ele: 1800,
);

/// Server time of every test below: 12:00 UTC, an alert expires 6 h later.
final _serverNow = DateTime.utc(2026, 1, 1, 12);
final _serverExpiry = DateTime.utc(2026, 1, 1, 18);

class _DateAdapter implements HttpClientAdapter {
  _DateAdapter(this.body, {this.dateHeader});
  final Map<String, Object?> body;
  final DateTime? dateHeader;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(body),
    200,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      if (dateHeader != null) 'date': <String>[HttpDate.format(dateHeader!)],
    },
  );

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _heartbeatWith(DateTime expiresAt) => <String, Object?>{
  'activeHikers30m': 1,
  'sosAlerts': <Object?>[
    <String, Object?>{
      'id': 'sos_other',
      'status': 'active',
      'reason': 'injury',
      'lat': 45.505,
      'lon': 25.505,
      'isMine': false,
      'expiresAt': expiresAt.toUtc().toIso8601String(),
    },
  ],
};

Future<List<String>> _notified(_DateAdapter adapter) async {
  final ids = <String>[];
  final service = TrailLiveService(
    dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
      ..httpClientAdapter = adapter,
    tokenLoader: () async => _token,
    onSosNotificationCallback: (sos, _) async => ids.add(sos.id),
  );
  await service.sendHeartbeat(lat: 45.5, lon: 25.5);
  return ids;
}

void main() {
  group('C1 - the owner SOS never ends because of expiresAt', () {
    for (final fastHours in <int>[2, 7]) {
      for (final jumpsLater in <bool>[false, true]) {
        test('phone ${fastHours}h fast'
            '${jumpsLater ? ' (jumps while running)' : ''}: stays active '
            'until the server says otherwise', () async {
          final clock = FakeClock();
          if (!jumpsLater) clock.jump(Duration(hours: fastHours));
          final live = FakeLive()..expiresAt = _serverExpiry;
          final rig = Rig.make(live: live, clock: clock);
          final sent = await rig.c.send(_req);
          expect(sent.outcome, SosSendOutcome.synced);
          if (jumpsLater) clock.jump(Duration(hours: fastHours));

          final cid = sent.clientSosId;
          await rig.c.observeServerMine(
            clientSosId: cid,
            status: 'active',
            server: SosAlertModel(
              id: 'srv-$cid',
              clientSosId: cid,
              status: 'active',
              lat: 45.5,
              lon: 25.2,
              isMine: true,
              expiresAt: _serverExpiry,
            ),
          );
          await rig.c.reportPosition(lat: 45.6, lon: 25.3);
          await rig.c.retryTick(forcePoll: true);

          expect(rig.state.active, isNotNull);
          expect(rig.state.failed, isFalse);
          expect(rig.outbox.myPendingSos, isNotNull);
          expect(rig.outbox.pendingResolves, isEmpty);
          expect(rig.live.calls.where((c) => c.startsWith('resolve')), isEmpty);
          expect(rig.radio.stopped, isNot(contains(cid)));

          // The server's own word still ends it.
          rig.live.records[cid]!.status = 'resolved';
          await rig.c.retryTick(forcePoll: true);
          expect(rig.state.active, isNull);
        });
      }
    }

    test('the server answering `expired` is NOT a rescue: the alert and '
        'the advert stay, the banner offers a resend', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      rig.live.records[sent.clientSosId]!.status = 'expired';
      await rig.c.retryTick(forcePoll: true);
      expect(rig.state.active, isNotNull);
      expect(rig.state.serverExpired, isTrue);
      expect(rig.state.failed, isFalse);
      expect(rig.outbox.myPendingSos, isNotNull);
      expect(rig.radio.stopped, isNot(contains(sent.clientSosId)));
    });

    test('model: activity is the server status alone (a legacy expiresAt '
        'never hides an active SOS)', () {
      final sos = SosAlertModel(
        id: 'a',
        status: 'active',
        lat: 1,
        lon: 1,
        expiresAt: _serverExpiry,
      );
      final phoneNow = _serverNow.add(const Duration(hours: 7));
      expect(sos.isActive, isTrue);
      expect(sos.isActiveAt(phoneNow), isTrue, reason: 'no offset: active');
      // The phone is 7 h fast: the server estimate is phone - 7 h.
      expect(
        sos.isActiveAt(phoneNow, serverClockOffset: const Duration(hours: -7)),
        isTrue,
      );
      // Even with a true server clock past a legacy expiry it stays active:
      // an SOS ends only when someone closes it.
      expect(
        sos.isActiveAt(
          _serverExpiry.add(const Duration(minutes: 1)),
          serverClockOffset: Duration.zero,
        ),
        isTrue,
      );
      expect(
        SosAlertModel(
          id: 'b',
          status: 'resolved',
          lat: 1,
          lon: 1,
        ).isActiveAt(_serverNow),
        isFalse,
      );
    });
  });

  group('C1 - a responder sees a fresh nearby SOS on a fast phone', () {
    test('summary: phone 3 h fast with the server clock estimate', () {
      final sos = SosAlertModel(
        id: 'a',
        status: 'active',
        lat: 1,
        lon: 1,
        expiresAt: _serverNow.add(const Duration(hours: 2)),
      );
      final summary = TrailLiveSummary(
        activeHikers30m: 1,
        sosAlerts: <SosAlertModel>[sos],
      );
      final phoneNow = _serverNow.add(const Duration(hours: 3));
      expect(
        summary.nearbyActiveSos(
          now: phoneNow,
          serverClockOffset: const Duration(hours: -3),
        ),
        hasLength(1),
      );
      expect(summary.nearbyActiveSos(now: phoneNow), hasLength(1));
    });

    test('service: the HTTP Date header gives the server clock offset and a '
        'fresh SOS notifies on a phone 3 h fast', () async {
      final serverNow = DateTime.now().toUtc().subtract(
        const Duration(hours: 3),
      );
      final adapter = _DateAdapter(
        _heartbeatWith(serverNow.add(const Duration(hours: 1))),
        dateHeader: serverNow,
      );
      expect(await _notified(adapter), <String>['sos_other']);
    });

    test('service: an active alert with a legacy expiry in the past is '
        'still notified', () async {
      final serverNow = DateTime.now().toUtc();
      final adapter = _DateAdapter(
        _heartbeatWith(serverNow.subtract(const Duration(hours: 1))),
        dateHeader: serverNow,
      );
      expect(await _notified(adapter), <String>['sos_other']);
    });

    test('service: without a Date header it is treated as active', () async {
      final adapter = _DateAdapter(
        _heartbeatWith(
          DateTime.now().toUtc().subtract(const Duration(hours: 1)),
        ),
      );
      expect(await _notified(adapter), <String>['sos_other']);
    });

    test('service: the offset follows every response', () async {
      final adapter = _DateAdapter(
        _heartbeatWith(DateTime.now().toUtc()),
        dateHeader: DateTime.now().toUtc().subtract(const Duration(hours: 3)),
      );
      final service = TrailLiveService(
        dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
          ..httpClientAdapter = adapter,
        tokenLoader: () async => _token,
      );
      expect(service.serverClockOffset, isNull);
      await service.sendHeartbeat(lat: 45.5, lon: 25.5);
      final off = service.serverClockOffset!;
      expect(off.inMinutes, inInclusiveRange(-181, -179));
    });
  });

  group('C2 / C3 - a wrong or corrected phone clock', () {
    test('phone 1 day slow, offline send, clock corrected forward on '
        'reconnect: the create is sent, not pruned or cancelled', () async {
      final clock = FakeClock()..jump(const Duration(days: -1));
      final live = FakeLive()..offline = true;
      final rig = Rig.make(live: live, clock: clock);
      final sent = await rig.c.send(_req);
      expect(sent.outcome, SosSendOutcome.bluetoothOnly);

      clock.now = clock.now.add(const Duration(minutes: 1));
      clock.jump(const Duration(days: 1));
      live.offline = false;
      await rig.c.retryTick();

      expect(live.createdIds, hasLength(2));
      expect(live.createPacketAgeSecs.last, inInclusiveRange(0, 120));
      expect(rig.state.active, isNotNull);
      expect(rig.outbox.myPendingSos?.serverSosId, isNotNull);
      expect(live.calls.where((c) => c.contains('resolve')), isEmpty);
      expect(rig.outbox.pendingResolves, isEmpty);
    });

    test('the jump-corrected age survives a restart', () async {
      final dir = Directory.systemTemp.createTempSync('sos_clock');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/o.json');
      final live = FakeLive()..offline = true;
      final clock = FakeClock();
      final a = Rig.make(file: file, live: live, clock: clock);
      await a.c.send(_req);
      clock.now = clock.now.add(const Duration(minutes: 10));
      clock.jump(const Duration(days: 1));
      await a.c.retryTick(); // the guard notices the jump, still offline
      a.container.dispose();

      live.offline = false;
      final clock2 = FakeClock()
        ..jump(clock.now.difference(DateTime.utc(2026, 1, 1, 12)));
      final b = Rig.make(file: file, live: live, clock: clock2);
      await b.c.ready;
      expect(b.state.active, isNotNull);
      await b.c.retryTick();
      expect(live.createPacketAgeSecs.last, inInclusiveRange(590, 720));
      expect(b.state.active, isNotNull);
    });

    test(
      'no timer resolves the owner SOS (no client-initiated resolve)',
      () async {
        final rig = Rig.make();
        await rig.c.send(_req);
        rig.live.offline = true;
        rig.clock.now = rig.clock.now.add(const Duration(hours: 9));
        await rig.c.retryTick();
        rig.live.offline = false;
        await rig.c.retryTick();
        expect(rig.live.calls.where((c) => c.contains('resolve')), isEmpty);
        expect(rig.state.active, isNotNull);
      },
    );

    test('a cancel queued offline survives a +25 h clock correction', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      await rig.c.send(_req);
      await rig.c.cancel();
      expect(rig.outbox.pendingResolves, hasLength(1));
      rig.clock.jump(const Duration(hours: 25));
      await rig.c.retryTick();
      expect(rig.outbox.pendingResolves, hasLength(1));
      rig.live.offline = false;
      await rig.c.retryTick();
      expect(rig.live.calls.where((c) => c.contains('resolve')), isNotEmpty);
      expect(rig.outbox.pendingResolves, isEmpty);
    });
  });

  group('M5 - the owner position stamps strictly increase', () {
    test('same second, backward clock correction, restart', () async {
      final dir = Directory.systemTemp.createTempSync('sos_stamp');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/o.json');
      final live = FakeLive();
      final clock = FakeClock();
      final rig = Rig.make(file: file, live: live, clock: clock);
      await rig.c.send(_req);
      final created = rig.radio.published.last.createdEpochSec;

      await rig.c.reportPosition(lat: 45.6, lon: 25.3);
      final s1 = rig.radio.published.last.createdEpochSec;
      await rig.c.reportPosition(lat: 45.61, lon: 25.3);
      final s2 = rig.radio.published.last.createdEpochSec;
      expect(s1, greaterThan(created));
      expect(s2, greaterThan(s1));

      clock.jump(const Duration(days: -1));
      await rig.c.reportPosition(lat: 45.62, lon: 25.3);
      final s3 = rig.radio.published.last.createdEpochSec;
      expect(s3, greaterThan(s2));
      rig.container.dispose();

      // After a restart the first advert is not older than the last one sent.
      final clock2 = FakeClock()
        ..jump(clock.now.difference(DateTime.utc(2026, 1, 1, 12)));
      final b = Rig.make(file: file, live: live, clock: clock2);
      await b.c.ready;
      expect(b.radio.published.last.createdEpochSec, greaterThanOrEqualTo(s3));
      await b.c.reportPosition(lat: 45.63, lon: 25.3);
      expect(b.radio.published.last.createdEpochSec, greaterThan(s3));
    });
  });

  group('L8 - the owner `expired` answer keeps the advert on the air', () {
    test('stopBle is never called; the radio start still settles', () async {
      final live = FakeLive()..createExpired = true;
      final gate = Completer<bool>();
      final events = <String>[];
      final sender = SosSender(
        outbox: Rig.make(live: live).outbox,
        liveService: () => live,
        deviceToken: () async => _token,
        publishBle: (_) {
          events.add('publish');
          return gate.future.then((v) {
            events.add('started');
            return v;
          });
        },
        stopBle: (_) async => events.add('stop'),
        bleWait: const Duration(seconds: 3),
      );
      final f = sender.send(_req);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(events, <String>['publish'], reason: 'radio still starting');
      gate.complete(true);
      final r = await f;
      expect(r.serverExpired, isTrue);
      expect(events, <String>['publish', 'started'], reason: 'no stop');
      expect(sender.outbox.myPendingSos, isNotNull, reason: 'slot kept');
    });
  });
}
