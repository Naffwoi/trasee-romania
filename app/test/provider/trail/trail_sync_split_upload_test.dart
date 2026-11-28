import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/entities/waypoint_entity.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/trail/form_data.dart';

typedef _RawHandler = Future<ResponseBody> Function(
  RequestOptions options,
  Uint8List bodyBytes,
);

class _RecordingMockAdapter implements HttpClientAdapter {
  _RecordingMockAdapter(this.handler);

  final _RawHandler handler;
  final List<({RequestOptions options, Uint8List bodyBytes})> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final builder = BytesBuilder(copy: false);
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        builder.add(chunk);
      }
    }
    final bytes = builder.takeBytes();
    calls.add((options: options, bodyBytes: bytes));
    return handler(options, bytes);
  }

  @override
  void close({bool force = false}) {}
}

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

class _FixedAuth extends Auth {
  _FixedAuth(this._user);
  final UserEntity _user;

  @override
  Future<UserEntity?> build() async => _user;
}

class _AlwaysOnline extends OnlineStatus {
  @override
  bool build() => true;

  @override
  Future<bool> refresh() async => true;
}

void _preloadMacOsObjectBoxFrameworkIfPresent() {
  if (!Platform.isMacOS) return;
  final frameworkBinary = File(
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
  );
  if (!frameworkBinary.existsSync()) return;
  try {
    DynamicLibrary.open(frameworkBinary.path);
  } catch (_) {}
}

