import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/clock_jump_guard.dart';

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

class _Clocks {
  DateTime wall = DateTime.utc(2026, 1, 1, 12);
  Duration mono = Duration.zero;

  /// Time passes: both clocks advance.
  void pass(Duration d) {
    wall = wall.add(d);
    mono += d;
  }

  /// The wall clock is set / corrected.
  void jump(Duration d) => wall = wall.add(d);

  int get sec => wall.millisecondsSinceEpoch ~/ 1000;

  ClockJumpGuard guard() =>
      ClockJumpGuard(wallClock: () => wall, monotonic: () => mono);
}

PendingMySosEntry _entry(SosOriginCredentials c, int createdSec) =>
    PendingMySosEntry(
      clientSosId: c.clientSosId,
      sosClaimSecret: c.sosClaimSecret,
      sosClaimHash: c.sosClaimHash,
      reason: SosReason.lost,
      lat: 45.5,
      lon: 25.2,
      createdEpochSec: createdSec,
    );

void main() {
  group('ClockJumpGuard', () {
    test('normal passage of time and small drift are not a jump', () {
      final k = _Clocks();
      final g = k.guard();
      k.pass(const Duration(minutes: 30));
      expect(g.check(), 0);
      k.jump(const Duration(seconds: 90));
      expect(g.check(), 0);
    });

    test('forward and backward jumps are reported once, in seconds', () {
      final k = _Clocks();
      final g = k.guard();
      k.pass(const Duration(minutes: 1));
      k.jump(const Duration(hours: 5));
      expect(g.check(), 5 * 3600);
      expect(g.check(), 0);
      k.pass(const Duration(minutes: 1));
      k.jump(const Duration(days: -1));
      expect(g.check(), -86400);
      expect(g.check(), 0);
    });

    test('a jump is measured against the passage of time since the check', () {
      final k = _Clocks();
      final g = k.guard();
      k.pass(const Duration(minutes: 10));
      k.jump(const Duration(hours: 1));
      k.pass(const Duration(minutes: 10));
      expect(g.check(), 3600);
    });
  });

  group('ClockJumpGuard with the native elapsed-since-boot clock', () {
    // A phone: the wall clock and the native clock (which counts sleep).
    late DateTime wall;
    late Duration boot;
    late bool channelUp;
    setUp(() {
      wall = DateTime.utc(2026, 1, 1, 12);
      boot = const Duration(hours: 5);
      channelUp = true;
    });

    ClockJumpGuard make() => ClockJumpGuard(
      wallClock: () => wall,
      elapsedSinceBoot: () async => channelUp ? boot : null,
    );

    /// Real time passes (the phone may sleep: both clocks advance).
    void pass(Duration d) {
      wall = wall.add(d);
      boot += d;
    }

    Future<int> sample(ClockJumpGuard g) async {
      await g.refresh();
      return g.check();
    }

    test('a 30 h sleep is not a jump: nothing is shifted', () async {
      final g = make();
      expect(await sample(g), 0, reason: 'first sample is the baseline');
      pass(const Duration(hours: 30)); // a Stopwatch would not count this
      expect(await sample(g), 0);
    });

    test('a real forward NTP correction is reported once', () async {
      final g = make();
      await sample(g);
      pass(const Duration(minutes: 10));
      wall = wall.add(const Duration(hours: 3)); // NTP fix, boot unchanged
      expect(await sample(g), 3 * 3600);
      expect(await sample(g), 0);
    });

    test('a backward correction is reported', () async {
      final g = make();
      await sample(g);
      pass(const Duration(minutes: 10));
      wall = wall.subtract(const Duration(days: 1));
      expect(await sample(g), -86400);
    });

    test('a reboot (elapsed restarts) is never corrected', () async {
      final g = make();
      await sample(g);
      pass(const Duration(hours: 2));
      // Rebooted 1 h ago-ish: the elapsed clock restarts from ~0; the wall
      // clock keeps going (and may differ from any projection).
      boot = const Duration(minutes: 3);
      wall = wall.add(const Duration(hours: 1));
      expect(await sample(g), 0);
      // And the baseline is the new boot: a later jump is measured on it.
      pass(const Duration(minutes: 20));
      expect(await sample(g), 0);
      wall = wall.add(const Duration(hours: 2));
      expect(await sample(g), 2 * 3600);
    });

    test('check() alone consumes no stale sample twice', () async {
      final g = make();
      await sample(g);
      pass(const Duration(minutes: 1));
      wall = wall.add(const Duration(hours: 1));
      await g.refresh();
      expect(g.check(), 3600);
      expect(g.check(), 0);
    });

    test('without the channel: a forward jump (or a long sleep) is ignored, '
        'a backward jump is corrected', () async {
      channelUp = false;
      final g = make();
      await sample(g);
      wall = wall.add(const Duration(hours: 30)); // sleep or NTP: unknowable
      expect(await sample(g), 0);
      wall = wall.subtract(const Duration(hours: 5));
      expect(await sample(g), -5 * 3600);
    });
  });

  group('the outbox follows a clock jump', () {
    late Directory dir;
    late File file;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('sos_jump');
      file = File('${dir.path}/outbox.json');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    SosOutboxAndRelayStore make(_Clocks k) => SosOutboxAndRelayStore(
      customFile: file,
      nowEpochSec: () => k.sec,
      clockGuard: k.guard(),
    );

    test('a mule whose clock jumps forward keeps its held packets and '
        'reports the true holding time', () async {
      final k = _Clocks();
      final store = make(k);
      final c = SosOriginCredentials.mint(_token);
      final kept = await store.upsertRelayedAlert(
        clientSosId: c.clientSosId,
        sosClaimHash: c.sosClaimHash,
        lat: 1,
        lon: 1,
        packetEpochSec: k.sec,
      );
      expect(kept, isNotNull);
      k.pass(const Duration(hours: 1));
      k.jump(const Duration(hours: 7));
      expect(store.relayQueue, hasLength(1), reason: 'not aged out');
      final json = store.relayQueue.single.toRelayApiJson(nowEpochSec: k.sec);
      expect(json['packetAgeSec'], inInclusiveRange(3590, 3610));
    });

    test('a backward correction keeps entries and their true age', () async {
      final k = _Clocks();
      final store = make(k);
      final c = SosOriginCredentials.mint(_token);
      await store.upsertRelayedAlert(
        clientSosId: c.clientSosId,
        sosClaimHash: c.sosClaimHash,
        lat: 1,
        lon: 1,
        packetEpochSec: k.sec,
      );
      k.pass(const Duration(hours: 1));
      k.jump(const Duration(days: -1));
      final json = store.relayQueue.single.toRelayApiJson(nowEpochSec: k.sec);
      expect(json['packetAgeSec'], inInclusiveRange(3590, 3610));
    });

    test('slot, pending cancels and the cancelled set are shifted and '
        'persisted; the last packet stamp is not', () async {
      final k = _Clocks();
      final store = make(k);
      await store.ensureLoaded();
      final a = SosOriginCredentials.mint(_token);
      final b = SosOriginCredentials.mint(_token);
      await store.setMyPendingSos(_entry(a, k.sec));
      await store.setMyPendingSos(_entry(b, k.sec)); // a -> pending resolve
      final created = k.sec;
      final stamp = await store.nextPacketStamp(k.sec + 100);
      expect(stamp, k.sec + 100);

      k.pass(const Duration(minutes: 5));
      k.jump(const Duration(hours: 3));
      expect(store.checkClock(), 3 * 3600);

      expect(store.myPendingSos!.createdEpochSec, created + 3 * 3600);
      expect(store.myPendingSos!.lastPacketEpochSec, stamp);
      final resolve = store.pendingResolves.single;
      expect(resolve.resolvedEpochSec, created + 3 * 3600);
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect(
        (json['myPendingSos'] as Map)['createdEpochSec'],
        created + 3 * 3600,
      );
      expect(
        ((json['cancelledSosIds'] as Map)[a.clientSosId] as int),
        created + 3 * 3600,
      );
    });

    test(
      'a pending cancel lives 24 h from the CANCEL, not the creation',
      () async {
        final k = _Clocks();
        final store = make(k);
        await store.ensureLoaded();
        final c = SosOriginCredentials.mint(_token);
        await store.setMyPendingSos(_entry(c, k.sec));
        k.pass(const Duration(hours: 7));
        await store.moveMySosToPendingResolve(clientSosId: c.clientSosId);
        k.pass(const Duration(hours: 20));
        expect(store.pendingResolves, hasLength(1));
        k.pass(const Duration(hours: 5));
        expect(store.pendingResolves, isEmpty);
      },
    );

    test('the owner slot is never aged out by the clock', () async {
      final k = _Clocks();
      final store = make(k);
      await store.ensureLoaded();
      final c = SosOriginCredentials.mint(_token);
      await store.setMyPendingSos(_entry(c, k.sec));
      k.pass(const Duration(hours: 30));
      expect(store.myPendingSos, isNotNull);
    });

    test(
      'nextPacketStamp is max(now, last + 31) and survives a reload',
      () async {
        final k = _Clocks();
        final store = make(k);
        await store.ensureLoaded();
        final c = SosOriginCredentials.mint(_token);
        await store.setMyPendingSos(_entry(c, k.sec));
        final s1 = await store.nextPacketStamp(k.sec);
        final s2 = await store.nextPacketStamp(k.sec);
        final s3 = await store.nextPacketStamp(k.sec - 86400);
        expect(s1, greaterThan(k.sec - 1));
        expect(s2, s1! + 31, reason: 'mules drop stamps < 30 s above the last');
        expect(s3, s2! + 31);
        final again = make(k);
        await again.ensureLoaded();
        expect(again.myPendingSos!.lastPacketEpochSec, s3);
      },
    );
  });

  group('L7 - the outbox file is unreadable (before first unlock)', () {
    late Directory dir;
    late File file;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('sos_l7');
      file = File('${dir.path}/outbox.json');
    });
    tearDown(() {
      Process.runSync('chmod', ['600', file.path]);
      dir.deleteSync(recursive: true);
    });

    Future<SosOriginCredentials> seedDiskSos() async {
      final c = SosOriginCredentials.mint(_token);
      final seed = SosOutboxAndRelayStore(customFile: file);
      await seed.ensureLoaded();
      await seed.setMyPendingSos(
        _entry(c, DateTime.now().millisecondsSinceEpoch ~/ 1000),
      );
      Process.runSync('chmod', ['000', file.path]);
      return c;
    }

    test('a cancel made while unloaded survives the load', () async {
      final z = await seedDiskSos();
      final store = SosOutboxAndRelayStore(customFile: file);
      await store.ensureLoaded();
      store.recordCancelSync(clientSosId: z.clientSosId);
      Process.runSync('chmod', ['600', file.path]);
      await store.ensureLoaded();

      expect(store.myPendingSos, isNull, reason: 'the cancelled SOS is gone');
      expect(store.isSosCancelled(z.clientSosId), isTrue);
      expect(store.pendingResolves.map((r) => r.clientSosId), [z.clientSosId]);
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect(json.containsKey('myPendingSos'), isFalse);
    });

    test('a new SOS made while unloaded queues a resolve for the older '
        'disk-resident active one', () async {
      final z = await seedDiskSos();
      final store = SosOutboxAndRelayStore(customFile: file);
      final a = SosOriginCredentials.mint(_token);
      await store.setMyPendingSos(
        _entry(a, DateTime.now().millisecondsSinceEpoch ~/ 1000),
      );
      Process.runSync('chmod', ['600', file.path]);
      await store.ensureLoaded();

      expect(store.myPendingSos?.clientSosId, a.clientSosId);
      expect(store.pendingResolves.map((r) => r.clientSosId), [z.clientSosId]);
      expect(store.isSosCancelled(z.clientSosId), isTrue);
    });

    test(
      'an unrelated cancel while unloaded does not touch the disk SOS',
      () async {
        final z = await seedDiskSos();
        final store = SosOutboxAndRelayStore(customFile: file);
        await store.markSosCancelled('0123456789abcdef');
        Process.runSync('chmod', ['600', file.path]);
        await store.ensureLoaded();
        expect(store.myPendingSos?.clientSosId, z.clientSosId);
        expect(store.pendingResolves, isEmpty);
      },
    );
  });
}
