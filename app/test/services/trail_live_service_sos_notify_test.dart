import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:dio/dio.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hiiko/actions/request_start_permissions.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_de.dart';
import 'package:hiiko/i18n/app_localizations_en.dart';
import 'package:hiiko/i18n/app_localizations_fr.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/trail_live_service.dart';

class _Call {
  _Call.show(this.id, this.title, this.body, this.details, this.payload)
    : cancel = false;
  _Call.cancel(this.id)
    : cancel = true,
      title = null,
      body = null,
      details = null,
      payload = null;

  final bool cancel;
  final int id;
  final String? title;
  final String? body;
  final NotificationDetails? details;
  final String? payload;
}

class _FakePlugin extends Fake implements FlutterLocalNotificationsPlugin {
  final List<_Call> calls = <_Call>[];

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    calls.add(_Call.show(id, title, body, notificationDetails, payload));
  }

  @override
  Future<void> cancel(int id, {String? tag}) async {
    calls.add(_Call.cancel(id));
  }
}

const _cid = '0123456789abcdef';

/// Answers every request with [body] as a `text/event-stream`.
class _SseAdapter implements HttpClientAdapter {
  _SseAdapter(this.body);
  final String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody(
    Stream<Uint8List>.value(Uint8List.fromList(utf8.encode(body))),
    200,
    headers: {
      Headers.contentTypeHeader: ['text/event-stream'],
    },
  );

  @override
  void close({bool force = false}) {}
}

/// Answers successive requests with JSON maps from [responses].
class _JsonQueueAdapter implements HttpClientAdapter {
  _JsonQueueAdapter(Iterable<Map<String, Object?>> responses)
    : _queue = List<Map<String, Object?>>.of(responses);

  final List<Map<String, Object?>> _queue;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final payload = _queue.isNotEmpty
        ? _queue.removeAt(0)
        : const <String, Object?>{'activeHikers30m': 0, 'sosAlerts': []};
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: const {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Flexible HTTP adapter that routes `POST /live/heartbeat` and
/// `GET /live/sos/{id}` independently and records every request path.
class _LiveRoutingAdapter implements HttpClientAdapter {
  _LiveRoutingAdapter({
    required Iterable<Object> heartbeatResponses,
    this.onSosStatusRequest,
  }) : _heartbeats = List<Object>.of(heartbeatResponses);

  final List<Object> _heartbeats;
  final Future<ResponseBody> Function(RequestOptions options)?
  onSosStatusRequest;
  final List<String> sosStatusPaths = <String>[];

  static ResponseBody jsonResponse(
    Object payload, {
    int statusCode = 200,
  }) => ResponseBody.fromString(
    payload is String ? payload : jsonEncode(payload),
    statusCode,
    headers: const {
      Headers.contentTypeHeader: ['application/json'],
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
      final handler = onSosStatusRequest;
      if (handler != null) return handler(options);
      return jsonResponse(const <String, Object?>{}, statusCode: 404);
    }
    final next = _heartbeats.isNotEmpty
        ? _heartbeats.removeAt(0)
        : const <String, Object?>{'activeHikers30m': 0, 'sosAlerts': <Object?>[]};
    if (next is ResponseBody) return next;
    return jsonResponse(next);
  }

  @override
  void close({bool force = false}) {}
}

SosAlertModel _alert() => SosAlertModel(
  id: 'srv1',
  clientSosId: _cid,
  trailId: 'trail1',
  requesterName: 'Ana',
  reason: SosReason.injury,
  message: 'glezna',
  lat: 45.48395,
  lon: 25.59129,
  createdAt: DateTime.utc(2026, 11, 21, 10),
  status: 'active',
);

final _ro = lookupAppLocalizations(const Locale('ro'));

SosLocalNotificationHelper _helper(
  _FakePlugin plugin, {
  bool android = true,
  Duration quietAfter = const Duration(milliseconds: 20),
}) => SosLocalNotificationHelper(
  plugin: plugin,
  ensureInitializedOverride: () async => true,
  isAndroidOverride: android,
  quietAfter: quietAfter,
);

class _ThrowingCancelNotificationHelper extends SosLocalNotificationHelper {
  _ThrowingCancelNotificationHelper(_FakePlugin plugin)
    : super(
        plugin: plugin,
        ensureInitializedOverride: () async => true,
        isAndroidOverride: false,
        quietAfter: const Duration(hours: 1),
      );

  @override
  Future<void> cancelForKey(String key) async {
    throw StateError('cancel failed');
  }
}

void main() {
  group('buildSosAlarmNotificationDetails', () {
    test('rings like a call', () {
      final d = buildSosAlarmNotificationDetails(_ro);
      final a = d.android!;
      expect(a.channelId, 'sos_alarm_v2');
      expect(a.importance, Importance.max);
      expect(a.priority, Priority.max);
      expect(a.category, AndroidNotificationCategory.alarm);
      expect(a.visibility, NotificationVisibility.public);
      expect(a.fullScreenIntent, isTrue);
      expect(a.audioAttributesUsage, AudioAttributesUsage.alarm);
      expect(a.additionalFlags, [4]);
      expect(a.silent, isFalse);
      expect(
        (a.sound! as RawResourceAndroidNotificationSound).sound,
        'sos_alarm',
      );
      expect(a.actions!.map((x) => x.id), ['sos_go', 'sos_seen']);
      expect(a.actions!.map((x) => x.title), ['Du-mă la el', 'Am văzut']);
      expect(a.actions!.every((x) => x.showsUserInterface), isTrue);
      expect(a.channelName, 'SOS de la alți drumeți');
      final i = d.iOS!;
      expect(i.interruptionLevel, InterruptionLevel.timeSensitive);
      expect(i.sound, 'sos_alarm.caf');
      expect(i.presentSound, isTrue);
      expect(i.categoryIdentifier, 'sos_incoming');
    });

    test('the quiet version does not ring or open the screen', () {
      final d = buildSosAlarmNotificationDetails(_ro, quiet: true);
      expect(d.android!.fullScreenIntent, isFalse);
      expect(d.android!.additionalFlags, isNull);
      expect(d.android!.silent, isTrue);
      expect(d.iOS!.presentSound, isFalse);
    });
  });

  group('SosLocalNotificationHelper', () {
    test('posts a plain Romanian alert keyed by the alert', () async {
      final plugin = _FakePlugin();
      final sos = _alert();
      await _helper(plugin).showNearbySosNotification(
        sos: sos,
        distanceMeters: 1250,
        chosenLocale: const Locale('ro'),
      );
      final call = plugin.calls.first;
      expect(call.id, sosNotificationId(sos.dedupeKey));
      expect(call.title, 'Ana are nevoie de ajutor');
      expect(call.body, 'M-am accidentat · 1,3 km · „glezna”');
      final parsed = IncomingSos.tryParsePayload(call.payload)!;
      expect(parsed.id, sos.dedupeKey);
      expect(parsed.distanceM, 1250);
      await SosLocalNotificationHelper().cancelForKey(sos.dedupeKey);
    });

    test('a hiker without a name is "Cineva"', () async {
      final plugin = _FakePlugin();
      final sos = _alert().copyWith(requesterName: '');
      await _helper(plugin).showNearbySosNotification(
        sos: sos,
        chosenLocale: const Locale('ro'),
      );
      expect(plugin.calls.first.title, 'Cineva are nevoie de ajutor');
      expect(plugin.calls.first.body, 'M-am accidentat · „glezna”');
      await SosLocalNotificationHelper().cancelForKey(sos.dedupeKey);
    });

    test('after quietAfter Android re-posts it without sound', () async {
      final plugin = _FakePlugin();
      final sos = _alert();
      await _helper(plugin).showNearbySosNotification(sos: sos);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final id = sosNotificationId(sos.dedupeKey);
      expect(plugin.calls.map((c) => c.cancel), [false, true, false]);
      expect(plugin.calls.every((c) => c.id == id), isTrue);
      expect(plugin.calls.last.details!.android!.silent, isTrue);
      expect(plugin.calls.last.details!.android!.fullScreenIntent, isFalse);
    });

    test('cancelForKey stops the re-post, from any helper', () async {
      final plugin = _FakePlugin();
      final sos = _alert();
      await _helper(plugin).showNearbySosNotification(sos: sos);
      await _helper(plugin).cancelForKey(sos.dedupeKey);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(plugin.calls.map((c) => c.cancel), [false, true]);
    });

    test('iOS never re-posts', () async {
      final plugin = _FakePlugin();
      await _helper(
        plugin,
        android: false,
      ).showNearbySosNotification(sos: _alert());
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(plugin.calls, hasLength(1));
    });
  });

  group('live stream keepalive', () {
    test('`: keepalive` yields a keepalive event, `: connected` does not', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
        ..httpClientAdapter = _SseAdapter(
          ': connected\n\n: keepalive\n\nid: 9\nevent: resync_required\n'
          'data: {"reason":"ring_gap"}\n\n: keepalive\n\n',
        );
      final svc = TrailLiveService(dio: dio, tokenLoader: () async => 'c' * 64);
      final events = await svc.connectStream(lat: 45.5, lon: 25.5).toList();
      expect(events.map((e) => e.type), [
        TrailLiveSseEvent.keepalive,
        TrailLiveSseEvent.resyncRequired,
        TrailLiveSseEvent.keepalive,
      ]);
      expect(events.first.isKeepalive, isTrue);
      expect(events.first.eventId, isNull);
      expect(events.first.sos, isNull);
      expect(events.first.report, isNull);
      expect(
        TrailLiveSseEvent.keepaliveEvent.type,
        TrailLiveSseEvent.keepalive,
      );
    });
  });

  group('online resolve cancels the OS notification', () {
    late Directory dir;
    late File file;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('sos_notify_resolve');
      file = File('${dir.path}/notified.json');
      IncomingSosBus.instance = IncomingSosBus();
    });
    tearDown(() {
      IncomingSosBus.instance = IncomingSosBus();
      dir.deleteSync(recursive: true);
    });

    TrailLiveService session(
      _FakePlugin plugin, {
      HttpClientAdapter? adapter,
      DateTime Function()? clock,
    }) {
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'));
      if (adapter != null) dio.httpClientAdapter = adapter;
      return TrailLiveService(
        dio: dio,
        tokenLoader: () async => 'c' * 64,
        notifiedStoreFile: () async => file,
        clock: clock,
        notificationHelper: _helper(
          plugin,
          quietAfter: const Duration(hours: 1),
        ),
      );
    }

    final id = sosNotificationId('csos:$_cid');

    test('a resolved alert whose page was never opened is cancelled', () async {
      final plugin = _FakePlugin();
      final s = session(plugin);
      await s.notifyBleNearbySos(_alert());
      expect(plugin.calls.single.cancel, isFalse);
      await s.notifyBleNearbySos(_alert().copyWith(status: 'resolved'));
      expect(plugin.calls.map((c) => (c.cancel, c.id)), [
        (false, id),
        (true, id),
      ]);
      expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isTrue);
    });

