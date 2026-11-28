import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/components/trail/hike_recap_card.dart'
    show trimTrackEndsForPrivacy;
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/util/journal/massifs.dart';
import 'package:hiiko/util/map/polyline_simplify.dart';

/// One massif entry in the 32-range [CarpathianPassport] (`I4-3`).
class CarpathianPassportEntry {
  const CarpathianPassportEntry({
    required this.massif,
    required this.hikes,
  });

  final Massif massif;
  final List<HikeSummary> hikes;

  bool get isCompleted => hikes.isNotEmpty;
  int get hikeCount => hikes.length;

  double get totalKm {
    var sumM = 0.0;
    for (final h in hikes) {
      if (h.distanceM.isFinite && h.distanceM > 0) sumM += h.distanceM;
    }
    return sumM / 1000.0;
  }
}

/// Offline 32-massif Carpathian exploration passport (`I4-3`).
class CarpathianPassport {
  const CarpathianPassport({
    required this.entries,
  });

  final List<CarpathianPassportEntry> entries;

  int get totalMassifs => entries.length;

  int get completedCount {
    var count = 0;
    for (final e in entries) {
      if (e.isCompleted) count++;
    }
    return count;
  }

  CarpathianPassportEntry? entryFor(String massifId) {
    for (final e in entries) {
      if (e.massif.id == massifId) return e;
    }
    return null;
  }
}

/// Strictly device-local aggregated personal heatmap & Carpathian passport
/// snapshot (`DI-14`, `I4-3`). Never uploaded publicly.
class ActivityHeatmapData {
  const ActivityHeatmapData({
    required this.totalHikes,
    required this.totalKm,
    required this.totalElevationGainM,
    required this.visitedMassifIds,
    required this.maxSegmentDensity,
    required this.geoJson,
    required this.passport,
  });

  final int totalHikes;
  final double totalKm;
  final double totalElevationGainM;
  final Set<String> visitedMassifIds;
  final int maxSegmentDensity;
  final Map<String, dynamic> geoJson;
  final CarpathianPassport passport;

  String toGeoJsonString() => jsonEncode(geoJson);
}

/// Pure + Riverpod-wired aggregator building a simplified GeoJSON
/// `FeatureCollection` and 32-massif [CarpathianPassport] from local & synced
/// [HikeSummary] entries (`I4-3`, `DI-14`).
class ActivityHeatmapAggregator {
  const ActivityHeatmapAggregator._();

  static const double defaultPrivacyTrimM = 500.0;

  /// Enriches [catalogMassifs] with built-in coordinates from
  /// [kDefaultRomaniaMassifs] whenever `anchors` is empty (such as in
  /// `kDefaultRomanianMassifs` fallback).
  static List<Massif> resolveMassifsWithAnchors(List<Massif> catalogMassifs) {
    final anchorById = <String, List<MassifAnchor>>{
      for (final m in kDefaultRomaniaMassifs) m.id: m.anchors,
    };
    final source = catalogMassifs.isNotEmpty
        ? catalogMassifs
        : kDefaultRomaniaMassifs;
    return <Massif>[
      for (final m in source)
        m.anchors.isNotEmpty
            ? m
            : Massif(
                id: m.id,
                name: m.name,
                anchors: anchorById[m.id] ?? const <MassifAnchor>[],
              ),
    ];
  }

