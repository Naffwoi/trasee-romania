import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/provider/waypoint/waypoint_provider.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/local/sync_backoff.dart';

typedef _FetchHandler = Future<ResponseBody> Function(RequestOptions options);

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);
  final _FetchHandler handler;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests++;
    return handler(options);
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
  final dir = Directory.systemTemp.createTempSync('obx_p2_probe_');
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

TrailEntity _makePendingTrail(
  String localId, {
  String owner = 'acct-1',
  TrailSyncState syncState = TrailSyncState.pending,
  int syncAttempts = 0,
  DateTime? syncNextAttemptAt,
}) => TrailEntity(
  id: localId,
  localId: localId,
  owner: owner,
  name: 'Hike $localId',
  created: DateTime.utc(2026, 11, 19, 10),
  updated: DateTime.utc(2026, 11, 19, 10),
  syncState: syncState,
  syncAttempts: syncAttempts,
  syncNextAttemptAt: syncNextAttemptAt,
);

void main() {
  final skipReason = _probeObjectBoxSkipReason();

  group('P2 retry policy (ObjectBox drain integration)', () {
    late Directory tempDir;
    late Store store;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('obx_p2_test_');
      store = Store(getObjectBoxModel(), directory: tempDir.path);
    });

    tearDown(() {
      store.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    Future<TrailEntity> drainOnceWithAdapter(
      _MockAdapter adapter, {
      TrailEntity? seedTrail,
    }) async {
      final user = _makeUser('acct-1');
      store.box<UserEntity>().put(user);
      final localId = seedTrail?.localId ?? 'local-1700000000000-1';
      store.box<TrailEntity>().put(seedTrail ?? _makePendingTrail(localId));

      final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(store),
          authProvider.overrideWith(() => _FixedAuth(user)),
          onlineStatusProvider.overrideWith(_AlwaysOnline.new),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authProvider.future);
      await container.read(trailSyncProvider.notifier).drainIfOnline();

      final query = store
          .box<TrailEntity>()
          .query(TrailEntity_.localId.equals(localId))
          .build();
      final updated = query.findFirst()!;
      query.close();
      return updated;
    }

    test(
      'connection error does NOT consume a retry attempt and never parks row',
      () async {
        final adapter = _MockAdapter(
          (options) async => throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          ),
        );
        final updated = await drainOnceWithAdapter(
          adapter,
          seedTrail: _makePendingTrail(
            'local-1700000000000-1',
            syncAttempts: kMaxSyncAttempts - 1,
          ),
        );
        expect(updated.syncAttempts, kMaxSyncAttempts - 1);
        expect(updated.syncState, TrailSyncState.pending);
      },
      skip: skipReason,
    );

    test('timeout error does NOT consume a retry attempt', () async {
      final adapter = _MockAdapter(
        (options) async => throw DioException(
          requestOptions: options,
          type: DioExceptionType.receiveTimeout,
        ),
      );
      final updated = await drainOnceWithAdapter(adapter);
      expect(updated.syncAttempts, 0);
      expect(updated.syncState, TrailSyncState.pending);
    }, skip: skipReason);

    for (final status in [408, 429]) {
      test('HTTP $status does NOT consume a retry attempt', () async {
        final adapter = _MockAdapter(
          (_) async => ResponseBody.fromString('{"message":"err"}', status),
        );
        final updated = await drainOnceWithAdapter(adapter);
        expect(updated.syncAttempts, 0);
        expect(updated.syncState, TrailSyncState.pending);
      }, skip: skipReason);
    }

    test(
      'a trail that gets HTTP 500 every time parks after kMaxSyncAttempts',
      () async {
        final adapter = _MockAdapter(
          (_) async => ResponseBody.fromString('{"message":"boom"}', 500),
        );
        final updated = await drainOnceWithAdapter(
          adapter,
          seedTrail: _makePendingTrail(
            'local-1700000000000-5',
            syncAttempts: kMaxSyncAttempts - 1,
          ),
        );
        expect(updated.syncAttempts, kMaxSyncAttempts);
        expect(updated.syncState, TrailSyncState.failed);
      },
      skip: skipReason,
    );

    test(
      'a deleted photo file consumes an attempt and parks at the ceiling',
      () async {
        final adapter = _MockAdapter(
          (_) async => ResponseBody.fromString('{}', 200),
        );
        final seed = _makePendingTrail(
          'local-1700000000000-6',
          syncAttempts: kMaxSyncAttempts - 1,
        )..localPhotos = ['/nonexistent/dir/gone.jpg'];
        final updated = await drainOnceWithAdapter(adapter, seedTrail: seed);
        expect(updated.syncAttempts, kMaxSyncAttempts);
        expect(updated.syncState, TrailSyncState.failed);
      },
      skip: skipReason,
    );

    test('a parked row hit by a connection error stays parked until its next window', () async {
      final adapter = _MockAdapter(
        (options) async => throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        ),
      );
      final before = DateTime.now();
      final updated = await drainOnceWithAdapter(
        adapter,
        seedTrail: _makePendingTrail(
          'local-1700000000000-7',
          syncState: TrailSyncState.failed,
          syncAttempts: kMaxSyncAttempts,
          syncNextAttemptAt: DateTime.now().subtract(const Duration(hours: 1)),
        ),
      );
      expect(updated.syncState, TrailSyncState.failed);
      expect(updated.syncAttempts, kMaxSyncAttempts);
      expect(
        updated.syncNextAttemptAt!.difference(before).inHours,
        greaterThanOrEqualTo(23),
      );
    }, skip: skipReason);

    test('HTTP 422 validation error DOES consume a retry attempt and parks with 24h retry at maxAttempts', () async {
      final adapter = _MockAdapter(
        (_) async =>
            ResponseBody.fromString('{"message":"validation failed"}', 422),
      );
      final before = DateTime.now();
      final updated = await drainOnceWithAdapter(
        adapter,
        seedTrail: _makePendingTrail(
          'local-1700000000000-2',
          syncAttempts: kMaxSyncAttempts - 1,
        ),
      );
      expect(updated.syncAttempts, kMaxSyncAttempts);
      expect(updated.syncState, TrailSyncState.failed);
      expect(updated.syncNextAttemptAt, isNotNull);
      expect(
        updated.syncNextAttemptAt!.difference(before).inHours,
        greaterThanOrEqualTo(23),
      );
    }, skip: skipReason);

    test('parked failed row is due once 24 hours have elapsed', () {
      final now = DateTime.utc(2026, 11, 20, 12);
      final parked = _makePendingTrail(
        'local-1700000000000-3',
        syncState: TrailSyncState.failed,
        syncAttempts: kMaxSyncAttempts,
        syncNextAttemptAt: now.add(const Duration(hours: 24)),
      );
      expect(isDrainDue(parked, now.add(const Duration(hours: 23))), isFalse);
      expect(isDrainDue(parked, now.add(const Duration(hours: 24))), isTrue);
      expect(
        isDrainDue(parked, now.add(const Duration(minutes: 5)), onWifi: true),
        isTrue,
      );
    });

    test('parked failed row skips on cellular, retries once on Wi-Fi, and does not tight-loop on same Wi-Fi session', () async {
      final user = _makeUser('acct-1');
      store.box<UserEntity>().put(user);
      const localId = 'local-1700000000000-9';
      store.box<TrailEntity>().put(
        _makePendingTrail(
          localId,
          syncState: TrailSyncState.failed,
          syncAttempts: kMaxSyncAttempts,
          syncNextAttemptAt: DateTime.now().add(const Duration(hours: 20)),
        ),
      );

      var onWifi = false;
      final adapter = _MockAdapter(
        (_) async =>
            ResponseBody.fromString('{"message":"validation failed"}', 422),
      );
      final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(store),
          authProvider.overrideWith(() => _FixedAuth(user)),
          onlineStatusProvider.overrideWith(_AlwaysOnline.new),
          apiProvider.overrideWith(() => _StubApi(dio)),
          isOnWifiProvider.overrideWithValue(() async => onWifi),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authProvider.future);

      // Off Wi-Fi and before 24h: skipped.
      await container.read(trailSyncProvider.notifier).drainIfOnline();
      expect(adapter.requests, 0);

      // Connects to Wi-Fi: parked row gets one retry attempt.
      onWifi = true;
      await container.read(trailSyncProvider.notifier).drainIfOnline();
      expect(adapter.requests, 1);

      // Still on same Wi-Fi session: does not tight-loop on next drain.
      await container.read(trailSyncProvider.notifier).drainIfOnline();
      expect(adapter.requests, 1);

      // Leaves Wi-Fi then reconnects later: gets another fresh Wi-Fi retry.
      onWifi = false;
      await container.read(trailSyncProvider.notifier).drainIfOnline();
      onWifi = true;
      await container.read(trailSyncProvider.notifier).drainIfOnline();
      expect(adapter.requests, 2);
    }, skip: skipReason);

    test('a Wi-Fi pass 1h+ after the previous one retries parked rows again '
        'even when no pass saw the Wi-Fi drop', () async {
      final user = _makeUser('acct-1');
      store.box<UserEntity>().put(user);
      const localId = 'local-1700000000000-10';
      store.box<TrailEntity>().put(
        _makePendingTrail(
          localId,
          syncState: TrailSyncState.failed,
          syncAttempts: kMaxSyncAttempts,
          syncNextAttemptAt: DateTime.now().add(const Duration(hours: 20)),
        ),
      );
      final adapter = _MockAdapter(
        (_) async =>
            ResponseBody.fromString('{"message":"validation failed"}', 422),
      );
      final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
        ..httpClientAdapter = adapter;
      var clock = DateTime(2026, 11, 19, 12);
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(store),
          authProvider.overrideWith(() => _FixedAuth(user)),
          onlineStatusProvider.overrideWith(_AlwaysOnline.new),
          apiProvider.overrideWith(() => _StubApi(dio)),
          isOnWifiProvider.overrideWithValue(() async => true),
          trailSyncClockProvider.overrideWithValue(() => clock),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authProvider.future);
      final sync = container.read(trailSyncProvider.notifier);

      await sync.drainIfOnline();
      expect(adapter.requests, 1);
      clock = clock.add(const Duration(minutes: 10));
      await sync.drainIfOnline();
      expect(adapter.requests, 1, reason: 'same session: no tight loop');
      clock = clock.add(const Duration(hours: 2));
      await sync.drainIfOnline();
      expect(adapter.requests, 2, reason: 'new Wi-Fi session after 1h+');
    }, skip: skipReason);

    test('HTTP 403 consent_required does NOT consume a sync attempt and aborts '
        'remaining candidates in the pass cleanly like 401', () async {
      final user = _makeUser('acct-1');
      store.box<UserEntity>().put(user);
      final obx1 = store.box<TrailEntity>().put(
        _makePendingTrail('local-1700000000000-11'),
      );
      final obx2 = store.box<TrailEntity>().put(
        _makePendingTrail('local-1700000000000-12'),
      );

      final adapter = _MockAdapter(
        (_) async => ResponseBody.fromString(
          '{"code":"consent_required","message":"Required legal consents missing","details":{"missing":["terms"]}}',
          403,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(store),
          authProvider.overrideWith(() => _FixedAuth(user)),
          onlineStatusProvider.overrideWith(_AlwaysOnline.new),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authProvider.future);
      await container.read(trailSyncProvider.notifier).drainIfOnline();

      expect(adapter.requests, 1, reason: 'must abort pass after first 403 consent_required');
      final t1 = store.box<TrailEntity>().get(obx1)!;
      final t2 = store.box<TrailEntity>().get(obx2)!;
      expect(t1.syncState, TrailSyncState.pending);
      expect(t1.syncAttempts, 0);
      expect(t1.syncNextAttemptAt, isNull);
      expect(t2.syncState, TrailSyncState.pending);
      expect(t2.syncAttempts, 0);
    }, skip: skipReason);

    test('HTTP 409 already_exists never reaches recordDrainFailure and '
        'retires cleanly', () async {
      final user = _makeUser('acct-1');
      store.box<UserEntity>().put(user);
      const localId = 'local-1700000000000-13';
      final obxId = store.box<TrailEntity>().put(
        _makePendingTrail(localId)..pendingServerId = 'alreadyexist123',
      );

      final adapter = _MockAdapter(
        (_) async => ResponseBody.fromString(
          '{"code":"already_exists","message":"Record already exists","details":{"id":"alreadyexist123"}}',
          409,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(store),
          authProvider.overrideWith(() => _FixedAuth(user)),
          onlineStatusProvider.overrideWith(_AlwaysOnline.new),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authProvider.future);
      await container.read(trailSyncProvider.notifier).drainIfOnline();

      expect(store.box<TrailEntity>().get(obxId), isNull);
      expect(
        container.read(trailSyncProvider.notifier).serverIdForRetired(localId),
        'alreadyexist123',
      );
    }, skip: skipReason);
  });

  group('shouldConsumeSyncAttempt', () {
    DioException statusErr(int code) {
      final req = RequestOptions(path: '/trail/form');
      return DioException(
        requestOptions: req,
        response: Response<dynamic>(requestOptions: req, statusCode: code),
        type: DioExceptionType.badResponse,
      );
    }

    test('returns false for connection errors, timeouts, 401, 408, 429', () {
      for (final type in [
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.cancel,
      ]) {
        expect(
          shouldConsumeSyncAttempt(
            DioException(
              requestOptions: RequestOptions(path: '/trail/form'),
              type: type,
            ),
          ),
          isFalse,
          reason: '$type must not consume an attempt',
        );
      }
      expect(shouldConsumeSyncAttempt(TimeoutException('timed out')), isFalse);
      for (final status in [401, 408, 429]) {
        expect(
          shouldConsumeSyncAttempt(statusErr(status)),
          isFalse,
          reason: 'HTTP $status must not consume an attempt',
        );
      }
    });

    test('returns true for 4xx validation/client errors (including wrapped waypoint errors)', () {
      for (final status in [400, 403, 404, 413, 422]) {
        expect(
          shouldConsumeSyncAttempt(statusErr(status)),
          isTrue,
          reason: 'HTTP $status must consume an attempt',
        );
      }
      final wp = Waypoint(
        id: 'wp-1',
        name: 'Peak',
        lat: 45,
        lon: 25,
        created: DateTime.utc(2026),
        updated: DateTime.utc(2026),
      );
      expect(
        shouldConsumeSyncAttempt(
          WaypointPhotoUploadException(wp, statusErr(422)),
        ),
        isTrue,
      );
      expect(
        shouldConsumeSyncAttempt(
          WaypointPhotoUploadException(wp, statusErr(429)),
        ),
        isFalse,
      );
    });

    test('returns true for 500 so a trail the server always rejects parks', () {
      expect(
        shouldConsumeSyncAttempt(statusErr(500)),
        isTrue,
        reason: 'HTTP 500 must consume an attempt',
      );
    });

    test(
      'returns false for 502/503/504 (server restarting behind the proxy)',
      () {
        for (final status in [502, 503, 504]) {
          expect(
            shouldConsumeSyncAttempt(statusErr(status)),
            isFalse,
            reason: 'HTTP $status is transient and must not consume an attempt',
          );
        }
      },
    );

    test(
      'returns true for local non-network errors (missing photo, bad json)',
      () {
        expect(
          shouldConsumeSyncAttempt(
            const FileSystemException('gone', '/x/photo.jpg'),
          ),
          isTrue,
        );
        expect(shouldConsumeSyncAttempt(const FormatException('bad')), isTrue);
        expect(shouldConsumeSyncAttempt(TypeError()), isTrue);
      },
    );

    test('returns false for raw socket errors', () {
      expect(
        shouldConsumeSyncAttempt(const SocketException('offline')),
        isFalse,
      );
    });

    test('returns false for 403 consent_required and true for plain 403', () {
      final req = RequestOptions(path: '/trail/form');
      final consentErr = DioException(
        requestOptions: req,
        response: Response<dynamic>(
          requestOptions: req,
          statusCode: 403,
          data: {
            'code': 'consent_required',
            'message': 'Required legal consents missing',
            'details': {
              'missing': ['terms'],
            },
          },
        ),
        type: DioExceptionType.badResponse,
      );
      expect(shouldConsumeSyncAttempt(consentErr), isFalse);
      expect(isConsentRequiredDrainError(consentErr), isTrue);

      final wp = Waypoint(
        id: 'wp-1',
        name: 'Peak',
        lat: 45,
        lon: 25,
        created: DateTime.utc(2026),
        updated: DateTime.utc(2026),
      );
      expect(
        shouldConsumeSyncAttempt(WaypointPhotoUploadException(wp, consentErr)),
        isFalse,
      );
      expect(
        isConsentRequiredDrainError(
          WaypointPhotoUploadException(wp, consentErr),
        ),
        isTrue,
      );
      expect(isConsentRequiredDrainError(statusErr(403)), isFalse);
    });
  });
}
