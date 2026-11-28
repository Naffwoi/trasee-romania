import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/clock_jump_guard.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/sos/sos_location.dart';
import 'package:hiiko/services/sos/sos_radio.dart';
import 'package:hiiko/services/sos/sos_sender.dart';
import 'package:hiiko/services/trail_live_service.dart';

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

DioException _http(int status) {
  final ro = RequestOptions(path: '/x');
  return DioException(
    requestOptions: ro,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: ro, statusCode: status),
  );
}

DioException _net() => DioException(
  requestOptions: RequestOptions(path: '/x'),
  type: DioExceptionType.connectionError,
);

class _Rec {
  _Rec(this.id, this.status);
  final String id;
  String status;
}

/// A server with controllable latency and results.
class FakeLive extends TrailLiveService {
  FakeLive()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1')),
        tokenLoader: () async => _token,
      );

  bool offline = false;
  bool tokenFails = false;
  Object? createError;
  Object? resolveError;
  Completer<void>? createGate;
  Completer<void>? tokenGate;
  final Map<String, _Rec> records = <String, _Rec>{};
  final List<String> calls = <String>[];
  final List<String> createdIds = <String>[];
  final List<int?> createPacketEpochSecs = <int?>[];
  final List<int?> createPacketAgeSecs = <int?>[];
  final List<int?> updatePacketEpochSecs = <int?>[];
  final List<Map<String, dynamic>> relayPayloads = <Map<String, dynamic>>[];

  /// The next N creates answer 403 (somebody else claimed the id).
  int forbidNextCreates = 0;

  /// Creates answer 200 `{"status":"expired"}`.
  bool createExpired = false;

  int count(String prefix) => calls.where((c) => c.startsWith(prefix)).length;

  @override
  Future<String> getDeviceToken() async {
    if (tokenGate != null) await tokenGate!.future;
    if (tokenFails) throw StateError('no token');
    return _token;
  }

  /// The server's `expiresAt` for every alert it hands back (server clock).
  DateTime? expiresAt;

  SosAlertModel _model(String cid, _Rec r) => SosAlertModel(
    id: r.id,
    clientSosId: cid,
    status: r.status,
    lat: 45.5,
    lon: 25.2,
    isMine: true,
    expiresAt: expiresAt,
  );

  @override
  Future<SosAlertModel> triggerSos({
    String? trailId,
    required SosReason reason,
    String? message,
    String? requesterName,
    double? lat,
    double? lon,
    double? ele,
    String? clientSosId,
    String? sosClaimSecret,
    int? packetEpochSec,
    int? packetAgeSec,
    int? locationAgeSec,
  }) async {
    final cid = clientSosId!;
    calls.add('create:$cid');
    createdIds.add(cid);
    createPacketEpochSecs.add(packetEpochSec);
    createPacketAgeSecs.add(packetAgeSec);
    if (createGate != null) await createGate!.future;
    if (offline) throw _net();
    if (createError != null) throw createError!;
    if (forbidNextCreates > 0) {
      forbidNextCreates--;
      throw _http(403);
    }
    if (createExpired) {
      return SosAlertModel(
        id: '',
        clientSosId: cid,
        status: 'expired',
        lat: 0,
        lon: 0,
        isMine: true,
      );
    }
    final rec = records.putIfAbsent(cid, () => _Rec('srv-$cid', 'active'));
    // Contract: the owner's create/claim re-activates an expired alert.
    if (rec.status == 'expired') rec.status = 'active';
    return _model(cid, rec);
  }

  @override
  Future<SosAlertModel> updateSosStatus({
    required String sosId,
    required String status,
    String? sosClaimSecret,
  }) async {
    calls.add('resolve:$sosId');
    if (resolveGate != null) await resolveGate!.future;
    if (offline) throw _net();
    if (resolveError != null) throw resolveError!;
    final rec = records.values.firstWhere((r) => r.id == sosId);
    rec.status = 'resolved';
    return _model('', rec);
  }

  @override
  Future<SosAlertModel?> relaySos(Map<String, dynamic> relayPayload) async {
    final cid = relayPayload['clientSosId'] as String;
    relayPayloads.add(relayPayload);
    calls.add('relay-resolve:$cid');
    if (resolveGate != null) await resolveGate!.future;
    if (offline) throw _net();
    if (relayError != null) throw relayError!;
    if (resolveError != null) throw resolveError!;
    final rec = records[cid];
    if (rec == null) {
      // The server never saw it: it tombstones the id (200), a later create
      // answers `resolved` without activating.
      records[cid] = _Rec('srv-$cid', 'resolved');
      return null;
    }
    rec.status = 'resolved';
    return _model(cid, rec);
  }

  /// Server answer of `GET /live/sos/mine`: every alert of the last 6 h,
  /// resolved ones included. [mineError] simulates a 503.
  Object? mineError;
  Object? updateError;
  Completer<void>? resolveGate;
  Object? relayError;

  @override
  Future<List<MySosServerEntry>> fetchMySosEntries() async {
    calls.add('poll');
    if (offline) throw _net();
    if (mineError != null) throw mineError!;
    return [
      for (final e in records.entries)
        MySosServerEntry(
          id: e.value.id,
          clientSosId: e.key,
          status: e.value.status,
        ),
    ];
  }

  @override
  Future<SosAlertModel> updateSos({
    required String sosId,
    String? status,
    double? lat,
    double? lon,
    double? ele,
    String? sosClaimSecret,
    int? packetEpochSec,
  }) async {
    calls.add('update:$sosId');
    updatePacketEpochSecs.add(packetEpochSec);
    if (offline) throw _net();
    if (updateError != null) throw updateError!;
    final entry = records.entries.firstWhere((e) => e.value.id == sosId);
    return _model(entry.key, entry.value);
  }
}

/// A radio that records what the controller asks of it.
class FakeRadio implements SosRadio, SosRadioHealth {
  FakeRadio({this.ok = true});
  bool ok;

  /// Holds every publishAlert until completed.
  Completer<void>? publishGate;

  /// Own-SOS air state, as the engine reports it.
  final StreamController<bool> air = StreamController<bool>.broadcast(
    sync: true,
  );

  @override
  Stream<bool> get airState => air.stream;
  final List<BleSosAlertPacket> published = <BleSosAlertPacket>[];
  final List<String> stopped = <String>[];
  final List<String> resolved = <String>[];

  /// Ids in the order their publishAlert calls finished.
  final List<String> completionOrder = <String>[];

  @override
  Future<bool> publishAlert(BleSosAlertPacket packet) async {
    published.add(packet);
    if (publishGate != null) await publishGate!.future;
    completionOrder.add(packet.clientSosId);
    return ok;
  }

  @override
  Future<void> publishResolved(BleSosResolvedPacket packet) async {
    resolved.add(packet.clientSosId);
  }

  @override
  Future<void> stopAlert(String clientSosId) async {
    stopped.add(clientSosId);
  }
}

