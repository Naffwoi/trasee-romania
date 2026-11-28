import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';
import 'package:hiiko/util/io/atomic_write.dart';

/// Mountain point-of-interest categories shown in the route planner (`CJ-5`).
enum PlannerPoiCategory {
  hutRefuge,
  water,
  trainBus,
  parking,
  salvamont,
  peakPass,
}

/// A single mountain POI surfaced by [PlannerPoiService] from bundled offline
/// catalogs or Overpass viewport cache.
class PlannerPoiItem {
  const PlannerPoiItem({
    required this.id,
    required this.name,
    required this.category,
    required this.lat,
    required this.lon,
    this.elevationM,
    this.openNow,
    this.phone,
    this.isOfflineBundled = false,
  });

  final String id;
  final String name;
  final PlannerPoiCategory category;
  final double lat;
  final double lon;
  final double? elevationM;
  final bool? openNow;
  final String? phone;
  final bool isOfflineBundled;

  PlannerPoiItem copyWith({
    String? id,
    String? name,
    PlannerPoiCategory? category,
    double? lat,
    double? lon,
    double? elevationM,
    bool? openNow,
    String? phone,
    bool? isOfflineBundled,
  }) {
    return PlannerPoiItem(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      elevationM: elevationM ?? this.elevationM,
      openNow: openNow ?? this.openNow,
      phone: phone ?? this.phone,
      isOfflineBundled: isOfflineBundled ?? this.isOfflineBundled,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlannerPoiItem &&
          other.id == id &&
          other.name == name &&
          other.category == category &&
          other.lat == lat &&
          other.lon == lon &&
          other.elevationM == elevationM &&
          other.openNow == openNow &&
          other.phone == phone &&
          other.isOfflineBundled == isOfflineBundled;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    category,
    lat,
    lon,
    elevationM,
    openNow,
    phone,
    isOfflineBundled,
  );
}

typedef PlannerAssetLoader = Future<String> Function(String assetPath);

/// Computes the optimal insertion index (`0..anchors.length`) in [anchors]
/// that minimizes the Haversine detour for visiting `([lat], [lon])` (`CJ-5`).
///
/// - For 0 or 1 anchors, appends at `anchors.length`.
/// - For >= 2 anchors, evaluates inserting between each consecutive pair
///   `(i, i + 1)` with cost `dist(a[i], poi) + dist(poi, a[i + 1]) - dist(a[i], a[i + 1])`
///   and compares against extending past `anchors.last` (`dist(a.last, poi)`).
int insertAnchorOptimalDetourIndex(
  List<RouteAnchor> anchors,
  double lat,
  double lon,
) {
  if (anchors.length <= 1) return anchors.length;

  var bestIndex = anchors.length;
  var bestCost = _haversineMeters(
    anchors.last.lat,
    anchors.last.lon,
    lat,
    lon,
  );

  for (var i = 0; i < anchors.length - 1; i++) {
    final a = anchors[i];
    final b = anchors[i + 1];
    final direct = _haversineMeters(a.lat, a.lon, b.lat, b.lon);
    final viaPoi =
        _haversineMeters(a.lat, a.lon, lat, lon) +
        _haversineMeters(lat, lon, b.lat, b.lon);
    final detourCost = viaPoi - direct;
    if (detourCost < bestCost) {
      bestCost = detourCost;
      bestIndex = i + 1;
    }
  }

  return bestIndex;
}

/// Deduplicates POIs of the same category within [maxDistanceM] (40 m default),
/// merging metadata so `phone`, `openNow`, and `elevationM` are preserved from
/// whichever record provides them.
///
/// Uses a spatial hash grid keyed by `(category, latCell, lonCell)` so average
/// complexity is O(N) instead of O(N²).
List<PlannerPoiItem> deduplicatePlannerPois(
  Iterable<PlannerPoiItem> items, {
  double maxDistanceM = 40.0,
}) {
  final kept = <PlannerPoiItem>[];

  if (maxDistanceM <= 0.0) {
    final exactBuckets = <(int, double, double), int>{};
    for (final candidate in items) {
      final key = (candidate.category.index, candidate.lat, candidate.lon);
      final existingIdx = exactBuckets[key];
      if (existingIdx != null) {
        kept[existingIdx] = _mergePoiPair(kept[existingIdx], candidate);
      } else {
        exactBuckets[key] = kept.length;
        kept.add(candidate);
      }
    }
    return kept;
  }

  // 1 deg lat ≈ 111,320 m; dividing by 111,000 m ensures each lat cell is
  // slightly wider than maxDistanceM, so a +/-1 lat cell search is guaranteed
  // to cover all candidates within maxDistanceM.
  final cellLatDeg = maxDistanceM / 111000.0;
  // Base lon cell width (~55,000 m/deg covers up to ~60° latitude with span 1;
  // higher latitudes widen lonSpan dynamically below).
  final cellLonDeg = maxDistanceM / 55000.0;
  final grid = <(int, int, int), List<int>>{};

  (int, int, int) bucketKey(PlannerPoiItem item) => (
    item.category.index,
    (item.lat / cellLatDeg).floor(),
    (item.lon / cellLonDeg).floor(),
  );

  for (final candidate in items) {
    final catIdx = candidate.category.index;
    final latCell = (candidate.lat / cellLatDeg).floor();
    final lonCell = (candidate.lon / cellLonDeg).floor();
    final cosLat = math.max(
      0.05,
      math.cos(candidate.lat * math.pi / 180.0).abs(),
    );
    final metersPerLonDeg = 111320.0 * cosLat;
    final lonSpan = math.max(
      1,
      (maxDistanceM / (cellLonDeg * metersPerLonDeg)).ceil(),
    );

    int? bestIdx;
    for (var dLat = -1; dLat <= 1; dLat++) {
      for (var dLon = -lonSpan; dLon <= lonSpan; dLon++) {
        final bucket = grid[(catIdx, latCell + dLat, lonCell + dLon)];
        if (bucket == null) continue;
        for (final idx in bucket) {
          if (bestIdx != null && idx >= bestIdx) continue;
          final existing = kept[idx];
          if (_haversineMeters(
                existing.lat,
                existing.lon,
                candidate.lat,
                candidate.lon,
              ) <=
              maxDistanceM) {
            bestIdx = idx;
          }
        }
      }
    }

    if (bestIdx != null) {
      final prevKey = bucketKey(kept[bestIdx]);
      final merged = _mergePoiPair(kept[bestIdx], candidate);
      kept[bestIdx] = merged;
      final nextKey = bucketKey(merged);
      if (nextKey != prevKey) {
        grid[prevKey]?.remove(bestIdx);
        (grid[nextKey] ??= <int>[]).add(bestIdx);
      }
    } else {
      final newIdx = kept.length;
      kept.add(candidate);
      (grid[(catIdx, latCell, lonCell)] ??= <int>[]).add(newIdx);
    }
  }

  return kept;
}

PlannerPoiItem _mergePoiPair(PlannerPoiItem a, PlannerPoiItem b) {
  final scoreA = _poiMetadataScore(a);
  final scoreB = _poiMetadataScore(b);
  final primary = scoreB > scoreA ? b : a;
  final secondary = identical(primary, a) ? b : a;

  return PlannerPoiItem(
    id: primary.id,
    name: _pickBetterName(primary.name, secondary.name),
    category: primary.category,
    lat: primary.lat,
    lon: primary.lon,
    elevationM: primary.elevationM ?? secondary.elevationM,
    openNow: primary.openNow ?? secondary.openNow,
    phone: _nonEmpty(primary.phone) ?? _nonEmpty(secondary.phone),
    isOfflineBundled: a.isOfflineBundled || b.isOfflineBundled,
  );
}

int _poiMetadataScore(PlannerPoiItem item) {
  var score = 0;
  if (_nonEmpty(item.phone) != null) score += 4;
  if (item.openNow != null) score += 2;
  if (item.elevationM != null) score += 1;
  return score;
}

const Set<String> _kGenericFallbackNames = {
  'mountain hut',
  'mountain chalet',
  'mountain shelter',
  'spring',
  'drinking water',
  'bus stop',
  'train station',
  'parking',
};

String _pickBetterName(String primary, String secondary) {
  final pTrim = primary.trim();
  final sTrim = secondary.trim();
  if (pTrim.isEmpty) return sTrim;
  if (sTrim.isEmpty) return pTrim;
  final pGeneric = _kGenericFallbackNames.contains(pTrim.toLowerCase());
  final sGeneric = _kGenericFallbackNames.contains(sTrim.toLowerCase());
  if (pGeneric && !sGeneric) return sTrim;
  return pTrim;
}

String? _nonEmpty(String? raw) {
  final trimmed = raw?.trim();
  return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
}

double _haversineMeters(double lat1, double lon1, double lat2, double lon2) {
  if (lat1 == lat2 && lon1 == lon2) return 0.0;
  final d = SphericalGreatCircle(
    Geographic(lat: lat1, lon: lon1),
  ).distanceTo(Geographic(lat: lat2, lon: lon2));
  return d.isFinite ? d : double.infinity;
}

class _CachedPlannerPoiEntry {
  const _CachedPlannerPoiEntry({
    required this.item,
    this.openingHours,
  });

