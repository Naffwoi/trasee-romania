import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:hiiko/components/navigation/my_sos_overlay.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/sos_ble_broadcaster.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/sos/sos_location.dart';
import 'package:hiiko/services/sos/sos_sender.dart';
import 'package:hiiko/services/trail_live_service.dart';

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

class _Server implements HttpClientAdapter {
  bool offline = false;
  bool hang = false;
  Completer<void>? gate;
  final Set<String> resolvedOnServer = {};
  final List<Map<String, dynamic>> posted = [];
  final List<Map<String, dynamic>> patched = [];
  final List<Map<String, dynamic>> relayed = [];

  ResponseBody _json(Object body) => ResponseBody.fromString(
    jsonEncode(body),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (hang) await Completer<void>().future;
    if (gate != null) await gate!.future;
    if (offline) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    final data = options.data is Map
        ? Map<String, dynamic>.from(options.data as Map)
        : <String, dynamic>{};
    if (options.method == 'POST' && options.path == '/live/sos') {
      posted.add(data);
      final cid = data['clientSosId'] as String;
      return _json(<String, Object?>{
        'id': 'srv-$cid',
        'status': resolvedOnServer.contains(cid) ? 'resolved' : 'active',
        'reason': 'other',
        'lat': data['lat'],
        'lon': data['lon'],
        'clientSosId': cid,
      });
    }
    if (options.method == 'POST' && options.path == '/live/sos/relay') {
      relayed.add(data);
      return _json(<String, Object?>{});
    }
    if (options.method == 'PATCH') {
      patched.add(<String, dynamic>{...data, 'path': options.path});
      return _json(<String, Object?>{
        'id': 'x',
        'status': 'resolved',
        'lat': 1.0,
        'lon': 1.0,
      });
    }
    return ResponseBody.fromString('{}', 404);
  }

  @override
  void close({bool force = false}) {}
}

TrailLiveService _service(_Server s) => TrailLiveService(
  dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
    ..httpClientAdapter = s,
  tokenLoader: () async => _token,
);

File _outboxFile() {
  final dir = Directory.systemTemp.createTempSync('sos_safety');
  addTearDown(() => dir.deleteSync(recursive: true));
  return File('${dir.path}/outbox.json');
}

const _request = SosSendRequest(
  reason: SosReason.lost,
  message: 'm',
  requesterName: 'Ana',
  lat: 45.5,
  lon: 25.2,
  ele: 1800,
);

class _Ble extends SosBleBroadcaster {
  _Ble(this.ok);
  bool ok;
  final published = <BleSosAlertPacket>[];
  int released = 0;
  @override
  Future<bool> publish(BleSosAlertPacket packet) async {
    published.add(packet);
    return ok;
  }

  @override
  Future<void> publishResolved(BleSosResolvedPacket packet) async {}
  @override
  Future<void> release() async => released++;
  @override
  Future<void> dispose() async {}
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => false;
}

