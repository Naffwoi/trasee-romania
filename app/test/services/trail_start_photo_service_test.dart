import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:exif/exif.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:image/image.dart' as img;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';
import 'package:hiiko/services/trail_start_photo_service.dart';

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.handler);

  final Future<ResponseBody> Function(
    RequestOptions options,
    Uint8List bodyBytes,
  )
  handler;
  final List<RequestOptions> requests = <RequestOptions>[];
  final List<Uint8List> requestBodies = <Uint8List>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final chunks = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        chunks.addAll(chunk);
      }
    }
    final bytes = Uint8List.fromList(chunks);
    requests.add(options);
    requestBodies.add(bytes);
    return handler(options, bytes);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeOnlineStatus extends OnlineStatus {
  _FakeOnlineStatus(this._initial);
  final bool _initial;

  @override
  bool build() => _initial;
}

DioException _dioStatusError(int statusCode, {Object? data}) {
  final req = RequestOptions(path: '/trails/trail1/start-photos');
  return DioException(
    requestOptions: req,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(
      requestOptions: req,
      statusCode: statusCode,
      data: data,
    ),
  );
}

DioException _dioConnectionError() {
  return DioException(
    requestOptions: RequestOptions(path: '/trails/trail1/start-photos'),
    type: DioExceptionType.connectionError,
    error: const SocketException('No route to host'),
  );
}

Uint8List _makeDirtyJpegWithGpsExif() {
  final source = img.Image(width: 64, height: 48);
  img.fill(source, color: img.ColorRgb8(31, 90, 78));
  source.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(
    '2026:11:26 10:15:00',
  );
  source.exif.exifIfd['OffsetTimeOriginal'] = img.IfdValueAscii('+02:00');
  source.exif.gpsIfd[0x0001] = img.IfdValueAscii('N');
  source.exif.gpsIfd[0x0002] = img.IfdValueRational(45, 1)
    ..value.add(img.IfdValueRational(26, 1).value.first)
    ..value.add(img.IfdValueRational(4488, 100).value.first);
  source.exif.gpsIfd[0x0003] = img.IfdValueAscii('E');
  source.exif.gpsIfd[0x0004] = img.IfdValueRational(25, 1)
    ..value.add(img.IfdValueRational(27, 1).value.first)
    ..value.add(img.IfdValueRational(2268, 100).value.first);
  return img.encodeJpg(source, quality: 88);
}

/// Extracts the embedded JPEG payload (`FFD8..FFD9`) from a multipart/form-data
/// body so we can inspect EXIF tags on the exact bytes transmitted over HTTP.
Uint8List _extractJpegFromMultipart(Uint8List body) {
  var start = -1;
  for (var i = 0; i < body.length - 1; i++) {
    if (body[i] == 0xFF && body[i + 1] == 0xD8) {
      start = i;
      break;
    }
  }
  expect(start, greaterThanOrEqualTo(0), reason: 'JPEG SOI marker missing');
  var end = -1;
  for (var i = body.length - 2; i >= start + 2; i--) {
    if (body[i] == 0xFF && body[i + 1] == 0xD9) {
      end = i + 2;
      break;
    }
  }
  expect(end, greaterThan(start), reason: 'JPEG EOI marker missing');
  return Uint8List.sublistView(body, start, end);
}

Trail _makeTrail({
  String id = 'trail1234567890',
  TrailSyncState syncState = TrailSyncState.synced,
  double? lat = 45.4000,
  double? lon = 25.4000,
  Gpx? gpx,
}) {
  return Trail.mock().copyWith(
    id: id,
    syncState: syncState,
    lat: lat,
    lon: lon,
    expand: gpx != null ? TrailExpand(gpx: gpx) : null,
  );
}

