import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/valhalla.dart';

/// Sustained steep section detected along a planned route (`I4-1`).
class SteepGradeWarning {
  const SteepGradeWarning({
    required this.startDistanceM,
    required this.endDistanceM,
    required this.lengthM,
    required this.avgGradePct,
  });

  final double startDistanceM;
  final double endDistanceM;
  final double lengthM;
  final double avgGradePct;
}

/// Real-time intelligence metrics for a planned route (`I4-1`).
class RouteIntelligenceReport {
  const RouteIntelligenceReport({
    required this.totalDistanceM,
    required this.elevationGainM,
    required this.elevationLossM,
    this.maxElevationM,
    required this.estimatedDurationSeconds,
    required this.steepWarnings,
    required this.hasAlpineExposure,
  });

  final double totalDistanceM;
  final double elevationGainM;
  final double elevationLossM;
  final double? maxElevationM;
  final int estimatedDurationSeconds;
  final List<SteepGradeWarning> steepWarnings;
  final bool hasAlpineExposure;
}

/// Analyzes planned route geometry and elevations for steep grade warnings
/// (`> 20%` sustained over `>= 400 m`), alpine ridge exposure (`> 1800 m`),
/// and Naismith/Munter moving duration estimates (`I4-1`).
class RouteIntelligenceAnalyzer {
  const RouteIntelligenceAnalyzer._();

  static const double steepGradeThresholdPct = 20.0;
  static const double minSteepLengthM = 400.0;
  static const double alpineExposureThresholdM = 1800.0;

  /// Single source of truth for scaling a baseline route or segment duration
  /// (in seconds) by [paceLevel]. Valhalla `costing_options` stay at baseline
  /// speed so pace is never applied twice.
  static double scaleDurationSeconds(
    double baseDurationSeconds,
    FitnessPaceLevel paceLevel,
  ) {
    if (!baseDurationSeconds.isFinite || baseDurationSeconds <= 0) {
      return 0.0;
    }
    return baseDurationSeconds * paceLevel.durationMultiplier;
  }

  /// Baseline (unscaled) duration for a single [segment], preferring Valhalla's
  /// `durationSeconds` and falling back to [estimateSegmentDurationSeconds].
  static double baselineSegmentDurationSeconds(
    RouteSegment segment, {
    required String travelProfile,
    Map<String, dynamic>? costingOptions,
  }) {
    final raw = segment.durationSeconds;
    if (raw != null && raw > 0) return raw;
    if (segment.polyline.length < 2) return 0.0;
    return estimateSegmentDurationSeconds(
      polyline: segment.polyline,
      travelProfile: travelProfile,
      costingOptions: costingOptions,
    );
  }

  /// Pace-scaled duration for a single [segment], sharing the exact same
  /// [scaleDurationSeconds] path used by [analyzeSegments] and
  /// `RouteAnchorsState`.
  static double scaledSegmentDurationSeconds(
    RouteSegment segment, {
    required String travelProfile,
    Map<String, dynamic>? costingOptions,
    FitnessPaceLevel paceLevel = FitnessPaceLevel.moderate,
  }) => scaleDurationSeconds(
    baselineSegmentDurationSeconds(
      segment,
      travelProfile: travelProfile,
      costingOptions: costingOptions,
    ),
    paceLevel,
  );

  static RouteIntelligenceReport analyzeSegments(
    List<RouteSegment> segments, {
    String travelProfile = 'pedestrian',
    Map<String, dynamic>? costingOptions,
    FitnessPaceLevel paceLevel = FitnessPaceLevel.moderate,
  }) {
    if (segments.isEmpty) {
      return const RouteIntelligenceReport(
        totalDistanceM: 0.0,
        elevationGainM: 0.0,
        elevationLossM: 0.0,
        maxElevationM: null,
        estimatedDurationSeconds: 0,
        steepWarnings: <SteepGradeWarning>[],
        hasAlpineExposure: false,
      );
    }

    final pts = <({double lat, double lon, double? ele})>[];
    var totalValhallaDurationS = 0.0;
    var hasAnyValhallaDuration = false;

    for (final seg in segments) {
      if (seg.durationSeconds != null && seg.durationSeconds! > 0) {
        hasAnyValhallaDuration = true;
      }
      totalValhallaDurationS += baselineSegmentDurationSeconds(
        seg,
        travelProfile: travelProfile,
        costingOptions: costingOptions,
      );

      final elevProfile = seg.elevationProfile;
      final elevs = seg.elevations;
      if (elevProfile != null &&
          elevs != null &&
          elevProfile.length >= 2 &&
          elevProfile.length == elevs.length) {
        for (var i = 0; i < elevProfile.length; i++) {
          if (pts.isNotEmpty &&
              pts.last.lat == elevProfile[i].lat &&
              pts.last.lon == elevProfile[i].lon) {
            continue;
          }
          pts.add((
            lat: elevProfile[i].lat,
            lon: elevProfile[i].lon,
            ele: elevs[i],
          ));
        }
      } else {
        for (final p in seg.polyline) {
          if (pts.isNotEmpty && pts.last.lat == p.lat && pts.last.lon == p.lon) {
            continue;
          }
          pts.add((lat: p.lat, lon: p.lon, ele: null));
        }
      }
    }

    // Recompute exact polyline distance across segments so summary distance
    // matches RouteSegment.distanceMeters even when elevationProfile is sparser.
    var polyDistM = 0.0;
    for (final seg in segments) {
      polyDistM += seg.distanceMeters;
    }

    final report = analyzePoints(
      pts,
      travelProfile: travelProfile,
      overrideTotalDistanceM: polyDistM > 0 ? polyDistM : null,
      valhallaDurationSeconds:
          hasAnyValhallaDuration ? totalValhallaDurationS : null,
      paceLevel: paceLevel,
    );
    return report;
  }

