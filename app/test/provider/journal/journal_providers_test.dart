import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:path/path.dart' as p;
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/journal/my_hikes_repository.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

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
  final dir = Directory.systemTemp.createTempSync('obx_journal_prov_probe_');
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

class _CountingAdapter implements HttpClientAdapter {
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    throw DioException.connectionError(
      requestOptions: options,
      reason: 'Unexpected network call',
    );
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

class _GuestAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

class _SignedInAuth extends Auth {
  _SignedInAuth(this._user);
  final UserEntity _user;

  @override
  Future<UserEntity?> build() async => _user;
}

class _FixedOnline extends OnlineStatus {
  _FixedOnline(this._online);
  final bool _online;

  @override
  bool build() => _online;
}

class _FakeMyHikesRepository implements MyHikesRepository {
  _FakeMyHikesRepository({
    this.onGuest,
    this.onSignedIn,
  });

  final Future<MyHikesLoadResult> Function()? onGuest;
  final Future<MyHikesLoadResult> Function({
    required String accountId,
    required String actorId,
    required bool isOnline,
  })? onSignedIn;

  int guestCalls = 0;
  int signedInCalls = 0;

  @override
  Dio get dio => throw UnimplementedError();

  @override
  Future<MyHikesLoadResult> loadGuest() async {
    guestCalls++;
    return onGuest != null
        ? onGuest!()
        : (hikes: const <HikeSummary>[], partial: false);
  }

  @override
  Future<MyHikesLoadResult> loadForUser({
    required String accountId,
    required String actorId,
    bool isOnline = true,
  }) async {
    signedInCalls++;
    return onSignedIn != null
        ? onSignedIn!(
            accountId: accountId,
            actorId: actorId,
            isOnline: isOnline,
          )
        : (hikes: const <HikeSummary>[], partial: false);
  }
}

void main() {
  const omu = PeakEntryModel(
    id: 1001,
    name: 'Vârful Omu',
    lat: 45.44572,
    lon: 25.45628,
    ele: 2505,
    prominenceM: 500,
    kind: 'peak',
  );
  const caraiman = PeakEntryModel(
    id: 1002,
    name: 'Vârful Caraiman',
    lat: 45.41614,
    lon: 25.48789,
    ele: 2384,
    prominenceM: 200,
    kind: 'peak',
  );
  const moldoveanu = PeakEntryModel(
    id: 1003,
    name: 'Vârful Moldoveanu',
    lat: 45.5995,
    lon: 24.7362,
    ele: 2544,
    prominenceM: 800,
    kind: 'peak',
  );

  test('guest path makes 0 network calls and computes JournalStats via isolate', () async {
    final adapter = _CountingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
      ..httpClientAdapter = adapter;

    final fakeRepo = _FakeMyHikesRepository(
      onGuest: () async => (
        hikes: [
          HikeSummary(
            key: 'local:guest-1',
            name: 'Guest Omu Climb',
            date: DateTime(2026, 11, 10),
            distanceM: 14000,
            elevationGainM: 1100,
            track: const [(45.44572, 25.45628, 2505.0)],
            source: HikeSource.device,
            updated: DateTime.utc(2026, 11, 10, 15),
          ),
        ],
        partial: false,
      ),
    );

    final container = ProviderContainer(
      overrides: [
        apiProvider.overrideWith(() => _StubApi(dio)),
        authProvider.overrideWith(_GuestAuth.new),
        onlineStatusProvider.overrideWith(() => _FixedOnline(true)),
        myHikesRepositoryProvider.overrideWithValue(fakeRepo),
        journalPeakFinderProvider.overrideWith(
          (ref) async => OfflinePeakFinder.fromPeaks(const [omu, caraiman]),
        ),
        journalNowProvider.overrideWithValue(() => DateTime(2026, 11, 20)),
      ],
    );
    addTearDown(container.dispose);

    final hikes = await container.read(myHikesProvider.future);
    final stats = await container.read(journalStatsProvider.future);

    expect(adapter.requestCount, 0);
    expect(fakeRepo.guestCalls, 1);
    expect(fakeRepo.signedInCalls, 0);
    expect(hikes, hasLength(1));
    expect(stats.partial, isFalse);
    expect(stats.year, 2026);
    expect(stats.hikesThisYear, 1);
    expect(stats.kmThisYear, closeTo(14.0, 1e-6));
    expect(stats.gainThisYear, closeTo(1100.0, 1e-6));
    expect(stats.monthStreak, 1);
    expect(stats.peaks.map((p) => p.name).toList(), ['Vârful Omu']);
    expect(stats.massifIdsDone, {'bucegi'});
    expect(stats.totalMassifs, 32);
  });

  test('signed-in stats merge peaks with earliest firstDate, cache per-hike peaks by key+updated, and propagate partial', () async {
    final user = UserEntity(
      id: 'acct-1',
      collectionId: 'users',
      collectionName: 'users',
      actorId: 'actor-1',
      username: 'ana',
      preferredUsername: 'ana',
      email: 'ana@example.test',
      iri: 'https://example.test/u/ana',
      serverUrl: 'https://example.test',
      created: DateTime.utc(2026, 1, 1),
      updated: DateTime.utc(2026, 1, 1),
    );

    var partialFlag = false;
    var updatedAt = DateTime.utc(2026, 10, 1, 10);
    final fakeRepo = _FakeMyHikesRepository(
      onSignedIn: ({
        required accountId,
        required actorId,
        required isOnline,
      }) async {
        expect(accountId, 'acct-1');
        expect(actorId, 'actor-1');
        return (
          hikes: [
            HikeSummary(
              key: 'trail:omu-2025',
              trailId: 'omu-2025',
              name: 'Omu 2025',
              date: DateTime(2025, 7, 5),
              distanceM: 10000,
              elevationGainM: 900,
              track: const [(45.44572, 25.45628, 2505.0)],
              source: HikeSource.trail,
              updated: DateTime.utc(2025, 7, 5, 12),
            ),
            HikeSummary(
              key: 'trail:omu-moldoveanu-2026',
              trailId: 'omu-moldoveanu-2026',
              name: 'Omu & Moldoveanu 2026',
              date: DateTime(2026, 10, 1),
              distanceM: 25000,
              elevationGainM: 1800,
              track: const [
                (45.44572, 25.45628, 2505.0),
                (45.5995, 24.7362, 2544.0),
              ],
              source: HikeSource.trail,
              updated: updatedAt,
            ),
          ],
          partial: partialFlag,
        );
      },
    );

    final peakCache = JournalPeakCache();
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _SignedInAuth(user)),
        onlineStatusProvider.overrideWith(() => _FixedOnline(true)),
        myHikesRepositoryProvider.overrideWithValue(fakeRepo),
        journalPeakCacheProvider.overrideWithValue(peakCache),
        journalPeakFinderProvider.overrideWith(
          (ref) async =>
              OfflinePeakFinder.fromPeaks(const [omu, caraiman, moldoveanu]),
        ),
        journalNowProvider.overrideWithValue(() => DateTime(2026, 11, 20)),
      ],
    );
    addTearDown(container.dispose);

