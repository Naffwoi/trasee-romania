import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:path/path.dart' as p;
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/services/journal/my_hikes_repository.dart';
import 'package:hiiko/util/geo/polyline.dart';

void _preloadMacOsObjectBoxFrameworkIfPresent() {
  if (!Platform.isMacOS) return;
  final candidates = [
    p.join(
      Directory.current.path,
      'build',
      'ios',
      'SourcePackages',
      'artifacts',
      'objectbox-swift-spm',
      'ObjectBox-Sync.xcframework',
      'macos-arm64_x86_64',
      'ObjectBox.framework',
      'Versions',
      'A',
      'ObjectBox',
    ),
    p.join(
      Directory.current.path,
      'app',
      'build',
      'ios',
      'SourcePackages',
      'artifacts',
      'objectbox-swift-spm',
      'ObjectBox-Sync.xcframework',
      'macos-arm64_x86_64',
      'ObjectBox.framework',
      'Versions',
      'A',
      'ObjectBox',
    ),
  ];
  for (final candidate in candidates) {
    final binary = File(candidate);
    if (!binary.existsSync()) continue;
    try {
      DynamicLibrary.open(binary.path);
      return;
    } catch (_) {}
  }
}

String? _probeObjectBoxSkipReason() {
  _preloadMacOsObjectBoxFrameworkIfPresent();
  final dir = Directory.systemTemp.createTempSync('obx_my_hikes_probe_');
  try {
    final store = Store(getObjectBoxModel(), directory: dir.path);
    store.close();
    return null;
  } on Object catch (e) {
    return 'Native libobjectbox is not installed on this host: $e';
  } finally {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  }
}

typedef _FakeRouteHandler = ResponseBody Function(RequestOptions options);

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this._handler);

  final _FakeRouteHandler _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

String _buildGpxWithPoints(int count) {
  final sb = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg>',
  );
  for (var i = 0; i < count; i++) {
    final lat = (45.40 + i * 0.0001).toStringAsFixed(6);
    final lon = (25.45 + i * 0.0001).toStringAsFixed(6);
    final ele = (1500 + i).toStringAsFixed(1);
    sb.write('<trkpt lat="$lat" lon="$lon"><ele>$ele</ele></trkpt>');
  }
  sb.write('</trkseg></trk></gpx>');
  return sb.toString();
}

Map<String, dynamic> _serverTrailJson({
  required String id,
  required String name,
  required String author,
  required String dateIso,
  double distance = 12000,
  double elevationGain = 850,
  double? movingDuration = 7200,
  bool completed = true,
  String? polyline,
  String updatedIso = '2026-10-01T12:00:00.000Z',
}) {
  return {
    'id': id,
    'collectionId': 'trails',
    'name': name,
    'author': author,
    'date': dateIso,
    'completed': completed,
    'distance': distance,
    'elevation_gain': elevationGain,
    'elevation_loss': elevationGain,
    'duration': movingDuration ?? 3600,
    if (movingDuration != null) 'moving_duration': movingDuration,
    if (polyline != null) 'polyline': polyline,
    'created': updatedIso,
    'updated': updatedIso,
  };
}

Map<String, dynamic> _summitLogJson({
  required String id,
  required String author,
  required String trailId,
  required String dateStr,
  Map<String, dynamic>? expandedTrail,
  double? distance,
  double? elevationGain,
  String updatedIso = '2026-10-05T12:00:00.000Z',
}) {
  return {
    'id': id,
    'collectionId': 'summit_logs',
    'collectionName': 'summit_logs',
    'author': author,
    'trail': trailId,
    'date': dateStr,
    'text': 'Logged summit',
    if (distance != null) 'distance': distance,
    if (elevationGain != null) 'elevation_gain': elevationGain,
    'created': updatedIso,
    'updated': updatedIso,
    if (expandedTrail != null) 'expand': {'trail': expandedTrail},
  };
}

