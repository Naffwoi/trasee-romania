import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/sos_relay_flush.dart';
import 'package:hiiko/services/trail_live_service.dart';

const _id = '0123456789abcdef';
const _hash = 'fedcba9876543210';
const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

String _hex(int n) => n.toRadixString(16).padLeft(16, '0');

class _Live extends TrailLiveService {
  _Live()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://x.example/api/v1')),
        tokenLoader: () async => _token,
      );
  final List<Map<String, dynamic>> payloads = [];
  @override
  Future<SosAlertModel?> relaySos(Map<String, dynamic> relayPayload) async {
    payloads.add(relayPayload);
    return SosAlertModel(
      id: 'srv-1',
      clientSosId: relayPayload['clientSosId'] as String,
      lat: 1,
      lon: 1,
    );
  }
}

({SosOutboxAndRelayStore store, void Function(int) at}) _store() {
  final dir = Directory.systemTemp.createTempSync('sos_mule');
  addTearDown(() => dir.deleteSync(recursive: true));
  var now = 1700000000;
  final store = SosOutboxAndRelayStore(
    customFile: File('${dir.path}/o.json'),
    nowEpochSec: () => now,
  );
  return (store: store, at: (t) => now = t);
}

Future<RelayedSosEntry?> _hear(
  SosOutboxAndRelayStore s,
  int stamp, {
  String id = _id,
  String hash = _hash,
  double lat = 45.0,
}) => s.upsertRelayedAlert(
  clientSosId: id,
  sosClaimHash: hash,
  lat: lat,
  lon: 25.0,
  packetEpochSec: stamp,
);

void main() {
  const t0 = 1700000000;

  group('mule hears a newer stamp for a held entry', () {
    test('updates position and stamp, restarts the hold, re-uploads', () async {
      final h = _store();
      await _hear(h.store, 1000, lat: 45.0);
      await h.store.markRelayedUploaded(_id, serverSosId: 'srv-1');
      expect(h.store.pendingRelayUploads, isEmpty);

      h.at(t0 + 3600);
      final e = await _hear(h.store, 1100, lat: 45.5);
      expect(e!.lat, 45.5);
      expect(e.packetEpochSec, 1100);
      expect(e.receivedAtEpochSec, t0 + 3600);
      expect(e.uploadedActiveToServer, isFalse);
      expect(e.toRelayApiJson(nowEpochSec: t0 + 3600)['packetAgeSec'], 0);
    });

    test('same or older stamp changes nothing', () async {
      final h = _store();
      await _hear(h.store, 1000);
      h.at(t0 + 600);
      final e = await _hear(h.store, 1000, lat: 46.0);
      expect(e!.lat, 45.0);
      expect(e.receivedAtEpochSec, t0);
    });

    test('the hold is 24 h and a newer stamp restarts it', () async {
      final h = _store();
      await _hear(h.store, 1000);
      h.at(t0 + 23 * 3600);
      expect(h.store.relayQueue, hasLength(1));
      await _hear(h.store, 1100);
      h.at(t0 + 40 * 3600);
      expect(h.store.relayQueue, hasLength(1), reason: 'restarted at +23 h');
      h.at(t0 + 23 * 3600 + 24 * 3600 + 5);
      expect(h.store.relayQueue, isEmpty);
    });
  });

  group('re-upload rate limit (10 min per entry)', () {
    test('the first upload is immediate; updates wait 10 min', () async {
      final h = _store();
      await _hear(h.store, 1000);
      expect(h.store.pendingRelayUploads, hasLength(1));
      await h.store.markRelayedUploaded(_id, serverSosId: 'srv-1');

      h.at(t0 + 60);
      await _hear(h.store, 1100);
      expect(h.store.pendingRelayUploads, isEmpty);
      h.at(t0 + 599);
      expect(h.store.pendingRelayUploads, isEmpty);
      h.at(t0 + 600);
      expect(h.store.pendingRelayUploads, hasLength(1));
    });

    test('flusher sends a newer-stamp update for an uploaded entry', () async {
      final h = _store();
      final live = _Live();
      final flusher = SosRelayFlusher(
        now: () => DateTime.fromMillisecondsSinceEpoch(
          (h.store.relayQueue.isEmpty ? t0 : t0 + 700) * 1000,
          isUtc: true,
        ),
      );
      await _hear(h.store, 1000);
      await flusher.flush(store: h.store, service: live);
      expect(live.payloads, hasLength(1));
      h.at(t0 + 700);
      await _hear(h.store, 1100, lat: 45.7);
      await flusher.flush(store: h.store, service: live);
      expect(live.payloads, hasLength(2));
      expect(live.payloads.last['packetEpochSec'], 1100);
      expect(live.payloads.last['lat'], 45.7);
    });
  });

  group('relay queue eviction never drops a fresh active entry', () {
    test('full of fresh active entries: the least recently heard one makes '
        'room, the newcomer is kept', () async {
      final h = _store();
      for (var i = 0; i < SosOutboxAndRelayStore.kRelayQueueMax; i++) {
        await _hear(h.store, 1000 + i, id: _hex(i + 1), hash: _hex(i + 1000));
      }
      expect(
        h.store.relayQueue,
        hasLength(SosOutboxAndRelayStore.kRelayQueueMax),
      );
      await h.store.upsertRelayedAlert(
        clientSosId: _hex(9999),
        sosClaimHash: _hex(4242),
        lat: 1,
        lon: 1,
        packetEpochSec: 5,
      );
      // A flood can't lock a new SOS out: the newcomer is stored...
      expect(h.store.relayQueue.any((e) => e.clientSosId == _hex(9999)), true);
      expect(
        h.store.relayQueue,
        hasLength(SosOutboxAndRelayStore.kRelayQueueMax),
      );
      // ...and only the entry heard least recently (first, at t=1000) left.
      expect(h.store.relayQueue.any((e) => e.clientSosId == _hex(1)), false);
      for (var i = 1; i < SosOutboxAndRelayStore.kRelayQueueMax; i++) {
        expect(
          h.store.relayQueue.any((e) => e.clientSosId == _hex(i + 1)),
          isTrue,
          reason: 'active entry $i must stay',
        );
      }
    });

    test('a resolved entry is the victim when room is needed', () async {
      final h = _store();
      final secretHex = '00112233445566778899aabbccddeeff';
      final hashOfSecret = bytesToHexLower(
        computeSosClaimHashBytes(tryHexToBytes(secretHex)!),
      );
      await _hear(h.store, 10, id: _hex(1), hash: hashOfSecret);
      await h.store.applyVerifiedResolution(
        clientSosId: _hex(1),
        sosRevealTokenHex: secretHex,
        resolvedEpochSec: 20,
      );
      await h.store.markRelayedUploaded(_hex(1), resolved: true);
      for (var i = 1; i < SosOutboxAndRelayStore.kRelayQueueMax; i++) {
        await _hear(h.store, 1000 + i, id: _hex(i + 1), hash: _hex(i + 1000));
      }
      expect(
        h.store.relayQueue,
        hasLength(SosOutboxAndRelayStore.kRelayQueueMax),
      );
      final fresh = await _hear(h.store, 99999, id: _hex(777), hash: _hex(778));
      expect(fresh, isNotNull);
      expect(h.store.relayQueue.any((e) => e.clientSosId == _hex(1)), isFalse);
      expect(
        h.store.relayQueue,
        hasLength(SosOutboxAndRelayStore.kRelayQueueMax),
      );
    });
  });
}