/// The phone's clocks. Assigning [now] is time PASSING (the monotonic clock
/// advances with it); [jump] is the wall clock being corrected / set wrong
/// while the monotonic clock does not move.
class FakeClock {
  DateTime _now = DateTime.utc(2026, 1, 1, 12);
  Duration mono = Duration.zero;

  DateTime get now => _now;
  set now(DateTime v) {
    mono += v.difference(_now);
    _now = v;
  }

  void jump(Duration d) => _now = _now.add(d);

  DateTime call() => _now;

  ClockJumpGuard guard() =>
      ClockJumpGuard(wallClock: call, monotonic: () => mono);
}

class Rig {
  Rig._(this.container, this.live, this.radio, this.clock, this.outbox);
  final ProviderContainer container;
  final FakeLive live;
  final FakeRadio radio;
  final FakeClock clock;
  final SosOutboxAndRelayStore outbox;
  late final File file;

  MySosController get c => container.read(mySosProvider.notifier);
  MySosState get state => container.read(mySosProvider);

  static Rig make({
    FakeLive? live,
    FakeRadio? radio,
    File? file,
    FakeClock? clock,
    Duration? requestTimeout,
  }) {
    final l = live ?? FakeLive();
    final r = radio ?? FakeRadio();
    final k = clock ?? FakeClock();
    final f =
        file ??
        (() {
          final dir = Directory.systemTemp.createTempSync('sos_owner');
          addTearDown(() => dir.deleteSync(recursive: true));
          return File('${dir.path}/outbox.json');
        })();
    final outbox = SosOutboxAndRelayStore(
      customFile: f,
      nowEpochSec: () => k.now.millisecondsSinceEpoch ~/ 1000,
      clockGuard: k.guard(),
    );
    final container = ProviderContainer(
      overrides: [
        sosOutboxProvider.overrideWithValue(outbox),
        sosRadioProvider.overrideWithValue(SosRadioRouter(fallback: r)),
        trailLiveServiceProvider.overrideWithValue(l),
        sosClockProvider.overrideWithValue(k.call),
        if (requestTimeout != null)
          sosSenderProvider.overrideWith(
            (ref) => SosSender(
              outbox: ref.watch(sosOutboxProvider),
              liveService: () => ref.read(trailLiveServiceProvider),
              deviceToken: () async => _token,
              publishBle: r.publishAlert,
              stopBle: r.stopAlert,
              requestTimeout: requestTimeout,
              bleWait: const Duration(milliseconds: 50),
              nowEpochSec: () => k.now.millisecondsSinceEpoch ~/ 1000,
            ),
          ),
      ],
    );
    addTearDown(container.dispose);
    return Rig._(container, l, r, k, outbox)..file = f;
  }
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('item 2 - Bluetooth state is re-checked, never assumed', () {
    test('adapter off -> banner state drops Bluetooth and shows the failure '
        'card while the server does not have the alert; adapter on -> '
        'republished and restored', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      await rig.c.send(_req);
      expect(rig.state.active!.viaBluetooth, isTrue);
      expect(rig.state.failed, isFalse);

      rig.radio.ok = false;
      rig.radio.air.add(false);
      await _settle();
      expect(rig.state.active!.viaBluetooth, isFalse);
      expect(rig.state.failed, isTrue, reason: 'nothing broadcasts, no server');

      rig.radio.ok = true;
      final before = rig.radio.published.length;
      rig.radio.air.add(true);
      await _settle();
      expect(rig.radio.published.length, before + 1);
      expect(rig.state.active!.viaBluetooth, isTrue);
      expect(rig.state.failed, isFalse);
    });

    test(
      'a server-confirmed alert loses Bluetooth without a failure card',
      () async {
        final rig = Rig.make();
        await rig.c.send(_req);
        expect(rig.state.active!.id, startsWith('srv-'));
        rig.radio.air.add(false);
        await _settle();
        expect(rig.state.active!.viaBluetooth, isFalse);
        expect(rig.state.failed, isFalse);
      },
    );

    test('every position republish updates viaBluetooth', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      await rig.c.send(_req);
      rig.radio.ok = false;
      await rig.c.reportPosition(lat: 45.6, lon: 25.3);
      expect(rig.state.active!.viaBluetooth, isFalse);
      rig.radio.ok = true;
      await rig.c.reportPosition(lat: 45.7, lon: 25.4);
      expect(rig.state.active!.viaBluetooth, isTrue);
    });

