import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/journal/my_hikes_repository.dart';
import 'package:hiiko/util/journal/hike_stats.dart';
import 'package:hiiko/util/journal/massifs.dart';
import 'package:hiiko/util/journal/summit_detector.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

/// Bounded in-memory LRU cache of detected peaks per hike, keyed by
/// `${hike.key}@${hike.updated.millisecondsSinceEpoch}` (DD-4.7).
class JournalPeakCache {
  JournalPeakCache({this.maxEntries = 1024});

  final int maxEntries;
  final LinkedHashMap<String, List<ClimbedPeak>> _entries =
      LinkedHashMap<String, List<ClimbedPeak>>();

  static String keyFor(HikeSummary hike) =>
      '${hike.key}@${hike.updated.millisecondsSinceEpoch}';

  List<ClimbedPeak>? get(String key) {
    final existing = _entries.remove(key);
    if (existing == null) return null;
    _entries[key] = existing;
    return existing;
  }

  void put(String key, List<ClimbedPeak> peaks) {
    if (maxEntries <= 0) return;
    _entries.remove(key);
    if (_entries.length >= maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    _entries[key] = List<ClimbedPeak>.unmodifiable(peaks);
  }

  int get length => _entries.length;
}

/// 64-entry in-memory LRU cache for [trailPeakHeadlineProvider] (`ClimbedPeak?`
/// including cached `null` misses).
class TrailPeakHeadlineCache {
  TrailPeakHeadlineCache({this.maxEntries = 64});

  final int maxEntries;
  final LinkedHashMap<String, ClimbedPeak?> _entries =
      LinkedHashMap<String, ClimbedPeak?>();

  bool contains(String polyline) => _entries.containsKey(polyline);

  ({bool hit, ClimbedPeak? value}) lookup(String polyline) {
    if (!_entries.containsKey(polyline)) {
      return (hit: false, value: null);
    }
    final val = _entries.remove(polyline);
    _entries[polyline] = val;
    return (hit: true, value: val);
  }

  ClimbedPeak? get(String polyline) => lookup(polyline).value;

  void put(String polyline, ClimbedPeak? peak) {
    if (maxEntries <= 0) return;
    _entries.remove(polyline);
    if (_entries.length >= maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    _entries[polyline] = peak;
  }

  int get length => _entries.length;
}

/// Injectable clock seam for [journalStatsProvider] (`DateTime.now` in prod).
final journalNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Injectable [MyHikesRepository] seam for tests.
final myHikesRepositoryProvider = Provider<MyHikesRepository>((ref) {
  final dio = ref.watch(apiProvider);
  final store = ref.watch(objectBoxProvider);
  return MyHikesRepository(dio: dio, store: store);
});

/// Injectable offline peak finder loader (`romania_peaks_v1.json`).
final journalPeakFinderProvider = FutureProvider<OfflinePeakFinder>((
  ref,
) async {
  final finder = OfflinePeakFinder();
  await finder.ensureLoaded();
  return finder;
});

/// Injectable 32-massif dataset loader (`ro_massifs_v1.json`).
final journalMassifsProvider = FutureProvider<List<Massif>>(
  (ref) => loadMassifs(),
);

/// Container-scoped per-hike peak cache.
final journalPeakCacheProvider = Provider<JournalPeakCache>(
  (ref) => JournalPeakCache(),
);

/// Container-scoped 64-entry LRU cache for encoded polyline summit headlines.
final trailPeakHeadlineCacheProvider = Provider<TrailPeakHeadlineCache>(
  (ref) => TrailPeakHeadlineCache(maxEntries: 64),
);

/// Local + server hikes (and the `partial` offline-fallback flag) for the
/// current user. Watches [authProvider] and [onlineStatusProvider] and
/// re-loads (debounced) whenever the on-device trail box changes, so a hike
/// recorded as a guest shows up in Eu without a manual refresh.
final myHikesResultProvider = FutureProvider<MyHikesLoadResult>((ref) async {
  final user = await ref.watch(authProvider.future);
  final isOnline = ref.watch(onlineStatusProvider);
  final repo = ref.watch(myHikesRepositoryProvider);
  _watchLocalTrailChanges(ref);

  if (user == null) {
    return repo.loadGuest();
  }
  return repo.loadForUser(
    accountId: user.id,
    actorId: user.actorId,
    isOnline: isOnline,
  );
});

void _watchLocalTrailChanges(Ref ref) {
  try {
    final store = ref.read(objectBoxProvider);
    Timer? debounce;
    final sub = store.box<TrailEntity>().query().watch().listen((_) {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 600), ref.invalidateSelf);
    });
    ref.onDispose(() {
      debounce?.cancel();
      sub.cancel();
    });
  } catch (_) {
    // No ObjectBox store available (unit tests): rely on explicit invalidation.
  }
}