  static RouteIntelligenceReport analyzePoints(
    List<({double lat, double lon, double? ele})> points, {
    String travelProfile = 'pedestrian',
    double? overrideTotalDistanceM,
    double? valhallaDurationSeconds,
    FitnessPaceLevel paceLevel = FitnessPaceLevel.moderate,
  }) {
    if (points.length < 2) {
      final singleEle = points.length == 1 ? points.first.ele : null;
      return RouteIntelligenceReport(
        totalDistanceM: 0.0,
        elevationGainM: 0.0,
        elevationLossM: 0.0,
        maxElevationM: singleEle,
        estimatedDurationSeconds: 0,
        steepWarnings: const <SteepGradeWarning>[],
        hasAlpineExposure:
            singleEle != null && singleEle > alpineExposureThresholdM,
      );
    }

    var cumDistM = 0.0;
    var gainM = 0.0;
    var lossM = 0.0;
    double? maxEleM;

    final warnings = <SteepGradeWarning>[];
    var inSteepRun = false;
    var runStartDist = 0.0;
    var runEndDist = 0.0;
    var runAbsDeltaEle = 0.0;

    void flushSteepRun() {
      if (!inSteepRun) return;
      final runLen = runEndDist - runStartDist;
      if (runLen >= minSteepLengthM && runLen > 0) {
        final avgGrade = (runAbsDeltaEle / runLen) * 100.0;
        if (avgGrade > steepGradeThresholdPct) {
          warnings.add(
            SteepGradeWarning(
              startDistanceM: runStartDist,
              endDistanceM: runEndDist,
              lengthM: runLen,
              avgGradePct: avgGrade,
            ),
          );
        }
      }
      inSteepRun = false;
      runStartDist = 0.0;
      runEndDist = 0.0;
      runAbsDeltaEle = 0.0;
    }

    for (var i = 0; i < points.length; i++) {
      final cur = points[i];
      if (cur.ele != null && cur.ele!.isFinite) {
        if (maxEleM == null || cur.ele! > maxEleM) {
          maxEleM = cur.ele!;
        }
      }
      if (i == 0) continue;

      final prev = points[i - 1];
      final segDist = SphericalGreatCircle(
        Geographic(lat: prev.lat, lon: prev.lon),
      ).distanceTo(Geographic(lat: cur.lat, lon: cur.lon));
      if (!segDist.isFinite || segDist <= 0.0) continue;

      final segStart = cumDistM;
      cumDistM += segDist;

      if (prev.ele != null &&
          cur.ele != null &&
          prev.ele!.isFinite &&
          cur.ele!.isFinite) {
        final dEle = cur.ele! - prev.ele!;
        if (dEle > 0) {
          gainM += dEle;
        } else {
          lossM += -dEle;
        }

        final gradePct = (dEle.abs() / segDist) * 100.0;
        if (gradePct > steepGradeThresholdPct) {
          if (!inSteepRun) {
            inSteepRun = true;
            runStartDist = segStart;
            runEndDist = cumDistM;
            runAbsDeltaEle = dEle.abs();
          } else {
            runEndDist = cumDistM;
            runAbsDeltaEle += dEle.abs();
          }
        } else {
          flushSteepRun();
        }
      } else {
        flushSteepRun();
      }
    }
    flushSteepRun();

    final effectiveDistM = overrideTotalDistanceM ?? cumDistM;
    final isCycling = travelProfile == 'bicycle';
    final double baseEstSec;
    if (valhallaDurationSeconds != null && valhallaDurationSeconds > 0) {
      baseEstSec = valhallaDurationSeconds;
    } else {
      baseEstSec = estimateMountainMovingDurationSeconds(
        distanceMeters: effectiveDistM,
        elevationGainMeters: gainM,
        elevationLossMeters: lossM,
        isCycling: isCycling,
      );
    }
    final estSec = scaleDurationSeconds(baseEstSec, paceLevel).round();

    return RouteIntelligenceReport(
      totalDistanceM: effectiveDistM,
      elevationGainM: gainM,
      elevationLossM: lossM,
      maxElevationM: maxEleM,
      estimatedDurationSeconds: estSec,
      steepWarnings: warnings,
      hasAlpineExposure:
          maxEleM != null && maxEleM > alpineExposureThresholdM,
    );
  }
}