  /// Aggregates [hikes] into a privacy-trimmed, Douglas–Peucker simplified
  /// GeoJSON `FeatureCollection` plus the 32-range [CarpathianPassport].
  static ActivityHeatmapData aggregate({
    required List<HikeSummary> hikes,
    List<Massif> catalogMassifs = kDefaultRomanianMassifs,
    bool applyPrivacyTrim = true,
    double privacyTrimM = defaultPrivacyTrimM,
    double simplifyToleranceM = 10.0,
    int maxPointsPerHike = 450,
  }) {
    final resolvedMassifs = resolveMassifsWithAnchors(catalogMassifs);
    final hikesByMassifId = <String, List<HikeSummary>>{
      for (final m in resolvedMassifs) m.id: <HikeSummary>[],
    };

    var totalMeters = 0.0;
    var totalGainM = 0.0;
    final visitedIds = <String>{};

    final preparedLines = <({
      HikeSummary hike,
      String? massifId,
      List<(double lat, double lon, double? ele)> points,
      Set<(int, int)> cells,
    })>[];

    // ~140m spatial grid cell counters across distinct hikes for overlap density.
    final globalCellCounts = <(int, int), int>{};

    for (final hike in hikes) {
      if (hike.distanceM.isFinite && hike.distanceM > 0) {
        totalMeters += hike.distanceM;
      }
      if (hike.elevationGainM.isFinite && hike.elevationGainM > 0) {
        totalGainM += hike.elevationGainM;
      }

      final matchedMassif = massifForTrack(
        hike.track,
        massifs: resolvedMassifs,
      );
      if (matchedMassif != null) {
        visitedIds.add(matchedMassif.id);
        (hikesByMassifId[matchedMassif.id] ??= <HikeSummary>[]).add(hike);
      }

      final isOfficialTrail =
          hike.trailId != null && hike.trailId!.trim().isNotEmpty;
      final shouldTrim = applyPrivacyTrim && !isOfficialTrail;
      final privacyTrack = shouldTrim
          ? trimTrackEndsForPrivacy(hike.track, privacyTrimM)
          : hike.track;

      if (privacyTrack.length < 2) continue;

      final simplified = simplifyPolylineMetres<(double, double, double?)>(
        privacyTrack,
        latOf: (p) => p.$1,
        lonOf: (p) => p.$2,
        toleranceM: simplifyToleranceM,
        maxPoints: maxPointsPerHike,
      );
      if (simplified.length < 2) continue;

      final hikeCells = _rasterizePolylineCells(simplified);
      for (final cell in hikeCells) {
        globalCellCounts[cell] = (globalCellCounts[cell] ?? 0) + 1;
      }

      preparedLines.add((
        hike: hike,
        massifId: matchedMassif?.id,
        points: simplified,
        cells: hikeCells,
      ));
    }

    var maxDensity = 0;
    final features = <Map<String, dynamic>>[];

    for (final item in preparedLines) {
      var lineDensity = 1;
      for (final cell in item.cells) {
        final c = globalCellCounts[cell] ?? 1;
        if (c > lineDensity) lineDensity = c;
      }
      if (lineDensity > maxDensity) maxDensity = lineDensity;

      features.add(<String, dynamic>{
        'type': 'Feature',
        'properties': <String, dynamic>{
          'hikeKey': item.hike.key,
          'name': item.hike.name,
          'massifId': item.massifId,
          'density': lineDensity,
          'distanceKm': double.parse(
            (item.hike.distanceM / 1000.0).toStringAsFixed(2),
          ),
        },
        'geometry': <String, dynamic>{
          'type': 'LineString',
          'coordinates': <List<double>>[
            for (final pt in item.points) <double>[pt.$2, pt.$1],
          ],
        },
      });
    }

    final passportEntries = <CarpathianPassportEntry>[
      for (final m in resolvedMassifs)
        CarpathianPassportEntry(
          massif: m,
          hikes: List<HikeSummary>.unmodifiable(
            hikesByMassifId[m.id] ?? const <HikeSummary>[],
          ),
        ),
    ];

    return ActivityHeatmapData(
      totalHikes: hikes.length,
      totalKm: totalMeters / 1000.0,
      totalElevationGainM: totalGainM,
      visitedMassifIds: Set<String>.unmodifiable(visitedIds),
      maxSegmentDensity: maxDensity,
      geoJson: <String, dynamic>{
        'type': 'FeatureCollection',
        'features': features,
      },
      passport: CarpathianPassport(
        entries: List<CarpathianPassportEntry>.unmodifiable(passportEntries),
      ),
    );
  }

  /// Rasterizes segments onto a ~140m spatial grid so overlapping hikes across
  /// different recordings share cells even when GPX vertices are offset.
  static Set<(int, int)> _rasterizePolylineCells(
    List<(double lat, double lon, double? ele)> pts,
  ) {
    final cells = <(int, int)>{};
    const latScale = 800.0; // ~138m per cell
    const lonScale = 560.0; // ~140m per cell at 45.5° N
    for (var i = 0; i < pts.length; i++) {
      final a = pts[i];
      cells.add(((a.$1 * latScale).round(), (a.$2 * lonScale).round()));
      if (i + 1 < pts.length) {
        final b = pts[i + 1];
        final dLat = (b.$1 - a.$1) * latScale;
        final dLon = (b.$2 - a.$2) * lonScale;
        final steps = math.max(1, math.max(dLat.abs(), dLon.abs()).ceil());
        for (var s = 1; s < steps; s++) {
          final t = s / steps;
          final lat = a.$1 + (b.$1 - a.$1) * t;
          final lon = a.$2 + (b.$2 - a.$2) * t;
          cells.add(((lat * latScale).round(), (lon * lonScale).round()));
        }
      }
    }
    return cells;
  }
}

/// Device-local personal heatmap & Carpathian passport provider (`I4-3`).
final activityHeatmapProvider = FutureProvider<ActivityHeatmapData>((ref) async {
  final hikes = await ref.watch(myHikesProvider.future);
  final massifs = await ref.watch(massifCatalogProvider.future);
  return ActivityHeatmapAggregator.aggregate(
    hikes: hikes,
    catalogMassifs: massifs,
  );
});
