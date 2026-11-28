import 'dart:math' as math;

import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/util/geo/geo_math.dart' show projectPointOnSegment;
import 'package:hiiko/util/gpx/watch_gpx_exporter.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/valhalla.dart'
    show estimateMountainMovingDurationSeconds;

/// A single track sample `(lat, lon, ele)` used by [MultiDayStageSplitter].
typedef MultiDayTrackPoint = ({double lat, double lon, double? ele});

/// Self-contained mountain accommodation / water candidate for
/// [MultiDayStageSplitter], avoiding cross-file dependencies on POI services.
class StagePoiAnchor {
  const StagePoiAnchor({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    this.isOpenHut = false,
    this.isShelter = false,
    this.isWater = false,
    this.elevationM,
  });

  final String id;
  final String name;
  final double lat;
  final double lon;
  final bool isOpenHut;
  final bool isShelter;
  final bool isWater;
  final double? elevationM;

  bool get isAccommodation => isOpenHut || isShelter;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lat': lat,
    'lon': lon,
    'isOpenHut': isOpenHut,
    'isShelter': isShelter,
    'isWater': isWater,
    if (elevationM != null) 'elevationM': elevationM,
  };

  factory StagePoiAnchor.fromJson(Map<String, dynamic> json) {
    return StagePoiAnchor(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      isOpenHut: json['isOpenHut'] as bool? ?? false,
      isShelter: json['isShelter'] as bool? ?? false,
      isWater: json['isWater'] as bool? ?? false,
      elevationM: (json['elevationM'] as num?)?.toDouble(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is StagePoiAnchor &&
        other.id == id &&
        other.name == name &&
        other.lat == lat &&
        other.lon == lon &&
        other.isOpenHut == isOpenHut &&
        other.isShelter == isShelter &&
        other.isWater == isWater &&
        other.elevationM == elevationM;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    lat,
    lon,
    isOpenHut,
    isShelter,
    isWater,
    elevationM,
  );
}

/// Thin adapter around `ridge_sunset_calculator.dart`'s
/// [computeLocalRidgeSunset] primitive so callers and tests can inject a
/// [DemTileGrid] or custom sunset override cleanly.
class RidgeSunsetCalculator {
  const RidgeSunsetCalculator({
    this.dem,
    this.computeOverride,
  });

  final DemTileGrid? dem;
  final RidgeSunsetResult Function(
    double lat,
    double lon,
    double eleM,
    DateTime refDate,
  )?
  computeOverride;

  RidgeSunsetResult computeLocalSunset({
    required double lat,
    required double lon,
    required double eleM,
    required DateTime refDate,
  }) {
    final override = computeOverride;
    if (override != null) {
      return override(lat, lon, eleM, refDate);
    }
    return computeLocalRidgeSunset(
      dem ?? DemTileGrid(),
      lat,
      lon,
      eleM,
      refDate,
    );
  }
}

/// Configuration parameters for splitting a route into multi-day stages (`CJ-6`).
class MultiDaySplitRequest {
  const MultiDaySplitRequest({
    this.targetDays,
    this.targetHoursPerDay = 6.0,
    this.fitnessPace = FitnessPaceLevel.moderate,
    this.snapToHuts = true,
    this.maxHutSnapDetourM = 1200.0,
    this.departureDate,
  });

  final int? targetDays;
  final double targetHoursPerDay;
  final FitnessPaceLevel fitnessPace;
  final bool snapToHuts;
  final double maxHutSnapDetourM;
  final DateTime? departureDate;
}

/// A single daily stage produced by [MultiDayStageSplitter.split] (`CJ-6`).
class MultiDayStage {
  const MultiDayStage({
    required this.dayNumber,
    required this.startDistanceM,
    required this.endDistanceM,
    required this.distanceM,
    required this.elevationGainM,
    required this.elevationLossM,
    required this.estimatedDurationSeconds,
    this.endAccommodation,
    this.hasDailyClimbWarning = false,
    this.hasSunsetRisk = false,
    this.sunsetTimeFormatted,
    required this.points,
  });

  final int dayNumber;
  final double startDistanceM;
  final double endDistanceM;
  final double distanceM;
  final double elevationGainM;
  final double elevationLossM;
  final int estimatedDurationSeconds;
  final StagePoiAnchor? endAccommodation;
  final bool hasDailyClimbWarning;
  final bool hasSunsetRisk;
  final String? sunsetTimeFormatted;
  final List<MultiDayTrackPoint> points;

  Map<String, dynamic> toJson() => {
    'dayNumber': dayNumber,
    'startDistanceM': startDistanceM,
    'endDistanceM': endDistanceM,
    'distanceM': distanceM,
    'elevationGainM': elevationGainM,
    'elevationLossM': elevationLossM,
    'estimatedDurationSeconds': estimatedDurationSeconds,
    if (endAccommodation != null)
      'endAccommodation': endAccommodation!.toJson(),
    'hasDailyClimbWarning': hasDailyClimbWarning,
    'hasSunsetRisk': hasSunsetRisk,
    if (sunsetTimeFormatted != null)
      'sunsetTimeFormatted': sunsetTimeFormatted,
    'points': [
      for (final p in points)
        {
          'lat': p.lat,
          'lon': p.lon,
          if (p.ele != null) 'ele': p.ele,
        },
    ],
  };

  factory MultiDayStage.fromJson(Map<String, dynamic> json) {
    final rawPoints = json['points'];
    final parsedPoints = <MultiDayTrackPoint>[];
    if (rawPoints is List) {
      for (final item in rawPoints) {
        if (item is Map) {
          final lat = (item['lat'] as num?)?.toDouble();
          final lon = (item['lon'] as num?)?.toDouble();
          if (lat != null && lon != null && lat.isFinite && lon.isFinite) {
            final ele = (item['ele'] as num?)?.toDouble();
            parsedPoints.add((lat: lat, lon: lon, ele: ele));
          }
        }
      }
    }

    final rawAcc = json['endAccommodation'];
    return MultiDayStage(
      dayNumber: (json['dayNumber'] as num).toInt(),
      startDistanceM: (json['startDistanceM'] as num).toDouble(),
      endDistanceM: (json['endDistanceM'] as num).toDouble(),
      distanceM: (json['distanceM'] as num).toDouble(),
      elevationGainM: (json['elevationGainM'] as num).toDouble(),
      elevationLossM: (json['elevationLossM'] as num).toDouble(),
      estimatedDurationSeconds:
          (json['estimatedDurationSeconds'] as num).toInt(),
      endAccommodation: rawAcc is Map
          ? StagePoiAnchor.fromJson(Map<String, dynamic>.from(rawAcc))
          : null,
      hasDailyClimbWarning: json['hasDailyClimbWarning'] as bool? ?? false,
      hasSunsetRisk: json['hasSunsetRisk'] as bool? ?? false,
      sunsetTimeFormatted: json['sunsetTimeFormatted'] as String?,
      points: parsedPoints,
    );
  }
}

/// Complete multi-day itinerary generated by [MultiDayStageSplitter] (`CJ-6`).
class MultiDayItinerary {
  const MultiDayItinerary({
    required this.id,
    required this.title,
    required this.stages,
    required this.totalDistanceM,
    required this.totalGainM,
    this.totalLossM = 0.0,
    this.totalDurationSeconds = 0,
    this.createdAt,
  });

  final String id;
  final String title;
  final List<MultiDayStage> stages;
  final double totalDistanceM;
  final double totalGainM;
  final double totalLossM;
  final int totalDurationSeconds;
  final DateTime? createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'totalDistanceM': totalDistanceM,
    'totalGainM': totalGainM,
    'totalLossM': totalLossM,
    'totalDurationSeconds': totalDurationSeconds,
    if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
    'stages': [for (final s in stages) s.toJson()],
  };

  factory MultiDayItinerary.fromJson(Map<String, dynamic> json) {
    final rawStages = json['stages'];
    final stages = <MultiDayStage>[];
    if (rawStages is List) {
      for (final item in rawStages) {
        if (item is Map) {
          stages.add(
            MultiDayStage.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final rawCreated = json['createdAt'];
    return MultiDayItinerary(
      id: json['id'] as String,
      title: json['title'] as String,
      stages: stages,
      totalDistanceM: (json['totalDistanceM'] as num).toDouble(),
      totalGainM: (json['totalGainM'] as num).toDouble(),
      totalLossM: (json['totalLossM'] as num?)?.toDouble() ?? 0.0,
      totalDurationSeconds:
          (json['totalDurationSeconds'] as num?)?.toInt() ?? 0,
      createdAt: rawCreated is String ? DateTime.tryParse(rawCreated) : null,
    );
  }
}

class _ProjectedPoi {
  const _ProjectedPoi({
    required this.segIndex,
    required this.t,
    required this.point,
    required this.poi,
    required this.detourM,
  });

  final int segIndex;
  final double t;
  final MultiDayTrackPoint point;
  final StagePoiAnchor poi;
  final double detourM;
}

/// Dynamic Programming multi-day stage splitter (`DJ-8`, `CJ-6`).
class MultiDayStageSplitter {
  const MultiDayStageSplitter._();

  static const double maxCandidateSpacingM = 500.0;
  static const double maxWaterProximityM = 500.0;
  static const double heavyClimbThresholdM = 1200.0;
  static const double hutBonus = 6.0;
  static const double waterBonus = 2.0;
  static const double heavyClimbPenalty = 12.0;

  static int _idCounter = 0;

  static String _nextItineraryId() {
    _idCounter += 1;
    return 'mplan_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
  }

  /// Extracts continuous `(lat, lon, ele)` samples from planned
  /// [RouteSegment]s, interpolating downsampled segment elevations onto the
  /// full-resolution polyline when available.
  static List<MultiDayTrackPoint> extractTrackPointsFromSegments(
    List<RouteSegment> segments,
  ) {
    final out = <MultiDayTrackPoint>[];
    for (final seg in segments) {
      if (seg.polyline.isEmpty) continue;
      final poly = seg.polyline;
      final elevProfile = seg.elevationProfile;
      final elevs = seg.elevations;

      List<double?> resolvedEles;
      if (elevProfile != null &&
          elevs != null &&
          elevProfile.isNotEmpty &&
          elevProfile.length == elevs.length) {
        if (elevProfile.length == poly.length) {
          resolvedEles = [
            for (final e in elevs) e.isFinite ? e : null,
          ];
        } else {
          resolvedEles = _interpolateElevationsOntoPolyline(
            poly,
            elevProfile,
            elevs,
          );
        }
      } else {
        resolvedEles = List<double?>.filled(poly.length, null);
      }

      for (var i = 0; i < poly.length; i++) {
        final p = poly[i];
        if (!p.lat.isFinite || !p.lon.isFinite) continue;
        final ele = resolvedEles[i];
        if (out.isNotEmpty && out.last.lat == p.lat && out.last.lon == p.lon) {
          if (out.last.ele == null && ele != null) {
            out[out.length - 1] = (lat: p.lat, lon: p.lon, ele: ele);
          }
          continue;
        }
        out.add((lat: p.lat, lon: p.lon, ele: ele));
      }
    }
    return out;
  }

  static List<double?> _interpolateElevationsOntoPolyline(
    List<Geographic> poly,
    List<Geographic> elevProfile,
    List<double> elevs,
  ) {
    if (poly.isEmpty) return const [];
    if (elevProfile.length == 1) {
      final v = elevs.first.isFinite ? elevs.first : null;
      return List<double?>.filled(poly.length, v);
    }

    final polyCum = _cumulativeDistancesGeo(poly);
    final profCum = _cumulativeDistancesGeo(elevProfile);
    final polyTotal = polyCum.last;
    final profTotal = profCum.last;
    if (polyTotal <= 0 || profTotal <= 0) {
      final v = elevs.first.isFinite ? elevs.first : null;
      return List<double?>.filled(poly.length, v);
    }

    final result = List<double?>.filled(poly.length, null);
    var profIdx = 0;
    for (var i = 0; i < poly.length; i++) {
      final targetProfDist = (polyCum[i] / polyTotal) * profTotal;
      while (profIdx < profCum.length - 2 &&
          profCum[profIdx + 1] < targetProfDist) {
        profIdx++;
      }
      final d0 = profCum[profIdx];
      final d1 = profCum[profIdx + 1];
      final e0 = elevs[profIdx];
      final e1 = elevs[profIdx + 1];
      if (!e0.isFinite || !e1.isFinite) {
        result[i] = e0.isFinite ? e0 : (e1.isFinite ? e1 : null);
      } else if (d1 - d0 <= 1e-6) {
        result[i] = e0;
      } else {
        final t = ((targetProfDist - d0) / (d1 - d0)).clamp(0.0, 1.0);
        result[i] = e0 + (e1 - e0) * t;
      }
    }
    return result;
  }

  static List<double> _cumulativeDistancesGeo(List<Geographic> pts) {
    final cum = List<double>.filled(pts.length, 0.0);
    for (var i = 1; i < pts.length; i++) {
      final d = SphericalGreatCircle(pts[i - 1]).distanceTo(pts[i]);
      cum[i] = cum[i - 1] + (d.isFinite && d > 0 ? d : 0.0);
    }
    return cum;
  }

  /// Splits [trackPoints] into balanced daily stages using Dynamic Programming
  /// over cumulative equivalent effort `E(i) = distKm(i) + gainM(i) / 100.0`.
  static MultiDayItinerary split({
    required String title,
    required List<MultiDayTrackPoint> trackPoints,
    MultiDaySplitRequest request = const MultiDaySplitRequest(),
    List<StagePoiAnchor> hutsAndShelters = const [],
    List<StagePoiAnchor> waterPoints = const [],
    RidgeSunsetCalculator? sunsetCalculator,
  }) {
    final cleaned = _cleanTrackPoints(trackPoints);
    if (cleaned.length < 2) {
      return MultiDayItinerary(
        id: _nextItineraryId(),
        title: title,
        stages: const [],
        totalDistanceM: 0.0,
        totalGainM: 0.0,
        createdAt: DateTime.now().toUtc(),
      );
    }

    // 1. Resample at <= 500 m spacing so DP always has dense candidate nodes.
    final densified = _densifyPolyline(cleaned, maxStepM: maxCandidateSpacingM);

    // 2. Project eligible open huts / shelters (<= maxHutSnapDetourM) onto
    // exact polyline coordinates so huts become exact split vertices.
    final eligibleHuts = request.snapToHuts
        ? hutsAndShelters.where((h) => h.isAccommodation).toList()
        : const <StagePoiAnchor>[];
    final (:nodes, :snappedHuts) = _insertProjectedHuts(
      densified,
      eligibleHuts,
      request.maxHutSnapDetourM,
    );

    final n = nodes.length;
    if (n < 2) {
      return MultiDayItinerary(
        id: _nextItineraryId(),
        title: title,
        stages: const [],
        totalDistanceM: 0.0,
        totalGainM: 0.0,
        createdAt: DateTime.now().toUtc(),
      );
    }

    // 3. Cumulative distance, gain, loss, and equivalent effort E(i).
    final cumDistM = List<double>.filled(n, 0.0);
    final cumGainM = List<double>.filled(n, 0.0);
    final cumLossM = List<double>.filled(n, 0.0);
    final effort = List<double>.filled(n, 0.0);

    for (var i = 1; i < n; i++) {
      final prev = nodes[i - 1];
      final cur = nodes[i];
      final d = _distanceM(prev.lat, prev.lon, cur.lat, cur.lon);
      cumDistM[i] = cumDistM[i - 1] + d;
      var dg = 0.0;
      var dl = 0.0;
      if (prev.ele != null &&
          cur.ele != null &&
          prev.ele!.isFinite &&
          cur.ele!.isFinite) {
        final delta = cur.ele! - prev.ele!;
        if (delta > 0) {
          dg = delta;
        } else {
          dl = -delta;
        }
      }
      cumGainM[i] = cumGainM[i - 1] + dg;
      cumLossM[i] = cumLossM[i - 1] + dl;
      effort[i] = cumDistM[i] / 1000.0 + cumGainM[i] / 100.0;
    }

    final totalDistM = cumDistM.last;
    final totalGainM = cumGainM.last;
    final totalLossM = cumLossM.last;
    final totalEffort = effort.last;

    if (totalDistM <= 0.0) {
      return MultiDayItinerary(
        id: _nextItineraryId(),
        title: title,
        stages: const [],
        totalDistanceM: 0.0,
        totalGainM: 0.0,
        createdAt: DateTime.now().toUtc(),
      );
    }

    // 4. Water proximity lookup for each node.
    final allWater = <StagePoiAnchor>[
      ...waterPoints,
      for (final h in hutsAndShelters)
        if (h.isWater) h,
    ];
    final hasWater = List<bool>.filled(n, false);
    if (allWater.isNotEmpty) {
      for (var i = 1; i < n - 1; i++) {
        final pt = nodes[i];
        for (final w in allWater) {
          if (_distanceM(pt.lat, pt.lon, w.lat, w.lon) <= maxWaterProximityM) {
            hasWater[i] = true;
            break;
          }
        }
      }
    }

    // 5. Determine target stage count K and per-stage effort target E_target.
    final maxPossibleK = math.max(1, n - 1);
    final int kCount;
    if (request.targetDays != null) {
      kCount = request.targetDays!.clamp(1, maxPossibleK);
    } else {
      final hours = request.targetHoursPerDay > 0
          ? request.targetHoursPerDay
          : 6.0;
      final dailyCapacity =
          (hours * 4.5) / request.fitnessPace.durationMultiplier;
      final rawK = (totalEffort / math.max(0.1, dailyCapacity)).ceil();
      kCount = math.min(rawK.clamp(2, 14), maxPossibleK);
    }
    final eTarget = totalEffort / kCount;

    // 6. Select compact candidate split vertex indices (preserving all hut &
    // water nodes + ~250 m spaced route samples) so DP stays fast even on
    // 10k-point tracks.
    final candIndices = _buildCandidateIndices(
      n: n,
      cumDistM: cumDistM,
      snappedHuts: snappedHuts,
      hasWater: hasWater,
      minRequiredSplits: kCount,
    );

    // 7. Run DP partitioning over candidate vertices.
    final splitNodeIndices = _solveDpPartition(
      kCount: kCount,
      eTarget: eTarget,
      candIndices: candIndices,
      effort: effort,
      cumGainM: cumGainM,
      snappedHuts: snappedHuts,
      hasWater: hasWater,
      snapToHuts: request.snapToHuts,
    );

    // 8. Build contiguous stages + sunset / climb warnings.
    final calc = sunsetCalculator ?? const RidgeSunsetCalculator();
    final refBase = request.departureDate ?? DateTime.now();
    final hasExplicitClock =
        request.departureDate != null &&
        (refBase.hour != 0 || refBase.minute != 0 || refBase.second != 0);

    final stages = <MultiDayStage>[];
    var totalDurationSec = 0;

    for (var s = 0; s < kCount; s++) {
      final startIdx = splitNodeIndices[s];
      final endIdx = splitNodeIndices[s + 1];
      final stagePoints = List<MultiDayTrackPoint>.unmodifiable(
        nodes.sublist(startIdx, endIdx + 1),
      );
      final startDist = cumDistM[startIdx];
      final endDist = cumDistM[endIdx];
      final distM = math.max(0.0, endDist - startDist);
      final gainM = math.max(0.0, cumGainM[endIdx] - cumGainM[startIdx]);
      final lossM = math.max(0.0, cumLossM[endIdx] - cumLossM[startIdx]);
      final estDurationSec = _estimateStageDurationSeconds(
        distanceM: distM,
        elevationGainM: gainM,
        elevationLossM: lossM,
        fitnessPace: request.fitnessPace,
      );
      totalDurationSec += estDurationSec;

      final dayHour = (s == 0 && hasExplicitClock) ? refBase.hour : 8;
      final dayMin = (s == 0 && hasExplicitClock) ? refBase.minute : 0;
      final stageStart = refBase.isUtc
          ? DateTime.utc(
              refBase.year,
              refBase.month,
              refBase.day,
              dayHour,
              dayMin,
            ).add(Duration(days: s))
          : DateTime(
              refBase.year,
              refBase.month,
              refBase.day,
              dayHour,
              dayMin,
            ).add(Duration(days: s));
      final stageFinish = stageStart.add(Duration(seconds: estDurationSec));

      final endPt = stagePoints.last;
      final endEle = endPt.ele ?? 1000.0;
      final sunsetRes = calc.computeLocalSunset(
        lat: endPt.lat,
        lon: endPt.lon,
        eleM: endEle,
        refDate: stageStart,
      );
      final rawSunset = sunsetRes.ridgeSunset ?? sunsetRes.astroSunset;
      DateTime? effectiveSunset;
      if (rawSunset != null) {
        effectiveSunset = stageStart.isUtc
            ? rawSunset.toUtc()
            : rawSunset.toLocal();
      }
      final hasSunsetRisk =
          effectiveSunset != null && stageFinish.isAfter(effectiveSunset);
      final sunsetFormatted = effectiveSunset != null
          ? '${effectiveSunset.hour.toString().padLeft(2, '0')}:'
                '${effectiveSunset.minute.toString().padLeft(2, '0')}'
          : null;

      stages.add(
        MultiDayStage(
          dayNumber: s + 1,
          startDistanceM: startDist,
          endDistanceM: endDist,
          distanceM: distM,
          elevationGainM: gainM,
          elevationLossM: lossM,
          estimatedDurationSeconds: estDurationSec,
          endAccommodation: request.snapToHuts ? snappedHuts[endIdx] : null,
          hasDailyClimbWarning: gainM > heavyClimbThresholdM,
          hasSunsetRisk: hasSunsetRisk,
          sunsetTimeFormatted: sunsetFormatted,
          points: stagePoints,
        ),
      );
    }

    return MultiDayItinerary(
      id: _nextItineraryId(),
      title: title,
      stages: List<MultiDayStage>.unmodifiable(stages),
      totalDistanceM: totalDistM,
      totalGainM: totalGainM,
      totalLossM: totalLossM,
      totalDurationSeconds: totalDurationSec,
      createdAt: DateTime.now().toUtc(),
    );
  }

  /// Builds a valid GPX 1.1 [Gpx] document for a single [MultiDayStage].
  static Gpx buildStageGpxDocument(MultiDayStage stage, String stageTitle) {
    final cleanTitle = WatchGpxExporter.sanitizeTrackName(stageTitle);
    final wpts = <Wpt>[
      for (final pt in stage.points)
        Wpt(lat: pt.lat, lon: pt.lon, ele: pt.ele),
    ];

    final accommodation = stage.endAccommodation;
    final coursePoints = <Wpt>[
      if (accommodation != null)
        Wpt(
          lat: accommodation.lat,
          lon: accommodation.lon,
          ele: accommodation.elevationM,
          name: WatchGpxExporter.sanitizeTrackName(accommodation.name),
          sym: 'Lodge',
        ),
    ];

    return Gpx()
      ..version = '1.1'
      ..creator = 'hiiko'
      ..metadata = (Metadata()..name = cleanTitle)
      ..wpts = coursePoints
      ..trks = [
        Trk(
          name: cleanTitle,
          trksegs: [Trkseg(trkpts: wpts)],
        ),
      ];
  }

  /// Generates valid GPX 1.1 XML for [stage] using [WatchGpxExporter] naming
  /// sanitization and Garmin `<sym>` conventions.
  static String buildStageGpx(MultiDayStage stage, String stageTitle) {
    final doc = buildStageGpxDocument(stage, stageTitle);
    return GpxWriter().asString(doc, pretty: true);
  }

  static int _estimateStageDurationSeconds({
    required double distanceM,
    required double elevationGainM,
    required double elevationLossM,
    required FitnessPaceLevel fitnessPace,
  }) {
    final sec = estimateMountainMovingDurationSeconds(
      distanceMeters: distanceM,
      elevationGainMeters: elevationGainM,
      elevationLossMeters: elevationLossM,
      paceLevel: fitnessPace,
    );
    return math.max(0, sec.round());
  }

  static List<MultiDayTrackPoint> _cleanTrackPoints(
    List<MultiDayTrackPoint> raw,
  ) {
    final out = <MultiDayTrackPoint>[];
    for (final pt in raw) {
      if (!pt.lat.isFinite || !pt.lon.isFinite) continue;
      final ele = (pt.ele != null && pt.ele!.isFinite) ? pt.ele : null;
      if (out.isNotEmpty && out.last.lat == pt.lat && out.last.lon == pt.lon) {
        if (out.last.ele == null && ele != null) {
          out[out.length - 1] = (lat: pt.lat, lon: pt.lon, ele: ele);
        }
        continue;
      }
      out.add((lat: pt.lat, lon: pt.lon, ele: ele));
    }

    // Linearly fill strictly interior null elevations when flanked by known
    // values so intermediate resampling preserves elevation gain smoothly.
    var lastValidIdx = -1;
    for (var i = 0; i < out.length; i++) {
      if (out[i].ele != null) {
        if (lastValidIdx >= 0 && i - lastValidIdx > 1) {
          final e0 = out[lastValidIdx].ele!;
          final e1 = out[i].ele!;
          final span = i - lastValidIdx;
          for (var j = lastValidIdx + 1; j < i; j++) {
            final t = (j - lastValidIdx) / span;
            out[j] = (lat: out[j].lat, lon: out[j].lon, ele: e0 + (e1 - e0) * t);
          }
        }
        lastValidIdx = i;
      }
    }
    return out;
  }

  static List<MultiDayTrackPoint> _densifyPolyline(
    List<MultiDayTrackPoint> points, {
    required double maxStepM,
  }) {
    if (points.length < 2) return points;
    final out = <MultiDayTrackPoint>[points.first];
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      final segDist = _distanceM(a.lat, a.lon, b.lat, b.lon);
      if (segDist > maxStepM) {
        final steps = (segDist / maxStepM).ceil();
        for (var s = 1; s < steps; s++) {
          final t = s / steps;
          final ele = (a.ele != null && b.ele != null)
              ? a.ele! + (b.ele! - a.ele!) * t
              : null;
          out.add((
            lat: a.lat + (b.lat - a.lat) * t,
            lon: a.lon + (b.lon - a.lon) * t,
            ele: ele,
          ));
        }
      }
      out.add(b);
    }
    return out;
  }

  static ({
    List<MultiDayTrackPoint> nodes,
    List<StagePoiAnchor?> snappedHuts,
  })
  _insertProjectedHuts(
    List<MultiDayTrackPoint> densified,
    List<StagePoiAnchor> huts,
    double maxDetourM,
  ) {
    if (huts.isEmpty || densified.length < 2) {
      return (
        nodes: densified,
        snappedHuts: List<StagePoiAnchor?>.filled(densified.length, null),
      );
    }

    final projectionsBySeg = <int, List<_ProjectedPoi>>{};
    for (final hut in huts) {
      if (!hut.lat.isFinite || !hut.lon.isFinite) continue;
      var bestSeg = -1;
      var bestT = 0.0;
      var bestLat = 0.0;
      var bestLon = 0.0;
      var bestDetour = double.infinity;

      for (var i = 0; i < densified.length - 1; i++) {
        final a = densified[i];
        final b = densified[i + 1];
        final proj = _projectOntoSegment(a, b, hut.lat, hut.lon);
        final detour = _distanceM(proj.lat, proj.lon, hut.lat, hut.lon);
        if (detour < bestDetour) {
          bestDetour = detour;
          bestSeg = i;
          bestT = proj.t;
          bestLat = proj.lat;
          bestLon = proj.lon;
        }
      }

      if (bestSeg >= 0 && bestDetour <= maxDetourM) {
        // Ignore huts projecting right at the route origin (km 0).
        if (bestSeg == 0 && bestT < 1e-4) continue;
        final a = densified[bestSeg];
        final b = densified[bestSeg + 1];
        final ele = (a.ele != null && b.ele != null)
            ? a.ele! + (b.ele! - a.ele!) * bestT
            : (a.ele ?? b.ele);
        (projectionsBySeg[bestSeg] ??= []).add(
          _ProjectedPoi(
            segIndex: bestSeg,
            t: bestT,
            point: (lat: bestLat, lon: bestLon, ele: ele),
            poi: hut,
            detourM: bestDetour,
          ),
        );
      }
    }

    if (projectionsBySeg.isEmpty) {
      return (
        nodes: densified,
        snappedHuts: List<StagePoiAnchor?>.filled(densified.length, null),
      );
    }

    final nodes = <MultiDayTrackPoint>[densified.first];
    final snapped = <StagePoiAnchor?>[null];
    final hutDetour = <double>[double.infinity];

    bool shouldReplaceHut(
      StagePoiAnchor? existing,
      double existingDetour,
      StagePoiAnchor candidate,
      double candidateDetour,
    ) {
      if (existing == null) return true;
      if (candidate.isOpenHut && !existing.isOpenHut) return true;
      if (!candidate.isOpenHut && existing.isOpenHut) return false;
      return candidateDetour < existingDetour;
    }

    void appendNode(
      MultiDayTrackPoint pt,
      StagePoiAnchor? hut,
      double detour,
    ) {
      final distToPrev = _distanceM(
        nodes.last.lat,
        nodes.last.lon,
        pt.lat,
        pt.lon,
      );
      if (distToPrev <= 2.0) {
        if (hut != null &&
            shouldReplaceHut(snapped.last, hutDetour.last, hut, detour)) {
          snapped[snapped.length - 1] = hut;
          hutDetour[hutDetour.length - 1] = detour;
        }
        return;
      }
      nodes.add(pt);
      snapped.add(hut);
      hutDetour.add(detour);
    }

    for (var i = 0; i < densified.length - 1; i++) {
      final segProjections = projectionsBySeg[i];
      if (segProjections != null && segProjections.isNotEmpty) {
        segProjections.sort((a, b) => a.t.compareTo(b.t));
        for (final proj in segProjections) {
          appendNode(proj.point, proj.poi, proj.detourM);
        }
      }
      appendNode(densified[i + 1], null, double.infinity);
    }

    return (nodes: nodes, snappedHuts: snapped);
  }

  static List<int> _buildCandidateIndices({
    required int n,
    required List<double> cumDistM,
    required List<StagePoiAnchor?> snappedHuts,
    required List<bool> hasWater,
    required int minRequiredSplits,
  }) {
    if (n <= 400) {
      return List<int>.generate(n, (i) => i);
    }
    final picked = <int>{0, n - 1};
    var lastDist = 0.0;
    const sampleStepM = 250.0;

    for (var i = 1; i < n - 1; i++) {
      if (snappedHuts[i] != null ||
          hasWater[i] ||
          cumDistM[i] - lastDist >= sampleStepM) {
        picked.add(i);
        lastDist = cumDistM[i];
      }
    }

    if (picked.length - 1 < minRequiredSplits) {
      for (var i = 1; i < n - 1 && picked.length - 1 < minRequiredSplits; i++) {
        picked.add(i);
      }
    }

    final sorted = picked.toList()..sort();
    return sorted;
  }

  static List<int> _solveDpPartition({
    required int kCount,
    required double eTarget,
    required List<int> candIndices,
    required List<double> effort,
    required List<double> cumGainM,
    required List<StagePoiAnchor?> snappedHuts,
    required List<bool> hasWater,
    required bool snapToHuts,
  }) {
    final m = candIndices.length;
    if (kCount <= 1 || m <= 2) {
      return [0, candIndices.last];
    }

    final scale = 10.0 / math.max(1.0, eTarget);
    const windows = <(double, double)>[
      (0.75, 1.25),
      (0.55, 1.45),
      (0.35, 1.65),
      (0.0, double.infinity),
    ];

    for (final (minRatio, maxRatio) in windows) {
      final minEffort = eTarget * minRatio;
      final maxEffort = maxRatio.isFinite
          ? eTarget * maxRatio
          : double.infinity;

      final dp = List<List<double>>.generate(
        kCount + 1,
        (_) => List<double>.filled(m, double.infinity),
      );
      final parent = List<List<int>>.generate(
        kCount + 1,
        (_) => List<int>.filled(m, -1),
      );

      // Step 1: 0 -> c_j
      final maxStep1 = m - 1 - (kCount - 1);
      for (var j = 1; j <= maxStep1; j++) {
        final nodeJ = candIndices[j];
        final stageEffort = effort[nodeJ] - effort[0];
        if (stageEffort < minEffort || stageEffort > maxEffort) continue;
        final stageGain = cumGainM[nodeJ] - cumGainM[0];
        final normDelta = (stageEffort - eTarget) * scale;
        final isLast = j == m - 1;
        final hBonus = (!isLast && snapToHuts && snappedHuts[nodeJ] != null)
            ? hutBonus
            : 0.0;
        final wBonus = (!isLast && hasWater[nodeJ]) ? waterBonus : 0.0;
        final cPenalty = stageGain > heavyClimbThresholdM
            ? heavyClimbPenalty
            : 0.0;
        dp[1][j] = normDelta * normDelta - hBonus - wBonus + cPenalty;
        parent[1][j] = 0;
      }

      // Steps 2..kCount
      for (var step = 2; step <= kCount; step++) {
        final minJ = step;
        final maxJ = step == kCount ? m - 1 : m - 1 - (kCount - step);
        final startJ = step == kCount ? m - 1 : minJ;
        for (var j = startJ; j <= maxJ; j++) {
          final nodeJ = candIndices[j];
          final isLast = j == m - 1;
          final hBonus = (!isLast && snapToHuts && snappedHuts[nodeJ] != null)
              ? hutBonus
              : 0.0;
          final wBonus = (!isLast && hasWater[nodeJ]) ? waterBonus : 0.0;

          var bestCost = double.infinity;
          var bestPrev = -1;
          for (var p = j - 1; p >= step - 1; p--) {
            final prevCost = dp[step - 1][p];
            if (!prevCost.isFinite) continue;
            final nodeP = candIndices[p];
            final stageEffort = effort[nodeJ] - effort[nodeP];
            if (stageEffort > maxEffort) {
              // Because effort is monotonically non-decreasing as p shrinks,
              // earlier p only produce >= effort.
              break;
            }
            if (stageEffort < minEffort) continue;

            final normDelta = (stageEffort - eTarget) * scale;
            final stageGain = cumGainM[nodeJ] - cumGainM[nodeP];
            final cPenalty = stageGain > heavyClimbThresholdM
                ? heavyClimbPenalty
                : 0.0;
            final total =
                prevCost + normDelta * normDelta - hBonus - wBonus + cPenalty;
            if (total < bestCost) {
              bestCost = total;
              bestPrev = p;
            }
          }
          dp[step][j] = bestCost;
          parent[step][j] = bestPrev;
        }
      }

      if (dp[kCount][m - 1].isFinite) {
        final splitCandIndices = List<int>.filled(kCount + 1, 0);
        var cur = m - 1;
        for (var step = kCount; step >= 1; step--) {
          splitCandIndices[step] = cur;
          cur = parent[step][cur];
        }
        splitCandIndices[0] = 0;
        return [for (final c in splitCandIndices) candIndices[c]];
      }
    }

    // Defensive fallback (unreachable since the last window is [0, infinity)).
    return [
      for (var s = 0; s <= kCount; s++)
        candIndices[((s * (m - 1)) / kCount).round()],
    ];
  }

  static ({double lat, double lon, double t}) _projectOntoSegment(
    MultiDayTrackPoint a,
    MultiDayTrackPoint b,
    double pLat,
    double pLon,
  ) {
    final proj = projectPointOnSegment(
      pLat,
      pLon,
      a.lat,
      a.lon,
      b.lat,
      b.lon,
      minCosLat: 0.05,
    );
    return (lat: proj.lat, lon: proj.lon, t: proj.t);
  }

  static double _distanceM(double lat1, double lon1, double lat2, double lon2) {
    final d = SphericalGreatCircle(
      Geographic(lat: lat1, lon: lon1),
    ).distanceTo(Geographic(lat: lat2, lon: lon2));
    return d.isFinite && d > 0 ? d : 0.0;
  }
}
