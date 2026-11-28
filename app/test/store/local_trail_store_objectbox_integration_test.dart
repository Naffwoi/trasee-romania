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
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/services/guest_upload_service.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/local/id.dart';

class _Always401Adapter implements HttpClientAdapter {
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    return ResponseBody.fromString('{"message":"unauthorized"}', 401);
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

/// On macOS, if the iOS SPM build cache already holds the universal macOS
/// `ObjectBox.framework` binary, preload it into the process (and verify
/// `obx_version` is exposed) so `Store(...)` can run against a real ObjectBox
/// engine without requiring a separate global `/usr/local/lib/libobjectbox.dylib`
/// install.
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
  } catch (_) {
    // Fall through to normal ObjectBox probe.
  }
}

/// Checks whether the native ObjectBox dynamic library (`libobjectbox`) can be
/// loaded in this `flutter test` host environment. Returns a skip reason when
/// unavailable so the test suite reports an explicit skip instead of crashing
/// on hosts without desktop `libobjectbox`.
String? _probeObjectBoxSkipReason() {
  _preloadMacOsObjectBoxFrameworkIfPresent();
  final dir = Directory.systemTemp.createTempSync('obx_probe_');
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

void main() {
  final skipReason = _probeObjectBoxSkipReason();

  group('ObjectBox integration (real Store)', skip: skipReason, () {
    late Directory tempDir;
    late Store store;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('obx_guest_test_');
      store = Store(getObjectBoxModel(), directory: tempDir.path);
    });

    tearDown(() {
      store.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('releaseUnsyncedTrailsToGuest and reassignGuestTrailsToAccount preserve '
        'drafts and reset foreign server trail/waypoint ids in ObjectBox', () {
      final trailBox = store.box<TrailEntity>();
      final waypointBox = store.box<WaypointEntity>();

      // 1. Draft owned by old account
      final draft =
          TrailEntity(
              id: 'local-1000-1',
              name: 'Old Account Draft',
              created: DateTime.utc(2026, 1, 1),
              updated: DateTime.utc(2026, 1, 1),
              owner: 'acct-old',
              localId: 'local-1000-1',
              syncState: TrailSyncState.draft,
            )
            ..originalGpxData = '<gpx><trk/></gpx>'
            ..trackFollowsRoads = true
            ..localPhotos = ['/docs/unsynced/_guest/local-1000-1/draft.jpg'];

      // 2. Partially uploaded failed row from ANOTHER server with server
      //    trail id and server waypoint ids
      final foreignFailed =
          TrailEntity(
              id: 'oldservertrail1',
              name: 'Foreign Server Trail',
              created: DateTime.utc(2026, 1, 2),
              updated: DateTime.utc(2026, 1, 2),
              owner: 'acct-old',
              localId: 'local-1000-2',
              syncState: TrailSyncState.failed,
              syncAttempts: 3,
              syncNextAttemptAt: DateTime.utc(2026, 1, 3),
            )
            ..photos = ['old_server_photo.jpg']
            ..localPhotos = ['/docs/unsynced/_guest/local-1000-2/local.jpg'];

      final wp1 = WaypointEntity(
        id: 'oldserverwp0001',
        localKey: 'local-1000-3',
        name: 'Refuge',
        lat: 45.5,
        lon: 25.5,
        author: 'actor-old',
        photos: ['old_wp_photo.jpg'],
        localPhotos: [
          '/docs/unsynced/_guest/local-1000-2/waypoints/local-1000-3/w.jpg',
        ],
        created: DateTime.utc(2026, 1, 2),
        updated: DateTime.utc(2026, 1, 2),
      );
      final wp2 = WaypointEntity(
        id: 'oldserverwp0002',
        localKey: null,
        name: 'Summit',
        lat: 45.6,
        lon: 25.6,
        author: 'actor-old',
        photos: ['old_wp_photo2.jpg'],
        created: DateTime.utc(2026, 1, 2),
        updated: DateTime.utc(2026, 1, 2),
      );
      foreignFailed.waypoints.addAll([wp1, wp2]);

      // 3. Synced row owned by old account (must NOT be released)
      final synced = TrailEntity(
        id: 'syncedtrail0001',
        name: 'Already Synced',
        created: DateTime.utc(2026, 1, 3),
        updated: DateTime.utc(2026, 1, 3),
        owner: 'acct-old',
        localId: 'local-1000-4',
        syncState: TrailSyncState.synced,
      );

      // 4. Other account's pending row (must NOT be touched)
      final otherAccount = TrailEntity(
        id: 'local-1000-5',
        name: 'Other Account Trail',
        created: DateTime.utc(2026, 1, 4),
        updated: DateTime.utc(2026, 1, 4),
        owner: 'acct-other',
        localId: 'local-1000-5',
        syncState: TrailSyncState.pending,
      );

      trailBox.putMany([draft, foreignFailed, synced, otherAccount]);

      // Step A: release unsynced rows of acct-old to guest.
      final releasedCount = releaseUnsyncedTrailsToGuest(store, 'acct-old');
      expect(releasedCount, 2);

      final guestTrails = readGuestLocalTrails(store, oldestFirst: true);
      expect(guestTrails.map((t) => t.localId).toList(), [
        'local-1000-1',
        'local-1000-2',
      ]);
      expect(trailBox.get(draft.obxId)!.releasedFromAccountId, 'acct-old');
      expect(
        trailBox.get(foreignFailed.obxId)!.releasedFromAccountId,
        'acct-old',
      );

      // Synced and other-account rows untouched.
      final syncedReloaded = trailBox.get(synced.obxId)!;
      expect(syncedReloaded.owner, 'acct-old');
      final otherReloaded = trailBox.get(otherAccount.obxId)!;
      expect(otherReloaded.owner, 'acct-other');

      // Step B: a DIFFERENT account (acct-new) must NOT be offered or claim
      // rows released from acct-old; they remain in "Ture fără cont".
      expect(
        reassignGuestTrailsToAccount(
          store,
          accountId: 'acct-new',
          authorActorId: 'actor-new',
        ),
        isEmpty,
      );
      expect(
        readGuestLocalTrails(
          store,
          oldestFirst: true,
        ).map((t) => t.localId).toList(),
        ['local-1000-1', 'local-1000-2'],
      );

      // Add a legacy/anonymous guest row (releasedFromAccountId == null) with
      // foreign server ids: acct-new DOES claim it and resets its server ids.
      final legacyForeign =
          TrailEntity(
              id: 'legacyservertr1',
              name: 'Legacy Anonymous Foreign Trail',
              created: DateTime.utc(2026, 1, 5),
              updated: DateTime.utc(2026, 1, 5),
              owner: null,
              localId: 'local-1000-6',
              syncState: TrailSyncState.failed,
              syncAttempts: 3,
              syncNextAttemptAt: DateTime.utc(2026, 1, 6),
            )
            ..photos = ['old_server_photo.jpg']
            ..localPhotos = ['/docs/unsynced/_guest/local-1000-6/local.jpg'];
      final legacyWp1 = WaypointEntity(
        id: 'legacyserverwp1',
        localKey: 'local-1000-7',
        name: 'Legacy Refuge',
        lat: 45.5,
        lon: 25.5,
        author: 'actor-old',
        photos: ['old_wp_photo.jpg'],
        localPhotos: [
          '/docs/unsynced/_guest/local-1000-6/waypoints/local-1000-7/w.jpg',
        ],
        created: DateTime.utc(2026, 1, 5),
        updated: DateTime.utc(2026, 1, 5),
      );
      final legacyWp2 = WaypointEntity(
        id: 'legacyserverwp2',
        localKey: null,
        name: 'Legacy Summit',
        lat: 45.6,
        lon: 25.6,
        author: 'actor-old',
        photos: ['old_wp_photo2.jpg'],
        created: DateTime.utc(2026, 1, 5),
        updated: DateTime.utc(2026, 1, 5),
      );
      legacyForeign.waypoints.addAll([legacyWp1, legacyWp2]);
      trailBox.put(legacyForeign);

      final reassignedToNew = reassignGuestTrailsToAccount(
        store,
        accountId: 'acct-new',
        authorActorId: 'actor-new',
      );
      expect(reassignedToNew, ['local-1000-6']);

      // Verify legacy anonymous foreign-server row became pending with local
      // trail id and local waypoint ids persisted in ObjectBox.
      final foreignReloaded = trailBox.get(legacyForeign.obxId)!;
      expect(foreignReloaded.owner, 'acct-new');
      expect(foreignReloaded.authorRecordId, 'actor-new');
      expect(foreignReloaded.syncState, TrailSyncState.pending);
      expect(foreignReloaded.syncAttempts, 0);
      expect(foreignReloaded.syncNextAttemptAt, isNull);
      expect(foreignReloaded.id, 'local-1000-6');
      expect(isLocalId(foreignReloaded.id), isTrue);
      expect(foreignReloaded.photos, isEmpty);
      expect(foreignReloaded.localPhotos, [
        '/docs/unsynced/_guest/local-1000-6/local.jpg',
      ]);

      for (final wp in foreignReloaded.waypoints) {
        expect(isLocalId(wp.id), isTrue);
        expect(wp.localKey, isNotNull);
        expect(isLocalId(wp.localKey!), isTrue);
        expect(wp.photos, isEmpty);
      }
      expect(
        hasKeylessPendingWaypoint(
          foreignReloaded.waypoints
              .map((w) => (id: w.id, localKey: w.localKey))
              .toList(),
        ),
        isFalse,
      );

      // Step C: acct-old signs back in -> reclaims its own draft & failed rows
      // (preserving draft state + originalGpxData AND preserving server ids!).
      final reassignedToOld = reassignGuestTrailsToAccount(
        store,
        accountId: 'acct-old',
        authorActorId: 'actor-old',
      );
      expect(
        reassignedToOld,
        unorderedEquals(['local-1000-1', 'local-1000-2']),
      );
      expect(readGuestLocalTrails(store), isEmpty);

      // Verify draft stayed draft and preserved originalGpxData.
      final draftReloaded = trailBox.get(draft.obxId)!;
      expect(draftReloaded.owner, 'acct-old');
      expect(draftReloaded.authorRecordId, 'actor-old');
      expect(draftReloaded.releasedFromAccountId, isNull);
      expect(draftReloaded.syncState, TrailSyncState.draft);
      expect(draftReloaded.originalGpxData, '<gpx><trk/></gpx>');
      expect(draftReloaded.trackFollowsRoads, isTrue);
      expect(draftReloaded.localPhotos, [
        '/docs/unsynced/_guest/local-1000-1/draft.jpg',
      ]);

      // Verify acct-old's half-uploaded row KEPT its server id & waypoint ids.
      final oldFailedReloaded = trailBox.get(foreignFailed.obxId)!;
      expect(oldFailedReloaded.owner, 'acct-old');
      expect(oldFailedReloaded.releasedFromAccountId, isNull);
      expect(oldFailedReloaded.id, 'oldservertrail1');
      expect(oldFailedReloaded.syncState, TrailSyncState.pending);
      expect(
        oldFailedReloaded.waypoints.map((w) => w.id),
        unorderedEquals(['oldserverwp0001', 'oldserverwp0002']),
      );
      expect(waypointBox.getAll().length, greaterThanOrEqualTo(4));

      // Verify selectDrainCandidates picks up only the pending row for acct-new, NOT draft.
      final candidates = selectDrainCandidates(
        store,
        accountId: 'acct-new',
        now: DateTime.utc(2026, 1, 7),
      );
      expect(candidates.map((e) => e.localId).toList(), ['local-1000-6']);

      // Verify revertTrailUploadingToPending reverts uploading -> pending
      // without touching syncAttempts.
      markTrailUploading(store, 'local-1000-6');
      expect(
        trailBox.get(legacyForeign.obxId)!.syncState,
        TrailSyncState.uploading,
      );
      revertTrailUploadingToPending(store, 'local-1000-6');
      final reverted = trailBox.get(legacyForeign.obxId)!;
      expect(reverted.syncState, TrailSyncState.pending);
      expect(reverted.syncAttempts, 0);
    });

    test('guestLocalTrailsProvider reacts to real ObjectBox mutations and '
        'ObjectBoxGuestUploadDismissalStore persists across reads', () async {
      final container = ProviderContainer(
        overrides: [objectBoxProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      final seenCounts = <int>[];
      final sub = container.listen(
        guestLocalTrailsProvider,
        (_, next) => seenCounts.add(next.length),
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(container.read(guestLocalTrailsProvider), isEmpty);

      // Insert a guest row directly into ObjectBox without manual invalidate.
      final guest = TrailEntity(
        id: 'local-2000-1',
        name: 'Reactive Guest Hike',
        created: DateTime.utc(2026, 2, 1),
        updated: DateTime.utc(2026, 2, 1),
        owner: null,
        localId: 'local-2000-1',
        syncState: TrailSyncState.pending,
      );
      store.box<TrailEntity>().put(guest);

      // Wait for ObjectBox stream event to propagate.
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (container.read(guestLocalTrailsProvider).isEmpty &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      expect(container.read(guestLocalTrailsProvider).map((t) => t.localId), [
        'local-2000-1',
      ]);

      // Dismissal persistence against real LocalSettingsEntity box.
      final dismissalStore = ObjectBoxGuestUploadDismissalStore(store);
      expect(dismissalStore.readDismissedAccountId(), isNull);
      dismissalStore.writeDismissedAccountId('acct-42');
      expect(dismissalStore.readDismissedAccountId(), 'acct-42');
      dismissalStore.writeDismissedAccountId(null);
      expect(dismissalStore.readDismissedAccountId(), isNull);
    });

    test('HTTP 401 during TrailSync drain leaves row pending with unchanged '
        'syncAttempts and aborts remaining candidates in the pass', () async {
      final user = UserEntity(
        id: 'acct-401',
        collectionId: 'users',
        collectionName: 'users',
        actorId: 'actor-401',
        username: 'hiker',
        preferredUsername: 'hiker',
        email: 'hiker@trasee.skillfy.ro',
        iri: '$kDefaultServerUrl/u/hiker',
        serverUrl: kDefaultServerUrl,
        created: DateTime.utc(2026, 1, 1),
        updated: DateTime.utc(2026, 1, 1),
        avatar: null,
      );
      store.box<UserEntity>().put(user);

      final t1 = TrailEntity(
        id: 'local-3000-1',
        name: 'First Pending Trail',
        created: DateTime.utc(2026, 3, 1),
        updated: DateTime.utc(2026, 3, 1),
        owner: 'acct-401',
        localId: 'local-3000-1',
        syncState: TrailSyncState.pending,
        gpxData: '<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg><trkpt lat="45.5" lon="25.5"/></trkseg></trk></gpx>',
      );
      final t2 = TrailEntity(
        id: 'local-3000-2',
        name: 'Second Pending Trail',
        created: DateTime.utc(2026, 3, 2),
        updated: DateTime.utc(2026, 3, 2),
        owner: 'acct-401',
        localId: 'local-3000-2',
        syncState: TrailSyncState.pending,
        gpxData: '<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg><trkpt lat="45.6" lon="25.6"/></trkseg></trk></gpx>',
      );
      store.box<TrailEntity>().putMany([t1, t2]);

      final adapter = _Always401Adapter();
      final dio = Dio(BaseOptions(baseUrl: kDefaultServerUrl))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(store),
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(() => _FixedAuth(user)),
          onlineStatusProvider.overrideWith(_AlwaysOnline.new),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailSyncProvider.notifier).drainIfOnline();

      // Aborted after the first 401 without attempting the second trail.
      expect(adapter.requestCount, 1);
      expect(container.read(trailSyncProvider), isEmpty);

      final t1Reloaded = store.box<TrailEntity>().get(t1.obxId)!;
      final t2Reloaded = store.box<TrailEntity>().get(t2.obxId)!;
      expect(t1Reloaded.syncState, TrailSyncState.pending);
      expect(t1Reloaded.syncAttempts, 0);
      expect(t1Reloaded.syncNextAttemptAt, isNull);
      expect(t2Reloaded.syncState, TrailSyncState.pending);
      expect(t2Reloaded.syncAttempts, 0);
    });

    test('Item 2 & 3: releasing half-uploaded trail with server id S for account A '
        'is NOT offered to account B, and when A signs back in keeps id S and '
        'drain uploads only remaining waypoints without creating a duplicate trail', () async {
      final userA = UserEntity(
        id: 'acct-A',
        collectionId: 'users',
        collectionName: 'users',
        actorId: 'actor-A',
        username: 'alice',
        preferredUsername: 'alice',
        email: 'alice@trasee.skillfy.ro',
        iri: '$kDefaultServerUrl/u/alice',
        serverUrl: kDefaultServerUrl,
        created: DateTime.utc(2026, 1, 1),
        updated: DateTime.utc(2026, 1, 1),
        avatar: null,
      );
      store.box<UserEntity>().put(userA);

      final trail = TrailEntity(
        id: 'serverTrailS',
        name: 'Half Uploaded Hike',
        created: DateTime.utc(2026, 4, 1),
        updated: DateTime.utc(2026, 4, 1),
        owner: 'acct-A',
        localId: 'local-4000-1',
        syncState: TrailSyncState.failed,
        gpxData: '<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg><trkpt lat="45.5" lon="25.5"/></trkseg></trk></gpx>',
      );
      final alreadyUploadedWp = WaypointEntity(
        id: 'serverWp1',
        localKey: 'local-4000-2',
        name: 'Already On Server',
        lat: 45.5,
        lon: 25.5,
        author: 'actor-A',
        created: DateTime.utc(2026, 4, 1),
        updated: DateTime.utc(2026, 4, 1),
      );
      final pendingWp = WaypointEntity(
        id: 'local-4000-3',
        localKey: 'local-4000-3',
        name: 'Still Local',
        lat: 45.6,
        lon: 25.6,
        author: 'actor-A',
        created: DateTime.utc(2026, 4, 1),
        updated: DateTime.utc(2026, 4, 1),
      );
      trail.waypoints.addAll([alreadyUploadedWp, pendingWp]);
      store.box<TrailEntity>().put(trail);

      // 1. Account A expires -> release to guest.
      expect(releaseUnsyncedTrailsToGuest(store, 'acct-A'), 1);

      final recordingAdapter = _RecordingUploadAdapter();
      final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
        ..httpClientAdapter = recordingAdapter;

      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(store),
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(() => _FixedAuth(userA)),
          onlineStatusProvider.overrideWith(_AlwaysOnline.new),
        ],
      );
      addTearDown(container.dispose);

      final guestService = container.read(guestUploadServiceProvider);

      // 2. Account B signs in -> promptAndUpload must NOT offer A's trail.
      var promptedForB = false;
      final resB = await guestService.promptAndUpload(
        accountId: 'acct-B',
        authorActorId: 'actor-B',
        confirmUpload: (_) async {
          promptedForB = true;
          return true;
        },
      );
      expect(promptedForB, isFalse);
      expect(resB.totalFound, 0);
      // Still sits in "Ture fără cont" on the device.
      expect(readGuestLocalTrails(store), hasLength(1));

      // 3. Account A signs back in -> promptAndUpload offers & reclaims it,
      //    preserving serverTrailS and serverWp1, and triggers drain.
      int? promptedCountForA;
      final resA = await guestService.promptAndUpload(
        accountId: 'acct-A',
        authorActorId: 'actor-A',
        confirmUpload: (count) async {
          promptedCountForA = count;
          return true;
        },
      );
      expect(promptedCountForA, 1);
      expect(resA.accepted, isTrue);
      expect(resA.uploadedCount, 1);

      // Drain must NOT have called PUT /trail/form (no duplicate trail!).
      expect(recordingAdapter.trailCreateCalls, 0);
      // Drain uploaded ONLY the remaining local waypoint, attached to serverTrailS!
      expect(recordingAdapter.waypointCreateCalls, 1);
      // Retired server id memoized as serverTrailS.
      expect(
        container
            .read(trailSyncProvider.notifier)
            .serverIdForRetired('local-4000-1'),
        'serverTrailS',
      );
    });

    test('updateLocalTrail keeps releasedFromAccountId on an edited released '
        'hike', () {
      final box = store.box<TrailEntity>();
      box.put(
        TrailEntity(
          id: 'local-5000-1',
          name: 'Released',
          created: DateTime.utc(2026, 1, 1),
          updated: DateTime.utc(2026, 1, 1),
          owner: null,
          localId: 'local-5000-1',
          syncState: TrailSyncState.pending,
          releasedFromAccountId: 'acct-A',
        ),
      );

      final outcome = updateLocalTrail(
        store,
        trail: Trail.empty().copyWith(
          id: 'local-5000-1',
          localId: 'local-5000-1',
          name: 'Edited',
        ),
        localId: 'local-5000-1',
        trailLocalPhotos: const [],
        waypointLocalPhotosByKey: const {},
      );

      expect(outcome, LocalUpdateOutcome.updated);
      final row = box
          .query(TrailEntity_.localId.equals('local-5000-1'))
          .build()
          .findFirst()!;
      expect(row.name, 'Edited');
      expect(row.releasedFromAccountId, 'acct-A');
    });

    test('guestLocalIdsReleasedFromOtherAccount lists only rows released '
        'from another account', () {
      final box = store.box<TrailEntity>();
      TrailEntity row(String localId, String? releasedFrom) => TrailEntity(
        id: localId,
        name: localId,
        created: DateTime.utc(2026, 1, 1),
        updated: DateTime.utc(2026, 1, 1),
        owner: null,
        localId: localId,
        syncState: TrailSyncState.pending,
        releasedFromAccountId: releasedFrom,
      );
      box.putMany([
        row('local-7000-1', null),
        row('local-7000-2', 'acct-A'),
        row('local-7000-3', 'acct-B'),
      ]);
      expect(guestLocalIdsReleasedFromOtherAccount(store, 'acct-A'), {
        'local-7000-3',
      });
    });

    test('ensurePendingServerIds assigns 15-char [a-z0-9] ids to trail and '
        'waypoints in one transaction and never overwrites existing ones', () {
      final trailBox = store.box<TrailEntity>();
      final trail = TrailEntity(
        id: 'local-8000-1',
        localId: 'local-8000-1',
        owner: 'acct-1',
        name: 'Pending IDs Test',
        created: DateTime.utc(2026, 5, 1),
        updated: DateTime.utc(2026, 5, 1),
        syncState: TrailSyncState.pending,
      );
      final wpFresh = WaypointEntity(
        id: 'local-8000-2',
        localKey: 'local-8000-2',
        name: 'Fresh WP',
        lat: 45.1,
        lon: 25.1,
        author: 'actor-1',
        created: DateTime.utc(2026, 5, 1),
        updated: DateTime.utc(2026, 5, 1),
      );
      final wpPreset = WaypointEntity(
        id: 'local-8000-3',
        localKey: 'local-8000-3',
        pendingServerId: 'presetwpid00001',
        name: 'Preset WP',
        lat: 45.2,
        lon: 25.2,
        author: 'actor-1',
        created: DateTime.utc(2026, 5, 1),
        updated: DateTime.utc(2026, 5, 1),
      );
      trail.waypoints.addAll([wpFresh, wpPreset]);
      final obxId = trailBox.put(trail);

      ensurePendingServerIds(store, 'local-8000-1');

      final reloaded1 = trailBox.get(obxId)!;
      final firstTrailPending = reloaded1.pendingServerId;
      expect(firstTrailPending, isNotNull);
      expect(RegExp(r'^[a-z0-9]{15}$').hasMatch(firstTrailPending!), isTrue);

      final wps1 = {for (final w in reloaded1.waypoints) w.localKey!: w};
      final firstWpFreshPending = wps1['local-8000-2']!.pendingServerId;
      expect(firstWpFreshPending, isNotNull);
      expect(RegExp(r'^[a-z0-9]{15}$').hasMatch(firstWpFreshPending!), isTrue);
      expect(wps1['local-8000-3']!.pendingServerId, 'presetwpid00001');

      // Calling a second time must never overwrite existing pendingServerIds.
      ensurePendingServerIds(store, 'local-8000-1');
      final reloaded2 = trailBox.get(obxId)!;
      expect(reloaded2.pendingServerId, firstTrailPending);
      final wps2 = {for (final w in reloaded2.waypoints) w.localKey!: w};
      expect(wps2['local-8000-2']!.pendingServerId, firstWpFreshPending);
      expect(wps2['local-8000-3']!.pendingServerId, 'presetwpid00001');
    });

    test('markTrailPhotoUploaded and markWaypointPhotoUploaded migrate one '
        'photo per transaction', () {
      final trailBox = store.box<TrailEntity>();
      final trail = TrailEntity(
        id: 'srvtrail0000001',
        localId: 'local-8100-1',
        owner: 'acct-1',
        name: 'Photo Migrate Test',
        created: DateTime.utc(2026, 5, 1),
        updated: DateTime.utc(2026, 5, 1),
        syncState: TrailSyncState.uploading,
      )..localPhotos = ['/dir/p1.jpg', '/dir/p2.jpg'];
      final wp = WaypointEntity(
        id: 'srvwp0000000001',
        localKey: 'local-8100-2',
        name: 'WP Photos',
        lat: 45.1,
        lon: 25.1,
        author: 'actor-1',
        localPhotos: ['/dir/w1.jpg', '/dir/w2.jpg'],
        created: DateTime.utc(2026, 5, 1),
        updated: DateTime.utc(2026, 5, 1),
      );
      trail.waypoints.add(wp);
      final obxId = trailBox.put(trail);

      markWaypointPhotoUploaded(
        store,
        localId: 'local-8100-1',
        waypointLocalKey: 'local-8100-2',
        uploadedLocalPath: '/dir/w1.jpg',
        serverPhotoFilenames: ['w1_abc1234567.jpg'],
      );
      markTrailPhotoUploaded(
        store,
        localId: 'local-8100-1',
        uploadedLocalPath: '/dir/p1.jpg',
        serverPhotoFilenames: ['p1_xyz9876543.jpg'],
      );

      final after1 = trailBox.get(obxId)!;
      expect(after1.localPhotos, ['/dir/p2.jpg']);
      expect(after1.photos, ['p1_xyz9876543.jpg']);
      expect(after1.waypoints.single.localPhotos, ['/dir/w2.jpg']);
      expect(after1.waypoints.single.photos, ['w1_abc1234567.jpg']);
    });

    test('unsyncedLocalIds returns drafts, pending, uploading, and failed '
        'localIds across accounts while excluding synced and null localIds', () {
      final trailBox = store.box<TrailEntity>();
      TrailEntity row({
        required String id,
        String? localId,
        String? owner,
        required TrailSyncState syncState,
      }) => TrailEntity(
        id: id,
        localId: localId,
        owner: owner,
        name: id,
        created: DateTime.utc(2026, 5, 1),
        updated: DateTime.utc(2026, 5, 1),
        syncState: syncState,
      );

      trailBox.putMany([
        row(
          id: 'local-unsync-1',
          localId: 'local-unsync-1',
          syncState: TrailSyncState.draft,
        ),
        row(
          id: 'local-unsync-2',
          localId: 'local-unsync-2',
          syncState: TrailSyncState.pending,
        ),
        row(
          id: 'srv-uploading',
          localId: 'local-unsync-3',
          owner: 'acct-1',
          syncState: TrailSyncState.uploading,
        ),
        row(
          id: 'local-unsync-4',
          localId: 'local-unsync-4',
          owner: 'acct-1',
          syncState: TrailSyncState.failed,
        ),
        row(
          id: 'srv-synced',
          localId: 'local-unsync-5',
          owner: 'acct-1',
          syncState: TrailSyncState.synced,
        ),
        row(
          id: 'local-null-id',
          localId: null,
          syncState: TrailSyncState.draft,
        ),
        row(
          id: 'srv-downloaded',
          localId: null,
          syncState: TrailSyncState.synced,
        ),
        row(
          id: 'local-unsync-6',
          localId: 'local-unsync-6',
          owner: 'acct-other',
          syncState: TrailSyncState.pending,
        ),
      ]);

      expect(unsyncedLocalIds(store), {
        'local-unsync-1',
        'local-unsync-2',
        'local-unsync-3',
        'local-unsync-4',
        'local-unsync-6',
      });
    });
  });
}

class _RecordingUploadAdapter implements HttpClientAdapter {
  int trailCreateCalls = 0;
  int waypointCreateCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.contains('/trail/form')) {
      trailCreateCalls++;
      return ResponseBody.fromString(
        '{"id":"duplicateTrail","name":"dup","created":"2026-04-01T00:00:00Z","updated":"2026-04-01T00:00:00Z"}',
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (options.path.contains('/waypoint')) {
      waypointCreateCalls++;
      return ResponseBody.fromString(
        '{"id":"serverWp2","name":"Still Local","lat":45.6,"lon":25.6,"author":"actor-A","trail":"serverTrailS","created":"2026-04-01T00:00:00Z","updated":"2026-04-01T00:00:00Z"}',
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString(
      '{}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
