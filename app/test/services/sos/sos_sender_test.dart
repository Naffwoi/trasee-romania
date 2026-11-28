import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/sos_ble_broadcaster.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/sos/sos_sender.dart';
import 'package:hiiko/services/trail_live_service.dart';

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

class FakeSosAdapter implements HttpClientAdapter {
  FakeSosAdapter({this.failPosts = false});

  bool failPosts;
  final List<Map<String, dynamic>> posted = [];
  final List<String> patched = [];
  Completer<void>? holdPost;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'POST' && options.path == '/live/sos') {
      posted.add(Map<String, dynamic>.from(options.data as Map));
      if (holdPost != null) await holdPost!.future;
      if (failPosts) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      }
      return ResponseBody.fromString(
        jsonEncode(<String, Object?>{
          'id': 'srv-1',
          'status': 'active',
          'reason': 'other',
          'lat': options.data['lat'],
          'lon': options.data['lon'],
          'clientSosId': options.data['clientSosId'],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (options.method == 'PATCH') {
      patched.add(options.path);
      if (failPosts) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      }
      return ResponseBody.fromString(
        jsonEncode(<String, Object?>{
          'id': 'srv-1',
          'status': 'resolved',
          'lat': 1.0,
          'lon': 1.0,
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString('{}', 404);
  }

  @override
  void close({bool force = false}) {}
}

TrailLiveService makeService(FakeSosAdapter adapter) => TrailLiveService(
  dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
    ..httpClientAdapter = adapter,
  tokenLoader: () async => _token,
);

SosOutboxAndRelayStore makeOutbox() {
  final dir = Directory.systemTemp.createTempSync('sos_outbox_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  return SosOutboxAndRelayStore(customFile: File('${dir.path}/outbox.json'));
}

const _request = SosSendRequest(
  reason: SosReason.lost,
  message: 'm',
  requesterName: 'Ana',
  lat: 45.5,
  lon: 25.2,
  ele: 1800,
);

class _FakeBroadcaster extends SosBleBroadcaster {
  _FakeBroadcaster(this.ok);
  final bool ok;
  final published = <BleSosAlertPacket>[];
  @override
  Future<bool> publish(BleSosAlertPacket packet) async {
    published.add(packet);
    return ok;
  }

  @override
  Future<void> publishResolved(BleSosResolvedPacket packet) async {}
  @override
  Future<void> release() async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  test(
    'success registers with server, persists outbox, broadcasts BLE',
    () async {
      final adapter = FakeSosAdapter();
      final outbox = makeOutbox();
      final published = <BleSosAlertPacket>[];
      final sender = SosSender(
        outbox: outbox,
        liveService: () => makeService(adapter),
        deviceToken: () async => _token,
        publishBle: (p) async {
          published.add(p);
          return true;
        },
      );
      SosAlertModel? local;
      final result = await sender.send(_request, onLocal: (l) => local = l);

      expect(result.outcome, SosSendOutcome.synced);
      expect(local!.id, startsWith('local-'));
      expect(result.sos.id, 'srv-1');
      expect(result.sos.isMine, isTrue);
      expect(result.sos.localClaimSecret, isNotEmpty);
      expect(adapter.posted.single['clientSosId'], result.clientSosId);
      expect(adapter.posted.single['sosClaimSecret'], hasLength(32));
      expect(published.single.clientSosId, result.clientSosId);
      expect(outbox.myPendingSos!.serverSosId, 'srv-1');
      expect(outbox.myPendingSos!.needsServerCreateOrClaim, isFalse);
    },
  );

  test(
    'server failure with BLE running is bluetoothOnly, queued in outbox',
    () async {
      final adapter = FakeSosAdapter(failPosts: true);
      final outbox = makeOutbox();
      final sender = SosSender(
        outbox: outbox,
        liveService: () => makeService(adapter),
        deviceToken: () async => _token,
        publishBle: (_) async => true,
      );
      final result = await sender.send(_request);
      expect(result.outcome, SosSendOutcome.bluetoothOnly);
      expect(outbox.myPendingSos!.needsServerCreateOrClaim, isTrue);
    },
  );

  test('server failure and no BLE is a failed send', () async {
    final sender = SosSender(
      outbox: makeOutbox(),
      liveService: () => null,
      deviceToken: () async => _token,
      publishBle: (_) async => false,
    );
    final result = await sender.send(_request);
    expect(result.outcome, SosSendOutcome.failed);
  });

  test('a second send reuses the pending clientSosId', () async {
    final adapter = FakeSosAdapter(failPosts: true);
    final outbox = makeOutbox();
    final sender = SosSender(
      outbox: outbox,
      liveService: () => makeService(adapter),
      deviceToken: () async => _token,
      publishBle: (_) async => true,
    );
    final first = await sender.send(_request);
    final second = await sender.send(_request);
    expect(second.clientSosId, first.clientSosId);
  });

  test(
    'retryCreate claims an unsynced alert once the server is back',
    () async {
      final adapter = FakeSosAdapter(failPosts: true);
      final outbox = makeOutbox();
      final sender = SosSender(
        outbox: outbox,
        liveService: () => makeService(adapter),
        deviceToken: () async => _token,
        publishBle: (_) async => true,
      );
      await sender.send(_request);
      adapter.failPosts = false;
      final retry = await sender.retryCreate(outbox.myPendingSos!);
      expect(retry.verdict, SosServerVerdict.ok);
      expect(retry.server!.id, 'srv-1');
      expect(outbox.myPendingSos!.needsServerCreateOrClaim, isFalse);
    },
  );

  group('MySosController', () {
    ProviderContainer makeContainer(
      FakeSosAdapter adapter,
      _FakeBroadcaster ble,
    ) {
      final outbox = makeOutbox();
      final container = ProviderContainer(
        overrides: [
          sosOutboxProvider.overrideWithValue(outbox),
          sosBleBroadcasterProvider.overrideWithValue(ble),
          trailLiveServiceProvider.overrideWithValue(makeService(adapter)),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('double submit sends exactly one incident id', () async {
      final adapter = FakeSosAdapter()..holdPost = Completer<void>();
      final container = makeContainer(adapter, _FakeBroadcaster(true));
      final c = container.read(mySosProvider.notifier);
      final a = c.send(_request);
      final b = c.send(_request);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      adapter.holdPost!.complete();
      final ra = await a;
      final rb = await b;
      expect(rb.clientSosId, ra.clientSosId);
      expect(adapter.posted, hasLength(1));
      expect(container.read(mySosProvider).active!.id, 'srv-1');
      expect(container.read(mySosProvider).failed, isFalse);
    });

    test(
      'failure sets the persistent failed flag; dismiss clears it',
      () async {
        final adapter = FakeSosAdapter(failPosts: true);
        final container = makeContainer(adapter, _FakeBroadcaster(false));
        final c = container.read(mySosProvider.notifier);
        final r = await c.send(_request);
        expect(r.outcome, SosSendOutcome.failed);
        expect(container.read(mySosProvider).failed, isTrue);
        c.dismissFailure();
        expect(container.read(mySosProvider).failed, isFalse);
      },
    );

    test('cancel clears the alert and resolves on the server', () async {
      final adapter = FakeSosAdapter();
      final container = makeContainer(adapter, _FakeBroadcaster(true));
      final c = container.read(mySosProvider.notifier);
      await c.send(_request);
      expect(container.read(mySosProvider).active, isNotNull);
      await c.cancel();
      expect(container.read(mySosProvider).active, isNull);
      expect(adapter.patched, ['/live/sos/srv-1']);
      expect(container.read(sosOutboxProvider).myPendingSos, isNull);
    });
  });

  test(
    'item 3: the local alert claims no Bluetooth until the radio confirms it',
    () async {
      final adapter = FakeSosAdapter()..holdPost = Completer<void>();
      final outbox = makeOutbox();
      final bleGate = Completer<bool>();
      final sender = SosSender(
        outbox: outbox,
        liveService: () => makeService(adapter),
        deviceToken: () async => _token,
        publishBle: (p) => bleGate.future,
      );
      SosAlertModel? local;
      final ble = <bool>[];
      final sending = sender.send(
        _request,
        onLocal: (l) => local = l,
        onBle: (cid, on) => ble.add(on),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(local, isNotNull);
      expect(local!.viaBluetooth, isFalse, reason: 'nothing confirmed yet');
      expect(ble, isEmpty);
      bleGate.complete(true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ble, [true], reason: 'reported as soon as the radio confirms');
      adapter.holdPost!.complete();
      final result = await sending;
      expect(result.sos.viaBluetooth, isTrue);
    },
  );

  test('item 3: a radio that fails reports false through onBle', () async {
    final adapter = FakeSosAdapter(failPosts: true);
    final sender = SosSender(
      outbox: makeOutbox(),
      liveService: () => makeService(adapter),
      deviceToken: () async => _token,
      publishBle: (p) async => false,
    );
    final ble = <bool>[];
    final result = await sender.send(_request, onBle: (cid, on) => ble.add(on));
    expect(ble, [false]);
    expect(result.outcome, SosSendOutcome.failed);
  });

  test(
    'S0-2: SOS with no position still broadcasts BLE and posts location: null to server',
    () async {
      final adapter = FakeSosAdapter();
      final outbox = makeOutbox();
      final published = <BleSosAlertPacket>[];
      final sender = SosSender(
        outbox: outbox,
        liveService: () => makeService(adapter),
        deviceToken: () async => _token,
        publishBle: (p) async {
          published.add(p);
          return true;
        },
      );

      final result = await sender.send(
        const SosSendRequest(
          reason: SosReason.lost,
          message: 'Fără GPS',
          requesterName: 'Elena',
          trailId: 'trail-1',
        ),
      );

      expect(result.outcome, SosSendOutcome.synced);
      expect(published, hasLength(1));
      expect(published.single.clientSosId, result.clientSosId);
      expect(published.single.hasLocation, isFalse);
      expect(adapter.posted, hasLength(1));
      expect(adapter.posted.single.containsKey('location'), isTrue);
      expect(adapter.posted.single['location'], isNull);
      expect(adapter.posted.single.containsKey('lat'), isFalse);
      expect(adapter.posted.single.containsKey('lon'), isFalse);
      expect(outbox.myPendingSos!.hasLocation, isFalse);
    },
  );
}
