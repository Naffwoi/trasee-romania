import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/trail_live_service.dart';

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _cidHex = '0123456789abcdef';

class _FakePlugin extends Fake implements FlutterLocalNotificationsPlugin {
  final List<(bool cancel, int id)> calls = <(bool, int)>[];

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    calls.add((false, id));
  }

  @override
  Future<void> cancel(int id, {String? tag}) async {
    calls.add((true, id));
  }
}

class _RoutingAdapter implements HttpClientAdapter {
  _RoutingAdapter({
    required Iterable<Map<String, Object?>> heartbeats,
    this.onSosStatus,
  }) : _heartbeats = List<Map<String, Object?>>.of(heartbeats);

  final List<Map<String, Object?>> _heartbeats;
  final Future<ResponseBody> Function(RequestOptions options)? onSosStatus;
  final List<String> sosStatusPaths = <String>[];

  static ResponseBody jsonBody(Object payload, {int statusCode = 200}) =>
      ResponseBody.fromString(
        jsonEncode(payload),
        statusCode,
        headers: const <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'GET' && options.path.startsWith('/live/sos/')) {
      sosStatusPaths.add(options.path);
      final handler = onSosStatus;
      if (handler != null) return handler(options);
      return jsonBody(const <String, Object?>{}, statusCode: 404);
    }
    final next = _heartbeats.isNotEmpty
        ? _heartbeats.removeAt(0)
        : const <String, Object?>{'activeHikers30m': 0, 'sosAlerts': <Object?>[]};
    return jsonBody(next);
  }

  @override
  void close({bool force = false}) {}
}

SosAlertModel _sos({String status = 'active'}) => SosAlertModel(
  id: 'sos_abandoned',
  clientSosId: 'cid_abandoned',
  status: status,
  lat: 45.5,
  lon: 25.5,
);