ProviderContainer _container(
  _Server server,
  _Ble ble, {
  List<Override> extra = const [],
  File? file,
  Duration? requestTimeout,
}) {
  final outbox = SosOutboxAndRelayStore(customFile: file ?? _outboxFile());
  final container = ProviderContainer(
    overrides: [
      ...extra,
      sosOutboxProvider.overrideWithValue(outbox),
      sosBleBroadcasterProvider.overrideWithValue(ble),
      trailLiveServiceProvider.overrideWithValue(_service(server)),
      if (requestTimeout != null)
        sosSenderProvider.overrideWith(
          (ref) => SosSender(
            outbox: ref.watch(sosOutboxProvider),
            liveService: () => ref.read(trailLiveServiceProvider),
            deviceToken: () async => _token,
            publishBle: ble.publish,
            requestTimeout: requestTimeout,
            bleWait: const Duration(milliseconds: 50),
          ),
        ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1 - a resolved SOS never swallows the next emergency', () {
    test(
      'sender: server answers resolved -> fresh credentials, one resend',
      () async {
        final server = _Server();
        final outbox = SosOutboxAndRelayStore(customFile: _outboxFile());
        final sender = SosSender(
          outbox: outbox,
          liveService: () => _service(server),
          deviceToken: () async => _token,
          publishBle: (_) async => true,
        );
        final first = await sender.send(_request);
        expect(first.outcome, SosSendOutcome.synced);
        // Rescuers resolve it; the outbox still holds the synced entry.
        server.resolvedOnServer.add(first.clientSosId);
        final second = await sender.send(_request);
        expect(second.clientSosId, isNot(first.clientSosId));
        expect(second.outcome, SosSendOutcome.synced);
        expect(second.sos.status, 'active');
        expect(server.posted.map((p) => p['clientSosId']).toList(), [
          first.clientSosId,
          first.clientSosId,
          second.clientSosId,
        ]);
        expect(outbox.myPendingSos!.clientSosId, second.clientSosId);
      },
    );

    test(
      'controller: server resolve clears outbox + state; next SOS is new',
      () async {
        final server = _Server();
        final ble = _Ble(true);
        final container = _container(server, ble);
        final c = container.read(mySosProvider.notifier);
        final first = await c.send(_request);
        await c.observeServerMine(
          clientSosId: first.clientSosId,
          status: 'resolved',
        );
        expect(container.read(mySosProvider).active, isNull);
        expect(container.read(sosOutboxProvider).myPendingSos, isNull);
        final second = await c.send(_request);
        expect(second.clientSosId, isNot(first.clientSosId));
      },
    );

    test(
      'controller: an active synced SOS is not sent a second time',
      () async {
        final server = _Server();
        final container = _container(server, _Ble(true));
        final c = container.read(mySosProvider.notifier);
        final first = await c.send(_request);
        final again = await c.send(_request);
        expect(again.clientSosId, first.clientSosId);
        expect(server.posted, hasLength(1));
      },
    );

    test('retry that learns the alert was resolved drops it', () async {
      final server = _Server()..offline = true;
      final ble = _Ble(true);
      final container = _container(server, ble);
      final c = container.read(mySosProvider.notifier);
      final first = await c.send(_request);
      expect(container.read(mySosProvider).active!.id, startsWith('local-'));
      server
        ..offline = false
        ..resolvedOnServer.add(first.clientSosId);
      await c.retryTick();
      expect(container.read(mySosProvider).active, isNull);
      expect(container.read(sosOutboxProvider).myPendingSos, isNull);
      expect(c.debugRetryTimer?.isActive ?? false, isFalse);
    });
  });

  group('2 - one outbox for navigation and map', () {
    test('cancel on the map after a send elsewhere reaches the server with '
        'the right claim secret', () async {
      final server = _Server();
      final container = _container(server, _Ble(true));
      final nav = SosSender(
        outbox: container.read(sosOutboxProvider),
        liveService: () => _service(server),
        deviceToken: () async => _token,
        publishBle: (_) async => true,
      );
      final sent = await nav.send(_request);
      final c = container.read(mySosProvider.notifier);
      c.debugSetActive(sent.sos);
      await c.cancel();
      expect(server.patched.single['sosClaimSecret'], isNotEmpty);
      expect(
        server.patched.single['sosClaimSecret'],
        server.posted.single['sosClaimSecret'],
      );
      expect(container.read(sosOutboxProvider).myPendingSos, isNull);
    });

    test('navigation_screen builds no second store', () {
      final src = <String>[
        File('lib/routes/navigation_screen.dart').readAsStringSync(),
        File('lib/services/navigation/nav_screen_coordinators.dart')
            .readAsStringSync(),
        File('lib/services/navigation/nav_sos_coordinator.dart')
            .readAsStringSync(),
      ].join('\n');
      expect(src.contains('SosOutboxAndRelayStore('), isFalse);
      expect(src.contains('ref.read(sosOutboxProvider)'), isTrue);
    });

    test('ensureLoaded is idempotent and keeps in-memory state', () async {
      final store = SosOutboxAndRelayStore(customFile: _outboxFile());
      await store.ensureLoaded();
      await store.upsertRelayedAlert(
        clientSosId: '0123456789abcdef',
        sosClaimHash: 'fedcba9876543210',
        lat: 1,
        lon: 2,
        packetEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );
      await Future.wait([store.ensureLoaded(), store.ensureLoaded()]);
      expect(store.relayQueue, hasLength(1));
    });
  });

  group('3 - offline cancel is retried', () {
    test('after reconnect', () async {
      final server = _Server()..offline = true;
      final container = _container(server, _Ble(true));
      final c = container.read(mySosProvider.notifier);
      final sent = await c.send(_request);
      expect(sent.outcome, SosSendOutcome.bluetoothOnly);
      await c.cancel();
      final outbox = container.read(sosOutboxProvider);
      expect(outbox.pendingResolves.single.clientSosId, sent.clientSosId);
      expect(outbox.myPendingSos, isNull);
      expect(c.debugRetryTimer?.isActive, isTrue);
      server.offline = false;
      await c.retryTick();
      expect(outbox.pendingResolves, isEmpty);
      expect(server.relayed.single['status'], 'resolved');
      expect(c.debugRetryTimer?.isActive ?? false, isFalse);
    });

    test('after an app restart', () async {
      final file = _outboxFile();
      final server = _Server()..offline = true;
      final c1 = _container(server, _Ble(true), file: file);
      final first = c1.read(mySosProvider.notifier);
      await first.send(_request);
      await first.cancel();
      c1.dispose();

      final c2 = _container(server, _Ble(true), file: file);
      final restored = c2.read(mySosProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(restored.debugRetryTimer?.isActive, isTrue);
      expect(c2.read(mySosProvider).active, isNull);
      server.offline = false;
      await restored.retryTick();
      expect(c2.read(sosOutboxProvider).myPendingSos, isNull);
    });

    test('cancel during an in-flight create waits, then resolves', () async {
      final server = _Server()..gate = Completer<void>();
      final container = _container(server, _Ble(true));
      final c = container.read(mySosProvider.notifier);
      final sending = c.send(_request);
      while (container.read(mySosProvider).active == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      // The create is on the wire (held at the gate) before the person cancels.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final cancelling = c.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(server.patched, isEmpty, reason: 'resolve must wait for create');
      server.gate!.complete();
      await sending;
      await cancelling;
      expect(container.read(mySosProvider).active, isNull);
      expect(server.posted, hasLength(1));
      // The cancel was recorded before the create landed, so it carries no
      // server id: the relay-resolve (by clientSosId) is the route.
      expect(server.patched.length + server.relayed.length, 1);
      expect(container.read(sosOutboxProvider).myPendingSos, isNull);
    });
  });

  group('4 - BLE broadcaster reports real success', () {
    const channel = MethodChannel('sos_test_ble');
    var started = false;
    Future<bool> run({
      required bool adapterOn,
      bool startOk = true,
      bool granted = true,
    }) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'checkPermissions':
                return granted;
              case 'getState':
                return <Object?, Object?>{
                  'supported': true,
                  'adapterOn': adapterOn,
                  'permissionsGranted': granted,
                  'running': started,
                  'advertising': started && adapterOn,
                };
              case 'startDualRole':
                started = startOk;
                return startOk;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final b = SosBleBroadcaster(
        engineFactory: () => BleMeshEngine(
          methodChannel: channel,
          isSupportedPlatform: true,
          eventStreamOverride: const Stream<Object?>.empty(),
        ),
      );
      addTearDown(b.dispose);
      return b.publish(
        BleSosAlertPacket(
          clientSosId: '0123456789abcdef',
          sosClaimHash: 'fedcba9876543210',
          reason: SosReason.lost,
          isStationary: false,
          lat: 45.5,
          lon: 25.2,
          eleM: 1000,
          createdEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          shortMsg: 'x',
        ),
      );
    }

    test('adapter off -> false', () async {
      expect(await run(adapterOn: false), isFalse);
    });
    test('native start failed -> false', () async {
      expect(await run(adapterOn: true, startOk: false), isFalse);
    });
    test('permission denied -> false', () async {
      expect(await run(adapterOn: true, granted: false), isFalse);
    });
    test('adapter on and started -> true', () async {
      expect(await run(adapterOn: true), isTrue);
    });
  });

  group('5 - stalled requests', () {
    test('a hung POST times out and leaves the alert queued', () async {
      final server = _Server()..hang = true;
      final outbox = SosOutboxAndRelayStore(customFile: _outboxFile());
      final sender = SosSender(
        outbox: outbox,
        liveService: () => _service(server),
        deviceToken: () async => _token,
        publishBle: (_) async => true,
        requestTimeout: const Duration(milliseconds: 80),
        bleWait: const Duration(milliseconds: 50),
      );
      final r = await sender.send(_request);
      expect(r.outcome, SosSendOutcome.bluetoothOnly);
      expect(outbox.myPendingSos!.needsServerCreateOrClaim, isTrue);
    });

    test(
      'controller arms the retry after a timeout and ticks never pile up',
      () async {
        final server = _Server()..hang = true;
        final container = _container(
          server,
          _Ble(true),
          requestTimeout: const Duration(milliseconds: 200),
        );
        final c = container.read(mySosProvider.notifier);
        await c.send(_request);
        expect(c.debugRetryTimer?.isActive, isTrue);
        final a = c.retryTick();
        final b = c.retryTick();
        await Future.wait([a, b]);
        expect(server.posted, isEmpty); // hung: nothing was recorded
        server.hang = false;
        await Future.wait([c.retryTick(), c.retryTick()]);
        expect(server.posted, hasLength(1));
      },
    );
  });

  group('6 - the radio changes owner, the alert keeps going', () {
    test(
      'radioChanged republishes over the new radio and keeps the retry',
      () async {
        final server = _Server()..offline = true;
        final ble = _Ble(true);
        final container = _container(server, ble);
        final c = container.read(mySosProvider.notifier);
        final sent = await c.send(_request);
        ble.published.clear();
        await c.radioChanged();
        expect(ble.published.single.clientSosId, sent.clientSosId);
        expect(c.debugRetryTimer?.isActive, isTrue);
      },
    );
  });

  group('7 - failure UI is consistent', () {
    testWidgets('no network + no BLE: failure card, no Bluetooth claim', (
      tester,
    ) async {
      final server = _Server()..offline = true;
      late final ProviderContainer container;
      await tester.runAsync(() async {
        container = _container(
          server,
          _Ble(false),
          extra: [
            onlineStatusProvider.overrideWith(_StubOnline.new),
            localeProvider.overrideWithValue(const Locale('ro')),
          ],
        );
        await container.read(mySosProvider.notifier).send(_request);
      });
      final st = container.read(mySosProvider);
      expect(st.failed, isTrue);
      expect(st.active!.viaBluetooth, isFalse);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: const Scaffold(
              body: SingleChildScrollView(child: MySosOverlay()),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('sos-send-failed-card')),
        findsOneWidget,
      );
      expect(find.textContaining('Bluetooth'), findsNothing);
    }, skip: false);

    test('the failure card can be raised and dismissed', () {
      final container = _container(_Server(), _Ble(true));
      final c = container.read(mySosProvider.notifier);
      c.reportFailure();
      expect(container.read(mySosProvider).failed, isTrue);
      c.dismissFailure();
      expect(container.read(mySosProvider).failed, isFalse);
    });
  });

  group('8 - freshest position', () {
    geo.Position pos(double lat, DateTime at, double acc) => geo.Position(
      latitude: lat,
      longitude: 25,
      timestamp: at,
      accuracy: acc,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

    test('newer last-known beats an older seed', () async {
      final now = DateTime.now();
      final session = SosLocationSession.forTesting(
        seed: const LocationMarkerPosition(
          latitude: 1,
          longitude: 25,
          accuracy: 0,
        ),
        seedAt: now.subtract(const Duration(minutes: 20)),
        lastKnown: () async => pos(2, now, 12),
      );
      await session.seedFromLastKnown();
      expect(session.live.value!.latitude, 2);
      expect(session.live.value!.accuracy, 12);
      session.dispose();
    });

    test('a fresher seed is kept over an older last-known', () async {
      final now = DateTime.now();
      final session = SosLocationSession.forTesting(
        seed: const LocationMarkerPosition(
          latitude: 1,
          longitude: 25,
          accuracy: 8,
        ),
        seedAt: now,
        lastKnown: () async =>
            pos(2, now.subtract(const Duration(hours: 1)), 5),
      );
      await session.seedFromLastKnown();
      expect(session.live.value!.latitude, 1);
      session.dispose();
    });
  });
}