void main() {
  final skipReason = _probeObjectBoxSkipReason();

  group('MyHikesRepository (ObjectBox + Fake Dio)', skip: skipReason, () {
    late Directory tempDir;
    late Store store;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('obx_my_hikes_test_');
      store = Store(getObjectBoxModel(), directory: tempDir.path);
    });

    tearDown(() {
      store.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('guest path reads only guest local captures as HikeSource.device with <=400 points and 0 HTTP calls', () async {
      final box = store.box<TrailEntity>();
      // 1. Valid guest local capture with 550 GPX points -> sampled to <= 400
      final guestCapture = TrailEntity(
        id: 'local-1000-1',
        localId: 'local-1000-1',
        owner: null,
        name: 'Guest Bucegi Hike',
        date: DateTime.utc(2026, 9, 10),
        distance: 14200,
        elevationGain: 980,
        movingDuration: 10800,
        gpxData: _buildGpxWithPoints(550),
        syncState: TrailSyncState.pending,
        created: DateTime.utc(2026, 9, 10),
        updated: DateTime.utc(2026, 9, 10),
      );
      // 2. Downloaded library row (localId == null) -> must be ignored
      final downloadedLibrary = TrailEntity(
        id: 'downloaded00001',
        localId: null,
        owner: null,
        name: 'Downloaded Route',
        created: DateTime.utc(2026, 9, 11),
        updated: DateTime.utc(2026, 9, 11),
        syncState: TrailSyncState.synced,
      );
      // 3. Another account's owned capture -> must be ignored for guest
      final ownedCapture = TrailEntity(
        id: 'local-1000-2',
        localId: 'local-1000-2',
        owner: 'acct-other',
        name: 'Other User Capture',
        created: DateTime.utc(2026, 9, 12),
        updated: DateTime.utc(2026, 9, 12),
        syncState: TrailSyncState.pending,
      );
      box.putMany([guestCapture, downloadedLibrary, ownedCapture]);

      final adapter = _FakeHttpAdapter(
        (_) => throw StateError('Guest path must never hit network'),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;

      final repo = MyHikesRepository(dio: dio, store: store);
      final result = await repo.loadGuest();

      expect(adapter.requests, isEmpty);
      expect(result.partial, isFalse);
      expect(result.hikes, hasLength(1));

      final hike = result.hikes.single;
      expect(hike.source, HikeSource.device);
      expect(hike.name, 'Guest Bucegi Hike');
      expect(hike.distanceM, 14200);
      expect(hike.elevationGainM, 980);
      expect(hike.durationS, 10800);
      expect(hike.track.length, 400);
      expect(hike.track.first.$3, closeTo(1500.0, 0.1));
      expect(hike.track.last.$3, closeTo(1500.0 + 549, 0.1));
    });

    test('guest path skips planned routes (not completed, no moving duration)', () async {
      final box = store.box<TrailEntity>();
      box.putMany([
        TrailEntity(
          id: 'local-2000-1',
          localId: 'local-2000-1',
          owner: null,
          name: 'Planned Route',
          date: DateTime.utc(2026, 9, 10),
          distance: 9000,
          gpxData: _buildGpxWithPoints(20),
          syncState: TrailSyncState.pending,
          created: DateTime.utc(2026, 9, 10),
          updated: DateTime.utc(2026, 9, 10),
        ),
        TrailEntity(
          id: 'local-2000-2',
          localId: 'local-2000-2',
          owner: null,
          name: 'Real Hike',
          date: DateTime.utc(2026, 9, 11),
          distance: 9000,
          movingDuration: 3600,
          gpxData: _buildGpxWithPoints(20),
          syncState: TrailSyncState.pending,
          created: DateTime.utc(2026, 9, 11),
          updated: DateTime.utc(2026, 9, 11),
        ),
      ]);
      final adapter = _FakeHttpAdapter((_) => _jsonResponse({}));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;
      final result = await MyHikesRepository(dio: dio, store: store).loadGuest();
      expect(result.hikes.map((h) => h.name), <String>['Real Hike']);
    });

    test('signed-in path pages /trail and /summit-log, extracts polylines, merges own unsynced local rows, and dedupes', () async {
      final box = store.box<TrailEntity>();

      final longGeo = List.generate(
        600,
        (i) => Geographic(lat: 45.40 + i * 0.0001, lon: 25.45 + i * 0.0001),
      );
      final encodedLongPoly = PolylineUtil.encode(longGeo);
      final summitPoly = PolylineUtil.encode([
        const Geographic(lat: 45.5995, lon: 24.7362),
        const Geographic(lat: 45.58478, lon: 24.55864),
      ]);

      // Local row 1: genuinely unsynced & not yet on server -> KEEP
      final keepLocal = TrailEntity(
        id: 'local-2000-1',
        localId: 'local-2000-1',
        pendingServerId: 'pendingnotonsrv',
        owner: 'acct-1',
        name: 'Offline Morning Climb',
        date: DateTime.utc(2026, 11, 1),
        distance: 6500,
        elevationGain: 420,
        gpxData: _buildGpxWithPoints(10),
        syncState: TrailSyncState.pending,
        created: DateTime.utc(2026, 11, 1),
        updated: DateTime.utc(2026, 11, 1),
      );
      // Local row 2: pendingServerId matches server trail 'srvtrail0000001' -> DROP
      final dupPending = TrailEntity(
        id: 'local-2000-2',
        localId: 'local-2000-2',
        pendingServerId: 'srvtrail0000001',
        owner: 'acct-1',
        name: 'Already Created via PendingId',
        date: DateTime.utc(2026, 10, 10),
        syncState: TrailSyncState.uploading,
        created: DateTime.utc(2026, 10, 10),
        updated: DateTime.utc(2026, 10, 10),
      );
      // Local row 3: id already stamped to 'srvtrail0000002' -> DROP
      final dupServerId = TrailEntity(
        id: 'srvtrail0000002',
        localId: 'local-2000-3',
        owner: 'acct-1',
        name: 'Already Stamped ServerId',
        date: DateTime.utc(2026, 10, 12),
        syncState: TrailSyncState.failed,
        created: DateTime.utc(2026, 10, 12),
        updated: DateTime.utc(2026, 10, 12),
      );
      box.putMany([keepLocal, dupPending, dupServerId]);

      final adapter = _FakeHttpAdapter((options) {
        if (options.uri.path.endsWith('/trail')) {
          expect(
            options.uri.queryParameters['filter'],
            "author='actor-1'&&(completed=true||moving_duration>0)",
          );
          expect(options.uri.queryParameters['perPage'], '200');
          expect(options.uri.queryParameters['sort'], '-date');
          final page = int.parse(options.uri.queryParameters['page'] ?? '1');
          if (page == 1) {
            return _jsonResponse({
              'page': 1,
              'perPage': 200,
              'totalItems': 2,
              'totalPages': 2,
              'items': [
                _serverTrailJson(
                  id: 'srvtrail0000001',
                  name: 'Server Hike Page 1',
                  author: 'actor-1',
                  dateIso: '2026-10-10T00:00:00.000Z',
                  polyline: encodedLongPoly,
                ),
              ],
            });
          }
          return _jsonResponse({
            'page': 2,
            'perPage': 200,
            'totalItems': 2,
            'totalPages': 2,
            'items': [
              _serverTrailJson(
                id: 'srvtrail0000002',
                name: 'Server Hike Page 2',
                author: 'actor-1',
                dateIso: '2026-09-15T00:00:00.000Z',
              ),
            ],
          });
        }

        if (options.uri.path.endsWith('/summit-log')) {
          expect(options.uri.queryParameters['filter'], "author='actor-1'");
          expect(options.uri.queryParameters['expand'], 'trail');
          expect(options.uri.queryParameters['perPage'], '200');
          return _jsonResponse({
            'page': 1,
            'perPage': 200,
            'totalItems': 2,
            'totalPages': 1,
            'items': [
              // Summit log on own recorded trail srvtrail0000001 -> DROP
              _summitLogJson(
                id: 'sumlogdup000001',
                author: 'actor-1',
                trailId: 'srvtrail0000001',
                dateStr: '2026-10-10',
                expandedTrail: _serverTrailJson(
                  id: 'srvtrail0000001',
                  name: 'Server Hike Page 1',
                  author: 'actor-1',
                  dateIso: '2026-10-10T00:00:00.000Z',
                  polyline: encodedLongPoly,
                ),
              ),
              // Summit log on someone else's public trail -> KEEP with expand.trail.polyline
              _summitLogJson(
                id: 'sumlogfriend001',
                author: 'actor-1',
                trailId: 'friendtrail0001',
                dateStr: '2026-08-20',
                expandedTrail: _serverTrailJson(
                  id: 'friendtrail0001',
                  name: 'Creasta Făgărașului',
                  author: 'actor-friend',
                  dateIso: '2026-08-20T00:00:00.000Z',
                  distance: 18500,
                  elevationGain: 1450,
                  polyline: summitPoly,
                ),
              ),
            ],
          });
        }

        throw StateError('Unexpected path: ${options.uri.path}');
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;
      final repo = MyHikesRepository(dio: dio, store: store);

      final result = await repo.loadForUser(
        accountId: 'acct-1',
        actorId: 'actor-1',
      );

      expect(result.partial, isFalse);
      // 2 trail pages + 1 summit-log page = 3 HTTP requests
      expect(adapter.requests, hasLength(3));

      // Expected kept hikes: keepLocal (device), srvtrail0000001 (trail),
      // srvtrail0000002 (trail), sumlogfriend001 (summitLog) -> 4 total!
      expect(result.hikes, hasLength(4));
      expect(result.hikes.map((h) => h.name).toList(), [
        'Offline Morning Climb',
        'Server Hike Page 1',
        'Server Hike Page 2',
        'Creasta Făgărașului',
      ]);
      expect(result.hikes.map((h) => h.source).toList(), [
        HikeSource.device,
        HikeSource.trail,
        HikeSource.trail,
        HikeSource.summitLog,
      ]);

      final page1Trail = result.hikes.firstWhere(
        (h) => h.trailId == 'srvtrail0000001',
      );
      expect(page1Trail.track, hasLength(400));

      final friendSummit = result.hikes.firstWhere(
        (h) => h.source == HikeSource.summitLog,
      );
      expect(friendSummit.trailId, 'friendtrail0001');
      expect(friendSummit.distanceM, 18500);
      expect(friendSummit.elevationGainM, 1450);
      expect(friendSummit.track, hasLength(2));
      expect(friendSummit.track.first.$1, closeTo(45.5995, 1e-4));
    });

    test('network error falls back to own local rows and sets partial = true', () async {
      final box = store.box<TrailEntity>();
      box.put(
        TrailEntity(
          id: 'local-3000-1',
          localId: 'local-3000-1',
          owner: 'acct-1',
          name: 'Local Fallback Hike',
          date: DateTime.utc(2026, 11, 5),
          distance: 9000,
          elevationGain: 600,
          gpxData: _buildGpxWithPoints(20),
          syncState: TrailSyncState.pending,
          created: DateTime.utc(2026, 11, 5),
          updated: DateTime.utc(2026, 11, 5),
        ),
      );

      final adapter = _FakeHttpAdapter((options) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'Airplane mode',
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;
      final repo = MyHikesRepository(dio: dio, store: store);

      final result = await repo.loadForUser(
        accountId: 'acct-1',
        actorId: 'actor-1',
      );

      expect(result.partial, isTrue);
      expect(result.hikes, hasLength(1));
      expect(result.hikes.single.name, 'Local Fallback Hike');
      expect(result.hikes.single.source, HikeSource.device);
      expect(result.hikes.single.track, hasLength(20));
    });
  });
}