void main() {
  late Directory tempDir;
  late DateTime fakeNow;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('start_photo_svc_test_');
    fakeNow = DateTime.utc(2026, 11, 26, 10, 0, 0);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('isWithinTrailStartGate', () {
    test('returns true at exact start and within 80 m, false beyond 80 m', () {
      const startLat = 45.4000;
      const startLon = 25.4000;

      expect(
        isWithinTrailStartGate(
          userLat: startLat,
          userLon: startLon,
          startLat: startLat,
          startLon: startLon,
        ),
        isTrue,
      );

      // ~50 m north (~0.00045 deg latitude)
      expect(
        isWithinTrailStartGate(
          userLat: startLat + 0.00045,
          userLon: startLon,
          startLat: startLat,
          startLon: startLon,
        ),
        isTrue,
      );

      // ~78 m north (~0.00070 deg latitude)
      expect(
        isWithinTrailStartGate(
          userLat: startLat + 0.00070,
          userLon: startLon,
          startLat: startLat,
          startLon: startLon,
        ),
        isTrue,
      );

      // ~95 m north (~0.00085 deg latitude) -> outside 80 m gate
      expect(
        isWithinTrailStartGate(
          userLat: startLat + 0.00085,
          userLon: startLon,
          startLat: startLat,
          startLon: startLon,
        ),
        isFalse,
      );

      // Non-finite inputs are rejected safely.
      expect(
        isWithinTrailStartGate(
          userLat: double.nan,
          userLon: startLon,
          startLat: startLat,
          startLon: startLon,
        ),
        isFalse,
      );
    });

    test('resolveTrailStartCoordinates falls back to first GPX point', () {
      final gpx = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.4123, lon: 25.4456),
                  Wpt(lat: 45.4500, lon: 25.4800),
                ],
              ),
            ],
          ),
        ];

      final noLatLon = _makeTrail(lat: null, lon: null, gpx: gpx);
      final resolved = resolveTrailStartCoordinates(noLatLon);
      expect(resolved, isNotNull);
      expect(resolved!.lat, closeTo(45.4123, 1e-6));
      expect(resolved.lon, closeTo(25.4456, 1e-6));

      final zeroLatLon = _makeTrail(lat: 0.0, lon: 0.0, gpx: gpx);
      final resolvedZero = resolveTrailStartCoordinates(zeroLatLon);
      expect(resolvedZero!.lat, closeTo(45.4123, 1e-6));
    });
  });

  group('TrailStartPhotoAskedStore', () {
    test('persists asked trail IDs atomically across reloads', () async {
      final store1 = TrailStartPhotoAskedStore(directory: tempDir);
      expect(await store1.hasBeenAsked('trail-a'), isFalse);

      await store1.markAsked('trail-a');
      await store1.markAsked('trail-b');
      expect(await store1.hasBeenAsked('trail-a'), isTrue);
      expect(await store1.hasBeenAsked('trail-b'), isTrue);
      expect(await store1.hasBeenAsked('trail-c'), isFalse);

      final persistedFile = File(
        '${tempDir.path}/${TrailStartPhotoAskedStore.fileName}',
      );
      expect(await persistedFile.exists(), isTrue);
      final leftovers = tempDir
          .listSync()
          .where((e) => e.path.contains('.tmp'))
          .toList();
      expect(leftovers, isEmpty);

      final store2 = TrailStartPhotoAskedStore(directory: tempDir);
      expect(await store2.hasBeenAsked('trail-a'), isTrue);
      expect(await store2.hasBeenAsked('trail-b'), isTrue);
      expect(await store2.loadAskedIds(), {'trail-a', 'trail-b'});
    });

    test('recovers cleanly from corrupt JSON file', () async {
      final persistedFile = File(
        '${tempDir.path}/${TrailStartPhotoAskedStore.fileName}',
      );
      await persistedFile.writeAsString('{broken json!');

      final store = TrailStartPhotoAskedStore(directory: tempDir);
      expect(await store.hasBeenAsked('trail-x'), isFalse);

      await store.markAsked('trail-x');
      expect(await store.hasBeenAsked('trail-x'), isTrue);
    });
  });

  group('checkStartPhotoPromptEligibility', () {
    Dio makeApi(_RecordingAdapter adapter) =>
        Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
          ..httpClientAdapter = adapter;

    test('returns true when synced, signed in, <=80m, not asked, needs_photo=true', () async {
      final adapter = _RecordingAdapter((options, _) async {
        expect(options.method, 'GET');
        expect(options.path, '/trails/trail1234567890/start-photos');
        return ResponseBody.fromString(
          '{"photos":[],"visible_count":0,"needs_photo":true,"can_contribute":true}',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      final askedStore = TrailStartPhotoAskedStore(directory: tempDir);
      final eligible = await checkStartPhotoPromptEligibility(
        trail: _makeTrail(),
        isAuthenticated: true,
        userLat: 45.4002,
        userLon: 25.4000,
        askedStore: askedStore,
        api: makeApi(adapter),
      );
      expect(eligible, isTrue);
      expect(adapter.requests, hasLength(1));
    });

    test('rejects unsynced trail, guest user, >80m distance, and already-asked trails without network calls', () async {
      final adapter = _RecordingAdapter((_, _) async {
        throw StateError('Should not hit network when locally ineligible');
      });
      final api = makeApi(adapter);
      final askedStore = TrailStartPhotoAskedStore(directory: tempDir);

      // Unsynced draft
      expect(
        await checkStartPhotoPromptEligibility(
          trail: _makeTrail(syncState: TrailSyncState.draft),
          isAuthenticated: true,
          userLat: 45.4000,
          userLon: 25.4000,
          askedStore: askedStore,
          api: api,
        ),
        isFalse,
      );

      // Unauthenticated guest
      expect(
        await checkStartPhotoPromptEligibility(
          trail: _makeTrail(),
          isAuthenticated: false,
          userLat: 45.4000,
          userLon: 25.4000,
          askedStore: askedStore,
          api: api,
        ),
        isFalse,
      );

      // Too far (> 80 m)
      expect(
        await checkStartPhotoPromptEligibility(
          trail: _makeTrail(),
          isAuthenticated: true,
          userLat: 45.4020,
          userLon: 25.4000,
          askedStore: askedStore,
          api: api,
        ),
        isFalse,
      );

      // Already asked
      await askedStore.markAsked('trail1234567890');
      expect(
        await checkStartPhotoPromptEligibility(
          trail: _makeTrail(),
          isAuthenticated: true,
          userLat: 45.4000,
          userLon: 25.4000,
          askedStore: askedStore,
          api: api,
        ),
        isFalse,
      );
      expect(adapter.requests, isEmpty);
    });

    test('returns false when server says needs_photo == false', () async {
      final adapter = _RecordingAdapter((_, _) async {
        return ResponseBody.fromString(
          '{"photos":[{"id":"p1"}],"visible_count":1,"needs_photo":false}',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      final askedStore = TrailStartPhotoAskedStore(directory: tempDir);
      final eligible = await checkStartPhotoPromptEligibility(
        trail: _makeTrail(),
        isAuthenticated: true,
        userLat: 45.4000,
        userLon: 25.4000,
        askedStore: askedStore,
        api: makeApi(adapter),
      );
      expect(eligible, isFalse);
    });

    test('allows prompt when offline or on connection error if not asked', () async {
      final askedStore = TrailStartPhotoAskedStore(directory: tempDir);

      // Offline flag -> skips network, allows prompt.
      final neverAdapter = _RecordingAdapter((_, _) async {
        throw StateError('Should not hit network while offline');
      });
      expect(
        await checkStartPhotoPromptEligibility(
          trail: _makeTrail(),
          isAuthenticated: true,
          userLat: 45.4000,
          userLon: 25.4000,
          askedStore: askedStore,
          api: makeApi(neverAdapter),
          isOnline: false,
        ),
        isTrue,
      );

      // Connection error while online -> allows prompt for offline queue.
      final connErrAdapter = _RecordingAdapter(
        (_, _) async => throw _dioConnectionError(),
      );
      expect(
        await checkStartPhotoPromptEligibility(
          trail: _makeTrail(),
          isAuthenticated: true,
          userLat: 45.4000,
          userLon: 25.4000,
          askedStore: askedStore,
          api: makeApi(connErrAdapter),
          isOnline: true,
        ),
        isTrue,
      );
    });
  });

  group('submitOrQueueTrailStartPhoto & LiveOutbox startPhoto', () {
    ProviderContainer makeOutboxContainer({
      required Dio dio,
      bool initiallyOnline = false,
    }) {
      final store = LiveOutboxStore(
        customFile: File('${tempDir.path}/outbox.json'),
        customFilesDir: Directory('${tempDir.path}/files'),
        now: () => fakeNow,
      );
      return ProviderContainer(
        overrides: [
          liveOutboxClockProvider.overrideWithValue(() => fakeNow),
          liveOutboxStoreProvider.overrideWithValue(store),
          apiProvider.overrideWithValue(dio),
          onlineStatusProvider.overrideWith(
            () => _FakeOnlineStatus(initiallyOnline),
          ),
          liveOutboxCurrentUserIdProvider.overrideWithValue(
            () => 'user12345678901',
          ),
        ],
      );
    }

    test('strips GPS/EXIF before uploading multipart photo to POST /trails/:id/start-photos', () async {
      final dirtyBytes = _makeDirtyJpegWithGpsExif();
      final preTags = await readExifFromBytes(dirtyBytes);
      expect(preTags.keys.where((k) => k.startsWith('GPS')), isNotEmpty);

      Uint8List? transmittedMultipart;
      final adapter = _RecordingAdapter((options, bodyBytes) async {
        expect(options.method, 'POST');
        expect(options.path, '/trails/trail1234567890/start-photos');
        final form = options.data as FormData;
        expect(form.files, hasLength(1));
        expect(form.files.single.key, 'photo');
        expect(form.files.single.value.filename, 'start_photo.jpg');
        transmittedMultipart = bodyBytes;
        return ResponseBody.fromString(
          '{"photo":{"id":"sp1"}}',
          201,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final container = makeOutboxContainer(dio: dio);
      addTearDown(container.dispose);
      final outbox = container.read(liveOutboxProvider.notifier);
      await outbox.ready;

      final result = await submitOrQueueTrailStartPhoto(
        trailId: 'trail1234567890',
        rawBytes: dirtyBytes,
        api: dio,
        outbox: outbox,
        isOnline: true,
      );

      expect(result, StartPhotoSubmitResult.uploaded);
      expect(transmittedMultipart, isNotNull);
      final uploadedJpeg = _extractJpegFromMultipart(transmittedMultipart!);
      final postTags = await readExifFromBytes(uploadedJpeg);
      expect(
        postTags.keys.where((k) => k.startsWith('GPS') || k.contains('DateTime')),
        isEmpty,
      );
      expect(container.read(liveOutboxProvider).items, isEmpty);
    });

    test('never uploads or queues raw bytes when EXIF stripping fails or returns empty', () async {
      final adapter = _RecordingAdapter((_, _) async {
        throw StateError('API must never be called with unstripped bytes');
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final container = makeOutboxContainer(dio: dio);
      addTearDown(container.dispose);
      final outbox = container.read(liveOutboxProvider.notifier);
      await outbox.ready;

      // Corrupt/non-image bytes -> real stripTourPhotoBytes throws -> failed.
      final corruptResult = await submitOrQueueTrailStartPhoto(
        trailId: 'trail1234567890',
        rawBytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]), // %PDF
        api: dio,
        outbox: outbox,
        isOnline: true,
      );
      expect(corruptResult, StartPhotoSubmitResult.failed);

      // Stripper returning empty bytes -> failed.
      final emptyStripResult = await submitOrQueueTrailStartPhoto(
        trailId: 'trail1234567890',
        rawBytes: Uint8List.fromList([1, 2, 3, 4]),
        api: dio,
        outbox: outbox,
        isOnline: false,
        stripBytes: (_) async => Uint8List(0),
      );
      expect(emptyStripResult, StartPhotoSubmitResult.failed);

      expect(adapter.requests, isEmpty);
      expect(container.read(liveOutboxProvider).items, isEmpty);
    });

    test('returns skippedOrFull on 409 without queueing offline', () async {
      final adapter = _RecordingAdapter((_, _) async {
        throw _dioStatusError(
          409,
          data: const {'code': 'start_photos_full'},
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final container = makeOutboxContainer(dio: dio);
      addTearDown(container.dispose);
      final outbox = container.read(liveOutboxProvider.notifier);
      await outbox.ready;

      final result = await submitOrQueueTrailStartPhoto(
        trailId: 'trail1234567890',
        rawBytes: _makeDirtyJpegWithGpsExif(),
        api: dio,
        outbox: outbox,
        isOnline: true,
      );
      expect(result, StartPhotoSubmitResult.skippedOrFull);
      expect(container.read(liveOutboxProvider).items, isEmpty);
    });

    test('queues sanitized bytes offline on connection error, retries with backoff on 503, and deletes staged file on 201', () async {
      var attempt = 0;
      final adapter = _RecordingAdapter((options, _) async {
        attempt++;
        if (attempt == 1) {
          throw _dioConnectionError();
        }
        if (attempt == 2) {
          throw _dioStatusError(503, data: const {'message': 'Unavailable'});
        }
        expect(options.method, 'POST');
        expect(options.path, '/trails/trail1234567890/start-photos');
        final form = options.data as FormData;
        expect(form.files.single.key, 'photo');
        expect(form.files.single.value.filename, 'start_photo.jpg');
        return ResponseBody.fromString(
          '{"photo":{"id":"sp_ok"}}',
          201,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final container = makeOutboxContainer(dio: dio);
      addTearDown(container.dispose);
      final outbox = container.read(liveOutboxProvider.notifier);
      await outbox.ready;

      // Attempt 1 hits connection error -> queued in outbox with sanitized file.
      final res = await submitOrQueueTrailStartPhoto(
        trailId: 'trail1234567890',
        rawBytes: _makeDirtyJpegWithGpsExif(),
        api: dio,
        outbox: outbox,
        isOnline: true,
      );
      expect(res, StartPhotoSubmitResult.queuedOffline);

      final queued = container.read(liveOutboxProvider).items.single;
      expect(queued.kind, LiveOutboxKind.startPhoto);
      expect(queued.kind.wireValue, 'start_photo');
      expect(queued.kind.ttl, isNull);
      expect(queued.payload['trail_id'], 'trail1234567890');
      expect(queued.files, hasLength(1));
      final stagedPath = queued.files.single;
      expect(await File(stagedPath).exists(), isTrue);

      // Verify staged file on disk is already EXIF-stripped!
      final stagedExif = await readExifFromBytes(
        await File(stagedPath).readAsBytes(),
      );
      expect(stagedExif.keys.where((k) => k.startsWith('GPS')), isEmpty);

      // Attempt 2: flush hits 503 -> kept queued with attempts=1 & backoff, file intact.
      await outbox.flush(ignoreBackoff: true);
      final after503 = container.read(liveOutboxProvider).items.single;
      expect(after503.attempts, 1);
      expect(after503.nextAttemptAt.isAfter(fakeNow), isTrue);
      expect(await File(stagedPath).exists(), isTrue);

      // Flush before backoff expires without ignoreBackoff -> skipped.
      await outbox.flush();
      expect(attempt, 2);

      // Advance past backoff and flush -> attempt 3 returns 201 -> removed & file deleted.
      fakeNow = fakeNow.add(const Duration(minutes: 2));
      await outbox.flush();
      expect(attempt, 3);
      expect(container.read(liveOutboxProvider).items, isEmpty);
      expect(await File(stagedPath).exists(), isFalse);
    });

    test('outbox flush treats 409 as flushed and deletes staged file', () async {
      final adapter = _RecordingAdapter((_, _) async {
        throw _dioStatusError(409, data: const {'code': 'already_uploaded'});
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final container = makeOutboxContainer(dio: dio);
      addTearDown(container.dispose);
      final outbox = container.read(liveOutboxProvider.notifier);
      await outbox.ready;

      final item = await outbox.enqueueStartPhoto(
        trailId: 'trail409',
        sanitizedBytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
      );
      final stagedPath = item.files.single;
      expect(await File(stagedPath).exists(), isTrue);

      await outbox.flush(ignoreBackoff: true);
      expect(container.read(liveOutboxProvider).items, isEmpty);
      expect(await File(stagedPath).exists(), isFalse);
    });

    test('LiveOutboxKind.startPhoto round-trips wire value and never expires', () async {
      expect(LiveOutboxKind.startPhoto.wireValue, 'start_photo');
      expect(LiveOutboxKind.fromWire('start_photo'), LiveOutboxKind.startPhoto);
      expect(LiveOutboxKind.startPhoto.ttl, isNull);

      final store = LiveOutboxStore(
        customFile: File('${tempDir.path}/ttl_start.json'),
        customFilesDir: Directory('${tempDir.path}/ttl_start_files'),
        now: () => fakeNow,
      );
      await store.add(
        LiveOutboxItem(
          id: 'sp-ttl-1',
          kind: LiveOutboxKind.startPhoto,
          payload: const {'trail_id': 'trail-ttl'},
          createdAt: fakeNow,
          nextAttemptAt: fakeNow,
        ),
      );
      fakeNow = fakeNow.add(const Duration(days: 60));
      final loaded = await store.loadItems();
      expect(loaded.map((i) => i.id), ['sp-ttl-1']);
    });
  });
}