  final PlannerPoiItem item;
  final String? openingHours;

  Map<String, dynamic> toJson() => {
    'id': item.id,
    'name': item.name,
    'category': item.category.name,
    'lat': item.lat,
    'lon': item.lon,
    if (item.elevationM != null) 'elevationM': item.elevationM,
    if (item.openNow != null) 'openNow': item.openNow,
    if (item.phone != null) 'phone': item.phone,
    if (openingHours != null) 'openingHours': openingHours,
  };

  factory _CachedPlannerPoiEntry.fromJson(
    Map<String, dynamic> json,
    DateTime now,
  ) {
    final categoryName = json['category'] as String? ?? '';
    final category = PlannerPoiCategory.values.firstWhere(
      (c) => c.name == categoryName,
      orElse: () => PlannerPoiCategory.hutRefuge,
    );
    final openingHours = json['openingHours'] as String?;
    final openNow = openingHours != null
        ? parseOpeningHoursOpenNow(openingHours, now)
        : json['openNow'] as bool?;

    return _CachedPlannerPoiEntry(
      openingHours: openingHours,
      item: PlannerPoiItem(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        category: category,
        lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
        lon: (json['lon'] as num?)?.toDouble() ?? 0.0,
        elevationM: (json['elevationM'] as num?)?.toDouble(),
        openNow: openNow,
        phone: json['phone'] as String?,
        isOfflineBundled: false,
      ),
    );
  }
}

/// Offline-first service fusing bundled Salvamont/peaks datasets with a
/// 30-day grid-cached Overpass query layer for the route planner (`DJ-7`, `CJ-5`).
class PlannerPoiService {
  PlannerPoiService({
    this.api,
    TrailNearbyPlacesService? nearbyService,
    NearbyCacheDirProvider? cacheDirProvider,
    PlannerAssetLoader? assetLoader,
    NearbyClock? clock,
    this.cacheTtl = const Duration(days: 30),
  }) : _cacheDirProvider = cacheDirProvider,
       _assetLoader = assetLoader ?? rootBundle.loadString,
       _clock = clock,
       _nearbyService =
           nearbyService ??
           TrailNearbyPlacesService(
             cacheDirProvider: cacheDirProvider,
             clock: clock,
             cacheTtl: cacheTtl,
           );