    final stats1 = await container.read(journalStatsProvider.future);
    expect(stats1.partial, isFalse);
    expect(stats1.hikesThisYear, 1);
    expect(stats1.kmByYear.keys.toList(), [2025, 2026]);
    expect(stats1.peaks.map((p) => p.name).toList(), [
      'Vârful Moldoveanu',
      'Vârful Omu',
    ]);
    // Omu was climbed in both 2025 and 2026 -> earliest firstDate (2025-07-05) kept
    expect(stats1.peaks[1].firstDate, DateTime(2025, 7, 5));
    expect(stats1.massifIdsDone, {'bucegi', 'fagaras'});

    // Verify per-hike peak cache populated with key + updated.millisecondsSinceEpoch
    final expectedKey =
        'trail:omu-moldoveanu-2026@${updatedAt.millisecondsSinceEpoch}';
    expect(peakCache.get(expectedKey), isNotNull);
    expect(peakCache.get(expectedKey), hasLength(2));

    // Flip partial = true and bump updated -> invalidating myHikesProvider refreshes stats
    partialFlag = true;
    updatedAt = DateTime.utc(2026, 10, 2, 10);
    container.invalidate(myHikesResultProvider);

    final stats2 = await container.read(journalStatsProvider.future);
    expect(stats2.partial, isTrue);
    final newKey =
        'trail:omu-moldoveanu-2026@${updatedAt.millisecondsSinceEpoch}';
    expect(peakCache.get(newKey), isNotNull);
  });

  test('direct myHikesProvider override feeds journalStatsProvider cleanly', () async {
    final container = ProviderContainer(
      overrides: [
        myHikesResultProvider.overrideWith(
          (ref) async => (hikes: [
            HikeSummary(
              key: 'trail:custom',
              name: 'Custom Override Hike',
              date: DateTime(2026, 11, 1),
              distanceM: 5000,
              elevationGainM: 300,
              track: const [(45.41614, 25.48789, 2384.0)],
              source: HikeSource.trail,
              updated: DateTime.utc(2026, 11, 1),
            ),
          ], partial: false),
        ),
        journalPeakFinderProvider.overrideWith(
          (ref) async => OfflinePeakFinder.fromPeaks(const [omu, caraiman]),
        ),
        journalNowProvider.overrideWithValue(() => DateTime(2026, 11, 20)),
      ],
    );
    addTearDown(container.dispose);

    final stats = await container.read(journalStatsProvider.future);
    expect(stats.hikesThisYear, 1);
    expect(stats.peaks.single.name, 'Vârful Caraiman');
    expect(stats.massifIdsDone, {'bucegi'});
  });

  test('trailPeakHeadlineProvider returns highest peak from encoded polyline with 64-entry LRU cache', () async {
    final headlineCache = TrailPeakHeadlineCache(maxEntries: 64);
    final container = ProviderContainer(
      overrides: [
        trailPeakHeadlineCacheProvider.overrideWithValue(headlineCache),
        journalPeakFinderProvider.overrideWith(
          (ref) async => OfflinePeakFinder.fromPeaks(const [omu, caraiman]),
        ),
      ],
    );
    addTearDown(container.dispose);

    // Empty polyline -> null
    expect(await container.read(trailPeakHeadlineProvider('').future), isNull);

    // Polyline touching Caraiman (2384 m) then Omu (2505 m) -> returns Omu
    final polyBoth = PolylineUtil.encode(const [
      Geographic(lat: 45.41614, lon: 25.48789),
      Geographic(lat: 45.44572, lon: 25.45628),
    ]);
    final peak = await container.read(trailPeakHeadlineProvider(polyBoth).future);
    expect(peak, isNotNull);
    expect(peak!.name, 'Vârful Omu');
    expect(peak.ele, 2505);
    expect(headlineCache.contains(polyBoth), isTrue);

    // Polyline in Cluj -> null, cached as null
    final polyNone = PolylineUtil.encode(const [
      Geographic(lat: 46.7712, lon: 23.6236),
    ]);
    expect(
      await container.read(trailPeakHeadlineProvider(polyNone).future),
      isNull,
    );
    expect(headlineCache.contains(polyNone), isTrue);

    // Verify 64-entry LRU eviction
    final lru = TrailPeakHeadlineCache(maxEntries: 64);
    for (var i = 0; i < 64; i++) {
      lru.put('poly-$i', null);
    }
    expect(lru.length, 64);
    // Touch poly-0 so it becomes MRU, making poly-1 the oldest LRU entry
    lru.get('poly-0');
    lru.put('poly-64', peak);
    expect(lru.length, 64);
    expect(lru.contains('poly-0'), isTrue);
    expect(lru.contains('poly-1'), isFalse);
    expect(lru.contains('poly-64'), isTrue);
  });

  test(
    'real myHikesRepositoryProvider guest chain reads ObjectBox with 0 network calls',
    skip: _probeObjectBoxSkipReason(),
    () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'obx_journal_prov_test_',
      );
      final store = Store(getObjectBoxModel(), directory: tempDir.path);
      addTearDown(() {
        store.close();
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      store.box<TrailEntity>().put(
        TrailEntity(
          id: 'local-9000-1',
          localId: 'local-9000-1',
          owner: null,
          name: 'Device Guest Omu',
          date: DateTime.utc(2026, 11, 12),
          distance: 11500,
          elevationGain: 950,
          movingDuration: 3600,
          gpxData:
              '<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg>'
              '<trkpt lat="45.44572" lon="25.45628"><ele>2505</ele></trkpt>'
              '</trkseg></trk></gpx>',
          syncState: TrailSyncState.pending,
          created: DateTime.utc(2026, 11, 12),
          updated: DateTime.utc(2026, 11, 12),
        ),
      );

      final adapter = _CountingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(store),
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(_GuestAuth.new),
          onlineStatusProvider.overrideWith(() => _FixedOnline(true)),
          journalPeakFinderProvider.overrideWith(
            (ref) async => OfflinePeakFinder.fromPeaks(const [omu]),
          ),
          journalNowProvider.overrideWithValue(() => DateTime(2026, 11, 20)),
        ],
      );
      addTearDown(container.dispose);

      final stats = await container.read(journalStatsProvider.future);
      expect(adapter.requestCount, 0);
      expect(stats.partial, isFalse);
      expect(stats.hikesThisYear, 1);
      expect(stats.kmThisYear, closeTo(11.5, 1e-6));
      expect(stats.peaks.single.name, 'Vârful Omu');
      expect(stats.massifIdsDone, {'bucegi'});

      // A hike recorded afterwards appears without a manual refresh.
      expect(await container.read(myHikesProvider.future), hasLength(1));
      final sub = container.listen(myHikesProvider, (_, _) {});
      addTearDown(sub.close);
      store.box<TrailEntity>().put(
        TrailEntity(
          id: 'local-9000-2',
          localId: 'local-9000-2',
          owner: null,
          name: 'Second Guest Hike',
          date: DateTime.utc(2026, 11, 15),
          distance: 5000,
          movingDuration: 1800,
          syncState: TrailSyncState.pending,
          created: DateTime.utc(2026, 11, 15),
          updated: DateTime.utc(2026, 11, 15),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      final refreshed = await container.read(myHikesProvider.future);
      expect(refreshed, hasLength(2));
    },
  );
}
