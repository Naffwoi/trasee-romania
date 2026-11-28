import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/sos_relay_flush.dart';
import 'package:hiiko/services/trail_live_service.dart';

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

DioException _http(int status, {Map<String, List<String>>? headers}) {
  final ro = RequestOptions(path: '/live/sos/relay');
  return DioException(
    requestOptions: ro,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(
      requestOptions: ro,
      statusCode: status,
      headers: Headers.fromMap(headers ?? const {}),
    ),
  );
}

class _Live extends TrailLiveService {
  _Live()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1')),
        tokenLoader: () async => _token,
      );

  final Map<String, Object> answers = <String, Object>{};
  final List<String> calls = <String>[];
  final List<Map<String, dynamic>> payloads = <Map<String, dynamic>>[];

  @override
  Future<SosAlertModel?> relaySos(Map<String, dynamic> relayPayload) async {
    final cid = relayPayload['clientSosId'] as String;
    calls.add(cid);
    payloads.add(relayPayload);
    final a = answers[cid];
    if (a is Exception) throw a;
    if (a is SosAlertModel) return a;
    return null;
  }
}

String _id(int n) => n.toRadixString(16).padLeft(16, '0');

void main() {
  late Directory dir;
  late SosOutboxAndRelayStore store;
  late _Live live;
  late DateTime now;
  late SosRelayFlusher flusher;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('sos_relay');
    store = SosOutboxAndRelayStore(customFile: File('${dir.path}/o.json'));
    await store.ensureLoaded();
    live = _Live();
    now = DateTime.utc(2026, 1, 1, 12);
    flusher = SosRelayFlusher(now: () => now);
    for (var i = 1; i <= 4; i++) {
      await store.upsertRelayedAlert(
        clientSosId: _id(i),
        sosClaimHash: _id(100 + i),
        reason: SosReason.lost,
        message: 'm',
        requesterName: 'r',
        lat: 45,
        lon: 25,
        ele: 1000,
        packetEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        hopCount: 1,
      );
    }
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> flush() => flusher.flush(store: store, service: live);

  List<String> pending() =>
      store.pendingRelayUploads.map((e) => e.clientSosId).toList();

  test('403 is dropped from the queue and never retried', () async {
    live.answers[_id(1)] = _http(403);
    await flush();
    expect(pending(), isEmpty, reason: 'others uploaded, 403 dropped');
    live.calls.clear();
    await flush();
    expect(live.calls, isEmpty);
  });

  test('a server answer of expired / resolved counts as done', () async {
    live.answers[_id(1)] = const SosAlertModel(
      id: 'srv-1',
      status: 'resolved',
      lat: 0,
      lon: 0,
    );
    // `{"status":"expired"}` has no id: relaySos returns null.
    await flush();
    expect(pending(), isEmpty);
    expect(live.calls, hasLength(4));
  });

  test('429 stops the flush and backs off; resumes after the pause', () async {
    live.answers[_id(2)] = _http(
      429,
      headers: {
        'retry-after': ['120'],
      },
    );
    await flush();
    expect(live.calls, [_id(1), _id(2)], reason: 'stopped at the 429');
    expect(pending(), [_id(2), _id(3), _id(4)]);
    expect(flusher.backingOff, isTrue);
    live.calls.clear();
    await flush();
    expect(live.calls, isEmpty, reason: 'still backing off');
    now = now.add(const Duration(seconds: 121));
    live.answers.remove(_id(2));
    await flush();
    expect(pending(), isEmpty);
  });

  test('network errors and 5xx keep the entry', () async {
    live.answers[_id(1)] = DioException(
      requestOptions: RequestOptions(path: '/x'),
      type: DioExceptionType.connectionError,
    );
    live.answers[_id(2)] = _http(503);
    await flush();
    expect(pending(), [_id(1), _id(2)]);
    expect(flusher.backingOff, isFalse);
  });

  test('a relay carries the age on the mule clock, never the originator '
      'timestamp', () async {
    final store2 = SosOutboxAndRelayStore(
      customFile: File('${dir.path}/o2.json'),
      nowEpochSec: () => 1000000,
    );
    await store2.ensureLoaded();
    await store2.upsertRelayedAlert(
      clientSosId: _id(9),
      sosClaimHash: _id(109),
      reason: SosReason.lost,
      message: 'm',
      requesterName: 'r',
      lat: 45,
      lon: 25,
      ele: 1000,
      // Originator clock 9 h behind: must not matter.
      packetEpochSec: 1000000 - 9 * 3600,
      hopCount: 1,
    );
    final mule = DateTime.fromMillisecondsSinceEpoch(
      (1000000 + 120) * 1000,
      isUtc: true,
    );
    await SosRelayFlusher(now: () => mule).flush(store: store2, service: live);
    expect(live.payloads.single['packetAgeSec'], 120);
  });
}