  static const double kMinOverpassZoom = 11.5;
  static const double kGridStepDeg = 0.15;
  static const int _kMaxGridCellsPerQuery = 36;
  static const int _kMaxMemoryCachedCells = 128;
  static const String _kSalvamontAsset = 'assets/data/salvamont_ro.json';
  static const String _kPeaksAsset = 'assets/data/romania_peaks_v1.json';

  final Dio? api;
  final TrailNearbyPlacesService _nearbyService;
  final NearbyCacheDirProvider? _cacheDirProvider;
  final PlannerAssetLoader _assetLoader;
  final NearbyClock? _clock;
  final Duration cacheTtl;

  final Map<(int, int), List<PlannerPoiItem>> _bundledBuckets = {};
  final Map<
    (int, int),
    ({DateTime cachedAtUtc, List<_CachedPlannerPoiEntry> entries})
  >
  _memoryCellCache = {};
  Future<void>? _loadFuture;
  bool _bundledLoaded = false;

  /// Clears the bounded in-memory Overpass grid cell cache.
  void clearMemoryCache() {
    _memoryCellCache.clear();
  }

  @visibleForTesting
  int get memoryCacheLength => _memoryCellCache.length;

  void _putMemoryCellCache(
    (int, int) cell,
    DateTime cachedAtUtc,
    List<_CachedPlannerPoiEntry> entries,
  ) {
    _memoryCellCache.remove(cell);
    _memoryCellCache[cell] = (cachedAtUtc: cachedAtUtc, entries: entries);
    while (_memoryCellCache.length > _kMaxMemoryCachedCells) {
      _memoryCellCache.remove(_memoryCellCache.keys.first);
    }
  }