    test(
      'a radio change republishes the latest position, not the first one',
      () async {
        final rig = Rig.make();
        rig.live.offline = true;
        await rig.c.send(_req);
        await rig.c.reportPosition(lat: 45.9, lon: 25.9);
        await rig.c.radioChanged();
        expect(rig.radio.published.last.lat, closeTo(45.9, 1e-6));
      },
    );
  });

  group('item 3 - no Bluetooth claim before the radio confirms', () {
    test('sending: no Bluetooth until confirmed, then Bluetooth while the '
        'server is still pending', () async {
      final rig = Rig.make();
      rig.radio.publishGate = Completer<void>();
      rig.live.createGate = Completer<void>();
      final sending = rig.c.send(_req);
      while (rig.live.count('create:') == 0) {
        await _settle();
      }
      expect(rig.state.submitting, isTrue);
      expect(rig.state.active!.viaBluetooth, isFalse);
      expect(rig.state.active!.id, startsWith('local-'));

      rig.radio.publishGate!.complete();
      await _settle();
      expect(rig.state.submitting, isTrue, reason: 'server still pending');
      expect(rig.state.active!.viaBluetooth, isTrue);

      rig.live.createGate!.complete();
      final r = await sending;
      expect(r.outcome, SosSendOutcome.synced);
      expect(rig.state.submitting, isFalse);
    });

    test('cancel while the radio is still starting stops Bluetooth and the '
        'create', () async {
      final rig = Rig.make();
      rig.radio.publishGate = Completer<void>();
      rig.live.createGate = Completer<void>();
      final sending = rig.c.send(_req);
      while (rig.live.count('create:') == 0) {
        await _settle();
      }
      final cancelling = rig.c.cancel();
      expect(rig.state.active, isNull);
      expect(rig.state.submitting, isFalse);
      expect(rig.radio.resolved, hasLength(1));
      rig.radio.publishGate!.complete();
      rig.live.createGate!.complete();
      await sending;
      await cancelling;
      expect(rig.live.records.values.single.status, 'resolved');
      expect(rig.state.active, isNull);
    });

    test('cancel before the local alert exists (only the sending card is '
        'up) never creates the alert', () async {
      final rig = Rig.make();
      rig.live.tokenGate = Completer<void>();
      final sending = rig.c.send(_req);
      await _settle();
      expect(rig.state.submitting, isTrue);
      expect(rig.state.active, isNull);

      await rig.c.cancel();
      expect(rig.state.submitting, isFalse);

      rig.live.tokenGate!.complete();
      await sending;
      await _settle();
      expect(rig.live.count('create:'), 0, reason: 'never registered');
      expect(rig.state.active, isNull);
      expect(rig.radio.resolved, hasLength(1), reason: 'Bluetooth stopped');
      expect(rig.outbox.myPendingSos, isNull);
    });

    test('a new send right after a cancel starts a fresh alert', () async {
      final rig = Rig.make();
      rig.live.tokenGate = Completer<void>();
      final first = rig.c.send(_req);
      await _settle();
      await rig.c.cancel();
      final second = rig.c.send(_req);
      rig.live.tokenGate!.complete();
      final a = await first;
      final b = await second;
      expect(b.clientSosId, isNot(a.clientSosId));
      expect(rig.live.records.keys, contains(b.clientSosId));
      expect(rig.state.active!.clientSosId, b.clientSosId);
    });
  });

  group('item 4 - a position republish never overwrites a cancel', () {
    test('republishes queued behind a cancel are no-ops', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      rig.radio.publishGate = Completer<void>();
      final first = rig.c.reportPosition(lat: 45.6, lon: 25.3);
      final second = rig.c.reportPosition(lat: 45.7, lon: 25.4);
      await _settle();
      final cancelling = rig.c.cancel();
      final published = rig.radio.published.length;
      rig.radio.publishGate!.complete();
      await first;
      await second;
      await cancelling;
      expect(
        rig.radio.published.length,
        published,
        reason: 'no alert frame may go out after the cancel',
      );
      expect(rig.state.active, isNull);
    });

    test('a position after the cancel is a no-op', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      await rig.c.cancel();
      final published = rig.radio.published.length;
      await rig.c.reportPosition(lat: 45.6, lon: 25.3);
      await rig.c.radioChanged();
      expect(rig.radio.published.length, published);
    });
  });

  group('item 7 - time never resolves the owner SOS', () {
    test(
      '6 h and 1 min of real time queue no resolve and drop nothing',
      () async {
        final rig = Rig.make();
        final sent = await rig.c.send(_req);
        expect(sent.outcome, SosSendOutcome.synced);
        rig.live.offline = true;
        rig.clock.now = rig.clock.now.add(const Duration(hours: 6, minutes: 1));
        await rig.c.retryTick();
        expect(rig.state.active, isNotNull);
        expect(rig.outbox.myPendingSos, isNotNull);
        expect(rig.outbox.pendingResolves, isEmpty);
        rig.live.offline = false;
        await rig.c.retryTick();
        expect(rig.live.calls.where((c) => c.startsWith('resolve:')), isEmpty);
        expect(rig.live.records.values.single.status, 'active');
      },
    );
  });

  group('server contract v2', () {
    test('a create sends the owner packet stamp (packetEpochSec), never '
        'older than the alert creation time', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      expect(
        rig.live.createPacketEpochSecs.single,
        greaterThanOrEqualTo(rig.clock.now.millisecondsSinceEpoch ~/ 1000),
      );
    });

    test('the first create carries no age (or 0)', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      expect(rig.live.createPacketAgeSecs.single ?? 0, 0);
    });

    test('a retry after a restart sends the age measured on the phone '
        'clock (now - createdAt)', () async {
      final dir = Directory.systemTemp.createTempSync('sos_owner_age');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/o.json');
      final live = FakeLive()..offline = true;
      final a = Rig.make(file: file, live: live);
      await a.c.send(_req);
      a.container.dispose();

      live.offline = false;
      final clock = FakeClock()..now = DateTime.utc(2026, 1, 1, 12, 30);
      final b = Rig.make(file: file, live: live, clock: clock);
      await b.c.ready;
      await b.c.retryTick();
      expect(live.createPacketAgeSecs.last, 1800);
    });

    test('a phone clock that jumps forward (NTP fix) never inflates the '
        'age of a running SOS', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      await rig.c.send(_req);
      rig.live.offline = false;
      rig.clock.jump(const Duration(hours: 5));
      await rig.c.retryTick();
      expect(rig.live.createPacketAgeSecs.last ?? 0, lessThan(60));
    });

    test('an owner create answered `expired` is never a rescue: the alert '
        'and the advert stay, "Resend" is offered', () async {
      final rig = Rig.make();
      rig.live.createExpired = true;
      final r = await rig.c.send(_req);
      await rig.c.retryTick();
      expect(r.serverExpired, isTrue);
      expect(rig.state.serverExpired, isTrue);
      expect(rig.state.failed, isFalse);
      expect(rig.state.active, isNotNull);
      expect(rig.outbox.myPendingSos, isNotNull);
      expect(rig.radio.stopped, isEmpty);
      expect(rig.live.createdIds, hasLength(1), reason: 'no silent retry');
    });

    test('a background retry answered `expired` (stale age after a restart) '
        'keeps the advert and shows "Resend"', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      final sent = await rig.c.send(_req);
      rig.live.offline = false;
      rig.live.createExpired = true;
      await rig.c.retryTick();
      expect(rig.state.serverExpired, isTrue);
      expect(rig.state.failed, isFalse);
      expect(rig.outbox.myPendingSos, isNotNull);
      expect(rig.radio.stopped, isNot(contains(sent.clientSosId)));
      final n = rig.live.createdIds.length;
      await rig.c.retryTick();
      expect(rig.live.createdIds, hasLength(n), reason: 'not retried');
    });

    test('the relay-resolve carries sosClaimHash', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      final sent = await rig.c.send(_req);
      rig.live.offline = false;
      await rig.c.cancel();
      final payload = rig.live.relayPayloads.last;
      expect(payload['clientSosId'], sent.clientSosId);
      expect(payload['sosClaimHash'], isNotEmpty);
      expect(payload['status'], 'resolved');
    });

    test('a position update answered with a terminal alert resolves it '
        'locally', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      rig.live.records[sent.clientSosId]!.status = 'resolved';
      await rig.c.reportPosition(lat: 45.6, lon: 25.3);
      expect(rig.state.active, isNull);
      expect(rig.outbox.myPendingSos, isNull);
    });

    test('create 403 on send: fresh credentials, ONE resend, new id on the '
        'air', () async {
      final rig = Rig.make();
      rig.live.forbidNextCreates = 1;
      final r = await rig.c.send(_req);
      expect(r.outcome, SosSendOutcome.synced);
      expect(rig.live.createdIds, hasLength(2));
      expect(rig.live.createdIds[1], isNot(rig.live.createdIds[0]));
      expect(r.clientSosId, rig.live.createdIds[1]);
      expect(rig.state.active!.clientSosId, r.clientSosId);
      expect(rig.state.failed, isFalse);
      expect(rig.radio.published.map((p) => p.clientSosId), [
        rig.live.createdIds[0],
        rig.live.createdIds[1],
      ]);
      expect(rig.outbox.myPendingSos!.clientSosId, r.clientSosId);
      expect(rig.outbox.myPendingSos!.needsServerCreateOrClaim, isFalse);
    });

    test(
      'create 403 twice on send: failure card, exactly two creates',
      () async {
        final rig = Rig.make();
        rig.live.forbidNextCreates = 2;
        final r = await rig.c.send(_req);
        expect(r.outcome, SosSendOutcome.rejected);
        expect(rig.live.createdIds, hasLength(2));
        expect(rig.state.failed, isTrue);
        await rig.c.retryTick();
        expect(
          rig.live.createdIds,
          hasLength(2),
          reason: 'no endless re-minting',
        );
      },
    );

    test('create 403: the dead id\'s radio start settles before the fresh id '
        'is published', () async {
      final rig = Rig.make(requestTimeout: const Duration(seconds: 5));
      rig.live.forbidNextCreates = 1;
      rig.radio.publishGate = Completer<void>();
      Future<void>.delayed(const Duration(milliseconds: 20), () {
        rig.radio.publishGate!.complete();
      });
      final r = await rig.c.send(_req);
      expect(r.outcome, SosSendOutcome.synced);
      expect(rig.radio.published, hasLength(2));
      expect(rig.radio.completionOrder, [
        rig.live.createdIds[0],
        rig.live.createdIds[1],
      ], reason: 'the first publish finished before the fresh one started');
      expect(
        rig.radio.stopped,
        contains(rig.live.createdIds[0]),
        reason: 'the dead id is taken off the air',
      );
    });

    test('create 403 on a background retry: fresh credentials once', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      final first = await rig.c.send(_req);
      expect(first.outcome, SosSendOutcome.bluetoothOnly);
      rig.live.offline = false;
      rig.live.forbidNextCreates = 1;
      await rig.c.retryTick();
      final fresh = rig.live.createdIds.last;
      expect(fresh, isNot(first.clientSosId));
      expect(rig.state.active!.clientSosId, fresh);
      expect(rig.state.active!.id, startsWith('srv-'));
      expect(rig.state.failed, isFalse);
      expect(rig.radio.published.last.clientSosId, fresh);
    });

    test(
      'a refused fresh id on a retry shows the failure card and stops',
      () async {
        final rig = Rig.make();
        rig.live.offline = true;
        await rig.c.send(_req);
        rig.live.offline = false;
        rig.live.forbidNextCreates = 2;
        await rig.c.retryTick();
        expect(rig.state.failed, isTrue);
        final creates = rig.live.createdIds.length;
        await rig.c.retryTick();
        expect(rig.live.createdIds.length, creates);
      },
    );
  });

  group('A - a cancel never loses the race with a create', () {
    test('cancel during an in-flight create resolves after it lands', () async {
      final rig = Rig.make();
      rig.live.createGate = Completer<void>();
      final sending = rig.c.send(_req);
      while (rig.live.count('create:') == 0) {
        await _settle();
      }
      final cancelling = rig.c.cancel();
      expect(rig.state.active, isNull, reason: 'the banner clears at once');
      await _settle();
      expect(
        rig.live.calls.where((c) => !c.startsWith('create')),
        isEmpty,
        reason: 'no resolve/relay-resolve while the create is on the wire',
      );
      rig.live.createGate!.complete();
      await sending;
      await cancelling;
      expect(rig.live.records.values.single.status, 'resolved');
      expect(rig.state.active, isNull);
      expect(rig.outbox.myPendingSos, isNull);
      expect(rig.outbox.pendingResolves, isEmpty);
      expect(rig.radio.resolved, hasLength(1));
    });

    test('a create that lands after the server tombstoned the id stays '
        'resolved', () async {
      final rig = Rig.make(requestTimeout: const Duration(milliseconds: 60));
      rig.live.createGate = Completer<void>();
      final sent = await rig.c.send(_req); // create hangs -> timeout
      expect(sent.outcome, SosSendOutcome.bluetoothOnly);
      await rig.c.cancel(); // relay-resolve: unseen id -> 200 tombstoned
      expect(
        rig.outbox.pendingResolves,
        isEmpty,
        reason: 'tombstone = success',
      );
      rig.live.createGate!.complete(); // the stalled create commits late
      await _settle();
      expect(rig.live.records[sent.clientSosId]!.status, 'resolved');
      expect(rig.state.active, isNull);
    });
  });

  group('B - the outbox keys everything by clientSosId', () {
    test('a new SOS keeps the older pending cancel; its completion does not '
        'clear the new SOS', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      final first = await rig.c.send(_req);
      await rig.c.cancel();
      final second = await rig.c.send(_req);
      expect(second.clientSosId, isNot(first.clientSosId));
      expect(rig.outbox.pendingResolves.map((r) => r.clientSosId), [
        first.clientSosId,
      ]);
      expect(rig.outbox.myPendingSos!.clientSosId, second.clientSosId);

      rig.live.offline = false;
      await rig.c.retryTick();
      expect(rig.outbox.pendingResolves, isEmpty);
      expect(rig.outbox.myPendingSos!.clientSosId, second.clientSosId);
      expect(rig.outbox.myPendingSos!.needsServerCreateOrClaim, isFalse);
      expect(rig.state.active!.clientSosId, second.clientSosId);
      expect(rig.live.records[second.clientSosId]!.status, 'active');
    });

    test('mark / clear with another clientSosId is a no-op', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      final sent = await rig.c.send(_req);
      await rig.outbox.markMySosSyncedOnline(
        clientSosId: 'ffffffffffffffff',
        serverSosId: 'x',
      );
      await rig.outbox.clearMyPendingSos(clientSosId: 'ffffffffffffffff');
      await rig.outbox.markMySosCreateRejected(clientSosId: 'ffffffffffffffff');
      final slot = rig.outbox.myPendingSos!;
      expect(slot.clientSosId, sent.clientSosId);
      expect(slot.serverSosId, isNull);
      expect(slot.needsServerCreateOrClaim, isTrue);
      expect(
        await rig.outbox.moveMySosToPendingResolve(
          clientSosId: 'ffffffffffffffff',
        ),
        isNull,
      );
      expect(rig.outbox.myPendingSos, isNotNull);
    });
  });

  group('C - server-resolved stops the Bluetooth advert', () {
    test(
      'observeServerMine(resolved) clears slot, banner and advert',
      () async {
        final rig = Rig.make();
        final sent = await rig.c.send(_req);
        expect(rig.radio.published, isNotEmpty);
        await rig.c.observeServerMine(
          clientSosId: sent.clientSosId,
          status: 'resolved',
        );
        expect(rig.state.active, isNull);
        expect(rig.outbox.myPendingSos, isNull);
        expect(rig.radio.stopped, [sent.clientSosId]);
      },
    );
  });

  group('D - a cancelled SOS is never re-activated', () {
    test(
      'serverMine active after cancel -> resolve again, button free',
      () async {
        final rig = Rig.make();
        final sent = await rig.c.send(_req);
        rig.live.offline = true;
        await rig.c.cancel(); // resolve lost: stays pending
        expect(rig.outbox.pendingResolves, hasLength(1));
        rig.live.offline = false;
        await rig.c.observeServerMine(
          clientSosId: sent.clientSosId,
          status: 'active',
          server: SosAlertModel(
            id: 'srv-${sent.clientSosId}',
            clientSosId: sent.clientSosId,
            lat: 1,
            lon: 1,
            isMine: true,
          ),
        );
        expect(rig.state.active, isNull);
        expect(rig.live.records[sent.clientSosId]!.status, 'resolved');
        expect(rig.live.count('resolve:'), 2);
        expect(rig.outbox.isSosCancelled(sent.clientSosId), isTrue);
        final next = await rig.c.send(_req);
        expect(next.clientSosId, isNot(sent.clientSosId));
        expect(rig.state.active!.clientSosId, next.clientSosId);
      },
    );

    test('the cancelled ids survive an app restart', () async {
      final dir = Directory.systemTemp.createTempSync('sos_owner_c');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/o.json');
      final a = Rig.make(file: file);
      final sent = await a.c.send(_req);
      await a.c.cancel();
      a.container.dispose();
      final b = Rig.make(file: file);
      await b.c.ready;
      await b.c.observeServerMine(
        clientSosId: sent.clientSosId,
        status: 'active',
        server: SosAlertModel(
          id: 'srv-${sent.clientSosId}',
          clientSosId: sent.clientSosId,
          lat: 1,
          lon: 1,
          isMine: true,
        ),
      );
      expect(b.state.active, isNull);
    });
  });

  group('E - the owner alert is never pruned by the phone clock', () {
    test('after 6 h of real time banner, slot and advert stay', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      expect(rig.state.active, isNotNull);
      rig.clock.now = rig.clock.now.add(const Duration(hours: 6, minutes: 1));
      await rig.c.retryTick();
      expect(rig.state.active, isNotNull);
      expect(rig.outbox.myPendingSos, isNotNull);
      expect(rig.radio.stopped, isNot(contains(sent.clientSosId)));
    });
  });

  group('F - send never throws, never sticks on submitting', () {
    test('a failing device token ends in the failure card', () async {
      final rig = Rig.make();
      rig.live.tokenFails = true;
      final r = await rig.c.send(_req);
      expect(r.outcome, SosSendOutcome.failed);
      expect(rig.state.failed, isTrue);
      expect(rig.state.submitting, isFalse);
      expect(rig.state.active, isNull);
    });
  });

  group('G - 403 is final', () {
    test('create 403 (every id refused): failure card, one fresh resend, no '
        'further retry', () async {
      final rig = Rig.make();
      rig.live.createError = _http(403);
      final r = await rig.c.send(_req);
      expect(r.outcome, SosSendOutcome.rejected);
      expect(rig.state.failed, isTrue);
      expect(rig.state.submitting, isFalse);
      expect(rig.c.debugRetryTimer?.isActive ?? false, isFalse);
      await rig.c.retryTick();
      await rig.c.retryTick();
      expect(rig.live.count('create:'), 2, reason: 'original + one fresh id');
    });

    test('resolve 403: the pending resolve is dropped', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      rig.live.resolveError = _http(403);
      await rig.c.cancel();
      expect(rig.outbox.pendingResolves, isEmpty);
      await rig.c.retryTick();
      expect(rig.live.count('resolve:'), 1);
      expect(rig.c.debugRetryTimer?.isActive ?? false, isFalse);
    });
  });

  group('H - one owner, one queue', () {
    test(
      'concurrent ticks / observations / radio changes never double-send',
      () async {
        final rig = Rig.make();
        rig.live.offline = true;
        final sent = await rig.c.send(_req);
        expect(rig.live.count('create:'), 1);
        rig.live
          ..offline = false
          ..createGate = Completer<void>();
        final ticks = [
          rig.c.retryTick(),
          rig.c.retryTick(),
          rig.c.observeServerMine(
            clientSosId: sent.clientSosId,
            status: 'active',
          ),
          rig.c.radioChanged(),
        ];
        await _settle();
        expect(rig.live.count('create:'), 2, reason: 'one retry in flight');
        rig.live.createGate!.complete();
        await Future.wait(ticks);
        expect(rig.live.count('create:'), 2);
        expect(rig.state.active!.id, 'srv-${sent.clientSosId}');
      },
    );

    test('only the controller touches the my-SOS outbox and the server', () {
      final nav = <String>[
        File('lib/routes/navigation_screen.dart').readAsStringSync(),
        for (final f in Directory('lib/services/navigation').listSync())
          if (f is File && f.path.endsWith('.dart')) f.readAsStringSync(),
      ].join('\n');
      for (final banned in [
        'triggerSos(',
        'updateSosStatus(',
        'myPendingSos',
        'markMySos',
        'setMyPendingSos',
        'clearMyPendingSos',
        'SosSender(',
        '_sosSendInFlight',
      ]) {
        expect(nav.contains(banned), isFalse, reason: banned);
      }
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        if (f.path.contains('/services/sos/') ||
            f.path.endsWith('sos_crypto_and_outbox.dart')) {
          continue;
        }
        final src = f.readAsStringSync();
        expect(
          src.contains('setMyPendingSos') || src.contains('moveMySosToPending'),
          isFalse,
          reason: f.path,
        );
      }
    });
  });

  group('I - outside navigation the server resolve is noticed', () {
    test('the poll runs while a synced alert exists and clears it', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      expect(rig.c.debugRetryTimer?.isActive, isTrue);
      await rig.c.retryTick();
      expect(rig.live.count('poll'), 0, reason: 'not due yet');
      rig.clock.now = rig.clock.now.add(const Duration(seconds: 61));
      await rig.c.retryTick();
      expect(rig.live.count('poll'), 1);
      expect(rig.state.active, isNotNull);

      rig.live.records[sent.clientSosId]!.status = 'resolved';
      await rig.c.retryTick(forcePoll: true);
      expect(rig.state.active, isNull);
      expect(rig.radio.stopped, contains(sent.clientSosId));
      expect(rig.outbox.myPendingSos, isNull);
      expect(rig.c.debugRetryTimer?.isActive ?? false, isFalse);
      final next = await rig.c.send(_req);
      expect(next.clientSosId, isNot(sent.clientSosId));
    });

    test('a network error while polling keeps the alert', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      rig.live.offline = true;
      await rig.c.retryTick(forcePoll: true);
      expect(rig.state.active, isNotNull);
    });
  });

  group('J - restart restores the real Bluetooth state', () {
    for (final ok in [true, false]) {
      test(
        'restore re-publishes; viaBluetooth == publish result ($ok)',
        () async {
          final dir = Directory.systemTemp.createTempSync('sos_owner_j');
          addTearDown(() => dir.deleteSync(recursive: true));
          final file = File('${dir.path}/o.json');
          final live = FakeLive()..offline = true;
          final a = Rig.make(file: file, live: live);
          final sent = await a.c.send(_req);
          a.container.dispose();

          final radio = FakeRadio(ok: ok);
          final b = Rig.make(file: file, live: live, radio: radio);
          await b.c.ready;
          expect(radio.published.single.clientSosId, sent.clientSosId);
          expect(b.state.active!.viaBluetooth, ok);
          expect(b.c.debugRetryTimer?.isActive, isTrue);
        },
      );
    }

    test('a later confirmed create clears the failure card', () async {
      final rig = Rig.make(radio: FakeRadio(ok: false));
      rig.live.offline = true;
      final r = await rig.c.send(_req);
      expect(r.outcome, SosSendOutcome.failed);
      expect(rig.state.failed, isTrue);
      rig.live.offline = false;
      await rig.c.retryTick();
      expect(rig.state.failed, isFalse);
      expect(rig.state.active!.id, 'srv-${r.clientSosId}');
    });

    test('viaBluetooth after a synced send comes from the radio', () async {
      final rig = Rig.make(radio: FakeRadio(ok: false));
      final r = await rig.c.send(_req);
      expect(r.outcome, SosSendOutcome.synced);
      expect(rig.state.active!.viaBluetooth, isFalse);
    });
  });

  group('C2 - the engine really stops the advert', () {
    test(
      'stopLocalSosAlert drops the frame, only for the matching id',
      () async {
        final engine = BleMeshEngine(isSupportedPlatform: false);
        addTearDown(engine.dispose);
        final creds = SosOriginCredentials.mint(_token);
        await engine.publishLocalSosAlert(
          BleSosAlertPacket(
            clientSosId: creds.clientSosId,
            sosClaimHash: creds.sosClaimHash,
            reason: SosReason.lost,
            isStationary: false,
            lat: 45.5,
            lon: 25.2,
            eleM: 1000,
            createdEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
            shortMsg: 'x',
          ),
        );
        expect(engine.hasLocalSosAlertFrame, isTrue);
        await engine.stopLocalSosAlert(clientSosId: 'ffffffffffffffff');
        expect(engine.hasLocalSosAlertFrame, isTrue);
        await engine.stopLocalSosAlert(clientSosId: creds.clientSosId);
        expect(engine.hasLocalSosAlertFrame, isFalse);
      },
    );
  });

  group('L - send and cancel never wait behind background work', () {
    test('send during an in-flight pending-cancel tick starts BLE and shows '
        'submitting within 1 s', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      await rig.c.send(_req);
      await rig.c.cancel(); // resolve owed, offline
      expect(rig.outbox.pendingResolves, hasLength(1));
      rig.live
        ..offline = false
        ..resolveGate =
            Completer<void>() // the tick's resolve hangs
        ..createGate = Completer<void>(); // keep the new send in flight
      final tick = rig.c.retryTick();
      await _settle();
      expect(rig.live.count('relay-resolve:'), 2, reason: 'tick in flight');
      final before = rig.radio.published.length;

      final sw = Stopwatch()..start();
      final sending = rig.c.send(_req);
      expect(rig.state.submitting, isTrue);
      while (rig.radio.published.length == before) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
      }
      expect(rig.state.submitting, isTrue);
      expect(rig.state.active, isNotNull);

      rig.live.resolveGate!.complete();
      rig.live.createGate!.complete();
      await sending;
      await tick;
      expect(rig.state.submitting, isFalse);
    });

    test('cancel is on disk before it returns and a hung tick does not delay '
        'the advert stop', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      rig.live.resolveGate = Completer<void>();
      final tick = rig.c.retryTick(forcePoll: true);
      final cancelling = rig.c.cancel();
      // Synchronously durable: no await between cancel() and the file read.
      final json = jsonDecode(rig.file.readAsStringSync()) as Map;
      expect(json.containsKey('myPendingSos'), isFalse);
      expect(json['cancelledSosIds'], contains(sent.clientSosId));
      expect(json['pendingSosResolves'], hasLength(1));
      await _settle();
      expect(rig.radio.resolved, [sent.clientSosId]);
      rig.live.resolveGate!.complete();
      await cancelling;
      await tick;
      expect(rig.outbox.pendingResolves, isEmpty);
    });
  });

  group('M - server contract', () {
    test(
      'resolve 404 from the relay is malformed: logged and dropped',
      () async {
        final rig = Rig.make();
        rig.live.offline = true;
        await rig.c.send(_req);
        rig.live
          ..offline = false
          ..relayError = _http(404);
        await rig.c.cancel();
        expect(rig.outbox.pendingResolves, isEmpty);
      },
    );

    test(
      'a resolve that hits a network error stays queued and is retried',
      () async {
        final rig = Rig.make();
        rig.live.offline = true;
        await rig.c.send(_req);
        await rig.c.cancel();
        expect(rig.outbox.pendingResolves, hasLength(1));
        rig.live.offline = false;
        await rig.c.retryTick();
        expect(rig.outbox.pendingResolves, isEmpty);
      },
    );

    test(
      'the poll reads /live/sos/mine; a resolved entry ends the alert',
      () async {
        final rig = Rig.make();
        final sent = await rig.c.send(_req);
        rig.live.records[sent.clientSosId]!.status = 'cancelled';
        await rig.c.retryTick(forcePoll: true);
        expect(rig.live.calls, contains('poll'));
        expect(rig.state.active, isNull);
        expect(rig.outbox.myPendingSos, isNull);
      },
    );

    test('a 503 from /live/sos/mine keeps the alert', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      rig.live.mineError = _http(503);
      await rig.c.retryTick(forcePoll: true);
      expect(rig.state.active, isNotNull);
      expect(rig.outbox.myPendingSos, isNotNull);
      expect(rig.radio.stopped, isEmpty);
    });

    test('a cancelled id is never re-adopted from the server', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      await rig.c.cancel();
      await rig.c.observeServerMine(
        clientSosId: sent.clientSosId,
        status: 'active',
        server: SosAlertModel(
          id: 'srv-${sent.clientSosId}',
          clientSosId: sent.clientSosId,
          lat: 1,
          lon: 1,
          isMine: true,
        ),
      );
      expect(rig.state.active, isNull);
    });

    test('a tombstoned create answer (no sos object) is parsed', () {
      final m = SosAlertModel.fromJson(<String, dynamic>{
        'status': 'resolved',
        'tombstoned': true,
      });
      expect(m.status, 'resolved');
    });
  });

  group('N - restore, stale send, timers', () {
    test('a 403-rejected SOS restored after restart shows the failure card '
        'and allows a new send', () async {
      final dir = Directory.systemTemp.createTempSync('sos_owner_n');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/o.json');
      final live = FakeLive()..createError = _http(403);
      final a = Rig.make(file: file, live: live);
      await a.c.send(_req);
      a.container.dispose();

      final b = Rig.make(file: file, live: live);
      await b.c.ready;
      expect(b.state.active, isNotNull);
      expect(b.state.failed, isTrue);
      expect(b.c.debugRetryTimer?.isActive ?? false, isFalse);

      live.createError = null;
      final r = await b.c.send(_req);
      expect(r.outcome, SosSendOutcome.synced);
      expect(b.state.failed, isFalse);
    });

    test('cancelling a send that retries a server-resolved alert creates no '
        'fresh one', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      final first = await rig.c.send(_req);
      rig.live
        ..offline = false
        ..records[first.clientSosId] = _Rec(
          'srv-${first.clientSosId}',
          'resolved',
        )
        ..createGate = Completer<void>();
      final sending = rig.c.send(_req);
      while (rig.live.count('create:') < 2) {
        await _settle();
      }
      final cancelling = rig.c.cancel();
      rig.live.createGate!.complete();
      await sending;
      await cancelling;
      expect(rig.live.count('create:'), 2, reason: 'no fresh alert');
      expect(rig.state.active, isNull);
      expect(rig.outbox.myPendingSos, isNull);
    });

    test('operations do not reset the retry timer', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      final timer = rig.c.debugRetryTimer;
      expect(timer?.isActive, isTrue);
      for (var i = 0; i < 3; i++) {
        await rig.c.observeServerMine(clientSosId: 'ffffffffffffffff');
        await rig.c.radioChanged();
      }
      expect(identical(rig.c.debugRetryTimer, timer), isTrue);
    });
  });

  group('K - the freshest position wins', () {
    final now = DateTime.utc(2026, 1, 1, 12);
    test('a fresh raw fix beats an old navigation-start position', () {
      final choice = pickFreshestSosFix([
        SosFixCandidate(
          lat: 1,
          lon: 1,
          accuracy: 6,
          at: now.subtract(const Duration(seconds: 2)),
          isLive: true,
        ),
        SosFixCandidate(
          lat: 2,
          lon: 2,
          accuracy: 20,
          at: now.subtract(const Duration(hours: 3)),
        ),
      ], now: now)!;
      expect(choice.fix.lat, 1);
      expect(choice.isApproximate, isFalse);
    });

    test('a newer last-known beats the seed, flagged approximate when old', () {
      final choice = pickFreshestSosFix([
        SosFixCandidate(
          lat: 2,
          lon: 2,
          accuracy: 20,
          at: now.subtract(const Duration(hours: 3)),
        ),
        SosFixCandidate(
          lat: 3,
          lon: 3,
          accuracy: 12,
          at: now.subtract(const Duration(minutes: 10)),
        ),
      ], now: now)!;
      expect(choice.fix.lat, 3);
      expect(choice.isApproximate, isTrue);
    });

    test('an old seed alone is never reported as precise', () {
      final choice = pickFreshestSosFix([
        SosFixCandidate(
          lat: 2,
          lon: 2,
          accuracy: 5,
          at: now.subtract(const Duration(hours: 2)),
        ),
      ], now: now)!;
      expect(choice.isApproximate, isTrue);
    });

    test('unknown timestamps are the oldest; no candidates -> null', () {
      final choice = pickFreshestSosFix([
        const SosFixCandidate(lat: 9, lon: 9),
        SosFixCandidate(
          lat: 4,
          lon: 4,
          accuracy: 9,
          at: now.subtract(const Duration(seconds: 5)),
          isLive: true,
        ),
      ], now: now)!;
      expect(choice.fix.lat, 4);
      expect(pickFreshestSosFix(const []), isNull);
    });

    test('navigation resolves its position through pickFreshestSosFix', () {
      final nav = File(
        'lib/services/navigation/nav_sos_coordinator.dart',
      ).readAsStringSync();
      expect(nav.contains('pickFreshestSosFix'), isTrue);
    });
  });

  group('expiry is never a rescue', () {
    test('poll: `expired` keeps the slot, the advert and the alert; the '
        'banner state is "expired"', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      rig.live.records[sent.clientSosId]!.status = 'expired';
      await rig.c.retryTick(forcePoll: true);
      expect(rig.state.serverExpired, isTrue);
      expect(rig.state.active!.clientSosId, sent.clientSosId);
      expect(rig.state.failed, isFalse);
      expect(rig.outbox.myPendingSos, isNotNull);
      expect(rig.radio.stopped, isEmpty);
    });

    test('poll: missing from /mine is unknown - nothing changes', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      rig.live.records.remove(sent.clientSosId);
      await rig.c.retryTick(forcePoll: true);
      expect(rig.state.active, isNotNull);
      expect(rig.state.serverExpired, isFalse);
      expect(rig.outbox.myPendingSos, isNotNull);
      expect(rig.radio.stopped, isEmpty);
    });

    for (final status in ['resolved', 'cancelled']) {
      test(
        'poll: `$status` clears the slot, the banner and the advert',
        () async {
          final rig = Rig.make();
          final sent = await rig.c.send(_req);
          rig.live.records[sent.clientSosId]!.status = status;
          await rig.c.retryTick(forcePoll: true);
          expect(rig.state.active, isNull);
          expect(rig.outbox.myPendingSos, isNull);
          expect(rig.radio.stopped, contains(sent.clientSosId));
        },
      );
    }

    test('observeServerMine: `expired` keeps; an unknown status changes '
        'nothing', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      await rig.c.observeServerMine(
        clientSosId: sent.clientSosId,
        status: null,
      );
      expect(rig.state.active, isNotNull);
      expect(rig.state.serverExpired, isFalse);
      await rig.c.observeServerMine(
        clientSosId: sent.clientSosId,
        status: 'expired',
      );
      expect(rig.state.serverExpired, isTrue);
      expect(rig.radio.stopped, isEmpty);
    });

    test(
      'resend re-activates with the same id/claim and a fresh age',
      () async {
        final rig = Rig.make();
        final sent = await rig.c.send(_req);
        rig.live.records[sent.clientSosId]!.status = 'expired';
        await rig.c.retryTick(forcePoll: true);
        expect(rig.state.serverExpired, isTrue);
        rig.clock.now = rig.clock.now.add(const Duration(hours: 7));
        final before = rig.live.createdIds.length;
        await rig.c.resend();
        expect(rig.live.createdIds, hasLength(before + 1));
        expect(rig.live.createdIds.last, sent.clientSosId);
        expect(rig.live.createPacketAgeSecs.last ?? 0, 0);
        expect(rig.state.serverExpired, isFalse);
        expect(rig.state.active!.status, 'active');
        expect(rig.live.records[sent.clientSosId]!.status, 'active');
        expect(rig.outbox.myPendingSos!.clientSosId, sent.clientSosId);
      },
    );

    test('resend offline keeps "expired" and the tick retries it', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      rig.live.records[sent.clientSosId]!.status = 'expired';
      await rig.c.retryTick(forcePoll: true);
      rig.live.offline = true;
      await rig.c.resend();
      expect(rig.state.serverExpired, isTrue);
      rig.live.offline = false;
      await rig.c.retryTick();
      expect(rig.state.serverExpired, isFalse);
    });

    test('cancel stays available while expired', () async {
      final rig = Rig.make();
      final sent = await rig.c.send(_req);
      rig.live.records[sent.clientSosId]!.status = 'expired';
      await rig.c.retryTick(forcePoll: true);
      await rig.c.cancel();
      expect(rig.state.active, isNull);
      expect(rig.radio.resolved, contains(sent.clientSosId));
    });

    test('after a restart a stale slot answered `expired` keeps the advert '
        'and resends with a fresh age (same id)', () async {
      final dir = Directory.systemTemp.createTempSync('sos_stale');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/outbox.json');
      final live = FakeLive()..offline = true;
      final a = Rig.make(file: file, live: live);
      final sent = await a.c.send(_req);
      a.container.dispose();

      live.offline = false;
      live.createExpired = true;
      final clock = FakeClock()..now = DateTime.utc(2026, 1, 1, 12, 30);
      final b = Rig.make(file: file, live: live, clock: clock);
      await b.c.ready;
      await b.c.retryTick();
      expect(live.createPacketAgeSecs.last, 1800);
      expect(b.state.serverExpired, isTrue);
      expect(b.radio.stopped, isEmpty);
      expect(b.outbox.myPendingSos, isNotNull);

      live.createExpired = false;
      await b.c.resend();
      expect(live.createdIds.last, sent.clientSosId);
      expect(live.createPacketAgeSecs.last ?? 0, 0);
      expect(b.state.serverExpired, isFalse);
    });
  });

  group('keepalive', () {
    test('an active online alert sends an owner position at least every '
        '30 min, even when the phone did not move', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      await rig.c.retryTick();
      final base = rig.live.count('update:');
      for (var i = 0; i < 4; i++) {
        rig.clock.now = rig.clock.now.add(const Duration(minutes: 8));
        await rig.c.retryTick();
      }
      // 32 minutes passed: at least one keepalive, not one per tick.
      final sent = rig.live.count('update:') - base;
      expect(sent, inInclusiveRange(1, 2));
      rig.clock.now = rig.clock.now.add(const Duration(minutes: 40));
      final before = rig.live.count('update:');
      await rig.c.retryTick();
      expect(rig.live.count('update:'), before + 1);
    });

    test('no keepalive while offline; resumes when back online', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      await rig.c.retryTick();
      rig.container.read(onlineStatusProvider.notifier).markOffline();
      rig.clock.now = rig.clock.now.add(const Duration(hours: 1));
      final before = rig.live.count('update:');
      await rig.c.retryTick();
      expect(rig.live.count('update:'), before);
      rig.container.read(onlineStatusProvider.notifier).markOnline();
      await rig.c.retryTick();
      expect(rig.live.count('update:'), before + 1);
    });

    test(
      'a keepalive answered `expired` turns the banner into "expired"',
      () async {
        final rig = Rig.make();
        final sent = await rig.c.send(_req);
        await rig.c.retryTick();
        rig.live.records[sent.clientSosId]!.status = 'expired';
        rig.clock.now = rig.clock.now.add(const Duration(minutes: 40));
        await rig.c.retryTick();
        expect(rig.state.serverExpired, isTrue);
        expect(rig.radio.stopped, isEmpty);
      },
    );
  });

  group('owner packet stamps', () {
    test('position updates grow the stamp by > 30 s (mules drop closer '
        'ones), also after a backward clock correction', () async {
      final rig = Rig.make();
      await rig.c.send(_req);
      await rig.c.reportPosition(lat: 45.51, lon: 25.2);
      final s1 = rig.radio.published.last.createdEpochSec;
      rig.clock.now = rig.clock.now.add(const Duration(seconds: 5));
      await rig.c.reportPosition(lat: 45.52, lon: 25.2);
      final s2 = rig.radio.published.last.createdEpochSec;
      expect(s2, greaterThanOrEqualTo(s1 + 31));
      rig.clock.jump(const Duration(days: -1));
      await rig.c.reportPosition(lat: 45.53, lon: 25.2);
      expect(
        rig.radio.published.last.createdEpochSec,
        greaterThanOrEqualTo(s2 + 31),
      );
    });
  });

  group('tick re-run', () {
    test('a tick overtaken by a cancel is re-run afterwards (the pending '
        'resolve is retried at once, not 30 s later)', () async {
      final rig = Rig.make();
      rig.live.offline = true;
      await rig.c.send(_req);
      rig.live.createGate = Completer<void>();
      final tick = rig.c.retryTick();
      await _settle();
      expect(rig.live.count('create:'), 2, reason: 'tick is in its create');
      await rig.c.cancel(); // resolve fails (offline): stays pending
      expect(rig.outbox.pendingResolves, hasLength(1));
      rig.live.offline = false;
      rig.live.createError = _net();
      rig.live.createGate!.complete();
      await tick;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(rig.outbox.pendingResolves, isEmpty);
    });
  });

  group('relay queue cap', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('sos_cap'));
    tearDown(() => dir.deleteSync(recursive: true));

    String hex(int i) => i.toRadixString(16).padLeft(16, '0');

    test('stays at 200: uploaded-and-resolved first, then the active entry '
        'heard least recently', () async {
      var sec = 1767268800;
      final store = SosOutboxAndRelayStore(
        customFile: File('${dir.path}/o.json'),
        nowEpochSec: () => sec,
      );
      await store.ensureLoaded();
      Future<void> add(int i) async {
        sec += 1;
        await store.upsertRelayedAlert(
          clientSosId: hex(i + 1),
          sosClaimHash: hex(i + 5000),
          lat: 1,
          lon: 1,
          packetEpochSec: sec,
        );
      }

      for (var i = 0; i < 200; i++) {
        await add(i);
      }
      expect(store.relayQueue, hasLength(200));
      final c = SosOriginCredentials.mint(_token);
      sec += 1;
      await store.upsertRelayedAlert(
        clientSosId: c.clientSosId,
        sosClaimHash: c.sosClaimHash,
        lat: 1,
        lon: 1,
        packetEpochSec: sec,
      );
      // Full of fresh active alerts: the one heard least recently (hex(1))
      // makes room, the newcomer is stored.
      expect(store.relayQueue, hasLength(200), reason: 'capped on insert');
      expect(store.relayQueue.any((e) => e.clientSosId == hex(1)), isFalse);
      expect(
        store.relayQueue.any((e) => e.clientSosId == c.clientSosId),
        isTrue,
      );
      expect(
        await store.applyVerifiedResolution(
          clientSosId: c.clientSosId,
          sosRevealTokenHex: c.sosClaimSecret,
          resolvedEpochSec: sec + 1,
        ),
        isTrue,
      );
      await store.markRelayedUploaded(c.clientSosId, resolved: true);
      await add(200);
      expect(store.relayQueue, hasLength(200));
      expect(
        store.relayQueue.any((e) => e.clientSosId == c.clientSosId),
        isFalse,
        reason: 'uploaded-and-resolved is evicted first',
      );
      expect(
        store.relayQueue.any((e) => e.clientSosId == hex(2)),
        isTrue,
        reason: 'a fresh active entry survives while a done entry exists',
      );
      expect(
        store.relayQueue.any((e) => e.clientSosId == hex(201)),
        isTrue,
        reason: 'the newcomer is stored',
      );
    });
  });
}
