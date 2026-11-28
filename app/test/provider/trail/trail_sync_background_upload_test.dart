import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:background_downloader/background_downloader.dart' hide Auth;
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/entities/waypoint_entity.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/cookie_jar_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/services/background_upload/background_upload_gateway.dart';
import 'package:hiiko/services/background_upload/background_upload_models.dart';
import 'package:hiiko/services/device_session_store.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/local/sync_backoff.dart';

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

class _SpyAuth extends Auth {
  _SpyAuth(this._user);
  final UserEntity _user;
  int recheckCalls = 0;

  @override
  Future<UserEntity?> build() async => _user;

  @override
  Future<void> recheckSession() async {
    recheckCalls++;
  }
}

class _AlwaysOnline extends OnlineStatus {
  @override
  bool build() => true;

  @override
  Future<bool> refresh() async => true;
}

/// In-memory fake of [BackgroundUploadGateway] that models both live status
/// callbacks and OS-persisted background updates across simulated app kills.
class _FakeBackgroundUploadGateway implements BackgroundUploadGateway {
  TaskStatusCallback? _callback;
  int startCalls = 0;
  final List<UploadTask> enqueuedTasks = [];
  final Map<String, UploadTask> _active = {};
  final Map<String, TaskRecord> _records = {};
  final List<TaskStatusUpdate> _pendingBackgroundUpdates = [];
  final List<String> canceledTaskIds = [];
  final List<String> deleteCalls = [];
  bool keepRecordsOnDelete = false;
  bool failNextEnqueue = false;

  @override
  void registerStatusCallback(TaskStatusCallback callback) {
    _callback = callback;
  }

  @override
  void unregisterStatusCallback() {
    _callback = null;
  }

  @override
  Future<void> start() async {
    startCalls++;
    final pending = List<TaskStatusUpdate>.from(_pendingBackgroundUpdates);
    _pendingBackgroundUpdates.clear();
    for (final update in pending) {
      _callback?.call(update);
    }
  }

  @override
  Future<bool> enqueue(UploadTask task) async {
    if (failNextEnqueue) {
      failNextEnqueue = false;
      return false;
    }
    enqueuedTasks.add(task);
    _active[task.taskId] = task;
    _records[task.taskId] = TaskRecord(
      task,
      TaskStatus.enqueued,
      0.0,
      -1,
    );
    return true;
  }

  @override
  Future<List<Task>> activeTasks() async => _active.values.toList();

  @override
  Future<List<TaskRecord>> allRecords() async => _records.values.toList();

  @override
  Future<void> deleteRecordWithId(String taskId) async {
    deleteCalls.add(taskId);
    if (keepRecordsOnDelete) return;
    _records.remove(taskId);
  }

  @override
  Future<bool> cancelTasksWithIds(List<String> taskIds) async {
    for (final id in taskIds) {
      canceledTaskIds.add(id);
      _active.remove(id);
      final rec = _records[id];
      if (rec != null) {
        _records[id] = TaskRecord(
          rec.task,
          TaskStatus.canceled,
          progressCanceled,
          -1,
        );
      }
    }
    return true;
  }

  /// Simulates the OS completing or failing [task]. When [_callback] is
  /// attached (app alive), delivers immediately; when detached (app killed),
  /// buffers the update & persists the [TaskRecord] until the next [start].
  void emitUpdate(TaskStatusUpdate update) {
    if (update.status.isFinalState) {
      _active.remove(update.task.taskId);
    }
    _records[update.task.taskId] = TaskRecord(
      update.task,
      update.status,
      update.status == TaskStatus.complete ? 1.0 : progressFailed,
      -1,
      update.exception,
    );
    final cb = _callback;
    if (cb != null) {
      cb(update);
    } else {
      _pendingBackgroundUpdates.add(update);
    }
  }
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
  final dir = Directory.systemTemp.createTempSync('obx_p4_probe_');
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

  group('C3-P4 OS background trail photo uploads', skip: skipReason, () {
    late Directory tempDir;
    late Store store;
    late UserEntity user;
    late PersistCookieJar cookieJar;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('obx_p4_bg_upload_');
      store = Store(getObjectBoxModel(), directory: tempDir.path);
      user = _makeUser('acct-1');
      store.box<UserEntity>().put(user);
      cookieJar = PersistCookieJar(
        storage: FileStorage(p.join(tempDir.path, 'cookies')),
      );
      await cookieJar.saveFromResponse(Uri.parse(kDefaultServerUrl), [
        Cookie('pb_auth', 'short.lived.jwt'),
      ]);
    });