  bool _isCellFresh(DateTime cachedAtUtc, DateTime now) {
    final nowUtc = now.toUtc();
    return !nowUtc.isBefore(cachedAtUtc) &&
        nowUtc.difference(cachedAtUtc) <= cacheTtl;
  }

  List<PlannerPoiItem> _materializeEntries(
    List<_CachedPlannerPoiEntry> entries,
    DateTime now,
  ) {
    return [
      for (final entry in entries)
        if (entry.item.name.isNotEmpty)
          entry.openingHours != null
              ? entry.item.copyWith(
                  openNow: parseOpeningHoursOpenNow(entry.openingHours!, now),
                )
              : entry.item,
    ];
  }

  DateTime _now() => (_clock ?? DateTime.now)();

  Future<void> _ensureBundledLoaded() async {
    if (_bundledLoaded) return;
    _loadFuture ??= _loadBundledAssets();
    await _loadFuture;
  }

  Future<void> _loadBundledAssets() async {
    await Future.wait([
      _loadSalvamontAsset(),
      _loadPeaksAsset(),
    ]);
    _bundledLoaded = true;
  }

  Future<void> _loadSalvamontAsset() async {
    try {
      final raw = await _assetLoader(_kSalvamontAsset);
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final dataset = SalvamontDataset.fromJson(
        Map<String, dynamic>.from(decoded),
      );

      for (final pt in dataset.points) {
        if (!pt.lat.isFinite || !pt.lon.isFinite) continue;
        final service = dataset.services[pt.serviceId];
        final backupService = pt.backupCountyServiceId != null
            ? dataset.services[pt.backupCountyServiceId!]
            : null;
        final category = pt.isRefuge
            ? PlannerPoiCategory.hutRefuge
            : PlannerPoiCategory.salvamont;
        final phone = pt.isRefuge
            ? _nonEmpty(pt.directBasePhone)
            : (_nonEmpty(pt.directBasePhone) ??
                  _nonEmpty(service?.primaryPhone) ??
                  _nonEmpty(backupService?.primaryPhone));
        final openNow = switch (pt.permanence) {
          SalvamontPermanence.always24x7 => true,
          SalvamontPermanence.shelterUnmanned => true,
          SalvamontPermanence.seasonal => null,
        };

        _indexBundledItem(
          PlannerPoiItem(
            id: 'salvamont:${pt.id}',
            name: pt.name,
            category: category,
            lat: pt.lat,
            lon: pt.lon,
            elevationM: pt.ele > 0 ? pt.ele.toDouble() : null,
            openNow: openNow,
            phone: phone,
            isOfflineBundled: true,
          ),
        );
      }
    } catch (_) {
      // Degrade gracefully when bundled Salvamont JSON cannot be read.
    }
  }

  Future<void> _loadPeaksAsset() async {
    try {
      final raw = await _assetLoader(_kPeaksAsset);
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;

      final ids = decoded['ids'] as List? ?? const [];
      final names = decoded['names'] as List? ?? const [];
      final lats = decoded['lats'] as List? ?? const [];
      final lons = decoded['lons'] as List? ?? const [];
      final eles = decoded['eles'] as List? ?? const [];
      final declaredCount = (decoded['count'] as num?)?.toInt() ?? ids.length;
      final count = [
        declaredCount,
        ids.length,
        names.length,
        lats.length,
        lons.length,
        eles.length,
      ].reduce(math.min);

      for (var i = 0; i < count; i++) {
        final lat = (lats[i] as num?)?.toDouble();
        final lon = (lons[i] as num?)?.toDouble();
        final name = names[i]?.toString().trim();
        if (lat == null ||
            lon == null ||
            !lat.isFinite ||
            !lon.isFinite ||
            name == null ||
            name.isEmpty) {
          continue;
        }
        final ele = (eles[i] as num?)?.toDouble();

        _indexBundledItem(
          PlannerPoiItem(
            id: 'peak:${ids[i]}',
            name: name,
            category: PlannerPoiCategory.peakPass,
            lat: lat,
            lon: lon,
            elevationM: (ele != null && ele > 0) ? ele : null,
            isOfflineBundled: true,
          ),
        );
      }
    } catch (_) {
      // Degrade gracefully when bundled peaks JSON cannot be read.
    }
  }

