import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/models/surface_verdict.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/surface_verdict_repository.dart';

typedef _AdapterHandler =
    Future<ResponseBody> Function(RequestOptions options);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  _AdapterHandler handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Object data, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
    },
  );
}

DioException _offlineError(RequestOptions options) {
  return DioException(
    requestOptions: options,
    type: DioExceptionType.connectionError,
    error: const SocketException('Network unreachable'),
  );
}

DioException _badRequestError(RequestOptions options) {
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(
      requestOptions: options,
      statusCode: 400,
      data: <String, Object?>{'message': 'Invalid firmness'},
    ),
  );
}

class _MutableOnline extends OnlineStatus {
  _MutableOnline(this._initial);

  final bool _initial;

  @override
  bool build() => _initial;

  void setOnline(bool value) => state = value;
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('surface_verdict_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'SurfaceFirmness and TrailRideVerdict JSON round-trip preserves all fields',
    () {
      final updated = DateTime.utc(2026, 11, 26, 8, 30, 0);
      final verdict = TrailRideVerdict(
        trailId: 'trail-bucegi',
        firmness: SurfaceFirmness.icy,
        firmnessScores: const <SurfaceFirmness, double>{
          SurfaceFirmness.icy: 0.75,
          SurfaceFirmness.powder: 0.25,
        },
        recentVotesCount: 4,
        isWeatherEstimated: false,
        cramponsRecommended: true,
        windHoldRisk: true,
        snowDepthCm: 18.5,
        updatedAt: updated,
      );

      final decoded = TrailRideVerdict.fromJson(verdict.toJson());
      expect(decoded.trailId, 'trail-bucegi');
      expect(decoded.firmness, SurfaceFirmness.icy);
      expect(decoded.firmnessScores[SurfaceFirmness.icy], 0.75);
      expect(decoded.firmnessScores[SurfaceFirmness.powder], 0.25);
      expect(decoded.recentVotesCount, 4);
      expect(decoded.isWeatherEstimated, isFalse);
      expect(decoded.cramponsRecommended, isTrue);
      expect(decoded.windHoldRisk, isTrue);
      expect(decoded.snowDepthCm, 18.5);
      expect(decoded.updatedAt, updated);
    },
  );