String? _probeObjectBoxSkipReason() {
  _preloadMacOsObjectBoxFrameworkIfPresent();
  final dir = Directory.systemTemp.createTempSync('obx_p1_probe_');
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

UserEntity _makeUser(String id) => UserEntity(
  id: id,
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-$id',
  username: 'user-$id',
  preferredUsername: 'user-$id',
  email: '$id@trasee.skillfy.ro',
  iri: '$kDefaultServerUrl/u/$id',
  serverUrl: kDefaultServerUrl,
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
  avatar: null,
);

ResponseBody _jsonResponse(Map<String, dynamic> body, [int status = 200]) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

Map<String, dynamic> _trailJson(
  String id, {
  String name = 'Hike',
  List<String> photos = const [],
}) => {
  'id': id,
  'name': name,
  'author': 'actor-acct-1',
  'photos': photos,
  'created': '2026-11-19T10:00:00Z',
  'updated': '2026-11-19T10:00:00Z',
};

Map<String, dynamic> _waypointJson(
  String id, {
  String trailId = 'trail1234567890',
  List<String> photos = const [],
}) => {
  'id': id,
  'name': 'WP',
  'lat': 45.5,
  'lon': 25.5,
  'author': 'actor-acct-1',
  'trail': trailId,
  'photos': photos,
  'created': '2026-11-19T10:00:00Z',
  'updated': '2026-11-19T10:00:00Z',
};

void main() {
  final skipReason = _probeObjectBoxSkipReason();

  group('TrailFormData.toFormData clientId & split upload', () {
    test('omits id on create when clientId is null, keeping existing callers '
        'unchanged', () async {
      final trail = Trail(
        id: '',
        name: 'Morning Hike',
        created: DateTime.utc(2026, 11, 19),
        updated: DateTime.utc(2026, 11, 19),
      );
      final form = await trail.toFormData(isCreate: true);
      expect(form.fields.where((e) => e.key == 'id'), isEmpty);
    });

    test('includes id: clientId on create when clientId is provided and sends '
        'no photos when newPhotos is omitted', () async {
      final trail = Trail(
        id: '',
        name: 'Morning Hike',
        created: DateTime.utc(2026, 11, 19),
        updated: DateTime.utc(2026, 11, 19),
        expand: const TrailExpand(gpxData: '<gpx/>'),
      );
      final form = await trail.toFormData(
        isCreate: true,
        clientId: 'abc123def456789',
      );
      expect(
        form.fields.where((e) => e.key == 'id').map((e) => e.value).toList(),
        ['abc123def456789'],
      );
      expect(
        form.files.where((f) => f.key == 'photos' || f.key == 'photos+'),
        isEmpty,
      );
      expect(form.files.map((f) => f.key), ['gpx']);
    });
  });

  group('P1 + D2 idempotent split upload (ObjectBox + mock Dio)', skip: skipReason, () {
    late Directory tempDir;
    late Store store;
    late UserEntity user;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('obx_p1_split_');
      store = Store(getObjectBoxModel(), directory: tempDir.path);
      user = _makeUser('acct-1');
      store.box<UserEntity>().put(user);
    });

    tearDown(() {
      store.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    ProviderContainer makeContainer(
      HttpClientAdapter adapter, {
      DateTime Function()? clock,
    }) {
      final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(store),
          authProvider.overrideWith(() => _FixedAuth(user)),
          onlineStatusProvider.overrideWith(_AlwaysOnline.new),
          apiProvider.overrideWith(() => _StubApi(dio)),
          if (clock != null) trailSyncClockProvider.overrideWithValue(clock),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    String createPhotoFile(String fileName) {
      final path = p.join(tempDir.path, fileName);
      File(path).writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
      return path;
    }

    test('1st request carries persisted pendingServerId and NO photos even '
        'when trail has localPhotos', () async {
      final photoPath = createPhotoFile('summit_view.jpg');
      const localId = 'local-9000-1';
      final trail = TrailEntity(
        id: localId,
        localId: localId,
        owner: user.id,
        name: 'First Request Check',
        created: DateTime.utc(2026, 11, 19, 10),
        updated: DateTime.utc(2026, 11, 19, 10),
        syncState: TrailSyncState.pending,
        gpxData:
            '<?xml version="1.0"?><gpx version="1.1"><trk><trkseg><trkpt lat="45.5" lon="25.5"/></trkseg></trk></gpx>',
      )..localPhotos = [photoPath];
      final obxId = store.box<TrailEntity>().put(trail);

      String? pendingObservedDuringFirstRequest;
      String? firstCreateBodyText;

      final adapter = _RecordingMockAdapter((options, bytes) async {
        if (options.path == '/trail/form') {
          // Verify pendingServerId was already persisted in ObjectBox BEFORE
          // the network call completed!
          pendingObservedDuringFirstRequest = store
              .box<TrailEntity>()
              .get(obxId)
              ?.pendingServerId;
          firstCreateBodyText = utf8.decode(bytes, allowMalformed: true);
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        return _jsonResponse({});
      });

      final container = makeContainer(adapter);
      await container.read(authProvider.future);
      await container.read(trailSyncProvider.notifier).drainIfOnline();

      expect(pendingObservedDuringFirstRequest, isNotNull);
      expect(
        RegExp(r'^[a-z0-9]{15}$').hasMatch(pendingObservedDuringFirstRequest!),
        isTrue,
      );
      expect(firstCreateBodyText, contains('name="id"'));
      expect(firstCreateBodyText, contains(pendingObservedDuringFirstRequest));
      expect(firstCreateBodyText, isNot(contains('summit_view.jpg')));
    });

    test('crash after server 200 before local persist -> next pass gets '
        '409 already_exists -> 1 effective create, 0 failed attempts, '
        'continues to waypoints', () async {
      const localId = 'local-9001-1';
      final trail = TrailEntity(
        id: localId,
        localId: localId,
        owner: user.id,
        name: 'Crash Recovery Hike',
        created: DateTime.utc(2026, 11, 19, 10),
        updated: DateTime.utc(2026, 11, 19, 10),
        syncState: TrailSyncState.pending,
      );
      final wp = WaypointEntity(
        id: 'local-9001-2',
        localKey: 'local-9001-2',
        name: 'Refuge',
        lat: 45.5,
        lon: 25.5,
        author: user.actorId,
        created: DateTime.utc(2026, 11, 19, 10),
        updated: DateTime.utc(2026, 11, 19, 10),
      );
      trail.waypoints.add(wp);
      final obxId = store.box<TrailEntity>().put(trail);

      final createdServerTrails = <String>{};
      final createdServerWaypoints = <Map<String, dynamic>>[];

      var now = DateTime.utc(2026, 11, 19, 12);
      final adapter = _RecordingMockAdapter((options, bytes) async {
        if (options.path == '/trail/form') {
          final bodyText = utf8.decode(bytes, allowMalformed: true);
          final idMatch = RegExp(
            r'name="id"\r?\n\r?\n([a-z0-9]{15})',
          ).firstMatch(bodyText);
          expect(idMatch, isNotNull, reason: 'PUT /trail/form must carry id');
          final clientId = idMatch!.group(1)!;

          if (!createdServerTrails.contains(clientId)) {
            // Server accepted and stored the trail, then connection dropped
            // before client received the 200 response!
            createdServerTrails.add(clientId);
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError,
            );
          }

          return _jsonResponse({
            'code': 'already_exists',
            'message': 'Record already exists',
            'details': {'id': clientId},
          }, 409);
        }

        if (options.path == '/waypoint' && options.method == 'PUT') {
          final wpBody = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
          createdServerWaypoints.add(wpBody);
          return _jsonResponse(
            _waypointJson(
              wpBody['id'] as String,
              trailId: wpBody['trail'] as String,
            ),
          );
        }

        return _jsonResponse({});
      });

      final container = makeContainer(adapter, clock: () => now);
      await container.read(authProvider.future);
      final sync = container.read(trailSyncProvider.notifier);

      // Pass 1: server creates trail, connection drops before persist.
      await sync.drainIfOnline();
      final afterPass1 = store.box<TrailEntity>().get(obxId)!;
      expect(afterPass1.syncAttempts, 0);
      expect(createdServerTrails, hasLength(1));
      expect(createdServerWaypoints, isEmpty);

      // Pass 2: advances past connection backoff; PUT /trail/form gets 409
      // already_exists -> treated as created, 0 failed attempts, creates
      // waypoint attached to that exact trail id, and retires local row!
      now = now.add(const Duration(minutes: 5));
      await sync.drainIfOnline();

      expect(createdServerTrails, hasLength(1));
      expect(createdServerWaypoints, hasLength(1));
      final serverTrailId = createdServerTrails.single;
      expect(createdServerWaypoints.single['trail'], serverTrailId);
      expect(
        RegExp(
          r'^[a-z0-9]{15}$',
        ).hasMatch(createdServerWaypoints.single['id'] as String),
        isTrue,
      );
      expect(store.box<TrailEntity>().get(obxId), isNull);
      expect(sync.serverIdForRetired(localId), serverTrailId);
    });

    test('409 id_taken on trail create re-mints once and succeeds; second '
        'id_taken counts a failed attempt', () async {
      // Case A: id_taken once -> re-mints and succeeds in same pass.
      const localIdA = 'local-9002-1';
      store.box<TrailEntity>().put(
        TrailEntity(
          id: localIdA,
          localId: localIdA,
          owner: user.id,
          pendingServerId: 'takenid00000001',
          name: 'Collision Once',
          created: DateTime.utc(2026, 11, 19, 10),
          updated: DateTime.utc(2026, 11, 19, 10),
          syncState: TrailSyncState.pending,
        ),
      );

      final seenTrailIdsA = <String>[];
      final adapterA = _RecordingMockAdapter((options, bytes) async {
        if (options.path == '/trail/form') {
          final text = utf8.decode(bytes, allowMalformed: true);
          final id = RegExp(
            r'name="id"\r?\n\r?\n([a-z0-9]{15})',
          ).firstMatch(text)!.group(1)!;
          seenTrailIdsA.add(id);
          if (seenTrailIdsA.length == 1) {
            return _jsonResponse({
              'code': 'id_taken',
              'message': 'Record id is already taken',
            }, 409);
          }
          return _jsonResponse(_trailJson(id));
        }
        return _jsonResponse({});
      });

      final containerA = makeContainer(adapterA);
      await containerA.read(authProvider.future);
      await containerA.read(trailSyncProvider.notifier).drainIfOnline();

      expect(seenTrailIdsA, hasLength(2));
      expect(seenTrailIdsA[0], 'takenid00000001');
      expect(seenTrailIdsA[1], isNot('takenid00000001'));
      expect(
        containerA
            .read(trailSyncProvider.notifier)
            .serverIdForRetired(localIdA),
        seenTrailIdsA[1],
      );

      // Case B: id_taken twice -> stops after 1 retry and counts 1 failed attempt.
      const localIdB = 'local-9002-2';
      final obxIdB = store.box<TrailEntity>().put(
        TrailEntity(
          id: localIdB,
          localId: localIdB,
          owner: user.id,
          pendingServerId: 'takenid00000002',
          name: 'Collision Twice',
          created: DateTime.utc(2026, 11, 19, 11),
          updated: DateTime.utc(2026, 11, 19, 11),
          syncState: TrailSyncState.pending,
        ),
      );

      var createCallsB = 0;
      final adapterB = _RecordingMockAdapter((options, bytes) async {
        if (options.path == '/trail/form') {
          createCallsB++;
          return _jsonResponse({
            'code': 'id_taken',
            'message': 'Record id is already taken',
          }, 409);
        }
        return _jsonResponse({});
      });

      final containerB = makeContainer(adapterB);
      await containerB.read(authProvider.future);
      await containerB.read(trailSyncProvider.notifier).drainIfOnline();

      expect(createCallsB, 2);
      final rowB = store.box<TrailEntity>().get(obxIdB)!;
      expect(rowB.syncAttempts, 1);
      expect(rowB.pendingServerId, isNot('takenid00000002'));
    });

    test('waypoint photos upload one per request and failure on photo 2 of 3 '
        'resumes with ONLY photos 2-3 on next pass', () async {
      final wPhoto1 = createPhotoFile('wp_one.jpg');
      final wPhoto2 = createPhotoFile('wp_two.jpg');
      final wPhoto3 = createPhotoFile('wp_three.jpg');

      const localId = 'local-9003-1';
      final trail = TrailEntity(
        id: localId,
        localId: localId,
        owner: user.id,
        name: 'Waypoint Split Photos',
        created: DateTime.utc(2026, 11, 19, 10),
        updated: DateTime.utc(2026, 11, 19, 10),
        syncState: TrailSyncState.pending,
      );
      final wp = WaypointEntity(
        id: 'local-9003-2',
        localKey: 'local-9003-2',
        name: 'Scenic Overlook',
        lat: 45.5,
        lon: 25.5,
        author: user.actorId,
        localPhotos: [wPhoto1, wPhoto2, wPhoto3],
        created: DateTime.utc(2026, 11, 19, 10),
        updated: DateTime.utc(2026, 11, 19, 10),
      );
      trail.waypoints.add(wp);
      final obxId = store.box<TrailEntity>().put(trail);

      final serverWpPhotos = <String>[];
      final uploadedFilenamesPerCall = <String>[];
      var failPhotoTwoOnce = true;
      var wpCreateCalls = 0;
      var trailCreateCalls = 0;

      var now = DateTime.utc(2026, 11, 19, 12);
      final adapter = _RecordingMockAdapter((options, bytes) async {
        final text = utf8.decode(bytes, allowMalformed: true);
        if (options.path == '/trail/form') {
          trailCreateCalls++;
          final id = RegExp(
            r'name="id"\r?\n\r?\n([a-z0-9]{15})',
          ).firstMatch(text)!.group(1)!;
          return _jsonResponse(_trailJson(id));
        }
        if (options.path == '/waypoint' && options.method == 'PUT') {
          wpCreateCalls++;
          final body = jsonDecode(text) as Map<String, dynamic>;
          return _jsonResponse(
            _waypointJson(
              body['id'] as String,
              trailId: body['trail'] as String,
            ),
          );
        }
        if (options.path.endsWith('/file') &&
            options.path.startsWith('/waypoint/')) {
          final fileMatches = RegExp(
            r'filename="([^"]+)"',
          ).allMatches(text).map((m) => m.group(1)!).toList();
          expect(
            fileMatches,
            hasLength(1),
            reason: 'Must upload exactly ONE waypoint photo per request',
          );
          final fileName = fileMatches.single;
          uploadedFilenamesPerCall.add(fileName);

          if (fileName == 'wp_two.jpg' && failPhotoTwoOnce) {
            failPhotoTwoOnce = false;
            return _jsonResponse({'message': 'server hiccup'}, 500);
          }

          final stem = fileName.split('.').first;
          serverWpPhotos.add('${stem}_abc1234567.jpg');
          final wpId = options.path.split('/')[2];
          return _jsonResponse(
            _waypointJson(wpId, photos: List<String>.from(serverWpPhotos)),
          );
        }
        if (options.path.startsWith('/waypoint/') && options.method == 'GET') {
          final wpId = options.path.split('/')[2];
          return _jsonResponse(
            _waypointJson(wpId, photos: List<String>.from(serverWpPhotos)),
          );
        }
        return _jsonResponse({});
      });

      final container = makeContainer(adapter, clock: () => now);
      await container.read(authProvider.future);
      final sync = container.read(trailSyncProvider.notifier);

      // Pass 1: wp_one.jpg succeeds, wp_two.jpg fails with 500.
      await sync.drainIfOnline();
      expect(uploadedFilenamesPerCall, ['wp_one.jpg', 'wp_two.jpg']);

      final afterPass1 = store.box<TrailEntity>().get(obxId)!;
      expect(afterPass1.waypoints.single.localPhotos, [wPhoto2, wPhoto3]);
      expect(afterPass1.waypoints.single.photos, ['wp_one_abc1234567.jpg']);

      // Pass 2: resumes -> uploads ONLY wp_two.jpg and wp_three.jpg!
      uploadedFilenamesPerCall.clear();
      now = now.add(const Duration(minutes: 5));
      await sync.drainIfOnline();

      expect(trailCreateCalls, 1);
      expect(wpCreateCalls, 1);
      expect(uploadedFilenamesPerCall, ['wp_two.jpg', 'wp_three.jpg']);
      expect(store.box<TrailEntity>().get(obxId), isNull);
    });

    test('waypoint PUT /waypoint handles 409 already_exists (persists server '
        'id and uploads photos) and 409 id_taken (re-mints once)', () async {
      final wpPhoto = createPhotoFile('wp_already.jpg');
      const localId = 'local-9005-1';
      final trail = TrailEntity(
        id: 'srvtrail9005001',
        localId: localId,
        owner: user.id,
        name: 'Waypoint 409 Cases',
        created: DateTime.utc(2026, 11, 19, 10),
        updated: DateTime.utc(2026, 11, 19, 10),
        syncState: TrailSyncState.pending,
      );
      final wpAlready = WaypointEntity(
        id: 'local-9005-2',
        localKey: 'local-9005-2',
        pendingServerId: 'wpalready000001',
        name: 'Already Created WP',
        lat: 45.5,
        lon: 25.5,
        author: user.actorId,
        localPhotos: [wpPhoto],
        created: DateTime.utc(2026, 11, 19, 10),
        updated: DateTime.utc(2026, 11, 19, 10),
      );
      final wpTaken = WaypointEntity(
        id: 'local-9005-3',
        localKey: 'local-9005-3',
        pendingServerId: 'wptaken00000001',
        name: 'Collision WP',
        lat: 45.6,
        lon: 25.6,
        author: user.actorId,
        created: DateTime.utc(2026, 11, 19, 10),
        updated: DateTime.utc(2026, 11, 19, 10),
      );
      trail.waypoints.addAll([wpAlready, wpTaken]);
      final obxId = store.box<TrailEntity>().put(trail);

      final seenWpPutIds = <String>[];
      final uploadedWpPhotoPaths = <String>[];

      final adapter = _RecordingMockAdapter((options, bytes) async {
        final text = utf8.decode(bytes, allowMalformed: true);
        if (options.path == '/waypoint' && options.method == 'PUT') {
          final body = jsonDecode(text) as Map<String, dynamic>;
          final id = body['id'] as String;
          seenWpPutIds.add(id);
          if (id == 'wpalready000001') {
            return _jsonResponse({
              'code': 'already_exists',
              'message': 'Record already exists',
              'details': {'id': id},
            }, 409);
          }
          if (id == 'wptaken00000001') {
            return _jsonResponse({
              'code': 'id_taken',
              'message': 'Record id is already taken',
            }, 409);
          }
          return _jsonResponse(
            _waypointJson(id, trailId: body['trail'] as String),
          );
        }
        if (options.path == '/waypoint/wpalready000001' &&
            options.method == 'GET') {
          return _jsonResponse(_waypointJson('wpalready000001'));
        }
        if (options.path == '/waypoint/wpalready000001/file' &&
            options.method == 'POST') {
          uploadedWpPhotoPaths.add(options.path);
          return _jsonResponse(
            _waypointJson(
              'wpalready000001',
              photos: ['wp_already_abc1234567.jpg'],
            ),
          );
        }
        return _jsonResponse({});
      });

      final container = makeContainer(adapter);
      await container.read(authProvider.future);
      await container.read(trailSyncProvider.notifier).drainIfOnline();

      expect(seenWpPutIds, hasLength(3));
      expect(seenWpPutIds[0], 'wpalready000001');
      expect(seenWpPutIds[1], 'wptaken00000001');
      expect(seenWpPutIds[2], isNot('wptaken00000001'));
      expect(RegExp(r'^[a-z0-9]{15}$').hasMatch(seenWpPutIds[2]), isTrue);
      expect(uploadedWpPhotoPaths, ['/waypoint/wpalready000001/file']);
      expect(store.box<TrailEntity>().get(obxId), isNull);
    });

    test('trail photos upload one per request with photos+ AFTER waypoints, '
        'and crash after photo accepted causes NO duplicate upload on resume', () async {
      final tPhoto1 = createPhotoFile('sunset_ridge.jpg');
      final tPhoto2 = createPhotoFile('alpine_lake.jpg');

      const localId = 'local-9004-1';
      final trail = TrailEntity(
        id: localId,
        localId: localId,
        owner: user.id,
        name: 'Trail Photos Resume',
        created: DateTime.utc(2026, 11, 19, 10),
        updated: DateTime.utc(2026, 11, 19, 10),
        syncState: TrailSyncState.pending,
      )..localPhotos = [tPhoto1, tPhoto2];
      final wp = WaypointEntity(
        id: 'local-9004-2',
        localKey: 'local-9004-2',
        name: 'Camp',
        lat: 45.5,
        lon: 25.5,
        author: user.actorId,
        created: DateTime.utc(2026, 11, 19, 10),
        updated: DateTime.utc(2026, 11, 19, 10),
      );
      trail.waypoints.add(wp);
      final obxId = store.box<TrailEntity>().put(trail);

      final callSequence = <String>[];
      final serverTrailPhotos = <String>[];
      var serverTrailId = '';
      var crashAfterFirstTrailPhotoAccepted = true;

      var now = DateTime.utc(2026, 11, 19, 12);
      final adapter = _RecordingMockAdapter((options, bytes) async {
        final text = utf8.decode(bytes, allowMalformed: true);
        if (options.path == '/trail/form') {
          callSequence.add('PUT /trail/form');
          serverTrailId = RegExp(
            r'name="id"\r?\n\r?\n([a-z0-9]{15})',
          ).firstMatch(text)!.group(1)!;
          return _jsonResponse(_trailJson(serverTrailId));
        }
        if (options.path == '/waypoint' && options.method == 'PUT') {
          callSequence.add('PUT /waypoint');
          final body = jsonDecode(text) as Map<String, dynamic>;
          return _jsonResponse(
            _waypointJson(
              body['id'] as String,
              trailId: body['trail'] as String,
            ),
          );
        }
        if (options.path == '/trail/$serverTrailId' &&
            options.method == 'GET') {
          callSequence.add('GET /trail');
          return _jsonResponse(
            _trailJson(
              serverTrailId,
              photos: List<String>.from(serverTrailPhotos),
            ),
          );
        }
        if (options.path == '/trail/$serverTrailId/file' &&
            options.method == 'POST') {
          expect(text, contains('name="photos+"'));
          final fileMatches = RegExp(
            r'filename="([^"]+)"',
          ).allMatches(text).map((m) => m.group(1)!).toList();
          expect(fileMatches, hasLength(1));
          final fileName = fileMatches.single;
          callSequence.add('POST /trail/file:$fileName');

          final stem = fileName.split('.').first;
          serverTrailPhotos.add('${stem}_r4nd0m1234.jpg');

          if (fileName == 'sunset_ridge.jpg' &&
              crashAfterFirstTrailPhotoAccepted) {
            crashAfterFirstTrailPhotoAccepted = false;
            // Server accepted and stored sunset_ridge_r4nd0m1234.jpg, then the
            // connection dropped before client persisted!
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError,
            );
          }

          return _jsonResponse(
            _trailJson(
              serverTrailId,
              photos: List<String>.from(serverTrailPhotos),
            ),
          );
        }
        return _jsonResponse({});
      });

      final container = makeContainer(adapter, clock: () => now);
      await container.read(authProvider.future);
      final sync = container.read(trailSyncProvider.notifier);

      // Pass 1: PUT /trail/form -> PUT /waypoint -> POST /trail/file:sunset_ridge.jpg
      // (accepted on server, then simulated crash before local persist).
      await sync.drainIfOnline();
      expect(callSequence, [
        'PUT /trail/form',
        'PUT /waypoint',
        'POST /trail/file:sunset_ridge.jpg',
      ]);
      // Local row still has sunset_ridge.jpg in localPhotos because of crash!
      final afterPass1 = store.box<TrailEntity>().get(obxId)!;
      expect(afterPass1.localPhotos, [tPhoto1, tPhoto2]);

      // Pass 2: resumes -> discovers sunset_ridge_r4nd0m1234.jpg on server,
      // skips re-uploading sunset_ridge.jpg, uploads ONLY alpine_lake.jpg!
      callSequence.clear();
      now = now.add(const Duration(minutes: 5));
      await sync.drainIfOnline();

      expect(
        callSequence.where((c) => c.startsWith('POST /trail/file:')).toList(),
        ['POST /trail/file:alpine_lake.jpg'],
      );
      expect(serverTrailPhotos, [
        'sunset_ridge_r4nd0m1234.jpg',
        'alpine_lake_r4nd0m1234.jpg',
      ]);
      expect(store.box<TrailEntity>().get(obxId), isNull);
    });
  });
}