  void _indexBundledItem(PlannerPoiItem item) {
    final key = _cellFor(item.lat, item.lon);
    (_bundledBuckets[key] ??= <PlannerPoiItem>[]).add(item);
  }

  (int, int) _cellFor(double lat, double lon) => (
    (lat / kGridStepDeg).floor(),
    (lon / kGridStepDeg).floor(),
  );

  bool _inBbox(
    double lat,
    double lon,
    double minLat,
    double minLon,
    double maxLat,
    double maxLon,
  ) =>
      lat >= minLat && lat <= maxLat && lon >= minLon && lon <= maxLon;

  static bool _isOverpassCategory(PlannerPoiCategory category) =>
      category == PlannerPoiCategory.hutRefuge ||
      category == PlannerPoiCategory.water ||
      category == PlannerPoiCategory.trainBus ||
      category == PlannerPoiCategory.parking;

  static PlannerPoiCategory _mapOverpassKind(TrailPlannerPlaceKind kind) =>
      switch (kind) {
        TrailPlannerPlaceKind.hutRefuge => PlannerPoiCategory.hutRefuge,
        TrailPlannerPlaceKind.water => PlannerPoiCategory.water,
        TrailPlannerPlaceKind.trainBus => PlannerPoiCategory.trainBus,
        TrailPlannerPlaceKind.parking => PlannerPoiCategory.parking,
      };

  /// Queries mountain POIs inside `[minLat, minLon, maxLat, maxLon]`.
  ///
  /// Always includes matching bundled Salvamont & peak/pass points offline.
  /// At `[zoom] >= 11.5`, consults the local ~0.15° grid cache (30-day TTL) and
  /// queries Overpass on cache misses when [api] (or constructor `api`) is online.
  Future<List<PlannerPoiItem>> queryViewport({
    required double minLat,
    required double minLon,
    required double maxLat,
    required double maxLon,
    double zoom = 13.0,
    Set<PlannerPoiCategory>? categories,
    Dio? api,
  }) async {
    if (!minLat.isFinite ||
        !minLon.isFinite ||
        !maxLat.isFinite ||
        !maxLon.isFinite ||
        minLat > maxLat ||
        minLon > maxLon) {
      return const [];
    }
    if (categories != null && categories.isEmpty) {
      return const [];
    }

    await _ensureBundledLoaded();

    final combined = <PlannerPoiItem>[];
    final minLatCell = (minLat / kGridStepDeg).floor();
    final maxLatCell = (maxLat / kGridStepDeg).floor();
    final minLonCell = (minLon / kGridStepDeg).floor();
    final maxLonCell = (maxLon / kGridStepDeg).floor();

    for (var li = minLatCell; li <= maxLatCell; li++) {
      for (var lj = minLonCell; lj <= maxLonCell; lj++) {
        final bucket = _bundledBuckets[(li, lj)];
        if (bucket == null) continue;
        for (final item in bucket) {
          if (_inBbox(item.lat, item.lon, minLat, minLon, maxLat, maxLon) &&
              (categories == null || categories.contains(item.category))) {
            combined.add(item);
          }
        }
      }
    }

    final needsOverpass =
        zoom >= kMinOverpassZoom &&
        (categories == null || categories.any(_isOverpassCategory));

    if (needsOverpass) {
      final overpassItems = await _queryOverpassWithGridCache(
        dio: api ?? this.api,
        minLat: minLat,
        minLon: minLon,
        maxLat: maxLat,
        maxLon: maxLon,
        minLatCell: minLatCell,
        maxLatCell: maxLatCell,
        minLonCell: minLonCell,
        maxLonCell: maxLonCell,
      );
      for (final item in overpassItems) {
        if (_inBbox(item.lat, item.lon, minLat, minLon, maxLat, maxLon) &&
            (categories == null || categories.contains(item.category))) {
          combined.add(item);
        }
      }
    }

    final deduped = deduplicatePlannerPois(combined);
    deduped.sort((a, b) {
      final byCat = a.category.index.compareTo(b.category.index);
      if (byCat != 0) return byCat;
      final byName = a.name.compareTo(b.name);
      if (byName != 0) return byName;
      return a.id.compareTo(b.id);
    });
    return List<PlannerPoiItem>.unmodifiable(deduped);
  }