    tearDown(() {
      store.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    Future<DeviceSessionStore> makeSessionStore(String token) async {
      final sessionStore = DeviceSessionStore();
      await sessionStore.write(token: token, sessionId: 'sess-1');
      return sessionStore;
    }

    String createPhotoFile(String fileName) {
      final path = p.join(tempDir.path, fileName);
      File(path).writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
      return path;
    }

    ProviderContainer makeContainer({
      required HttpClientAdapter adapter,
      required _FakeBackgroundUploadGateway gateway,
      required DeviceSessionStore sessionStore,
      _SpyAuth? auth,
      PersistCookieJar? jar,
      DateTime Function()? clock,
      String appVersion = '0.2.1',
    }) {
      final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
        ..httpClientAdapter = adapter;
      final spyAuth = auth ?? _SpyAuth(user);
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(store),
          authProvider.overrideWith(() => spyAuth),
          onlineStatusProvider.overrideWith(_AlwaysOnline.new),
          apiProvider.overrideWith(() => _StubApi(dio)),
          deviceSessionStoreProvider.overrideWithValue(sessionStore),
          cookieJarProvider.overrideWithValue(jar ?? cookieJar),
          appVersionLoaderProvider.overrideWithValue(() async => appVersion),
          backgroundUploadGatewayProvider.overrideWithValue(gateway),
          if (clock != null) trailSyncClockProvider.overrideWithValue(clock),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test(
      'keeps metadata steps in Dio, enqueues trail photos in background with photos+ and the short-lived session (never the device token), and retires only when all photos complete',
      () async {
        final photo1 = createPhotoFile('ridge_1.jpg');
        final photo2 = createPhotoFile('ridge_2.jpg');

        const localId = 'local-9400-1';
        final trail = TrailEntity(
          id: localId,
          localId: localId,
          owner: user.id,
          name: 'Background Photo Hike',
          created: DateTime.utc(2026, 11, 19, 10),
          updated: DateTime.utc(2026, 11, 19, 10),
          syncState: TrailSyncState.pending,
        )..localPhotos = [photo1, photo2];
        final wp = WaypointEntity(
          id: 'local-9400-2',
          localKey: 'local-9400-2',
          name: 'Spring',
          lat: 45.5,
          lon: 25.5,
          author: user.actorId,
          created: DateTime.utc(2026, 11, 19, 10),
          updated: DateTime.utc(2026, 11, 19, 10),
        );
        trail.waypoints.add(wp);
        final obxId = store.box<TrailEntity>().put(trail);

        var serverTrailId = '';
        final dioPaths = <String>[];
        final adapter = _RecordingMockAdapter((options, bytes) async {
          dioPaths.add('${options.method} ${options.path}');
          final text = utf8.decode(bytes, allowMalformed: true);
          if (options.path == '/trail/form') {
            serverTrailId = RegExp(
              r'name="id"\r?\n\r?\n([a-z0-9]{15})',
            ).firstMatch(text)!.group(1)!;
            return _jsonResponse(_trailJson(serverTrailId));
          }
          if (options.path == '/waypoint' && options.method == 'PUT') {
            final body = jsonDecode(text) as Map<String, dynamic>;
            return _jsonResponse(
              _waypointJson(
                body['id'] as String,
                trailId: body['trail'] as String,
              ),
            );
          }
          return _jsonResponse({});
        });

        final gateway = _FakeBackgroundUploadGateway();
        final sessionStore = await makeSessionStore('wds_live_device_token');
        final container = makeContainer(
          adapter: adapter,
          gateway: gateway,
          sessionStore: sessionStore,
        );

        await container.read(authProvider.future);
        final sync = container.read(trailSyncProvider.notifier);
        await sync.drainIfOnline();

        // Metadata stayed in Dio; trail photos NEVER hit Dio /trail/.../file.
        expect(dioPaths, ['PUT /trail/form', 'PUT /waypoint']);
        expect(gateway.startCalls, 1);
        expect(gateway.enqueuedTasks, hasLength(2));

        for (final task in gateway.enqueuedTasks) {
          expect(
            task.url,
            '$kDefaultServerUrl/api/v1/trail/$serverTrailId/file',
          );
          expect(task.httpRequestMethod, 'POST');
          expect(task.fileField, 'photos+');
          expect(task.headers['Cookie'], 'pb_auth=short.lived.jwt');
          expect(task.headers.containsKey('Authorization'), isFalse);
          expect(task.headers.values.join(), isNot(contains('wds_')));
          expect(task.headers['X-App-Version'], '0.2.1');
          expect(task.group, kTrailPhotoUploadGroup);
          expect(task.retries, 0);
        }

        // Trail stays in-flight and uploading until background tasks finish.
        expect(container.read(trailSyncProvider), contains(localId));
        final whileUploading = store.box<TrailEntity>().get(obxId)!;
        expect(whileUploading.syncState, TrailSyncState.uploading);
        expect(whileUploading.localPhotos, [photo1, photo2]);

        // Photo 1 completes -> markTrailPhotoUploaded moves photo 1, keeps row alive.
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks[0],
            TaskStatus.complete,
            null,
            jsonEncode(_trailJson(serverTrailId, photos: ['ridge_1_aaa111.jpg'])),
            null,
            200,
          ),
        );
        await sync.flushBackgroundUploadEventsForTest();

        final afterPhoto1 = store.box<TrailEntity>().get(obxId)!;
        expect(afterPhoto1.localPhotos, [photo2]);
        expect(afterPhoto1.photos, ['ridge_1_aaa111.jpg']);
        expect(container.read(trailSyncProvider), contains(localId));

        // Photo 2 completes -> marks photo 2 uploaded AND retires the local row.
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks[1],
            TaskStatus.complete,
            null,
            jsonEncode(
              _trailJson(
                serverTrailId,
                photos: ['ridge_1_aaa111.jpg', 'ridge_2_bbb222.jpg'],
              ),
            ),
            null,
            200,
          ),
        );
        await sync.flushBackgroundUploadEventsForTest();

        expect(store.box<TrailEntity>().get(obxId), isNull);
        expect(sync.serverIdForRetired(localId), serverTrailId);
        expect(container.read(trailSyncProvider), isNot(contains(localId)));
      },
    );

    test(
      'simulated app kill + relaunch reconciles completed background photo without duplicating active task and retires on final completion',
      () async {
        final photo1 = createPhotoFile('relaunch_1.jpg');
        final photo2 = createPhotoFile('relaunch_2.jpg');

        const localId = 'local-9401-1';
        final trail = TrailEntity(
          id: 'srvrelaunch0001',
          localId: localId,
          owner: user.id,
          name: 'Relaunch Recovery Hike',
          created: DateTime.utc(2026, 11, 19, 10),
          updated: DateTime.utc(2026, 11, 19, 10),
          syncState: TrailSyncState.pending,
        )..localPhotos = [photo1, photo2];
        final obxId = store.box<TrailEntity>().put(trail);

        final adapter = _RecordingMockAdapter((options, bytes) async {
          if (options.path == '/trail/srvrelaunch0001' &&
              options.method == 'GET') {
            return _jsonResponse(_trailJson('srvrelaunch0001'));
          }
          return _jsonResponse({});
        });

        final gateway = _FakeBackgroundUploadGateway();
        final sessionStore = await makeSessionStore('wds_relaunch_token');

        // Launch 1: enqueue both background uploads, then dispose (app killed!).
        final container1 = ProviderContainer(
          overrides: [
            objectBoxProvider.overrideWithValue(store),
            authProvider.overrideWith(() => _SpyAuth(user)),
            onlineStatusProvider.overrideWith(_AlwaysOnline.new),
            apiProvider.overrideWith(() => _StubApi(
              Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
                ..httpClientAdapter = adapter,
            )),
            deviceSessionStoreProvider.overrideWithValue(sessionStore),
            cookieJarProvider.overrideWithValue(cookieJar),
            appVersionLoaderProvider.overrideWithValue(() async => '0.2.1'),
            backgroundUploadGatewayProvider.overrideWithValue(gateway),
          ],
        );
        await container1.read(authProvider.future);
        await container1.read(trailSyncProvider.notifier).drainIfOnline();
        expect(gateway.enqueuedTasks, hasLength(2));
        final task1 = gateway.enqueuedTasks[0];
        final task2 = gateway.enqueuedTasks[1];

        // Kill app 1: detaches callbacks.
        container1.dispose();

        // While app is dead, OS completes photo 1 in background.
        gateway.emitUpdate(
          TaskStatusUpdate(
            task1,
            TaskStatus.complete,
            null,
            jsonEncode(
              _trailJson('srvrelaunch0001', photos: ['relaunch_1_xyz111.jpg']),
            ),
            null,
            200,
          ),
        );

        // Launch 2: fresh ProviderContainer against same ObjectBox store + gateway.
        final container2 = makeContainer(
          adapter: adapter,
          gateway: gateway,
          sessionStore: sessionStore,
        );
        await container2.read(authProvider.future);
        final sync2 = container2.read(trailSyncProvider.notifier);
        await sync2.drainIfOnline();
        await sync2.flushBackgroundUploadEventsForTest();

        // Photo 1 was reconciled via markTrailPhotoUploaded; photo 2 was NOT
        // re-enqueued (still only 2 total enqueued tasks) and localId is active.
        expect(gateway.enqueuedTasks, hasLength(2));
        final afterRelaunch = store.box<TrailEntity>().get(obxId)!;
        expect(afterRelaunch.localPhotos, [photo2]);
        expect(afterRelaunch.photos, ['relaunch_1_xyz111.jpg']);
        expect(container2.read(trailSyncProvider), contains(localId));

        // Now OS completes photo 2 -> trail retires cleanly.
        gateway.emitUpdate(
          TaskStatusUpdate(
            task2,
            TaskStatus.complete,
            null,
            jsonEncode(
              _trailJson(
                'srvrelaunch0001',
                photos: ['relaunch_1_xyz111.jpg', 'relaunch_2_xyz222.jpg'],
              ),
            ),
            null,
            200,
          ),
        );
        await sync2.flushBackgroundUploadEventsForTest();

        expect(store.box<TrailEntity>().get(obxId), isNull);
        expect(sync2.serverIdForRetired(localId), 'srvrelaunch0001');
      },
    );

    test(
      'failed background task follows existing retry policy: connection error keeps attempts unchanged, HTTP 500 consumes 1 attempt and parks at kMaxSyncAttempts',
      () async {
        final photo1 = createPhotoFile('fail_1.jpg');
        final photo2 = createPhotoFile('fail_2.jpg');

        const localId = 'local-9402-1';
        final obxId = store.box<TrailEntity>().put(
          TrailEntity(
            id: 'srvfail00000001',
            localId: localId,
            owner: user.id,
            name: 'Retry Policy BG Hike',
            created: DateTime.utc(2026, 11, 19, 10),
            updated: DateTime.utc(2026, 11, 19, 10),
            syncState: TrailSyncState.pending,
            syncAttempts: kMaxSyncAttempts - 1,
          )..localPhotos = [photo1, photo2],
        );

        var now = DateTime.utc(2026, 11, 19, 12);
        final adapter = _RecordingMockAdapter((options, bytes) async {
          if (options.path == '/trail/srvfail00000001' &&
              options.method == 'GET') {
            return _jsonResponse(_trailJson('srvfail00000001'));
          }
          return _jsonResponse({});
        });

        final gateway = _FakeBackgroundUploadGateway();
        final sessionStore = await makeSessionStore('wds_retry_token');
        final container = makeContainer(
          adapter: adapter,
          gateway: gateway,
          sessionStore: sessionStore,
          clock: () => now,
        );

        await container.read(authProvider.future);
        final sync = container.read(trailSyncProvider.notifier);

        // Pass 1: connection error -> does NOT consume an attempt, stays pending.
        await sync.drainIfOnline();
        expect(gateway.enqueuedTasks, hasLength(2));
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks[0],
            TaskStatus.failed,
            TaskConnectionException('Network dropped'),
          ),
        );
        await sync.flushBackgroundUploadEventsForTest();

        final afterConnErr = store.box<TrailEntity>().get(obxId)!;
        expect(afterConnErr.syncAttempts, kMaxSyncAttempts - 1);
        expect(afterConnErr.syncState, TrailSyncState.pending);
        expect(container.read(trailSyncProvider), isNot(contains(localId)));
        expect(gateway.canceledTaskIds, contains(gateway.enqueuedTasks[1].taskId));

        // Pass 2 (after 10m backoff for attempt 3): both tasks fail with HTTP 500
        // -> consumes exactly 1 attempt total and parks as failed at kMaxSyncAttempts.
        now = now.add(const Duration(minutes: 15));
        await sync.drainIfOnline();
        expect(gateway.enqueuedTasks, hasLength(4));
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks[2],
            TaskStatus.failed,
            TaskHttpException('Internal Server Error', 500),
          ),
        );
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks[3],
            TaskStatus.failed,
            TaskHttpException('Internal Server Error', 500),
          ),
        );
        await sync.flushBackgroundUploadEventsForTest();

        final after500 = store.box<TrailEntity>().get(obxId)!;
        expect(after500.syncAttempts, kMaxSyncAttempts);
        expect(after500.syncState, TrailSyncState.failed);
        expect(container.read(trailSyncProvider), isNot(contains(localId)));
      },
    );

    test(
      'HTTP 401 and 403 consent_required background failures revert to pending without consuming syncAttempts',
      () async {
        final photo = createPhotoFile('auth_check.jpg');
        const localId = 'local-9403-1';
        final obxId = store.box<TrailEntity>().put(
          TrailEntity(
            id: 'srvauth00000001',
            localId: localId,
            owner: user.id,
            name: 'Auth BG Hike',
            created: DateTime.utc(2026, 11, 19, 10),
            updated: DateTime.utc(2026, 11, 19, 10),
            syncState: TrailSyncState.pending,
          )..localPhotos = [photo],
        );

        final dioPaths = <String>[];
        final adapter = _RecordingMockAdapter((options, bytes) async {
          dioPaths.add('${options.method} ${options.path}');
          if (options.path == '/trail/srvauth00000001' &&
              options.method == 'GET') {
            return _jsonResponse(_trailJson('srvauth00000001'));
          }
          return _jsonResponse({});
        });

        final gateway = _FakeBackgroundUploadGateway();
        final spyAuth = _SpyAuth(user);
        final sessionStore = await makeSessionStore('wds_expired_token');
        final container = makeContainer(
          adapter: adapter,
          gateway: gateway,
          sessionStore: sessionStore,
          auth: spyAuth,
        );

        await container.read(authProvider.future);
        final sync = container.read(trailSyncProvider.notifier);

        // 403 consent_required
        await sync.drainIfOnline();
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks.last,
            TaskStatus.failed,
            TaskHttpException('Forbidden', 403),
            jsonEncode({
              'code': 'consent_required',
              'message': 'Consent required',
              'details': {
                'missing': ['terms'],
              },
            }),
          ),
        );
        await sync.flushBackgroundUploadEventsForTest();

        var row = store.box<TrailEntity>().get(obxId)!;
        expect(row.syncState, TrailSyncState.pending);
        expect(row.syncAttempts, 0);
        expect(row.syncNextAttemptAt, isNull);

        // 401 unauthorized
        await sync.drainIfOnline();
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks.last,
            TaskStatus.failed,
            TaskHttpException('Unauthorized', 401),
            jsonEncode({'code': 'session_revoked', 'message': 'Revoked'}),
          ),
        );
        await sync.flushBackgroundUploadEventsForTest();

        row = store.box<TrailEntity>().get(obxId)!;
        expect(row.syncState, TrailSyncState.pending);
        expect(row.syncAttempts, 0);
        expect(row.syncNextAttemptAt, isNull);
        expect(spyAuth.recheckCalls, 1);

        // After a background 401 the next drain must NOT re-enqueue the same
        // rejected request: it finishes through the foreground Dio path.
        final enqueuedBefore = gateway.enqueuedTasks.length;
        await sync.drainIfOnline();
        expect(gateway.enqueuedTasks, hasLength(enqueuedBefore));
        expect(
          dioPaths.any((p) => p.startsWith('POST /trail/srvauth00000001/file')),
          isTrue,
        );
      },
    );

    test(
      'all photos completing while app is killed retires trail on relaunch with zero extra requests',
      () async {
        final photo1 = createPhotoFile('killed_all_1.jpg');
        final photo2 = createPhotoFile('killed_all_2.jpg');

        const localId = 'local-9404-1';
        final obxId = store.box<TrailEntity>().put(
          TrailEntity(
            id: 'srvkillall00001',
            localId: localId,
            owner: user.id,
            name: 'Killed All Done Hike',
            created: DateTime.utc(2026, 11, 19, 10),
            updated: DateTime.utc(2026, 11, 19, 10),
            syncState: TrailSyncState.pending,
          )..localPhotos = [photo1, photo2],
        );

        final adapter1 = _RecordingMockAdapter((options, bytes) async {
          if (options.path == '/trail/srvkillall00001' &&
              options.method == 'GET') {
            return _jsonResponse(_trailJson('srvkillall00001'));
          }
          return _jsonResponse({});
        });
        final gateway = _FakeBackgroundUploadGateway();
        final sessionStore = await makeSessionStore('wds_kill_all_token');

        final container1 = ProviderContainer(
          overrides: [
            objectBoxProvider.overrideWithValue(store),
            authProvider.overrideWith(() => _SpyAuth(user)),
            onlineStatusProvider.overrideWith(_AlwaysOnline.new),
            apiProvider.overrideWith(() => _StubApi(
              Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
                ..httpClientAdapter = adapter1,
            )),
            deviceSessionStoreProvider.overrideWithValue(sessionStore),
            cookieJarProvider.overrideWithValue(cookieJar),
            appVersionLoaderProvider.overrideWithValue(() async => '0.2.1'),
            backgroundUploadGatewayProvider.overrideWithValue(gateway),
          ],
        );
        await container1.read(authProvider.future);
        await container1.read(trailSyncProvider.notifier).drainIfOnline();
        expect(gateway.enqueuedTasks, hasLength(2));
        final task1 = gateway.enqueuedTasks[0];
        final task2 = gateway.enqueuedTasks[1];
        container1.dispose();

        // Both photos complete while the app is dead.
        gateway.emitUpdate(
          TaskStatusUpdate(
            task1,
            TaskStatus.complete,
            null,
            jsonEncode(_trailJson('srvkillall00001', photos: ['killed_all_1_a.jpg'])),
            null,
            200,
          ),
        );
        gateway.emitUpdate(
          TaskStatusUpdate(
            task2,
            TaskStatus.complete,
            null,
            jsonEncode(
              _trailJson(
                'srvkillall00001',
                photos: ['killed_all_1_a.jpg', 'killed_all_2_b.jpg'],
              ),
            ),
            null,
            200,
          ),
        );

        // Relaunch with a fresh adapter that expects ZERO HTTP calls.
        final adapter2 = _RecordingMockAdapter((options, bytes) async {
          return _jsonResponse({});
        });
        final container2 = makeContainer(
          adapter: adapter2,
          gateway: gateway,
          sessionStore: sessionStore,
        );
        await container2.read(authProvider.future);
        final sync2 = container2.read(trailSyncProvider.notifier);
        await sync2.drainIfOnline();
        await sync2.flushBackgroundUploadEventsForTest();

        expect(adapter2.calls, isEmpty);
        expect(gateway.enqueuedTasks, hasLength(2));
        expect(store.box<TrailEntity>().get(obxId), isNull);
        expect(sync2.serverIdForRetired(localId), 'srvkillall00001');
      },
    );

    test(
      'photo 1 succeeds and photo 2 fails -> next pass enqueues ONLY photo 2',
      () async {
        final photo1 = createPhotoFile('partial_1.jpg');
        final photo2 = createPhotoFile('partial_2.jpg');

        const localId = 'local-9405-1';
        final obxId = store.box<TrailEntity>().put(
          TrailEntity(
            id: 'srvpartial00001',
            localId: localId,
            owner: user.id,
            name: 'Partial Resume Hike',
            created: DateTime.utc(2026, 11, 19, 10),
            updated: DateTime.utc(2026, 11, 19, 10),
            syncState: TrailSyncState.pending,
          )..localPhotos = [photo1, photo2],
        );

        var now = DateTime.utc(2026, 11, 19, 12);
        final serverPhotos = <String>[];
        final adapter = _RecordingMockAdapter((options, bytes) async {
          if (options.path == '/trail/srvpartial00001' &&
              options.method == 'GET') {
            return _jsonResponse(
              _trailJson('srvpartial00001', photos: List<String>.from(serverPhotos)),
            );
          }
          return _jsonResponse({});
        });

        final gateway = _FakeBackgroundUploadGateway();
        final sessionStore = await makeSessionStore('wds_partial_token');
        final container = makeContainer(
          adapter: adapter,
          gateway: gateway,
          sessionStore: sessionStore,
          clock: () => now,
        );

        await container.read(authProvider.future);
        final sync = container.read(trailSyncProvider.notifier);

        await sync.drainIfOnline();
        expect(gateway.enqueuedTasks, hasLength(2));

        // Photo 1 succeeds, photo 2 fails transiently.
        serverPhotos.add('partial_1_zzz111.jpg');
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks[0],
            TaskStatus.complete,
            null,
            jsonEncode(_trailJson('srvpartial00001', photos: serverPhotos)),
            null,
            200,
          ),
        );
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks[1],
            TaskStatus.failed,
            TaskConnectionException('timeout'),
          ),
        );
        await sync.flushBackgroundUploadEventsForTest();

        final afterPass1 = store.box<TrailEntity>().get(obxId)!;
        expect(afterPass1.localPhotos, [photo2]);
        expect(afterPass1.photos, ['partial_1_zzz111.jpg']);
        expect(afterPass1.syncAttempts, 0);

        // Pass 2 after backoff enqueues ONLY photo 2.
        now = now.add(const Duration(minutes: 2));
        await sync.drainIfOnline();
        expect(gateway.enqueuedTasks, hasLength(3));
        expect(gateway.enqueuedTasks.last.filename, 'partial_2.jpg');

        serverPhotos.add('partial_2_zzz222.jpg');
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks.last,
            TaskStatus.complete,
            null,
            jsonEncode(_trailJson('srvpartial00001', photos: serverPhotos)),
            null,
            200,
          ),
        );
        await sync.flushBackgroundUploadEventsForTest();

        expect(store.box<TrailEntity>().get(obxId), isNull);
        expect(sync.serverIdForRetired(localId), 'srvpartial00001');
      },
    );

    test(
      'missing local photo file before enqueue consumes an attempt and parks at kMaxSyncAttempts',
      () async {
        const localId = 'local-9406-1';
        final obxId = store.box<TrailEntity>().put(
          TrailEntity(
            id: 'srvmissing00001',
            localId: localId,
            owner: user.id,
            name: 'Missing File BG Hike',
            created: DateTime.utc(2026, 11, 19, 10),
            updated: DateTime.utc(2026, 11, 19, 10),
            syncState: TrailSyncState.pending,
            syncAttempts: kMaxSyncAttempts - 1,
          )..localPhotos = ['/nonexistent/bg_upload/deleted.jpg'],
        );

        final adapter = _RecordingMockAdapter((options, bytes) async {
          if (options.path == '/trail/srvmissing00001' &&
              options.method == 'GET') {
            return _jsonResponse(_trailJson('srvmissing00001'));
          }
          return _jsonResponse({});
        });

        final gateway = _FakeBackgroundUploadGateway();
        final sessionStore = await makeSessionStore('wds_missing_token');
        final container = makeContainer(
          adapter: adapter,
          gateway: gateway,
          sessionStore: sessionStore,
        );

        await container.read(authProvider.future);
        await container.read(trailSyncProvider.notifier).drainIfOnline();

        expect(gateway.enqueuedTasks, isEmpty);
        final row = store.box<TrailEntity>().get(obxId)!;
        expect(row.syncAttempts, kMaxSyncAttempts);
        expect(row.syncState, TrailSyncState.failed);
      },
    );

    TrailEntity relaunchTrail(String localId, String serverId, List<String> photos) =>
        TrailEntity(
          id: serverId,
          localId: localId,
          owner: user.id,
          name: 'Bg lock hike',
          created: DateTime.utc(2026, 11, 19, 10),
          updated: DateTime.utc(2026, 11, 19, 10),
          syncState: TrailSyncState.pending,
        )..localPhotos = photos;

    RecordingAdapterFor(String serverId) =>
        _RecordingMockAdapter((options, bytes) async {
          if (options.path == '/trail/$serverId' && options.method == 'GET') {
            return _jsonResponse(_trailJson(serverId));
          }
          return _jsonResponse({});
        });

    test(
      'in-flight lock is held until every enqueued task is processed, even when all finished natively',
      () async {
        final photo1 = createPhotoFile('lock_1.jpg');
        final photo2 = createPhotoFile('lock_2.jpg');
        const localId = 'local-9410-1';
        store.box<TrailEntity>().put(
          relaunchTrail(localId, 'srvlock00000001', [photo1, photo2]),
        );
        final gateway = _FakeBackgroundUploadGateway();
        final container = makeContainer(
          adapter: RecordingAdapterFor('srvlock00000001'),
          gateway: gateway,
          sessionStore: await makeSessionStore('wds_lock_token'),
        );
        await container.read(authProvider.future);
        final sync = container.read(trailSyncProvider.notifier);
        await sync.drainIfOnline();
        expect(gateway.enqueuedTasks, hasLength(2));

        // Record any moment the lock is released while photos still remain.
        final earlyReleases = <Set<String>>[];
        container.listen<Set<String>>(trailSyncProvider, (_, next) {
          if (next.contains(localId)) return;
          final row = store
              .box<TrailEntity>()
              .query(TrailEntity_.localId.equals(localId))
              .build()
              .findFirst();
          if (row != null && row.localPhotos.isNotEmpty) {
            earlyReleases.add(next);
          }
        });

        // Both photos finish natively before either completion is processed.
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks[0],
            TaskStatus.complete,
            null,
            jsonEncode(_trailJson('srvlock00000001', photos: ['lock_1_aaa.jpg'])),
            null,
            200,
          ),
        );
        gateway.emitUpdate(
          TaskStatusUpdate(
            gateway.enqueuedTasks[1],
            TaskStatus.complete,
            null,
            jsonEncode(
              _trailJson(
                'srvlock00000001',
                photos: ['lock_1_aaa.jpg', 'lock_2_bbb.jpg'],
              ),
            ),
            null,
            200,
          ),
        );
        await sync.flushBackgroundUploadEventsForTest();

        expect(earlyReleases, isEmpty);
        expect(container.read(trailSyncProvider), isNot(contains(localId)));
        expect(sync.serverIdForRetired(localId), 'srvlock00000001');
      },
    );

    test(
      'completion delivered via callback during start() is not processed again from allRecords()',
      () async {
        final photo1 = createPhotoFile('dedupe_1.jpg');
        final photo2 = createPhotoFile('dedupe_2.jpg');
        const localId = 'local-9411-1';
        store.box<TrailEntity>().put(
          relaunchTrail(localId, 'srvdedupe000001', [photo1, photo2]),
        );
        final adapter = RecordingAdapterFor('srvdedupe000001');
        final gateway = _FakeBackgroundUploadGateway()
          ..keepRecordsOnDelete = true;
        final sessionStore = await makeSessionStore('wds_dedupe_token');

        final container1 = makeContainer(
          adapter: adapter,
          gateway: gateway,
          sessionStore: sessionStore,
        );
        await container1.read(authProvider.future);
        await container1.read(trailSyncProvider.notifier).drainIfOnline();
        final task1 = gateway.enqueuedTasks[0];
        container1.dispose();

        // Completes while the app is dead: buffered for start() AND persisted.
        gateway.emitUpdate(
          TaskStatusUpdate(
            task1,
            TaskStatus.complete,
            null,
            jsonEncode(_trailJson('srvdedupe000001', photos: ['dedupe_1_a.jpg'])),
            null,
            200,
          ),
        );
        gateway.deleteCalls.clear();

        final container2 = makeContainer(
          adapter: adapter,
          gateway: gateway,
          sessionStore: sessionStore,
        );
        await container2.read(authProvider.future);
        final sync2 = container2.read(trailSyncProvider.notifier);
        await sync2.drainIfOnline();
        await sync2.flushBackgroundUploadEventsForTest();

        expect(
          gateway.deleteCalls.where((id) => id == task1.taskId),
          hasLength(1),
          reason: 'the completion must be processed exactly once',
        );
      },
    );

    test(
      'without a short-lived session the photos go through Dio and no wds_ token reaches the OS task',
      () async {
        final photo = createPhotoFile('nosession_1.jpg');
        const localId = 'local-9412-1';
        store.box<TrailEntity>().put(
          relaunchTrail(localId, 'srvnosess000001', [photo]),
        );
        final dioPaths = <String>[];
        final adapter = _RecordingMockAdapter((options, bytes) async {
          dioPaths.add('${options.method} ${options.path}');
          if (options.path == '/trail/srvnosess000001' &&
              options.method == 'GET') {
            return _jsonResponse(_trailJson('srvnosess000001'));
          }
          return _jsonResponse({});
        });
        final gateway = _FakeBackgroundUploadGateway();
        final emptyJar = PersistCookieJar(
          storage: FileStorage(p.join(tempDir.path, 'empty_cookies')),
        );
        final container = makeContainer(
          adapter: adapter,
          gateway: gateway,
          sessionStore: await makeSessionStore('wds_must_not_leak'),
          jar: emptyJar,
        );
        await container.read(authProvider.future);
        await container.read(trailSyncProvider.notifier).drainIfOnline();

        expect(gateway.enqueuedTasks, isEmpty);
        expect(
          dioPaths.any((p) => p.startsWith('POST /trail/srvnosess000001/file')),
          isTrue,
        );
      },
    );
  });
}
