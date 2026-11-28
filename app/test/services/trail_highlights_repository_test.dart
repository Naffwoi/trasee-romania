import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/trail_highlights_repository.dart';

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
    tempDir = await Directory.systemTemp.createTemp('highlights_repo_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'fetches highlights and trail-view, caches atomically under highlights_cache/<trailId>.json, and serves offline cache',
    () async {
      var online = true;
      final adapter = _FakeAdapter((options) async {
        if (!online) {
          throw _offlineError(options);
        }
        if (options.path.endsWith('/trail/trail-1/highlights')) {
          return _jsonBody(<String, Object?>{
            'trailId': 'trail-1',
            'trailViewCount': 2,
            'highlights': [
              <String, Object?>{
                'id': 'hl-1',
                'trailId': 'trail-1',
                'kind': 'point',
                'category': 'spring',
                'title': 'Izvorul Rece',
                'description': 'Apă rece tot anul.',
                'lat': 45.42,
                'lon': 25.51,
                'ele': 1420.0,
                'alongTrackStartM': 2400.0,
                'alongTrackEndM': 2400.0,
                'upvotes': 7,
                'gpsVerified': true,
                'privateLandWarning': false,
                'tips': [
                  <String, Object?>{
                    'id': 'tip-1',
                    'highlightId': 'hl-1',
                    'tip': 'Curge constant și în august secetos',
                    'seasonTag': 'summer',
                    'upvotes': 3,
                    'gpsVerified': true,
                  },
                ],
              },
            ],
          });
        }
        if (options.path.endsWith('/trail/trail-1/trail-view')) {
          return _jsonBody(<String, Object?>{
            'trailId': 'trail-1',
            'season': options.queryParameters['season'] ?? 'all',
            'photos': [
              <String, Object?>{
                'id': 'ph-summer',
                'trailId': 'trail-1',
                'highlightId': 'hl-1',
                'photoUrl': '/api/v1/files/trail_view_photos/ph-summer/a.jpg',
                'photoThumbUrl':
                    '/api/v1/files/trail_view_photos/ph-summer/a.jpg?thumb=300x300',
                'caption': 'Creastă în iulie',
                'lat': 45.43,
                'lon': 25.50,
                'ele': 2100.0,
                'alongTrackM': 4100.0,
                'capturedMonth': 7,
                'season': 'summer',
                'gpsVerified': true,
                'upvotes': 4,
              },
              <String, Object?>{
                'id': 'ph-winter',
                'trailId': 'trail-1',
                'photoUrl': '/api/v1/files/trail_view_photos/ph-winter/b.jpg',
                'photoThumbUrl':
                    '/api/v1/files/trail_view_photos/ph-winter/b.jpg?thumb=300x300',
                'caption': 'Zăpadă în ianuarie',
                'lat': 45.44,
                'lon': 25.49,
                'ele': 2250.0,
                'alongTrackM': 5100.0,
                'capturedMonth': 1,
                'season': 'winter',
                'gpsVerified': false,
                'upvotes': 2,
              },
            ],
          });
        }
        return _jsonBody(<String, Object?>{});
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      final repo = TrailHighlightsRepository(
        dio: dio,
        directoryProvider: () async => tempDir,
        tokenLoader: () async => 'deadbeef' * 8,
      );

      final res = await repo.fetchHighlights('trail-1');
      expect(res.fromCache, isFalse);
      expect(res.trailViewCount, 2);
      expect(res.highlights, hasLength(1));
      expect(res.highlights.first.title, 'Izvorul Rece');
      expect(res.highlights.first.gpsVerified, isTrue);
      expect(res.highlights.first.tips, hasLength(1));
      expect(adapter.requests.first.headers['X-Device-Token'], 'deadbeef' * 8);

      final photosAll = await repo.fetchTrailView('trail-1');
      expect(photosAll, hasLength(2));
      expect(
        photosAll.first.photoUrl,
        'https://test.local/api/v1/files/trail_view_photos/ph-summer/a.jpg',
      );

      // Atomic cache file exists without any leftover .tmp file.
      final cacheFile = File(
        p.join(tempDir.path, 'highlights_cache', 'trail-1.json'),
      );
      expect(await cacheFile.exists(), isTrue);
      expect(await File('${cacheFile.path}.tmp').exists(), isFalse);

      // Go offline -> served cleanly from disk cache, including season filtering.
      online = false;
      final cachedHighlights = await repo.fetchHighlights('trail-1');
      expect(cachedHighlights.fromCache, isTrue);
      expect(cachedHighlights.highlights, hasLength(1));
      expect(cachedHighlights.highlights.first.id, 'hl-1');

      final cachedWinter = await repo.fetchTrailView(
        'trail-1',
        season: TrailSeasonFilter.winter,
      );
      expect(cachedWinter, hasLength(1));
      expect(cachedWinter.single.id, 'ph-winter');
    },
  );

  test(
    'queues offline highlight, tip, photo, and vote in highlights_pending_outbox.json and flushes FIFO via syncPending()',
    () async {
      var online = false;
      final sentOps = <String>[];
      final adapter = _FakeAdapter((options) async {
        if (!online) {
          throw _offlineError(options);
        }
        if (options.method == 'POST' &&
            options.path.endsWith('/trail/trail-2/highlights')) {
          sentOps.add('create_highlight');
          return _jsonBody(<String, Object?>{
            'highlight': <String, Object?>{
              'id': 'server-hl-99',
              'trailId': 'trail-2',
              'kind': 'point',
              'category': 'viewpoint',
              'title': 'Belvedere Șaua Caprei',
              'lat': 45.6,
              'lon': 24.6,
              'ele': 2315.0,
              'alongTrackStartM': 3200.0,
              'alongTrackEndM': 3200.0,
              'gpsVerified': true,
              'tips': [],
            },
          });
        }
        if (options.method == 'POST' &&
            options.path.endsWith('/highlights/server-hl-99/tips')) {
          sentOps.add('add_tip:server-hl-99');
          return _jsonBody(<String, Object?>{
            'tip': <String, Object?>{
              'id': 'server-tip-5',
              'highlightId': 'server-hl-99',
              'tip': 'Vânt puternic pe creasta vestică',
              'seasonTag': 'autumn',
              'gpsVerified': true,
            },
          });
        }
        if (options.method == 'POST' &&
            options.path.endsWith('/trail/trail-2/trail-view')) {
          sentOps.add('upload_photo');
          return _jsonBody(<String, Object?>{
            'photo': <String, Object?>{
              'id': 'server-ph-7',
              'trailId': 'trail-2',
              'photoUrl': '/api/v1/files/trail_view_photos/server-ph-7/p.jpg',
              'photoThumbUrl':
                  '/api/v1/files/trail_view_photos/server-ph-7/p.jpg?thumb=300x300',
              'caption': 'Panorama spre Negoiu',
              'lat': 45.6,
              'lon': 24.6,
              'ele': 2315.0,
              'alongTrackM': 3200.0,
              'capturedMonth': 10,
              'season': 'autumn',
              'gpsVerified': true,
            },
          });
        }
        if (options.method == 'POST' &&
            options.path.endsWith('/highlights/vote')) {
          final body = Map<String, dynamic>.from(options.data as Map);
          sentOps.add('vote:${body['targetId']}:${body['vote']}');
          return _jsonBody(<String, Object?>{
            'targetType': body['targetType'],
            'targetId': body['targetId'],
            'vote': body['vote'],
            'upvotes': 1,
            'reportCount': 0,
            'hidden': false,
            'alreadyVoted': false,
          });
        }
        if (options.method == 'GET' &&
            options.path.endsWith('/trail/trail-2/highlights')) {
          return _jsonBody(<String, Object?>{
            'trailId': 'trail-2',
            'trailViewCount': 1,
            'highlights': [],
          });
        }
        return _jsonBody(<String, Object?>{});
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      final repo = TrailHighlightsRepository(
        dio: dio,
        directoryProvider: () async => tempDir,
        tokenLoader: () async => 'cafebabe' * 8,
      );

      // 1. Validation guard: tip < 4 words throws immediately without queuing.
      await expectLater(
        () => repo.addTip(
          highlightId: 'hl-any',
          trailId: 'trail-2',
          tip: 'Prea scurt',
        ),
        throwsArgumentError,
      );
      expect(await repo.loadPendingActions(), isEmpty);

      // 2. Offline highlight creation returns optimistic item with isPendingSync=true.
      final pendingHl = await repo.addHighlight(
        trailId: 'trail-2',
        category: HighlightCategory.viewpoint,
        title: 'Belvedere Șaua Caprei',
        lat: 45.6,
        lon: 24.6,
        ele: 2315.0,
        alongTrackStartM: 3200.0,
      );
      expect(pendingHl.isPendingSync, isTrue);

      // 3. Offline tip on that pending highlight queues behind it.
      final pendingTip = await repo.addTip(
        highlightId: pendingHl.id,
        trailId: 'trail-2',
        tip: 'Vânt puternic pe creasta vestică',
        seasonTag: TrailSeasonFilter.autumn,
      );
      expect(pendingTip.isPendingSync, isTrue);
      expect(pendingTip.highlightId, pendingHl.id);

      // 4. Offline photo upload queues with local bytes saved.
      final pendingPhoto = await repo.uploadTrailViewPhoto(
        trailId: 'trail-2',
        photoBytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
        caption: 'Panorama spre Negoiu',
        lat: 45.6,
        lon: 24.6,
        ele: 2315.0,
        alongTrackM: 3200.0,
        capturedMonth: 10,
      );
      expect(pendingPhoto.isPendingSync, isTrue);
      expect(pendingPhoto.localFilePath, isNotNull);
      expect(await File(pendingPhoto.localFilePath!).exists(), isTrue);

      // 5. Offline vote queues as 4th FIFO entry.
      final pendingVote = await repo.vote(
        targetType: 'highlight',
        targetId: pendingHl.id,
        vote: 'up',
      );
      expect(pendingVote.isPendingSync, isTrue);

      // Pending outbox file written atomically with no .tmp file left.
      final outboxFile = File(
        p.join(tempDir.path, 'highlights_pending_outbox.json'),
      );
      expect(await outboxFile.exists(), isTrue);
      expect(await File('${outboxFile.path}.tmp').exists(), isFalse);
      expect(await repo.loadPendingActions(), hasLength(4));

      // Offline fetches include optimistic pending items!
      final offlineHighlights = await repo.fetchHighlights('trail-2');
      expect(offlineHighlights.highlights, hasLength(1));
      expect(offlineHighlights.highlights.first.isPendingSync, isTrue);
      expect(offlineHighlights.highlights.first.tips, hasLength(1));
      expect(offlineHighlights.highlights.first.tips.first.isPendingSync, isTrue);
      expect(offlineHighlights.highlights.first.upvotes, 1);

      final offlinePhotos = await repo.fetchTrailView('trail-2');
      expect(offlinePhotos, hasLength(1));
      expect(offlinePhotos.first.isPendingSync, isTrue);

      // 6. Reconnect and flush FIFO -> temp highlight ID remapped to server-hl-99!
      online = true;
      final synced = await repo.syncPending();
      expect(synced, 4);
      expect(sentOps, [
        'create_highlight',
        'add_tip:server-hl-99',
        'upload_photo',
        'vote:server-hl-99:up',
      ]);
      expect(await repo.loadPendingActions(), isEmpty);
      expect(await File(pendingPhoto.localFilePath!).exists(), isFalse);
    },
  );

  test(
    'Riverpod provider flushes pending outbox automatically when onlineStatus transitions offline -> online',
    () async {
      var online = false;
      final syncedPaths = <String>[];
      final adapter = _FakeAdapter((options) async {
        if (!online) throw _offlineError(options);
        syncedPaths.add(options.path);
        return _jsonBody(<String, Object?>{
          'targetType': 'highlight',
          'targetId': 'hl-7',
          'vote': 'up',
          'upvotes': 5,
          'reportCount': 0,
          'hidden': false,
          'alreadyVoted': false,
        });
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;
      final onlineNotifier = _MutableOnline(false);

      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWithValue(dio),
          onlineStatusProvider.overrideWith(() => onlineNotifier),
          highlightsDirectoryProvider.overrideWithValue(() async => tempDir),
          highlightsDeviceTokenProvider.overrideWithValue(
            () async => '12345678' * 8,
          ),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(trailHighlightsRepositoryProvider);
      await repo.vote(targetType: 'highlight', targetId: 'hl-7', vote: 'up');
      expect(await repo.loadPendingActions(), hasLength(1));

      online = true;
      onlineNotifier.setOnline(true);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(syncedPaths, ['/live/highlights/vote']);
      expect(await repo.loadPendingActions(), isEmpty);
    },
  );

  test(
    'preserves concurrently enqueued tip while syncPending is awaiting network and rewrites mapped highlightId (TRAIL-01)',
    () async {
      var online = false;
      final firstCallStarted = Completer<void>();
      final releaseFirstCall = Completer<void>();
      final sentTips = <(String path, String tip)>[];

      final adapter = _FakeAdapter((options) async {
        if (!online) throw _offlineError(options);
        if (options.method == 'POST' &&
            options.path.endsWith('/trail/trail-race/highlights')) {
          if (!firstCallStarted.isCompleted) {
            firstCallStarted.complete();
          }
          await releaseFirstCall.future;
          return _jsonBody(<String, Object?>{
            'highlight': <String, Object?>{
              'id': 'server-hl-race',
              'trailId': 'trail-race',
              'kind': 'point',
              'category': 'viewpoint',
              'title': 'Belvedere Race',
              'lat': 45.5,
              'lon': 25.5,
              'ele': 1800.0,
              'alongTrackStartM': 1000.0,
              'alongTrackEndM': 1000.0,
              'gpsVerified': true,
              'tips': [],
            },
          });
        }
        if (options.method == 'POST' && options.path.contains('/tips')) {
          final body = Map<String, dynamic>.from(options.data as Map);
          sentTips.add((options.path, body['tip']?.toString() ?? ''));
          return _jsonBody(<String, Object?>{
            'tip': <String, Object?>{
              'id': 'server-tip-race',
              'highlightId': 'server-hl-race',
              'tip': body['tip'],
              'seasonTag': body['seasonTag'] ?? 'all',
              'gpsVerified': true,
            },
          });
        }
        return _jsonBody(<String, Object?>{});
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;
      final repo = TrailHighlightsRepository(
        dio: dio,
        directoryProvider: () async => tempDir,
        tokenLoader: () async => 'feedface' * 8,
      );

      // Queue an initial offline highlight.
      final pendingHl = await repo.addHighlight(
        trailId: 'trail-race',
        category: HighlightCategory.viewpoint,
        title: 'Belvedere Race',
        lat: 45.5,
        lon: 25.5,
        ele: 1800.0,
        alongTrackStartM: 1000.0,
      );
      expect(pendingHl.isPendingSync, isTrue);

      // Start syncing while first network call blocks on releaseFirstCall.
      online = true;
      final syncFuture = repo.syncPending();
      await firstCallStarted.future;

      // Enqueue a tip on the pending highlight while sync is blocked in-flight.
      final concurrentTip = await repo.addTip(
        highlightId: pendingHl.id,
        trailId: 'trail-race',
        tip: 'Poteca este alunecoasă după ploaie',
        seasonTag: TrailSeasonFilter.summer,
      );
      expect(concurrentTip.isPendingSync, isTrue);

      // Release the blocked network call and await sync completion.
      releaseFirstCall.complete();
      final firstSynced = await syncFuture;
      expect(firstSynced, 1);

      // The concurrently enqueued tip must still be in the outbox (not erased)
      // and its highlightId must be rewritten to the minted server ID.
      final remaining = await repo.loadPendingActions();
      expect(remaining, hasLength(1));
      expect(remaining.single.kind, PendingHighlightActionKind.addTip);
      expect(remaining.single.payload['highlightId'], 'server-hl-race');
      expect(
        remaining.single.payload['tip'],
        'Poteca este alunecoasă după ploaie',
      );

      // A subsequent syncPending delivers the preserved tip to the server ID.
      final secondSynced = await repo.syncPending();
      expect(secondSynced, 1);
      expect(sentTips, [
        ('/live/highlights/server-hl-race/tips', 'Poteca este alunecoasă după ploaie'),
      ]);
      expect(await repo.loadPendingActions(), isEmpty);
    },
  );

  test(
    'cleans up orphan .tmp file when atomic JSON write rename fails (TRAIL-17)',
    () async {
      // Force rename failure by placing a directory at the outbox target path.
      final outboxAsDir = Directory(
        p.join(tempDir.path, TrailHighlightsRepository.outboxFileName),
      );
      await outboxAsDir.create(recursive: true);

      final adapter = _FakeAdapter((options) async {
        throw _offlineError(options);
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;
      final repo = TrailHighlightsRepository(
        dio: dio,
        directoryProvider: () async => tempDir,
        tokenLoader: () async => '12345678' * 8,
      );

      await repo.vote(targetType: 'highlight', targetId: 'hl-9', vote: 'up');

      final orphanTmp = File('${outboxAsDir.path}.tmp');
      expect(await orphanTmp.exists(), isFalse);
    },
  );

  test(
    'preserves FIFO order, drops 4xx item, and keeps concurrent append when a later item fails offline (TRAIL-01)',
    () async {
      var online = false;
      var failTipsOffline = false;
      final firstCallStarted = Completer<void>();
      final releaseFirstCall = Completer<void>();

      final adapter = _FakeAdapter((options) async {
        if (!online) throw _offlineError(options);
        if (options.method == 'POST' &&
            options.path.endsWith('/trail/trail-fifo/highlights')) {
          if (!firstCallStarted.isCompleted) firstCallStarted.complete();
          await releaseFirstCall.future;
          return _jsonBody(<String, Object?>{
            'highlight': <String, Object?>{
              'id': 'server-hl-fifo',
              'trailId': 'trail-fifo',
              'kind': 'point',
              'category': 'spring',
              'title': 'Izvor FIFO',
              'lat': 45.5,
              'lon': 25.5,
              'ele': 1500.0,
              'alongTrackStartM': 500.0,
              'alongTrackEndM': 500.0,
              'gpsVerified': true,
              'tips': [],
            },
          });
        }
        if (options.method == 'POST' &&
            options.path.endsWith('/highlights/vote')) {
          // Permanent 4xx error on malformed vote -> must be dropped.
          throw DioException(
            requestOptions: options,
            response: Response<Object?>(
              requestOptions: options,
              statusCode: 400,
              data: <String, Object?>{'error': 'bad vote'},
            ),
            type: DioExceptionType.badResponse,
          );
        }
        if (options.method == 'POST' && options.path.contains('/tips')) {
          if (failTipsOffline) throw _offlineError(options);
          return _jsonBody(<String, Object?>{
            'tip': <String, Object?>{
              'id': 'server-tip-fifo',
              'highlightId': 'server-hl-fifo',
              'tip': 'ok',
              'seasonTag': 'all',
              'gpsVerified': true,
            },
          });
        }
        return _jsonBody(<String, Object?>{});
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;
      final repo = TrailHighlightsRepository(
        dio: dio,
        directoryProvider: () async => tempDir,
        tokenLoader: () async => 'abcd1234' * 8,
      );

      // Queue 3 offline actions: highlight, bad vote (will 400), tip1 (will fail offline).
      final pendingHl = await repo.addHighlight(
        trailId: 'trail-fifo',
        category: HighlightCategory.spring,
        title: 'Izvor FIFO',
        lat: 45.5,
        lon: 25.5,
        ele: 1500.0,
        alongTrackStartM: 500.0,
      );
      await repo.vote(
        targetType: 'highlight',
        targetId: pendingHl.id,
        vote: 'up',
      );
      await repo.addTip(
        highlightId: pendingHl.id,
        trailId: 'trail-fifo',
        tip: 'Primul sfat pus in coada',
      );

      online = true;
      failTipsOffline = true;
      final syncFuture = repo.syncPending();
      await firstCallStarted.future;

      // Enqueue tip2 concurrently while highlight POST is in flight.
      await repo.addTip(
        highlightId: pendingHl.id,
        trailId: 'trail-fifo',
        tip: 'Al doilea sfat pus concurent',
      );

      releaseFirstCall.complete();
      final synced = await syncFuture;
      expect(synced, 1);

      // Highlight succeeded & was removed; 400 vote was permanently dropped;
      // tip1 (offline) + tip2 (concurrent) remain in FIFO order with mapped server ID.
      final remaining = await repo.loadPendingActions();
      expect(remaining, hasLength(2));
      expect(remaining[0].payload['tip'], 'Primul sfat pus in coada');
      expect(remaining[0].payload['highlightId'], 'server-hl-fifo');
      expect(remaining[1].payload['tip'], 'Al doilea sfat pus concurent');
      expect(remaining[1].payload['highlightId'], 'server-hl-fifo');
    },
  );
}