  Future<List<PlannerPoiItem>> _queryOverpassWithGridCache({
    required Dio? dio,
    required double minLat,
    required double minLon,
    required double maxLat,
    required double maxLon,
    required int minLatCell,
    required int maxLatCell,
    required int minLonCell,
    required int maxLonCell,
  }) async {
    final now = _now();
    final cellCount =
        (maxLatCell - minLatCell + 1) * (maxLonCell - minLonCell + 1);

    // Guard against huge synthetic bounding boxes creating excessive files.
    if (cellCount > _kMaxGridCellsPerQuery) {
      if (dio == null) return const [];
      final places = await _nearbyService.tryFetchPlannerBbox(
        api: dio,
        minLat: minLat,
        minLon: minLon,
        maxLat: maxLat,
        maxLon: maxLon,
      );
      if (places == null) return const [];
      return places
          .map((p) => _toCachedEntry(p).item)
          .toList(growable: false);
    }

    final results = <PlannerPoiItem>[];
    final missingCells = <(int, int)>[];
    final staleByCell = <(int, int), List<PlannerPoiItem>>{};
    final cellsToReadFromDisk = <(int, int)>[];

    for (var li = minLatCell; li <= maxLatCell; li++) {
      for (var lj = minLonCell; lj <= maxLonCell; lj++) {
        final cell = (li, lj);
        final mem = _memoryCellCache[cell];
        if (mem != null) {
          // Refresh LRU order.
          _memoryCellCache.remove(cell);
          _memoryCellCache[cell] = mem;
          final items = _materializeEntries(mem.entries, now);
          if (_isCellFresh(mem.cachedAtUtc, now)) {
            results.addAll(items);
          } else {
            missingCells.add(cell);
            staleByCell[cell] = items;
          }
        } else {
          cellsToReadFromDisk.add(cell);
        }
      }
    }

    if (cellsToReadFromDisk.isNotEmpty) {
      final baseDir = await _resolveCacheBaseDir();
      final diskResults = await Future.wait([
        for (final cell in cellsToReadFromDisk)
          _readCellCache(cell, now, baseDir: baseDir),
      ]);
      for (var i = 0; i < cellsToReadFromDisk.length; i++) {
        final cell = cellsToReadFromDisk[i];
        final cached = diskResults[i];
        if (cached != null) {
          if (cached.cachedAtUtc != null) {
            _putMemoryCellCache(cell, cached.cachedAtUtc!, cached.entries);
          }
          if (cached.isFresh) {
            results.addAll(cached.items);
          } else {
            missingCells.add(cell);
            staleByCell[cell] = cached.items;
          }
        } else {
          missingCells.add(cell);
        }
      }
    }

    if (missingCells.isEmpty) return results;

    if (dio == null) {
      for (final stale in staleByCell.values) {
        results.addAll(stale);
      }
      return results;
    }

    var missMinLatIdx = missingCells.first.$1;
    var missMaxLatIdx = missingCells.first.$1;
    var missMinLonIdx = missingCells.first.$2;
    var missMaxLonIdx = missingCells.first.$2;
    for (final cell in missingCells) {
      if (cell.$1 < missMinLatIdx) missMinLatIdx = cell.$1;
      if (cell.$1 > missMaxLatIdx) missMaxLatIdx = cell.$1;
      if (cell.$2 < missMinLonIdx) missMinLonIdx = cell.$2;
      if (cell.$2 > missMaxLonIdx) missMaxLonIdx = cell.$2;
    }

    final fetched = await _nearbyService.tryFetchPlannerBbox(
      api: dio,
      minLat: missMinLatIdx * kGridStepDeg,
      minLon: missMinLonIdx * kGridStepDeg,
      maxLat: (missMaxLatIdx + 1) * kGridStepDeg,
      maxLon: (missMaxLonIdx + 1) * kGridStepDeg,
    );

    if (fetched == null) {
      for (final stale in staleByCell.values) {
        results.addAll(stale);
      }
      return results;
    }

    final entriesByCell = <(int, int), List<_CachedPlannerPoiEntry>>{
      for (final cell in missingCells) cell: <_CachedPlannerPoiEntry>[],
    };
    for (final place in fetched) {
      final entry = _toCachedEntry(place);
      results.add(entry.item);
      final cell = _cellFor(place.lat, place.lon);
      entriesByCell[cell]?.add(entry);
    }

    final nowUtc = now.toUtc();
    final baseDir = await _resolveCacheBaseDir();
    await Future.wait([
      for (final mapEntry in entriesByCell.entries)
        () async {
          _putMemoryCellCache(mapEntry.key, nowUtc, mapEntry.value);
          await _writeCellCacheAtomic(
            mapEntry.key,
            mapEntry.value,
            now,
            baseDir: baseDir,
          );
        }(),
    ]);

    return results;
  }

