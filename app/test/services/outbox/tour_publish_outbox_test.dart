import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';

class _FakeAuth extends Auth {
  _FakeAuth(this._user);
  final UserEntity? _user;

  @override
  Future<UserEntity?> build() async => _user;
}

class _FakeOnlineStatus extends OnlineStatus {
  _FakeOnlineStatus(this._online);
  final bool _online;

  @override
  bool build() => _online;
}

class _FakeTrailSync extends TrailSync {
  final List<String> uploadedDrafts = [];

  @override
  Set<String> build() => const {};

  @override
  Future<bool> uploadDraft(String localId) async {
    uploadedDrafts.add(localId);
    return true;
  }
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions) handler;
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

UserEntity _makeUser() => UserEntity(
  id: 'usr123456789012',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'act123456789012',
  username: 'ana',
  preferredUsername: 'ana',
  email: 'ana@test.ro',
  iri: 'https://test.ro/users/ana',
  serverUrl: 'https://test.ro',
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tour_publish_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  ProviderContainer makeContainer({
    required UserEntity? user,
    bool online = true,
    HttpClientAdapter? adapter,
    required _FakeTrailSync fakeSync,
    required List<Map<String, Object?>> savedLocalCalls,
  }) {
    final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
      ..httpClientAdapter =
          adapter ??
          _RecordingAdapter(
            (_) async => ResponseBody.fromString(
              '{"id":"ok1234567890123"}',
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            ),
          );
    final store = LiveOutboxStore(
      customFile: File('${tempDir.path}/outbox.json'),
      customFilesDir: Directory('${tempDir.path}/files'),
    );

    return ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _FakeAuth(user)),
        onlineStatusProvider.overrideWith(() => _FakeOnlineStatus(online)),
        apiProvider.overrideWithValue(dio),
        liveOutboxStoreProvider.overrideWithValue(store),
        liveOutboxCurrentUserIdProvider.overrideWithValue(() => user?.id),
        trailSyncProvider.overrideWith(() => fakeSync),
        tourLocalTrailSaverProvider.overrideWithValue(({
          required String localId,
          required bool completed,
          required bool isPublic,
          required String trailName,
          required List<String> photoPaths,
        }) async {
          savedLocalCalls.add({
            'localId': localId,
            'completed': completed,
            'isPublic': isPublic,
            'trailName': trailName,
            'photoPaths': photoPaths,
          });
        }),
      ],
    );
  }

  test('publishReview returns needsAccount for guest and sent/queued for signed-in', () async {
    final fakeSync = _FakeTrailSync();
    final savedCalls = <Map<String, Object?>>[];

    // Guest -> needsAccount
    final guestContainer = makeContainer(
      user: null,
      fakeSync: fakeSync,
      savedLocalCalls: savedCalls,
    );
    addTearDown(guestContainer.dispose);
    await guestContainer.read(authProvider.future);

    final guestRes = await guestContainer
        .read(tourPublishProvider.notifier)
        .publishReview(
          trailId: 'trail1234567890',
          rating: 5,
          conditions: const {TrailCondition.markingGood},
          text: 'Super',
        );
    expect(guestRes, PublishOutcome.needsAccount);

    // Signed-in offline -> queued with minted 15-char PocketBase id
    final offlineContainer = makeContainer(
      user: _makeUser(),
      online: false,
      fakeSync: fakeSync,
      savedLocalCalls: savedCalls,
    );
    addTearDown(offlineContainer.dispose);
    await offlineContainer.read(authProvider.future);

    final queuedRes = await offlineContainer
        .read(tourPublishProvider.notifier)
        .publishReview(
          trailId: 'trail1234567890',
          rating: 4,
          conditions: const {TrailCondition.mud},
          text: 'Noroi jos',
        );
    expect(queuedRes, PublishOutcome.queued);
    final queuedItem = offlineContainer.read(liveOutboxProvider).items.single;
    expect(
      RegExp(r'^[a-z0-9]{15}$').hasMatch(queuedItem.payload['id'].toString()),
      isTrue,
    );

    // Signed-in online -> sent
    final onlineContainer = makeContainer(
      user: _makeUser(),
      online: true,
      fakeSync: fakeSync,
      savedLocalCalls: savedCalls,
    );
    addTearDown(onlineContainer.dispose);
    await onlineContainer.read(authProvider.future);

    final sentRes = await onlineContainer
        .read(tourPublishProvider.notifier)
        .publishReview(
          trailId: 'trail1234567890',
          rating: 5,
          conditions: const {TrailCondition.quiet},
          text: 'Liniște pe creastă',
        );
    expect(sentRes, PublishOutcome.sent);
    expect(onlineContainer.read(liveOutboxProvider).items, isEmpty);
  });

  test('publishTour navigated public: marks completed, enqueues summitLog + review, flushes', () async {
    final fakeSync = _FakeTrailSync();
    final savedCalls = <Map<String, Object?>>[];
    final adapter = _RecordingAdapter(
      (_) async => ResponseBody.fromString(
        '{"id":"ok1234567890123"}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    );

    final container = makeContainer(
      user: _makeUser(),
      online: true,
      adapter: adapter,
      fakeSync: fakeSync,
      savedLocalCalls: savedCalls,
    );
    addTearDown(container.dispose);
    await container.read(authProvider.future);

    final outcome = await container
        .read(tourPublishProvider.notifier)
        .publishTour(
          TourPublishRequest(
            localId: 'local-100-0',
            originalTrailId: 'trail1234567890',
            trailName: 'Jepii Mici',
            date: DateTime.utc(2026, 11, 20, 12, 0),
            distanceM: 9200,
            elevationGainM: 1100,
            durationS: 12600,
            gpxData: '<gpx/>',
            rating: 5,
            conditions: const {TrailCondition.markingGood},
            tip: 'Lanțuri uscate',
            isPublic: true,
          ),
        );

    expect(outcome, PublishOutcome.sent);
    expect(savedCalls, hasLength(1));
    expect(savedCalls.single['completed'], isTrue);
    expect(
      adapter.requests.map((r) => '${r.method} ${r.path}'),
      ['PUT /summit-log/form', 'PUT /comment'],
    );
    expect(fakeSync.uploadedDrafts, isEmpty);
  });

  test('publishTour free recording public & private (signed-in vs guest)', () async {
    final fakeSync = _FakeTrailSync();
    final savedCalls = <Map<String, Object?>>[];

    final signedIn = makeContainer(
      user: _makeUser(),
      online: true,
      fakeSync: fakeSync,
      savedLocalCalls: savedCalls,
    );
    addTearDown(signedIn.dispose);
    await signedIn.read(authProvider.future);

    // Free recording + public -> completed: true, isPublic: true, uploadDraft
    final pubRes = await signedIn
        .read(tourPublishProvider.notifier)
        .publishTour(
          TourPublishRequest(
            localId: 'local-200-0',
            originalTrailId: null,
            trailName: 'Creasta Baiului',
            date: DateTime.utc(2026, 11, 20),
            distanceM: 14000,
            elevationGainM: 850,
            durationS: 18000,
            isPublic: true,
          ),
        );
    expect(pubRes, PublishOutcome.sent);
    expect(savedCalls.last['completed'], isTrue);
    expect(savedCalls.last['isPublic'], isTrue);
    expect(fakeSync.uploadedDrafts, ['local-200-0']);

    // Guest + private -> completed: true, isPublic: false, stays local (no uploadDraft)
    final guestSync = _FakeTrailSync();
    final guestSaved = <Map<String, Object?>>[];
    final guest = makeContainer(
      user: null,
      online: true,
      fakeSync: guestSync,
      savedLocalCalls: guestSaved,
    );
    addTearDown(guest.dispose);
    await guest.read(authProvider.future);

    final privGuestRes = await guest
        .read(tourPublishProvider.notifier)
        .publishTour(
          TourPublishRequest(
            localId: 'local-300-0',
            originalTrailId: null,
            trailName: 'Tură privată',
            date: DateTime.utc(2026, 11, 20),
            distanceM: 4000,
            elevationGainM: 200,
            durationS: 3600,
            isPublic: false,
          ),
        );
    expect(privGuestRes, PublishOutcome.sent);
    expect(guestSaved.single['completed'], isTrue);
    expect(guestSaved.single['isPublic'], isFalse);
    expect(guestSync.uploadedDrafts, isEmpty);
  });
}