  test(
    'fetches verdict, caches atomically under surface_verdict_cache/<trailId>.json, and serves cached copy offline',
    () async {
      var online = true;
      final adapter = _FakeAdapter((options) async {
        if (!online) {
          throw _offlineError(options);
        }
        return _jsonBody(<String, Object?>{
          'trailId': 'trail-42',
          'firmness': 'powder',
          'firmnessScores': <String, double>{
            'powder': 0.85,
            'packed': 0.15,
          },
          'recentVotesCount': 3,
          'isWeatherEstimated': false,
          'cramponsRecommended': false,
          'windHoldRisk': false,
          'snowDepthCm': 34.0,
          'updatedAt': '2026-11-26T08:00:00Z',
        });
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      final repo = SurfaceVerdictRepository(
        dio: dio,
        directoryProvider: () async => tempDir,
        tokenLoader: () async => 'a' * 64,
      );

      final fresh = await repo.fetchVerdict('trail-42');
      expect(fresh, isNotNull);
      expect(fresh!.fromCache, isFalse);
      expect(fresh.firmness, SurfaceFirmness.powder);
      expect(fresh.snowDepthCm, 34.0);
      expect(fresh.recentVotesCount, 3);
      expect(adapter.requests.single.headers['X-Device-Token'], 'a' * 64);

      final cacheFile = File(
        p.join(tempDir.path, 'surface_verdict_cache', 'trail-42.json'),
      );
      expect(await cacheFile.exists(), isTrue);
      final siblings = cacheFile.parent.listSync();
      expect(siblings.where((e) => e.path.contains('.tmp.')), isEmpty);

      // Simulate offline: fetchVerdict returns atomic disk cache copy.
      online = false;
      final cached = await repo.fetchVerdict('trail-42');
      expect(cached, isNotNull);
      expect(cached!.fromCache, isTrue);
      expect(cached.firmness, SurfaceFirmness.powder);
      expect(cached.snowDepthCm, 34.0);
      expect(cached.recentVotesCount, 3);
    },
  );

  test(
    'queues offline votes atomically in surface_verdict_outbox.json and flushPending() drains when network recovers',
    () async {
      var online = false;
      final postedPayloads = <Map<String, dynamic>>[];

      final adapter = _FakeAdapter((options) async {
        if (!online) {
          throw _offlineError(options);
        }
        if (options.method == 'POST' &&
            options.path.endsWith('/trail/trail-99/ride-verdict')) {
          final body = Map<String, dynamic>.from(options.data as Map);
          postedPayloads.add(body);
          return _jsonBody(<String, Object?>{
            'trailId': 'trail-99',
            'firmness': body['firmness'],
            'firmnessScores': <String, double>{
              body['firmness'] as String: 1.0,
            },
            'recentVotesCount': 1,
            'isWeatherEstimated': false,
            'cramponsRecommended': body['cramponsNeeded'] == true,
            'windHoldRisk': true,
            'snowDepthCm': (body['snowDepthCm'] as num?)?.toDouble() ?? 0.0,
            'updatedAt': '2026-11-26T09:00:00Z',
          });
        }
        return _jsonBody(<String, Object?>{});
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      final repo = SurfaceVerdictRepository(
        dio: dio,
        directoryProvider: () async => tempDir,
        tokenLoader: () async => 'b' * 64,
        clock: () => DateTime.utc(2026, 11, 26, 8, 45),
      );

      // Submit while offline -> queued atomically in surface_verdict_outbox.json
      final optimistic = await repo.submitVote(
        'trail-99',
        firmness: SurfaceFirmness.icy,
        snowDepthCm: 15.0,
        cramponsNeeded: true,
      );
      expect(optimistic.isPendingSync, isTrue);
      expect(optimistic.firmness, SurfaceFirmness.icy);
      expect(optimistic.cramponsRecommended, isTrue);
      expect(optimistic.snowDepthCm, 15.0);

      final outboxFile = File(
        p.join(tempDir.path, 'surface_verdict_outbox.json'),
      );
      expect(await outboxFile.exists(), isTrue);
      final pending = await repo.loadPendingVotes();
      expect(pending, hasLength(1));
      expect(pending.single.trailId, 'trail-99');
      expect(pending.single.firmness, SurfaceFirmness.icy);
      expect(pending.single.snowDepthCm, 15.0);
      expect(pending.single.cramponsNeeded, isTrue);

      // Still offline -> flushPending() keeps item queued and returns 0
      expect(await repo.flushPending(), 0);
      expect(await repo.loadPendingVotes(), hasLength(1));

      // Network recovers -> flushPending() drains outbox and updates cache
      online = true;
      final flushed = await repo.flushPending();
      expect(flushed, 1);
      expect(postedPayloads, hasLength(1));
      expect(postedPayloads.single['firmness'], 'icy');
      expect(postedPayloads.single['snowDepthCm'], 15.0);
      expect(postedPayloads.single['cramponsNeeded'], isTrue);
      expect(await repo.loadPendingVotes(), isEmpty);

      final cacheFile = File(
        p.join(tempDir.path, 'surface_verdict_cache', 'trail-99.json'),
      );
      expect(await cacheFile.exists(), isTrue);
      final cachedJson =
          jsonDecode(await cacheFile.readAsString()) as Map<String, dynamic>;
      expect(cachedJson['firmness'], 'icy');
      expect(cachedJson['windHoldRisk'], isTrue);
    },
  );

  test(
    'permanent 4xx on submitVote rethrows without queuing and Riverpod provider auto-flushes on reconnect',
    () async {
      var online = false;
      var return400 = true;

      final adapter = _FakeAdapter((options) async {
        if (!online) {
          throw _offlineError(options);
        }
        if (return400) {
          throw _badRequestError(options);
        }
        return _jsonBody(<String, Object?>{
          'trailId': 'trail-7',
          'firmness': 'wet',
          'firmnessScores': <String, double>{'wet': 1.0},
          'recentVotesCount': 1,
          'isWeatherEstimated': false,
          'cramponsRecommended': false,
          'windHoldRisk': false,
          'snowDepthCm': 0.0,
          'updatedAt': '2026-11-26T09:10:00Z',
        });
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      final onlineNotifier = _MutableOnline(false);
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWithValue(dio),
          onlineStatusProvider.overrideWith(() => onlineNotifier),
          surfaceVerdictDirectoryProvider.overrideWithValue(() async => tempDir),
          surfaceVerdictDeviceTokenProvider.overrideWithValue(
            () async => 'c' * 64,
          ),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(surfaceVerdictRepositoryProvider);

      // Queue one vote while offline
      await repo.submitVote(
        'trail-7',
        firmness: SurfaceFirmness.wet,
        cramponsNeeded: false,
      );
      expect(await repo.loadPendingVotes(), hasLength(1));

      // Reconnect -> Riverpod listener auto-flushes
      online = true;
      return400 = false;
      onlineNotifier.setOnline(true);

      // Give microtask/async flush a moment to complete
      for (var i = 0; i < 20; i++) {
        if ((await repo.loadPendingVotes()).isEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await repo.loadPendingVotes(), isEmpty);

      // Permanent 400 error on direct submitVote rethrows without queuing
      return400 = true;
      await expectLater(
        () => repo.submitVote(
          'trail-7',
          firmness: SurfaceFirmness.mud,
          cramponsNeeded: false,
        ),
        throwsA(isA<DioException>()),
      );
      expect(await repo.loadPendingVotes(), isEmpty);
    },
  );
}