void main() {
  late Directory dir;
  late File file;
  late DateTime now;
  late List<String> shown;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sos_notified');
    file = File('${dir.path}/notified.json');
    now = DateTime.utc(2026, 11, 1, 12);
    shown = <String>[];
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// A new app session: a fresh service over the same file.
  TrailLiveService session() => TrailLiveService(
    dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1')),
    tokenLoader: () async => _token,
    notifiedStoreFile: () async => file,
    nowForNotified: () => now,
    onSosNotificationCallback: (sos, _) async => shown.add(sos.id),
  );

  test('an open alert notifies once, also across an app restart', () async {
    final a = session();
    await a.notifyBleNearbySos(_sos());
    await a.notifyBleNearbySos(_sos());
    expect(shown, hasLength(1));

    final b = session();
    await b.notifyBleNearbySos(_sos());
    expect(shown, hasLength(1));
  });

  test(
    're-activation after resolved notifies again, across restarts',
    () async {
      await session().notifyBleNearbySos(_sos());
      expect(shown, hasLength(1));

      await session().notifyBleNearbySos(_sos(status: 'resolved'));
      await session().notifyBleNearbySos(_sos());
      expect(shown, hasLength(2));

      await session().notifyBleNearbySos(_sos(status: 'expired'));
      await session().notifyBleNearbySos(_sos());
      expect(shown, hasLength(3));
    },
  );

  test('entries unseen for more than 7 days are pruned', () async {
    await session().notifyBleNearbySos(_sos());
    now = now.add(const Duration(days: 8));
    // Another alert triggers the pruning of the stale one.
    await session().notifyBleNearbySos(
      const SosAlertModel(id: 'other', lat: 45.6, lon: 25.6),
    );
    expect(shown, hasLength(2));
    await session().notifyBleNearbySos(_sos());
    expect(shown, hasLength(3));
  });

  test('an alert still seen active stays remembered past 7 days', () async {
    await session().notifyBleNearbySos(_sos());
    for (var i = 0; i < 3; i++) {
      now = now.add(const Duration(days: 4));
      await session().notifyBleNearbySos(_sos());
    }
    expect(shown, hasLength(1));
  });

  test('a corrupt file is ignored', () async {
    file.writeAsStringSync('{not json');
    await session().notifyBleNearbySos(_sos());
    expect(shown, hasLength(1));
  });

  group('tracked online SOS persistence & trackedAt refresh (H.3-2)', () {
    SosAlertModel onlineAlert() => SosAlertModel(
      id: 'srv_online_1',
      clientSosId: _cidHex,
      trailId: 'trail1',
      requesterName: 'Ana',
      reason: SosReason.injury,
      message: 'glezna',
      lat: 45.48395,
      lon: 25.59129,
      createdAt: DateTime.utc(2026, 11, 1, 10),
      status: 'active',
    );

    TrailLiveService onlineSession({
      required _FakePlugin plugin,
      required _RoutingAdapter adapter,
      DateTime Function()? nowForNotified,
      DateTime Function()? clock,
    }) {
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
        ..httpClientAdapter = adapter;
      return TrailLiveService(
        dio: dio,
        tokenLoader: () async => _token,
        notifiedStoreFile: () async => file,
        nowForNotified: nowForNotified,
        clock: clock,
        notificationHelper: SosLocalNotificationHelper(
          plugin: plugin,
          ensureInitializedOverride: () async => true,
          isAndroidOverride: false,
          quietAfter: const Duration(hours: 1),
        ),
      );
    }

    setUp(() {
      IncomingSosBus.instance = IncomingSosBus();
    });

    tearDown(() {
      IncomingSosBus.instance = IncomingSosBus();
    });

    test(
      'tracked active online SOS survives restart; next empty heartbeat checks GET /live/sos/{id}, cancels notification, resolves bus, and removes key from disk',
      () async {
        final notifId = sosNotificationId('csos:$_cidHex');

        // Session 1: receives active online SOS in heartbeat.
        final plugin1 = _FakePlugin();
        final adapter1 = _RoutingAdapter(
          heartbeats: <Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[onlineAlert().toJson()],
            },
          ],
        );
        final s1 = onlineSession(
          plugin: plugin1,
          adapter: adapter1,
          nowForNotified: () => now,
        );
        await s1.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(plugin1.calls, [(false, notifId)]);
        expect(s1.onlineNotifiedSosCountForTest, 1);

        // Simulate app restart over the SAME store file (fresh service & bus).
        IncomingSosBus.instance = IncomingSosBus();
        IncomingSosBus.instance.restore(IncomingSos.fromAlert(onlineAlert()));

        final plugin2 = _FakePlugin();
        final adapter2 = _RoutingAdapter(
          heartbeats: const <Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
          ],
          onSosStatus: (_) async => _RoutingAdapter.jsonBody(
            const <String, Object?>{'status': 'resolved'},
          ),
        );
        final s2 = onlineSession(
          plugin: plugin2,
          adapter: adapter2,
          nowForNotified: () => now,
        );

        // First heartbeat after restart omits the SOS -> must load tracked keys
        // from disk BEFORE checking isNotEmpty, query GET /live/sos/{cid},
        // cancel OS notification, resolve bus, and purge key from disk!
        await s2.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s2.flushPendingSosClosureChecksForTest();
        expect(adapter2.sosStatusPaths, ['/live/sos/$_cidHex']);
        expect(plugin2.calls, [(true, notifId)]);
        expect(IncomingSosBus.instance.isResolved('csos:$_cidHex'), isTrue);
        expect(s2.onlineNotifiedSosCountForTest, 0);

        // Verify persisted file no longer carries the closed alert or tracked entry.
        final rawOnDisk = jsonDecode(file.readAsStringSync()) as Map;
        expect(rawOnDisk.containsKey('csos:$_cidHex'), isFalse);
        expect(rawOnDisk.containsKey('id:srv_online_1'), isFalse);
        final trackedOnDisk = rawOnDisk['__trackedOnline'];
        if (trackedOnDisk is Map) {
          expect(trackedOnDisk.containsKey('csos:$_cidHex'), isFalse);
        }

        // Session 3 over same file sees nothing left to query.
        final plugin3 = _FakePlugin();
        final adapter3 = _RoutingAdapter(
          heartbeats: const <Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
          ],
        );
        final s3 = onlineSession(
          plugin: plugin3,
          adapter: adapter3,
          nowForNotified: () => now,
        );
        await s3.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(adapter3.sosStatusPaths, isEmpty);
        expect(plugin3.calls, isEmpty);
      },
    );

    test(
      'trackedAt refreshes at t+20h so SOS stays tracked at t+30h (queries status) and drops silently at t+44h (persisting drop)',
      () async {
        final plugin = _FakePlugin();
        final adapter = _RoutingAdapter(
          heartbeats: <Map<String, Object?>>[
            // t+0h: active
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[onlineAlert().toJson()],
            },
            // t+20h: still active -> refreshes trackedAt to t+20h!
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[onlineAlert().toJson()],
            },
            // t+30h: absent -> only 10h since refresh, so STILL tracked & queried!
            const <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
            // t+44h: absent -> 24h since t+20h refresh -> silently dropped!
            const <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
          ],
          onSosStatus: (_) async => _RoutingAdapter.jsonBody(
            const <String, Object?>{'status': 'active'},
          ),
        );

        // Pass ONLY nowForNotified (verifies clock alignment when only one clock is supplied).
        final s = onlineSession(
          plugin: plugin,
          adapter: adapter,
          nowForNotified: () => now,
        );

        // t+0h
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(s.onlineNotifiedSosCountForTest, 1);

        // t+20h: alert seen active again -> trackedAt refreshed.
        now = now.add(const Duration(hours: 20));
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(s.onlineNotifiedSosCountForTest, 1);
        expect(adapter.sosStatusPaths, isEmpty);

        // t+30h (10h after refresh, 30h after initial sighting):
        // Must STILL be tracked and queried via GET /live/sos/{cid}.
        now = now.add(const Duration(hours: 10));
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(s.onlineNotifiedSosCountForTest, 1);
        expect(adapter.sosStatusPaths, ['/live/sos/$_cidHex']);
        expect(plugin.calls.where((c) => c.$1), isEmpty);

        // t+44h (24h after t+20h refresh): silently dropped without querying or cancelling.
        now = now.add(const Duration(hours: 14));
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(s.onlineNotifiedSosCountForTest, 0);
        expect(adapter.sosStatusPaths, ['/live/sos/$_cidHex']);
        expect(plugin.calls.where((c) => c.$1), isEmpty);
        expect(IncomingSosBus.instance.isResolved('csos:$_cidHex'), isFalse);

        // Drop was also persisted to disk so a restart does not resurrect it.
        final sRestart = onlineSession(
          plugin: _FakePlugin(),
          adapter: _RoutingAdapter(
            heartbeats: const <Map<String, Object?>>[
              <String, Object?>{'activeHikers30m': 0, 'sosAlerts': <Object?>[]},
            ],
          ),
          nowForNotified: () => now,
        );
        await sRestart.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(sRestart.onlineNotifiedSosCountForTest, 0);
      },
    );

    test(
      'legacy flat Map<String, int> JSON and partial/corrupt __trackedOnline entries load cleanly',
      () async {
        // 1. Legacy flat Map<String, int> without __trackedOnline.
        final seenMs = now.millisecondsSinceEpoch;
        file.writeAsStringSync(
          jsonEncode(<String, Object?>{
            'csos:$_cidHex': seenMs,
            'id:srv_online_1': seenMs,
          }),
        );
        final pluginLegacy = _FakePlugin();
        final adapterLegacy = _RoutingAdapter(
          heartbeats: <Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[onlineAlert().toJson()],
            },
          ],
        );
        final sLegacy = onlineSession(
          plugin: pluginLegacy,
          adapter: adapterLegacy,
          clock: () => now,
        );
        await sLegacy.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        // Dedupe remembered from legacy flat JSON -> does not re-notify,
        // while now tracking online entry.
        expect(pluginLegacy.calls, isEmpty);
        expect(sLegacy.onlineNotifiedSosCountForTest, 1);

        // 2. File with corrupt/partial __trackedOnline alongside one valid entry.
        final validCid = 'fedcba9876543210';
        file.writeAsStringSync(
          jsonEncode(<String, Object?>{
            'csos:$validCid': seenMs,
            '__trackedOnline': <String, Object?>{
              'csos:bad_missing_fields': <String, Object?>{'ids': <Object?>[]},
              'csos:bad_type': 'not-a-map',
              'csos:bad_ts': <String, Object?>{
                'ids': <Object?>['csos:bad_ts'],
                'trackedAtMs': 'nope',
              },
              'csos:$validCid': <String, Object?>{
                'ids': <Object?>['csos:$validCid', 'id:srv_valid', 42],
                'trackedAtMs': seenMs,
                'serverLookupId': validCid,
              },
            },
          }),
        );
        final pluginPartial = _FakePlugin();
        final adapterPartial = _RoutingAdapter(
          heartbeats: const <Map<String, Object?>>[
            <String, Object?>{'activeHikers30m': 0, 'sosAlerts': <Object?>[]},
          ],
          onSosStatus: (_) async => _RoutingAdapter.jsonBody(
            const <String, Object?>{'status': 'resolved'},
          ),
        );
        final sPartial = onlineSession(
          plugin: pluginPartial,
          adapter: adapterPartial,
          clock: () => now,
        );
        await sPartial.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await sPartial.flushPendingSosClosureChecksForTest();
        expect(adapterPartial.sosStatusPaths, ['/live/sos/$validCid']);
        expect(pluginPartial.calls, [(true, sosNotificationId('csos:$validCid'))]);
        expect(sPartial.onlineNotifiedSosCountForTest, 0);
      },
    );
  });
}
