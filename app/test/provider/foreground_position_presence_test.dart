import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/trail_live_service.dart';

class _FakeGeolocatorPlatform extends GeolocatorPlatform {
  final StreamController<Position> positionController =
      StreamController<Position>.broadcast();
  final StreamController<ServiceStatus> statusController =
      StreamController<ServiceStatus>.broadcast();

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      positionController.stream;

  @override
  Stream<ServiceStatus> getServiceStatusStream() => statusController.stream;

  void emitFix({
    required double lat,
    required double lon,
    required DateTime timestamp,
  }) {
    positionController.add(
      Position(
        latitude: lat,
        longitude: lon,
        timestamp: timestamp,
        accuracy: 8.0,
        altitude: 1200.0,
        altitudeAccuracy: 5.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 0.0,
        speedAccuracy: 0.0,
      ),
    );
  }

  Future<void> dispose() async {
    await positionController.close();
    await statusController.close();
  }
}

class _HeartbeatCaptureAdapter implements HttpClientAdapter {
  final List<Map<String, dynamic>> heartbeatPayloads = <Map<String, dynamic>>[];
  final List<DateTime> heartbeatTimestamps = <DateTime>[];
  int clearHeartbeatCalls = 0;
  DateTime Function() now = DateTime.now;
  Map<String, dynamic>? nearbySosJson;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'POST' && options.path.endsWith('/live/heartbeat')) {
      final data = options.data;
      if (data is Map) {
        heartbeatPayloads.add(Map<String, dynamic>.from(data));
      }
      heartbeatTimestamps.add(now());
      final body = jsonEncode(<String, dynamic>{
        'activeHikers30m': 0,
        'reports': <Object>[],
        'sosAlerts': nearbySosJson == null
            ? <Object>[]
            : <Map<String, dynamic>>[nearbySosJson!],
      });
      return ResponseBody.fromString(
        body,
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    }
    if (options.method == 'DELETE' && options.path.endsWith('/live/heartbeat')) {
      clearHeartbeatCalls++;
      return ResponseBody.fromString('', 204);
    }
    return ResponseBody.fromString('{}', 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'ForegroundPositionStream sends coarse presence:false heartbeats every 2 min, '
    'delivers nearby SOS, and does not call clearHeartbeat on release',
    () {
      fakeAsync((async) {
        final fakeGeo = _FakeGeolocatorPlatform();
        final prevGeo = GeolocatorPlatform.instance;
        GeolocatorPlatform.instance = fakeGeo;

        final startTime = DateTime.utc(2026, 11, 19, 12, 0, 0);
        final fakeClock = async.getClock(startTime);
        final prevClock = ForegroundPositionStream.clock;
        ForegroundPositionStream.clock = fakeClock.now;

        final adapter = _HeartbeatCaptureAdapter()
          ..now = fakeClock.now
          ..nearbySosJson = <String, dynamic>{
            'id': 'sos_nearby_1',
            'reason': 'injured',
            'message': 'Entorsă pe creastă',
            'requesterName': 'Andrei',
            'lat': 45.451,
            'lon': 25.462,
            'ele': 2100.0,
            'status': 'active',
            'isMine': false,
            'created': startTime.toIso8601String(),
          };

        final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
          ..httpClientAdapter = adapter;

        final notifiedSos = <SosAlertModel>[];
        final liveService = TrailLiveService(
          dio: dio,
          tokenLoader: () async =>
              '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
          notifiedStoreFile: () async => null,
          nowForNotified: fakeClock.now,
          onSosNotificationCallback: (sos, _) async {
            notifiedSos.add(sos);
          },
        );

        final container = ProviderContainer(
          overrides: [
            trailLiveServiceProvider.overrideWithValue(liveService),
          ],
        );

        try {
          final notifier = container.read(
            foregroundPositionStreamProvider.notifier,
          );
          notifier.acquire();
          async.flushMicrotasks();

          // Emit fixes every 30 seconds for 5 simulated minutes (t=0 .. t=5m).
          for (var i = 0; i <= 10; i++) {
            fakeGeo.emitFix(
              lat: 45.445833 + i * 0.0001,
              lon: 25.456389 + i * 0.0001,
              timestamp: fakeClock.now(),
            );
            async.flushMicrotasks();
            if (i < 10) {
              async.elapse(const Duration(seconds: 30));
            }
          }

          // Over 5 minutes with a 2-minute interval: t=0m, t=2m, t=4m -> 3 heartbeats.
          expect(adapter.heartbeatPayloads.length, 3);
          expect(
            adapter.heartbeatTimestamps,
            <DateTime>[
              startTime,
              startTime.add(const Duration(minutes: 2)),
              startTime.add(const Duration(minutes: 4)),
            ],
          );
          for (final payload in adapter.heartbeatPayloads) {
            expect(payload['presence'], isFalse);
            expect(payload['inNavigation'], isFalse);
            final lat = (payload['lat'] as num).toDouble();
            final lon = (payload['lon'] as num).toDouble();
            // Rounded to 0.01 degrees (~1 km).
            expect((lat * 100).roundToDouble() / 100, closeTo(lat, 1e-9));
            expect((lon * 100).roundToDouble() / 100, closeTo(lon, 1e-9));
          }
          expect(adapter.heartbeatPayloads.first['lat'], closeTo(45.45, 1e-9));
          expect(adapter.heartbeatPayloads.first['lon'], closeTo(25.46, 1e-9));

          // Nearby SOS returned by the fake server still reaches the notifier.
          expect(notifiedSos, hasLength(1));
          expect(notifiedSos.first.id, 'sos_nearby_1');

          // Releasing the stream must not call clearHeartbeat (no presence recorded).
          notifier.release();
          async.flushMicrotasks();
          expect(adapter.clearHeartbeatCalls, 0);
        } finally {
          ForegroundPositionStream.clock = prevClock;
          container.dispose();
          GeolocatorPlatform.instance = prevGeo;
          unawaited(fakeGeo.dispose());
        }
      });
    },
  );

  test(
    'TrailLiveService.sendHeartbeat omits presence:false by default and sends it when presence is false',
    () async {
      final adapter = _HeartbeatCaptureAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final service = TrailLiveService(
        dio: dio,
        tokenLoader: () async =>
            '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        notifiedStoreFile: () async => null,
      );

      await service.sendHeartbeat(
        lat: 45.445833,
        lon: 25.456389,
        inNavigation: true,
      );
      await service.sendHeartbeat(
        lat: 45.45,
        lon: 25.46,
        inNavigation: false,
        presence: false,
      );

      expect(adapter.heartbeatPayloads, hasLength(2));
      expect(adapter.heartbeatPayloads[0].containsKey('presence'), isFalse);
      expect(adapter.heartbeatPayloads[0]['inNavigation'], isTrue);
      expect(adapter.heartbeatPayloads[1]['presence'], isFalse);
      expect(adapter.heartbeatPayloads[1]['inNavigation'], isFalse);
    },
  );

  group('ForegroundPositionStream heartbeat locale (H.1-4)', () {
    Future<String> runForegroundHeartbeatAndCaptureSosTitle({
      required Locale deviceLocale,
      required Locale? appLocaleOverride,
    }) async {
      IncomingSosBus.instance = IncomingSosBus();
      resetLocalNotificationsInitForTest();

      final shownTitles = <String>[];
      final fakePlugin = _TitleCapturePlugin(shownTitles);
      final fakeGeo = _FakeGeolocatorPlatform();
      final prevGeo = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = fakeGeo;

      final prevClock = ForegroundPositionStream.clock;
      final prevDeviceLocale = ForegroundPositionStream.deviceLocale;
      final startTime = DateTime.utc(2026, 11, 23, 12, 0, 0);
      ForegroundPositionStream.clock = () => startTime;
      ForegroundPositionStream.deviceLocale = () => deviceLocale;

      final adapter = _HeartbeatCaptureAdapter();
      adapter.now = () => startTime;
      adapter.nearbySosJson = <String, dynamic>{
          'id': 'sos_locale_1',
          'reason': 'injury',
          'message': 'glezna',
          'requesterName': 'Andrei',
          'lat': 45.451,
          'lon': 25.462,
          'ele': 2100.0,
          'status': 'active',
          'isMine': false,
          'created': startTime.toIso8601String(),
        };

      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
        ..httpClientAdapter = adapter;

      final liveService = TrailLiveService(
        dio: dio,
        tokenLoader: () async =>
            '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        notifiedStoreFile: () async => null,
        deviceLocale: () => deviceLocale,
        notificationHelper: SosLocalNotificationHelper(
          plugin: fakePlugin,
          ensureInitializedOverride: () async => true,
          isAndroidOverride: false,
          quietAfter: const Duration(hours: 1),
          deviceLocale: () => deviceLocale,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          trailLiveServiceProvider.overrideWithValue(liveService),
          localeProvider.overrideWithValue(appLocaleOverride),
        ],
      );

      try {
        final notifier = container.read(
          foregroundPositionStreamProvider.notifier,
        );
        notifier.acquire();
        await Future<void>.delayed(Duration.zero);
        fakeGeo.emitFix(
          lat: 45.45,
          lon: 25.46,
          timestamp: startTime,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(shownTitles, hasLength(1));
        return shownTitles.single;
      } finally {
        ForegroundPositionStream.clock = prevClock;
        ForegroundPositionStream.deviceLocale = prevDeviceLocale;
        container.dispose();
        GeolocatorPlatform.instance = prevGeo;
        await fakeGeo.dispose();
        IncomingSosBus.instance = IncomingSosBus();
        resetLocalNotificationsInitForTest();
      }
    }

    test('de device with no app override notifies in English', () async {
      final title = await runForegroundHeartbeatAndCaptureSosTitle(
        deviceLocale: const Locale('de', 'DE'),
        appLocaleOverride: null,
      );
      expect(title, 'Andrei needs help');
    });

    test('de device with Locale(ro) override notifies in Romanian', () async {
      final title = await runForegroundHeartbeatAndCaptureSosTitle(
        deviceLocale: const Locale('de', 'DE'),
        appLocaleOverride: const Locale('ro'),
      );
      expect(title, 'Andrei are nevoie de ajutor');
    });

    test('ro device with Locale(en) override notifies in English', () async {
      final title = await runForegroundHeartbeatAndCaptureSosTitle(
        deviceLocale: const Locale('ro', 'RO'),
        appLocaleOverride: const Locale('en'),
      );
      expect(title, 'Andrei needs help');
    });

    test('ro device with no app override notifies in Romanian', () async {
      final title = await runForegroundHeartbeatAndCaptureSosTitle(
        deviceLocale: const Locale('ro', 'RO'),
        appLocaleOverride: null,
      );
      expect(title, 'Andrei are nevoie de ajutor');
    });

    test(
      'H.3-1: foreground heartbeat drops redundant isRo and passes chosenLocale',
      () async {
        final fakeGeo = _FakeGeolocatorPlatform();
        final prevGeo = GeolocatorPlatform.instance;
        GeolocatorPlatform.instance = fakeGeo;
        final prevClock = ForegroundPositionStream.clock;
        final startTime = DateTime.utc(2026, 11, 23, 12, 0, 0);
        ForegroundPositionStream.clock = () => startTime;

        final spy = _SpyHeartbeatLiveService();
        final container = ProviderContainer(
          overrides: [
            trailLiveServiceProvider.overrideWithValue(spy),
            localeProvider.overrideWithValue(const Locale('de')),
          ],
        );

        try {
          final notifier = container.read(
            foregroundPositionStreamProvider.notifier,
          );
          notifier.acquire();
          await Future<void>.delayed(Duration.zero);
          fakeGeo.emitFix(lat: 45.45, lon: 25.46, timestamp: startTime);
          await Future<void>.delayed(const Duration(milliseconds: 20));

          expect(spy.seenIsRo, [isNull]);
          expect(spy.seenChosenLocale, [const Locale('de')]);
        } finally {
          ForegroundPositionStream.clock = prevClock;
          container.dispose();
          GeolocatorPlatform.instance = prevGeo;
          await fakeGeo.dispose();
        }
      },
    );
  });
}

class _SpyHeartbeatLiveService extends TrailLiveService {
  _SpyHeartbeatLiveService()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1')),
        tokenLoader: () async => '0' * 64,
        notifiedStoreFile: () async => null,
      );

  final List<bool?> seenIsRo = <bool?>[];
  final List<Locale?> seenChosenLocale = <Locale?>[];

  @override
  Future<TrailLiveSummary?> sendHeartbeat({
    String? trailId,
    required double lat,
    required double lon,
    double? ele,
    bool inNavigation = false,
    bool stationary = false,
    bool presence = true,
    String? stateHash,
    bool? isRo,
    Locale? chosenLocale,
  }) async {
    seenIsRo.add(isRo);
    seenChosenLocale.add(chosenLocale);
    return const TrailLiveSummary(activeHikers30m: 0);
  }
}

class _TitleCapturePlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  _TitleCapturePlugin(this.titles);
  final List<String> titles;

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    if (title != null) titles.add(title);
  }
}