    test('also after a restart (persisted), and only once', () async {
      final plugin = _FakePlugin();
      await session(plugin).notifyBleNearbySos(_alert());
      // New app run: bus empty, notification still in the shade.
      IncomingSosBus.instance = IncomingSosBus();
      final s = session(plugin);
      await s.notifyBleNearbySos(_alert().copyWith(status: 'resolved'));
      await s.notifyBleNearbySos(_alert().copyWith(status: 'resolved'));
      expect(plugin.calls.where((c) => c.cancel).map((c) => c.id), [id]);
    });

    test('a closed alert never notified is not cancelled', () async {
      final plugin = _FakePlugin();
      await session(
        plugin,
      ).notifyBleNearbySos(_alert().copyWith(status: 'resolved'));
      expect(plugin.calls, isEmpty);
    });

    test(
      'heartbeat omitting a previously active online SOS NEVER cancels or resolves when status check returns 404, 500, timeout, or active',
      () async {
        final responses = <Future<ResponseBody> Function(RequestOptions)>[
          (_) async => _LiveRoutingAdapter.jsonResponse(
            const <String, Object?>{'error': 'not found'},
            statusCode: 404,
          ),
          (_) async => _LiveRoutingAdapter.jsonResponse(
            const <String, Object?>{'error': 'server error'},
            statusCode: 500,
          ),
          (opts) async => throw DioException(
            requestOptions: opts,
            type: DioExceptionType.receiveTimeout,
          ),
          (_) async => _LiveRoutingAdapter.jsonResponse(
            <String, Object?>{
              'id': 'srv1',
              'clientSosId': _cid,
              'status': 'active',
            },
          ),
        ];

        for (final statusHandler in responses) {
          IncomingSosBus.instance = IncomingSosBus();
          if (file.existsSync()) file.deleteSync();
          final plugin = _FakePlugin();
          final adapter = _LiveRoutingAdapter(
            heartbeatResponses: <Object>[
              <String, Object?>{
                'activeHikers30m': 1,
                'sosAlerts': <Object?>[_alert().toJson()],
              },
              const <String, Object?>{
                'activeHikers30m': 1,
                'sosAlerts': <Object?>[],
              },
            ],
            onSosStatusRequest: statusHandler,
          );
          final s = session(plugin, adapter: adapter);

          await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
          expect(plugin.calls.map((c) => (c.cancel, c.id)), [(false, id)]);
          expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);

          // Next heartbeat omits the SOS, and status check does NOT confirm closed.
          await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
          await s.flushPendingSosClosureChecksForTest();
          expect(adapter.sosStatusPaths, ['/live/sos/$_cid']);
          expect(plugin.calls.where((c) => c.cancel), isEmpty);
          expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);
          expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isFalse);
          expect(IncomingSosBus.instance.byId('csos:$_cid'), isNotNull);
        }
      },
    );

    test(
      'empty-body 200 {} heartbeat NEVER cancels notification or resolves bus',
      () async {
        final plugin = _FakePlugin();
        final adapter = _LiveRoutingAdapter(
          heartbeatResponses: <Object>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
            const <String, Object?>{},
          ],
          onSosStatusRequest: (_) async => _LiveRoutingAdapter.jsonResponse(
            const <String, Object?>{'status': 'resolved'},
          ),
        );
        final s = session(plugin, adapter: adapter);

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(plugin.calls.map((c) => (c.cancel, c.id)), [(false, id)]);
        expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);

        // Empty-body 200 {} heartbeat must NOT cancel or resolve.
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(plugin.calls.where((c) => c.cancel), isEmpty);
        expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);
        expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isFalse);
      },
    );

    test(
      'heartbeat omitting a previously active online SOS cancels and resolves ONLY when GET /live/sos/{id} explicitly returns resolved, cancelled, or expired',
      () async {
        for (final closedStatus in const ['resolved', 'cancelled', 'expired']) {
          IncomingSosBus.instance = IncomingSosBus();
          if (file.existsSync()) file.deleteSync();
          final plugin = _FakePlugin();
          final adapter = _LiveRoutingAdapter(
            heartbeatResponses: <Object>[
              <String, Object?>{
                'activeHikers30m': 1,
                'sosAlerts': <Object?>[_alert().toJson()],
              },
              const <String, Object?>{
                'activeHikers30m': 1,
                'sosAlerts': <Object?>[],
              },
              const <String, Object?>{
                'activeHikers30m': 1,
                'sosAlerts': <Object?>[],
              },
            ],
            onSosStatusRequest: (_) async => _LiveRoutingAdapter.jsonResponse(
              <String, Object?>{'status': closedStatus},
            ),
          );
          final s = session(plugin, adapter: adapter);

          await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
          expect(plugin.calls.map((c) => (c.cancel, c.id)), [(false, id)]);
          expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);

          await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
          await s.flushPendingSosClosureChecksForTest();
          expect(adapter.sosStatusPaths, ['/live/sos/$_cid']);
          expect(plugin.calls.map((c) => (c.cancel, c.id)), [
            (false, id),
            (true, id),
          ]);
          expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isTrue);
          expect(IncomingSosBus.instance.byId('csos:$_cid'), isNull);

          // Subsequent empty heartbeat must neither re-query nor cancel again.
          await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
          await s.flushPendingSosClosureChecksForTest();
          expect(adapter.sosStatusPaths, ['/live/sos/$_cid']);
          expect(plugin.calls.where((c) => c.cancel), hasLength(1));
        }
      },
    );

    test(
      'absent online SOS without clientSosId falls back to non-ble/non-local server id for GET /live/sos/{id}',
      () async {
        final plugin = _FakePlugin();
        final serverOnlyAlert = SosAlertModel(
          id: 'srv_only_42',
          trailId: 'trail1',
          requesterName: 'Ana',
          reason: SosReason.injury,
          message: 'glezna',
          lat: 45.48395,
          lon: 25.59129,
          createdAt: DateTime.utc(2026, 11, 21, 10),
          status: 'active',
        );
        final serverOnlyNotifId = sosNotificationId(serverOnlyAlert.dedupeKey);
        final adapter = _LiveRoutingAdapter(
          heartbeatResponses: <Object>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[serverOnlyAlert.toJson()],
            },
            const <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[],
            },
          ],
          onSosStatusRequest: (_) async => _LiveRoutingAdapter.jsonResponse(
            const <String, Object?>{'status': 'resolved'},
          ),
        );
        final s = session(plugin, adapter: adapter);

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(plugin.calls.map((c) => (c.cancel, c.id)), [
          (false, serverOnlyNotifId),
        ]);

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(adapter.sosStatusPaths, ['/live/sos/srv_only_42']);
        expect(plugin.calls.map((c) => (c.cancel, c.id)), [
          (false, serverOnlyNotifId),
          (true, serverOnlyNotifId),
        ]);
        expect(
          IncomingSosBus.instance.isResolved(serverOnlyAlert.dedupeKey),
          isTrue,
        );
      },
    );

    test(
      'heartbeat returning a resolved SOS in sosAlerts cancels notification and resolves bus',
      () async {
        final plugin = _FakePlugin();
        final s = session(
          plugin,
          adapter: _JsonQueueAdapter(<Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[
                _alert().copyWith(status: 'resolved').toJson(),
              ],
            },
          ]),
        );

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(plugin.calls.map((c) => (c.cancel, c.id)), [(false, id)]);
        expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(plugin.calls.map((c) => (c.cancel, c.id)), [
          (false, id),
          (true, id),
        ]);
        expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isTrue);
        expect(IncomingSosBus.instance.byId('csos:$_cid'), isNull);
      },
    );

    test(
      'notified SOS after 24 h elapsed is silently dropped from tracking WITHOUT calling cancelForKey, bus.resolve, or GET /live/sos/{id}',
      () async {
        var fakeNow = DateTime.utc(2026, 11, 21, 10, 0);
        final plugin = _FakePlugin();
        final adapter = _LiveRoutingAdapter(
          heartbeatResponses: <Object>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
            const <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[],
            },
            const <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[],
            },
          ],
          onSosStatusRequest: (_) async => _LiveRoutingAdapter.jsonResponse(
            const <String, Object?>{'status': 'active'},
          ),
        );
        final s = session(plugin, adapter: adapter, clock: () => fakeNow);

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(s.onlineNotifiedSosCountForTest, 1);
        expect(plugin.calls.map((c) => (c.cancel, c.id)), [(false, id)]);
        expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);

        // At 23h59m, still tracked and queried (server says active -> stays open).
        fakeNow = fakeNow.add(const Duration(hours: 23, minutes: 59));
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(s.onlineNotifiedSosCountForTest, 1);
        expect(adapter.sosStatusPaths, ['/live/sos/$_cid']);
        expect(plugin.calls.where((c) => c.cancel), isEmpty);
        expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isFalse);

        // At exactly 24h00m elapsed: silently dropped from internal tracking.
        fakeNow = fakeNow.add(const Duration(minutes: 1));
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(s.onlineNotifiedSosCountForTest, 0);
        // Must NOT issue another GET /live/sos/{id}, must NOT cancel, must NOT resolve!
        expect(adapter.sosStatusPaths, ['/live/sos/$_cid']);
        expect(plugin.calls.where((c) => c.cancel), isEmpty);
        expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);
        expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isFalse);
      },
    );

    test(
      'online heartbeat omitting a BLE-only SOS must NOT cancel its notification or query status',
      () async {
        final plugin = _FakePlugin();
        final bleSos = SosAlertModel(
          id: 'ble-$_cid',
          clientSosId: _cid,
          requesterName: 'Ana',
          reason: SosReason.injury,
          message: 'glezna',
          lat: 45.48395,
          lon: 25.59129,
          status: 'active',
          viaBluetooth: true,
        );
        final adapter = _LiveRoutingAdapter(
          heartbeatResponses: const <Object>[
            <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
          ],
          onSosStatusRequest: (_) async => _LiveRoutingAdapter.jsonResponse(
            const <String, Object?>{'status': 'resolved'},
          ),
        );
        final s = session(plugin, adapter: adapter);

        await s.notifyBleNearbySos(bleSos);
        expect(plugin.calls.map((c) => (c.cancel, c.id)), [(false, id)]);
        expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);

        // Online heartbeat does not know about the offline BLE-only SOS yet.
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(adapter.sosStatusPaths, isEmpty);
        expect(plugin.calls.where((c) => c.cancel), isEmpty);
        expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);
        expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isFalse);
      },
    );

    test(
      'fetchSosStatus parses status on 200 and returns null on error, non-200, or empty status',
      () async {
        final plugin = _FakePlugin();
        Future<String?> runWith(
          Future<ResponseBody> Function(RequestOptions) handler, {
          String lookupId = _cid,
        }) {
          final adapter = _LiveRoutingAdapter(
            heartbeatResponses: const <Object>[],
            onSosStatusRequest: handler,
          );
          return session(plugin, adapter: adapter).fetchSosStatus(lookupId);
        }

        expect(
          await runWith(
            (_) async => _LiveRoutingAdapter.jsonResponse(
              const <String, Object?>{'status': 'RESOLVED'},
            ),
          ),
          'resolved',
        );
        expect(
          await runWith(
            (_) async => _LiveRoutingAdapter.jsonResponse(
              const <String, Object?>{'status': 'active'},
            ),
          ),
          'active',
        );
        expect(
          await runWith(
            (_) async => _LiveRoutingAdapter.jsonResponse(
              const <String, Object?>{'status': ''},
            ),
          ),
          isNull,
        );
        expect(
          await runWith(
            (_) async => _LiveRoutingAdapter.jsonResponse(
              const <String, Object?>{},
            ),
          ),
          isNull,
        );
        expect(
          await runWith(
            (_) async => _LiveRoutingAdapter.jsonResponse(
              const <String, Object?>{'error': 'not found'},
              statusCode: 404,
            ),
          ),
          isNull,
        );
        expect(
          await runWith(
            (opts) async => throw DioException(
              requestOptions: opts,
              type: DioExceptionType.connectionTimeout,
            ),
          ),
          isNull,
        );
        expect(
          await runWith(
            (_) async => _LiveRoutingAdapter.jsonResponse(
              const <String, Object?>{'status': 'resolved'},
            ),
            lookupId: '   ',
          ),
          isNull,
        );
      },
    );

    test(
      'heartbeat returning unchanged:true preserves active online SOS notification',
      () async {
        final plugin = _FakePlugin();
        final s = session(
          plugin,
          adapter: _JsonQueueAdapter(<Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 1,
              'stateHash': 'h1',
              'sosAlerts': <Object?>[_alert().toJson()],
            },
            const <String, Object?>{
              'activeHikers30m': 1,
              'stateHash': 'h1',
              'unchanged': true,
            },
          ]),
        );

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(plugin.calls.where((c) => c.cancel), isEmpty);
        expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);
      },
    );

    test(
      'H.3-3: sendHeartbeat returns immediately while GET /live/sos/{id} is blocked on a Completer, and completing it cancels & resolves',
      () async {
        final statusGate = Completer<ResponseBody>();
        final statusStarted = Completer<void>();
        final plugin = _FakePlugin();
        final adapter = _LiveRoutingAdapter(
          heartbeatResponses: <Object>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
            const <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
          ],
          onSosStatusRequest: (_) {
            if (!statusStarted.isCompleted) statusStarted.complete();
            return statusGate.future;
          },
        );
        final s = session(plugin, adapter: adapter);

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(plugin.calls.map((c) => (c.cancel, c.id)), [(false, id)]);
        expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);

        var heartbeatReturned = false;
        final hbFuture = s
            .sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false)
            .then((_) => heartbeatReturned = true);
        try {
          await statusStarted.future.timeout(const Duration(seconds: 2));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          expect(
            heartbeatReturned,
            isTrue,
            reason:
                'sendHeartbeat must not block waiting for GET /live/sos/{id}',
          );
          expect(plugin.calls.where((c) => c.cancel), isEmpty);
          expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);

          statusGate.complete(
            _LiveRoutingAdapter.jsonResponse(
              const <String, Object?>{'status': 'resolved'},
            ),
          );
          await s.flushPendingSosClosureChecksForTest();
          expect(adapter.sosStatusPaths, ['/live/sos/$_cid']);
          expect(plugin.calls.map((c) => (c.cancel, c.id)), [
            (false, id),
            (true, id),
          ]);
          expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isTrue);
        } finally {
          if (!statusGate.isCompleted) {
            statusGate.complete(
              _LiveRoutingAdapter.jsonResponse(
                const <String, Object?>{'status': 'resolved'},
              ),
            );
          }
          await hbFuture;
          await s.flushPendingSosClosureChecksForTest();
        }
      },
    );

    test(
      'H.3-3: 8 absent alerts check at most 5 on first heartbeat and the remaining 3 on next immediate heartbeat without re-querying first 5',
      () async {
        final fakeNow = DateTime.utc(2026, 11, 21, 10, 0);
        final alerts = List<SosAlertModel>.generate(
          8,
          (i) => _alert().copyWith(
            id: 'srv_$i',
            clientSosId: '000000000000000$i',
          ),
        );
        final plugin = _FakePlugin();
        final adapter = _LiveRoutingAdapter(
          heartbeatResponses: <Object>[
            <String, Object?>{
              'activeHikers30m': 8,
              'sosAlerts': alerts.map((a) => a.toJson()).toList(),
            },
            const <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
            const <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
          ],
          onSosStatusRequest: (_) async => _LiveRoutingAdapter.jsonResponse(
            const <String, Object?>{'status': 'active'},
          ),
        );
        final s = session(plugin, adapter: adapter, clock: () => fakeNow);

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(s.onlineNotifiedSosCountForTest, 8);

        // First absent heartbeat: at most 5 GETs.
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(adapter.sosStatusPaths, hasLength(5));
        final firstBatch = Set<String>.of(adapter.sosStatusPaths);
        expect(firstBatch, hasLength(5));

        // Immediate second absent heartbeat (within 2m cooldown): checks only remaining 3.
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(adapter.sosStatusPaths, hasLength(8));
        final secondBatch = adapter.sosStatusPaths.sublist(5).toSet();
        expect(secondBatch, hasLength(3));
        expect(firstBatch.intersection(secondBatch), isEmpty);
      },
    );

    test(
      'H.3-3: 2-minute per-key cooldown skips check at 1m59s and queries again at 2m00s',
      () async {
        var fakeNow = DateTime.utc(2026, 11, 21, 10, 0, 0);
        final plugin = _FakePlugin();
        final adapter = _LiveRoutingAdapter(
          heartbeatResponses: <Object>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
            const <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
            const <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
            const <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
          ],
          onSosStatusRequest: (_) async => _LiveRoutingAdapter.jsonResponse(
            const <String, Object?>{'status': 'active'},
          ),
        );
        final s = session(plugin, adapter: adapter, clock: () => fakeNow);

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(adapter.sosStatusPaths, isEmpty);

        // t+0s: first absent heartbeat -> queried (count 1).
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(adapter.sosStatusPaths, ['/live/sos/$_cid']);

        // t+1m59s: still inside 2-minute cooldown -> skipped (still count 1).
        fakeNow = fakeNow.add(const Duration(minutes: 1, seconds: 59));
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(adapter.sosStatusPaths, ['/live/sos/$_cid']);

        // t+2m00s: cooldown elapsed -> queried again (count 2).
        fakeNow = fakeNow.add(const Duration(seconds: 1));
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s.flushPendingSosClosureChecksForTest();
        expect(adapter.sosStatusPaths, ['/live/sos/$_cid', '/live/sos/$_cid']);
      },
    );

    test(
      'H.4-4b: re-activated SOS during in-flight closure check is not cancelled or dropped',
      () async {
        var fakeNow = DateTime.utc(2026, 11, 21, 10, 0, 0);
        final statusGate = Completer<ResponseBody>();
        final statusStarted = Completer<void>();
        final alertJson = _alert().toJson();
        final plugin = _FakePlugin();
        final adapter = _LiveRoutingAdapter(
          heartbeatResponses: <Object>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[alertJson],
            },
            const <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[alertJson],
            },
          ],
          onSosStatusRequest: (_) {
            if (!statusStarted.isCompleted) statusStarted.complete();
            return statusGate.future;
          },
        );
        final s = session(plugin, adapter: adapter, clock: () => fakeNow);

        // Heartbeat 1: notifies & tracks csos:$_cid.
        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(s.onlineNotifiedSosCountForTest, 1);
        expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);

        try {
          // Heartbeat 2: omits $_cid -> starts in-flight closure check.
          await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
          await statusStarted.future.timeout(const Duration(seconds: 2));

          // Advance clock 1 s and receive Heartbeat 3 with alert active again.
          fakeNow = fakeNow.add(const Duration(seconds: 1));
          await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);

          // Stale closed response arrives after re-activation.
          statusGate.complete(
            _LiveRoutingAdapter.jsonResponse(
              const <String, Object?>{'status': 'resolved'},
            ),
          );
          await s.flushPendingSosClosureChecksForTest();

          expect(plugin.calls.where((c) => c.cancel), isEmpty);
          expect(s.onlineNotifiedSosCountForTest, 1);
          expect(IncomingSosBus.instance.isOpen('csos:$_cid'), isTrue);
          expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isFalse);
        } finally {
          if (!statusGate.isCompleted) {
            statusGate.complete(
              _LiveRoutingAdapter.jsonResponse(
                const <String, Object?>{'status': 'resolved'},
              ),
            );
          }
          await s.flushPendingSosClosureChecksForTest();
        }
      },
    );

    test(
      'H.4-4b: throwing cancelForKey still persists closed SOS removal across restart',
      () async {
        final plugin1 = _FakePlugin();
        final adapter1 = _LiveRoutingAdapter(
          heartbeatResponses: <Object>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
            const <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
          ],
          onSosStatusRequest: (_) async => _LiveRoutingAdapter.jsonResponse(
            const <String, Object?>{'status': 'resolved'},
          ),
        );
        final dio1 = Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
          ..httpClientAdapter = adapter1;
        final s1 = TrailLiveService(
          dio: dio1,
          tokenLoader: () async => 'c' * 64,
          notifiedStoreFile: () async => file,
          notificationHelper: _ThrowingCancelNotificationHelper(plugin1),
        );

        await s1.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s1.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s1.flushPendingSosClosureChecksForTest();

        final persisted =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        expect(persisted.containsKey('__trackedOnline'), isFalse);

        final restartedAdapter = _LiveRoutingAdapter(
          heartbeatResponses: const <Object>[
            <String, Object?>{
              'activeHikers30m': 0,
              'sosAlerts': <Object?>[],
            },
          ],
          onSosStatusRequest: (_) async => _LiveRoutingAdapter.jsonResponse(
            const <String, Object?>{'status': 'resolved'},
          ),
        );
        final s2 = session(_FakePlugin(), adapter: restartedAdapter);
        await s2.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        await s2.flushPendingSosClosureChecksForTest();

        expect(s2.onlineNotifiedSosCountForTest, 0);
        expect(restartedAdapter.sosStatusPaths, isEmpty);
      },
    );
  });

  group('bootstrap', () {
    setUp(resetLocalNotificationsInitForTest);
    tearDown(resetLocalNotificationsInitForTest);

    test('registers the iOS SOS category with foreground actions', () async {
      InitializationSettings? captured;
      await ensureLocalNotificationsInitialized(
        FlutterLocalNotificationsPlugin(),
        isSupportedPlatformOverride: true,
        isAndroidOverride: false,
        initializeOverride: (s) async {
          captured = s;
          return true;
        },
      );
      final category = captured!.iOS!.notificationCategories.single;
      expect(category.identifier, 'sos_incoming');
      expect(category.actions.map((a) => a.identifier), ['sos_go', 'sos_seen']);
      for (final action in category.actions) {
        expect(
          action.options,
          contains(DarwinNotificationActionOption.foreground),
        );
      }
    });

    test('buildSosIncomingCategory uses the given language', () {
      final en = buildSosIncomingCategory(
        lookupAppLocalizations(const Locale('en')),
      );
      expect(en.actions.map((a) => a.title), ['Go to them', 'Seen']);
    });
  });

  group('notification responses', () {
    test(
      'an SOS payload goes to sosResponses, not to the off-trail stream',
      () async {
        final sos = <NotificationResponse>[];
        final offTrail = <OffTrailNotificationAction>[];
        final s1 = NavAlertNotificationService.sosResponses.listen(sos.add);
        final s2 = NavAlertNotificationService.offTrailActions.listen(
          offTrail.add,
        );

        NavAlertNotificationService.handleNotificationResponse(
          NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: 'sos_go',
            payload: IncomingSos.fromAlert(_alert()).toPayload(),
          ),
        );
        NavAlertNotificationService.handleNotificationResponse(
          const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: NavAlertNotificationService.offTrailOkActionId,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(sos.single.actionId, 'sos_go');
        expect(offTrail, [OffTrailNotificationAction.ok]);
        await s1.cancel();
        await s2.cancel();
      },
    );
  });

  group('start permissions', () {
    Future<List<String>> run({
      required bool fsiAllowed,
      bool withFsi = true,
    }) async {
      final calls = <String>[];
      await runStartPermissions(
        checkLocation: () async {
          calls.add('loc');
          return LocationPermission.whileInUse;
        },
        notificationsEnabled: () async {
          calls.add('notif?');
          return false;
        },
        requestNotifications: () async => calls.add('notif!'),
        fullScreenIntentAllowed: withFsi
            ? () async {
                calls.add('fsi?');
                return fsiAllowed;
              }
            : null,
        askFullScreenIntent: withFsi ? () async => calls.add('fsi!') : null,
        bluetoothPromptAllowed: () async => true,
        checkBluetooth: () async {
          calls.add('bt?');
          return false;
        },
        requestBluetooth: () async {
          calls.add('bt!');
          return true;
        },
        pollInterval: Duration.zero,
      );
      return calls;
    }

    test(
      'asks for full-screen alerts after notifications, before Bluetooth',
      () async {
        expect(await run(fsiAllowed: false), [
          'loc',
          'notif?',
          'notif!',
          'fsi?',
          'fsi!',
          'bt?',
          'bt!',
        ]);
      },
    );

    test('does not ask when already allowed or not on Android', () async {
      expect(await run(fsiAllowed: true), [
        'loc',
        'notif?',
        'notif!',
        'fsi?',
        'bt?',
        'bt!',
      ]);
      expect(await run(fsiAllowed: false, withFsi: false), [
        'loc',
        'notif?',
        'notif!',
        'bt?',
        'bt!',
      ]);
    });
  });

  group('SOS notification locale resolution (H.1-4)', () {
    setUp(() {
      IncomingSosBus.instance = IncomingSosBus();
      resetLocalNotificationsInitForTest();
    });
    tearDown(() {
      IncomingSosBus.instance = IncomingSosBus();
      resetLocalNotificationsInitForTest();
    });

    TrailLiveService makeService(
      _FakePlugin plugin, {
      required HttpClientAdapter adapter,
      required Locale deviceLocale,
      Locale? chosenLocale,
    }) {
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
        ..httpClientAdapter = adapter;
      return TrailLiveService(
        dio: dio,
        tokenLoader: () async => 'c' * 64,
        notifiedStoreFile: () async => null,
        chosenLocale: chosenLocale,
        deviceLocale: () => deviceLocale,
        notificationHelper: SosLocalNotificationHelper(
          plugin: plugin,
          ensureInitializedOverride: () async => true,
          isAndroidOverride: false,
          quietAfter: const Duration(hours: 1),
          chosenLocale: chosenLocale,
          deviceLocale: () => deviceLocale,
        ),
      );
    }

    test(
      'sendHeartbeat without explicit isRo on de device uses English (not Romanian)',
      () async {
        final plugin = _FakePlugin();
        final s = makeService(
          plugin,
          deviceLocale: const Locale('de', 'DE'),
          adapter: _JsonQueueAdapter(<Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
          ]),
        );

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(plugin.calls, hasLength(1));
        expect(plugin.calls.single.title, 'Ana needs help');
        expect(plugin.calls.single.body, startsWith("I'm injured"));
      },
    );

    test(
      'sendHeartbeat with chosenLocale ro on de device uses Romanian',
      () async {
        final plugin = _FakePlugin();
        final s = makeService(
          plugin,
          deviceLocale: const Locale('de', 'DE'),
          adapter: _JsonQueueAdapter(<Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
          ]),
        );

        await s.sendHeartbeat(
          lat: 45.48,
          lon: 25.59,
          inNavigation: false,
          chosenLocale: const Locale('ro'),
        );
        expect(plugin.calls, hasLength(1));
        expect(plugin.calls.single.title, 'Ana are nevoie de ajutor');
        expect(plugin.calls.single.body, startsWith('M-am accidentat'));
      },
    );

    test(
      'sendHeartbeat with chosenLocale en on ro device uses English',
      () async {
        final plugin = _FakePlugin();
        final s = makeService(
          plugin,
          deviceLocale: const Locale('ro', 'RO'),
          adapter: _JsonQueueAdapter(<Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
          ]),
        );

        await s.sendHeartbeat(
          lat: 45.48,
          lon: 25.59,
          inNavigation: false,
          chosenLocale: const Locale('en'),
        );
        expect(plugin.calls, hasLength(1));
        expect(plugin.calls.single.title, 'Ana needs help');
      },
    );

    test(
      'sendHeartbeat without explicit isRo on ro device uses Romanian',
      () async {
        final plugin = _FakePlugin();
        final s = makeService(
          plugin,
          deviceLocale: const Locale('ro', 'RO'),
          adapter: _JsonQueueAdapter(<Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
          ]),
        );

        await s.sendHeartbeat(lat: 45.48, lon: 25.59, inNavigation: false);
        expect(plugin.calls, hasLength(1));
        expect(plugin.calls.single.title, 'Ana are nevoie de ajutor');
      },
    );

    test(
      'notifyBleNearbySos, connectStream, and showNearbySosNotification respect de device locale',
      () async {
        final pluginBle = _FakePlugin();
        final sBle = makeService(
          pluginBle,
          deviceLocale: const Locale('de'),
          adapter: _JsonQueueAdapter(const []),
        );
        await sBle.notifyBleNearbySos(_alert());
        expect(pluginBle.calls.single.title, 'Ana needs help');

        IncomingSosBus.instance = IncomingSosBus();
        final pluginSse = _FakePlugin();
        final sSse = makeService(
          pluginSse,
          deviceLocale: const Locale('de'),
          adapter: _SseAdapter(
            'id: 1\nevent: sos_alert\ndata: ${jsonEncode(<String, Object?>{'sos': _alert().toJson()})}\n\n',
          ),
        );
        await sSse.connectStream(lat: 45.48, lon: 25.59).toList();
        expect(pluginSse.calls.single.title, 'Ana needs help');

        final pluginHelper = _FakePlugin();
        final helper = SosLocalNotificationHelper(
          plugin: pluginHelper,
          ensureInitializedOverride: () async => true,
          isAndroidOverride: false,
          quietAfter: const Duration(hours: 1),
          deviceLocale: () => const Locale('de'),
        );
        await helper.showNearbySosNotification(sos: _alert());
        expect(pluginHelper.calls.single.title, 'Ana needs help');
      },
    );
  });

  group('SOS notification 16-language localization (H.2-6a)', () {
    setUp(() {
      IncomingSosBus.instance = IncomingSosBus();
      resetLocalNotificationsInitForTest();
    });
    tearDown(() {
      IncomingSosBus.instance = IncomingSosBus();
      resetLocalNotificationsInitForTest();
    });

    SosLocalNotificationHelper makeHelper(
      _FakePlugin plugin, {
      required Locale deviceLocale,
      Locale? chosenLocale,
      AppLocalizations Function(Locale)? l10nLookup,
    }) => SosLocalNotificationHelper(
      plugin: plugin,
      ensureInitializedOverride: () async => true,
      isAndroidOverride: false,
      quietAfter: const Duration(hours: 1),
      chosenLocale: chosenLocale,
      deviceLocale: () => deviceLocale,
      l10nLookup: l10nLookup,
    );

    test(
      'de and fr device locales without override use AppLocalizationsDe/Fr (not collapsed to en)',
      () async {
        for (final entry in <(Locale, Locale, Matcher)>[
          (const Locale('de', 'DE'), const Locale('de'), isA<AppLocalizationsDe>()),
          (const Locale('fr', 'FR'), const Locale('fr'), isA<AppLocalizationsFr>()),
        ]) {
          final (deviceLoc, expectedLoc, typeMatcher) = entry;
          final expectedL10n = lookupAppLocalizations(expectedLoc);
          final lookedUpLocales = <Locale>[];
          final lookedUpInstances = <AppLocalizations>[];
          final plugin = _FakePlugin();
          await makeHelper(
            plugin,
            deviceLocale: deviceLoc,
            l10nLookup: (loc) {
              lookedUpLocales.add(loc);
              final instance = lookupAppLocalizations(loc);
              lookedUpInstances.add(instance);
              return instance;
            },
          ).showNearbySosNotification(sos: _alert(), distanceMeters: 1250);

          expect(lookedUpLocales, [expectedLoc]);
          expect(lookedUpInstances.single, typeMatcher);
          final call = plugin.calls.single;
          expect(call.title, expectedL10n.incoming_sos_title('Ana'));
          // de/fr format 1.25 km with decimal comma ('1,3 km'), proving
          // AppLocalizationsDe/Fr was looked up rather than collapsing to 'en' ('1.3 km').
          expect(
            call.body,
            '${expectedL10n.sos_reason_injury} · 1,3 km · „glezna”',
          );
          expect(
            call.details!.android!.channelName,
            expectedL10n.incoming_sos_channel_name,
          );
          expect(
            call.details!.android!.actions!.map((a) => a.title),
            [expectedL10n.incoming_sos_navigate, expectedL10n.incoming_sos_seen],
          );
        }
      },
    );

    test(
      'chosenLocale de or fr uses AppLocalizationsDe/Fr even on en/ro device or when isRo: false is also passed',
      () async {
        for (final entry in <(Locale, Matcher)>[
          (const Locale('de'), isA<AppLocalizationsDe>()),
          (const Locale('fr'), isA<AppLocalizationsFr>()),
        ]) {
          final (chosen, typeMatcher) = entry;
          final expectedL10n = lookupAppLocalizations(chosen);
          AppLocalizations? captured;
          final plugin = _FakePlugin();
          await makeHelper(
            plugin,
            deviceLocale: const Locale('en', 'US'),
            l10nLookup: (loc) => captured = lookupAppLocalizations(loc),
          ).showNearbySosNotification(
            sos: _alert(),
            distanceMeters: 1250,
            chosenLocale: chosen,
            isRo: false,
          );
          expect(captured, typeMatcher);
          expect(plugin.calls.single.title, expectedL10n.incoming_sos_title('Ana'));
          expect(
            plugin.calls.single.body,
            '${expectedL10n.sos_reason_injury} · 1,3 km · „glezna”',
          );
        }
      },
    );

    test(
      'unsupported Locale("ja") falls back to English (never Romanian)',
      () async {
        AppLocalizations? captured;
        final plugin = _FakePlugin();
        await makeHelper(
          plugin,
          deviceLocale: const Locale('ja', 'JP'),
          l10nLookup: (loc) => captured = lookupAppLocalizations(loc),
        ).showNearbySosNotification(sos: _alert(), distanceMeters: 1250);
        expect(captured, isA<AppLocalizationsEn>());
        expect(plugin.calls.single.title, 'Ana needs help');
        expect(plugin.calls.single.body, "I'm injured · 1.3 km · „glezna”");
      },
    );

    test(
      'legacy isRo true/false is ignored in favour of resolveAppLocale (H.3-1)',
      () async {
        final expectedDe = lookupAppLocalizations(const Locale('de'));
        for (final legacyIsRo in const [true, false]) {
          AppLocalizations? captured;
          final plugin = _FakePlugin();
          await makeHelper(
            plugin,
            deviceLocale: const Locale('de', 'DE'),
            l10nLookup: (loc) => captured = lookupAppLocalizations(loc),
          ).showNearbySosNotification(
            sos: _alert(),
            distanceMeters: 1250,
            isRo: legacyIsRo,
          );
          expect(captured, isA<AppLocalizationsDe>());
          expect(
            plugin.calls.single.title,
            expectedDe.incoming_sos_title('Ana'),
          );
          expect(
            plugin.calls.single.body,
            '${expectedDe.sos_reason_injury} · 1,3 km · „glezna”',
          );
        }
      },
    );

    test(
      'sendHeartbeat, notifyBleNearbySos, and connectStream preserve de/fr locale without collapsing to en',
      () async {
        // User is ~1.55 km south of _alert() (45.48395, 25.59129) -> 1,6 km in de/fr, 1.6 km in en.
        const userLat = 45.47;
        const userLon = 25.59129;

        TrailLiveService makeSvc(
          _FakePlugin plugin,
          HttpClientAdapter adapter,
          Locale deviceLocale,
        ) {
          final dio = Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
            ..httpClientAdapter = adapter;
          return TrailLiveService(
            dio: dio,
            tokenLoader: () async => 'c' * 64,
            notifiedStoreFile: () async => null,
            deviceLocale: () => deviceLocale,
            notificationHelper: makeHelper(plugin, deviceLocale: deviceLocale),
          );
        }

        final pluginHb = _FakePlugin();
        final sHb = makeSvc(
          pluginHb,
          _JsonQueueAdapter(<Map<String, Object?>>[
            <String, Object?>{
              'activeHikers30m': 1,
              'sosAlerts': <Object?>[_alert().toJson()],
            },
          ]),
          const Locale('de', 'DE'),
        );
        await sHb.sendHeartbeat(lat: userLat, lon: userLon, inNavigation: false);
        expect(pluginHb.calls.single.body, contains('1,6 km'));

        IncomingSosBus.instance = IncomingSosBus();
        final pluginBle = _FakePlugin();
        final sBle = makeSvc(
          pluginBle,
          _JsonQueueAdapter(const []),
          const Locale('fr', 'FR'),
        );
        await sBle.notifyBleNearbySos(
          _alert(),
          userLat: userLat,
          userLon: userLon,
        );
        expect(pluginBle.calls.single.body, contains('1,6 km'));

        IncomingSosBus.instance = IncomingSosBus();
        final pluginSse = _FakePlugin();
        final sSse = makeSvc(
          pluginSse,
          _SseAdapter(
            'id: 1\nevent: sos_alert\ndata: ${jsonEncode(<String, Object?>{'sos': _alert().toJson()})}\n\n',
          ),
          const Locale('de', 'DE'),
        );
        await sSse.connectStream(lat: userLat, lon: userLon).toList();
        expect(pluginSse.calls.single.body, contains('1,6 km'));
      },
    );

    test(
      'all 16 AppLocalizations.supportedLocales work directly in showNearbySosNotification',
      () async {
        expect(AppLocalizations.supportedLocales, hasLength(16));
        for (final locale in AppLocalizations.supportedLocales) {
          final expectedL10n = lookupAppLocalizations(locale);
          final plugin = _FakePlugin();
          await makeHelper(plugin, deviceLocale: const Locale('en'))
              .showNearbySosNotification(
                sos: _alert(),
                distanceMeters: 1250,
                chosenLocale: locale,
              );
          final call = plugin.calls.single;
          expect(
            call.title,
            expectedL10n.incoming_sos_title('Ana'),
            reason: 'locale=${locale.languageCode}',
          );
          expect(
            call.body,
            '${expectedL10n.sos_reason_injury} · '
            '${formatSosDistance(1250, expectedL10n.localeName)} · „glezna”',
            reason: 'locale=${locale.languageCode}',
          );
          expect(
            call.details!.android!.channelName,
            expectedL10n.incoming_sos_channel_name,
            reason: 'locale=${locale.languageCode}',
          );
          expect(
            call.details!.android!.actions!.map((a) => a.title).toList(),
            [expectedL10n.incoming_sos_navigate, expectedL10n.incoming_sos_seen],
            reason: 'locale=${locale.languageCode}',
          );
        }
      },
    );
  });

  group('SOS notification dynamic locale & provider wiring (H.3-1)', () {
    setUp(() {
      IncomingSosBus.instance = IncomingSosBus();
      resetLocalNotificationsInitForTest();
    });
    tearDown(() {
      IncomingSosBus.instance = IncomingSosBus();
      resetLocalNotificationsInitForTest();
    });

    test(
      'setChosenLocale dynamically switches de -> fr -> null (device fallback) and ignores legacy isRo on heartbeat, SSE, and BLE',
      () async {
        const userLat = 45.47;
        const userLon = 25.59129;
        final expectedDe = lookupAppLocalizations(const Locale('de'));
        final expectedFr = lookupAppLocalizations(const Locale('fr'));
        final expectedEn = lookupAppLocalizations(const Locale('en'));

        final alert1 = _alert();
        final alert2 = _alert().copyWith(
          id: 'srv2',
          clientSosId: 'fedcba9876543210',
        );
        final alert3 = _alert().copyWith(
          id: 'srv3',
          clientSosId: '1122334455667788',
        );

        final capturedL10n = <AppLocalizations>[];
        final plugin = _FakePlugin();
        final dio = Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
          ..httpClientAdapter = _LiveRoutingAdapter(
            heartbeatResponses: <Object>[
              <String, Object?>{
                'activeHikers30m': 1,
                'sosAlerts': <Object?>[alert1.toJson()],
              },
              <String, Object?>{
                'activeHikers30m': 1,
                'sosAlerts': <Object?>[alert2.toJson()],
              },
              <String, Object?>{
                'activeHikers30m': 1,
                'sosAlerts': <Object?>[alert3.toJson()],
              },
            ],
            onSosStatusRequest: (_) async => _LiveRoutingAdapter.jsonResponse(
              const <String, Object?>{'status': 'active'},
            ),
          );

        final service = TrailLiveService(
          dio: dio,
          tokenLoader: () async => 'c' * 64,
          notifiedStoreFile: () async => null,
          chosenLocale: const Locale('de'),
          deviceLocale: () => const Locale('en', 'US'),
          notificationHelper: SosLocalNotificationHelper(
            plugin: plugin,
            ensureInitializedOverride: () async => true,
            isAndroidOverride: false,
            quietAfter: const Duration(hours: 1),
            deviceLocale: () => const Locale('en', 'US'),
            l10nLookup: (loc) {
              final l = lookupAppLocalizations(loc);
              capturedL10n.add(l);
              return l;
            },
          ),
        );

        // 1. Chosen 'de' on en_US device (even with legacy isRo: false).
        await service.sendHeartbeat(
          lat: userLat,
          lon: userLon,
          inNavigation: true,
          isRo: false,
        );
        expect(capturedL10n.last, isA<AppLocalizationsDe>());
        expect(plugin.calls.last.title, expectedDe.incoming_sos_title('Ana'));
        expect(plugin.calls.last.body, contains('1,6 km'));

        // 2. Dynamically switch to 'fr'.
        service.setChosenLocale(const Locale('fr'));
        await service.sendHeartbeat(
          lat: userLat,
          lon: userLon,
          inNavigation: true,
          isRo: true,
        );
        expect(capturedL10n.last, isA<AppLocalizationsFr>());
        expect(plugin.calls.last.title, expectedFr.incoming_sos_title('Ana'));
        expect(plugin.calls.last.body, contains('1,6 km'));

        // 3. Dynamically reset to null -> falls back to device en_US (even with isRo: true).
        service.setChosenLocale(null);
        await service.sendHeartbeat(
          lat: userLat,
          lon: userLon,
          inNavigation: true,
          isRo: true,
        );
        expect(capturedL10n.last, isA<AppLocalizationsEn>());
        expect(plugin.calls.last.title, expectedEn.incoming_sos_title('Ana'));
        expect(plugin.calls.last.body, contains('1.6 km'));
        await service.flushPendingSosClosureChecksForTest();
      },
    );

    test(
      'trailLiveServiceProvider listens to localeProvider and updates chosenLocale dynamically (de -> fr -> null) without recreating service',
      () {
        final testLocaleProvider =
            NotifierProvider<_TestLocaleNotifier, Locale?>(
              _TestLocaleNotifier.new,
            );
        final dio = Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'));
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWithValue(dio),
            localeProvider.overrideWith((ref) => ref.watch(testLocaleProvider)),
          ],
        );
        addTearDown(container.dispose);

        // Ensure apiProvider is initialized so trailLiveServiceProvider creates the service.
        container.read(apiProvider);
        final svcInitial = container.read(trailLiveServiceProvider);
        expect(svcInitial, isNotNull);
        expect(svcInitial!.chosenLocaleForTest, const Locale('de'));

        container.read(testLocaleProvider.notifier).setLocale(const Locale('fr'));
        final svcAfterFr = container.read(trailLiveServiceProvider);
        expect(identical(svcInitial, svcAfterFr), isTrue);
        expect(svcAfterFr!.chosenLocaleForTest, const Locale('fr'));

        container.read(testLocaleProvider.notifier).setLocale(null);
        final svcAfterNull = container.read(trailLiveServiceProvider);
        expect(identical(svcInitial, svcAfterNull), isTrue);
        expect(svcAfterNull!.chosenLocaleForTest, isNull);
      },
    );
  });
}

class _TestLocaleNotifier extends Notifier<Locale?> {
  @override
  Locale? build() => const Locale('de');

  void setLocale(Locale? next) => state = next;
}