  _CachedPlannerPoiEntry _toCachedEntry(TrailPlannerOverpassPlace place) {
    return _CachedPlannerPoiEntry(
      openingHours: place.openingHours,
      item: PlannerPoiItem(
        id: place.id,
        name: place.name,
        category: _mapOverpassKind(place.kind),
        lat: place.lat,
        lon: place.lon,
        elevationM: place.elevationM,
        openNow: place.openNow,
        phone: place.phone,
        isOfflineBundled: false,
      ),
    );
  }

  Future<Directory?> _resolveCacheBaseDir() async {
    try {
      return await (_cacheDirProvider ?? getApplicationSupportDirectory)();
    } catch (_) {
      return null;
    }
  }

  File _cellCacheFileForBase(Directory baseDir, (int, int) cell) {
    return File(
      p.join(
        baseDir.path,
        'planner_poi_cache',
        'cell_${cell.$1}_${cell.$2}.json',
      ),
    );
  }

  Future<
    ({
      List<PlannerPoiItem> items,
      List<_CachedPlannerPoiEntry> entries,
      DateTime? cachedAtUtc,
      bool isFresh,
    })?
  >
  _readCellCache(
    (int, int) cell,
    DateTime now, {
    Directory? baseDir,
  }) async {
    try {
      final resolvedDir = baseDir ?? await _resolveCacheBaseDir();
      if (resolvedDir == null) return null;
      final file = _cellCacheFileForBase(resolvedDir, cell);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;

      final cachedAtStr = decoded['cachedAt'] as String?;
      final cachedAt = cachedAtStr != null
          ? DateTime.tryParse(cachedAtStr)?.toUtc()
          : null;
      final isFresh = cachedAt != null && _isCellFresh(cachedAt, now);

      final rawItems = decoded['items'] as List? ?? const [];
      final entries = rawItems
          .whereType<Map>()
          .map(
            (m) => _CachedPlannerPoiEntry.fromJson(
              Map<String, dynamic>.from(m),
              now,
            ),
          )
          .where((entry) => entry.item.name.isNotEmpty)
          .toList(growable: false);
      final items = entries.map((e) => e.item).toList(growable: false);

      return (
        items: items,
        entries: entries,
        cachedAtUtc: cachedAt,
        isFresh: isFresh,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCellCacheAtomic(
    (int, int) cell,
    List<_CachedPlannerPoiEntry> entries,
    DateTime now, {
    Directory? baseDir,
  }) async {
    try {
      final resolvedDir = baseDir ?? await _resolveCacheBaseDir();
      if (resolvedDir == null) return;
      final file = _cellCacheFileForBase(resolvedDir, cell);

      final payload = <String, dynamic>{
        'cachedAt': now.toUtc().toIso8601String(),
        'items': entries.map((e) => e.toJson()).toList(growable: false),
      };

      await atomicWriteString(file, jsonEncode(payload));
    } catch (_) {
      // Cache persistence is best-effort.
    }
  }
}

final plannerPoiServiceProvider = Provider<PlannerPoiService>((ref) {
  final api = ref.watch(apiProvider);
  return PlannerPoiService(api: api);
});