/// Merged [HikeSummary] list derived from [myHikesResultProvider].
final myHikesProvider = FutureProvider<List<HikeSummary>>((ref) async {
  final res = await ref.watch(myHikesResultProvider.future);
  return res.hikes;
});

typedef _StatsIsolateInput = ({
  List<HikeSummary> hikes,
  List<(String cacheKey, HikeSummary hike)> uncachedHikes,
  List<List<ClimbedPeak>> cachedPeakLists,
  OfflinePeakFinder finder,
  List<Massif> massifs,
  DateTime now,
  bool partial,
});

typedef _StatsIsolateOutput = ({
  JournalStats stats,
  Map<String, List<ClimbedPeak>> newlyComputedPeaks,
});

_StatsIsolateOutput _computeJournalStatsIsolate(_StatsIsolateInput input) {
  final newlyComputed = <String, List<ClimbedPeak>>{};
  for (final (cacheKey, hike) in input.uncachedHikes) {
    newlyComputed[cacheKey] = detectPeaks(
      hike.track,
      input.finder,
      hikeDate: hike.date,
    );
  }

  final allPeaks = <ClimbedPeak>[
    for (final list in input.cachedPeakLists) ...list,
    for (final list in newlyComputed.values) ...list,
  ];
  final mergedPeaks = mergeClimbedPeaks(allPeaks);

  final massifIdsDone = <String>{};
  for (final hike in input.hikes) {
    final massif = massifForTrack(hike.track, massifs: input.massifs);
    if (massif != null) {
      massifIdsDone.add(massif.id);
    }
  }

  final stats = buildJournalStats(
    input.hikes,
    mergedPeaks,
    massifIdsDone,
    input.now,
    totalMassifs: input.massifs.isNotEmpty ? input.massifs.length : 32,
    partial: input.partial,
  );
  return (stats: stats, newlyComputedPeaks: newlyComputed);
}

/// Computed journal stats running summit detection, massif assignment, and
/// [buildJournalStats] in a background [compute] isolate.
final journalStatsProvider = FutureProvider<JournalStats>((ref) async {
  final hikesRes = await ref.watch(myHikesResultProvider.future);
  final finder = await ref.watch(journalPeakFinderProvider.future);
  final massifs = await ref.watch(journalMassifsProvider.future);
  final now = ref.watch(journalNowProvider)();
  final peakCache = ref.watch(journalPeakCacheProvider);

  final cachedPeakLists = <List<ClimbedPeak>>[];
  final uncachedHikes = <(String, HikeSummary)>[];

  for (final hike in hikesRes.hikes) {
    final cacheKey = JournalPeakCache.keyFor(hike);
    final hit = peakCache.get(cacheKey);
    if (hit != null) {
      cachedPeakLists.add(hit);
    } else {
      uncachedHikes.add((cacheKey, hike));
    }
  }

  final output = await compute<_StatsIsolateInput, _StatsIsolateOutput>(
    _computeJournalStatsIsolate,
    (
      hikes: hikesRes.hikes,
      uncachedHikes: uncachedHikes,
      cachedPeakLists: cachedPeakLists,
      finder: finder,
      massifs: massifs,
      now: now,
      partial: hikesRes.partial,
    ),
  );

  for (final entry in output.newlyComputedPeaks.entries) {
    peakCache.put(entry.key, entry.value);
  }

  return output.stats;
});

typedef _HeadlineIsolateInput = ({String polyline, OfflinePeakFinder finder});

ClimbedPeak? _computeHeadlinePeakIsolate(_HeadlineIsolateInput input) {
  final track = decodePolylineTrack(input.polyline);
  if (track.isEmpty) return null;
  final peaks = detectPeaks(track, input.finder);
  return peaks.isEmpty ? null : peaks.first;
}

/// Highest peak within 75 m of an encoded trail polyline, backed by a 64-entry
/// LRU cache.
final trailPeakHeadlineProvider = FutureProvider.family<ClimbedPeak?, String>((
  ref,
  polyline,
) async {
  final trimmed = polyline.trim();
  if (trimmed.isEmpty) return null;

  final cache = ref.watch(trailPeakHeadlineCacheProvider);
  final cached = cache.lookup(trimmed);
  if (cached.hit) {
    return cached.value;
  }

  final finder = await ref.watch(journalPeakFinderProvider.future);
  final highest = await compute<_HeadlineIsolateInput, ClimbedPeak?>(
    _computeHeadlinePeakIsolate,
    (polyline: trimmed, finder: finder),
  );
  cache.put(trimmed, highest);
  return highest;
});
