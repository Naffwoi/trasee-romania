import 'package:flutter/foundation.dart' show immutable;
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;
import 'package:hiiko/util/gpx/activity_segment_classifier.dart'
    show ActivitySegmentSummary;

/// Proportional `[0..1]` tug-of-war share for activity A and activity B.
typedef TugOfWarRatio = ({double ratioA, double ratioB});

/// Deterministic side-by-side comparison metrics and normalized 60-sample
/// elevation curves for two recorded activities (`CK-9`).
@immutable
class ActivityComparisonResult {
  const ActivityComparisonResult({
    required this.distanceAM,
    required this.distanceBM,
    required this.distanceDeltaM,
    required this.gainAM,
    required this.gainBM,
    required this.gainDeltaM,
    required this.lossAM,
    required this.lossBM,
    required this.lossDeltaM,
    required this.topSpeedAKmh,
    required this.topSpeedBKmh,
    required this.topSpeedDeltaKmh,
    required this.activeDurationA,
    required this.activeDurationB,
    required this.activeDurationDelta,
    required this.runsA,
    required this.runsB,
    required this.runsDelta,
    required this.elevationCurveA,
    required this.elevationCurveB,
  });

  final double distanceAM;
  final double distanceBM;

  /// `distanceAM - distanceBM`.
  final double distanceDeltaM;

  final double gainAM;
  final double gainBM;

  /// `gainAM - gainBM`.
  final double gainDeltaM;

  final double lossAM;
  final double lossBM;

  /// `lossAM - lossBM`.
  final double lossDeltaM;

  final double topSpeedAKmh;
  final double topSpeedBKmh;

  /// `topSpeedAKmh - topSpeedBKmh`.
  final double topSpeedDeltaKmh;

  final Duration activeDurationA;
  final Duration activeDurationB;

  /// `activeDurationA - activeDurationB`.
  final Duration activeDurationDelta;

  final int runsA;
  final int runsB;

  /// `runsA - runsB`.
  final int runsDelta;

  /// 60 elevation samples resampled across `[0%..100%]` of activity A.
  final List<double> elevationCurveA;

  /// 60 elevation samples resampled across `[0%..100%]` of activity B.
  final List<double> elevationCurveB;

  TugOfWarRatio get distanceRatios =>
      ActivityCompareEngine.tugOfWarRatios(distanceAM, distanceBM);

  TugOfWarRatio get gainRatios =>
      ActivityCompareEngine.tugOfWarRatios(gainAM, gainBM);

  TugOfWarRatio get lossRatios =>
      ActivityCompareEngine.tugOfWarRatios(lossAM, lossBM);

  TugOfWarRatio get topSpeedRatios =>
      ActivityCompareEngine.tugOfWarRatios(topSpeedAKmh, topSpeedBKmh);

  TugOfWarRatio get activeDurationRatios =>
      ActivityCompareEngine.tugOfWarRatios(
        activeDurationA.inSeconds.toDouble(),
        activeDurationB.inSeconds.toDouble(),
      );

  TugOfWarRatio get runsRatios => ActivityCompareEngine.tugOfWarRatios(
    runsA.toDouble(),
    runsB.toDouble(),
  );
}

/// Computes deltas, tug-of-war proportions, and 60-point normalized elevation
/// curves comparing two [HikeSummary] activities (`CK-9`).
class ActivityCompareEngine {
  const ActivityCompareEngine._();

  /// Number of resampled elevation points per activity over `[0%..100%]`.
  static const int kCurveSampleCount = 60;

  /// Computes normalized `[0..1]` tug-of-war shares `(ratioA, ratioB)`.
  ///
  /// Non-finite or negative values are treated as `0.0`. When both inputs are
  /// `0.0`, returns `(ratioA: 0.5, ratioB: 0.5)`.
  static TugOfWarRatio tugOfWarRatios(double a, double b) {
    final safeA = _sanitizeNonNegative(a);
    final safeB = _sanitizeNonNegative(b);
    final sum = safeA + safeB;
    if (sum <= 0.0) {
      return (ratioA: 0.5, ratioB: 0.5);
    }
    final ratioA = (safeA / sum).clamp(0.0, 1.0);
    final ratioB = (safeB / sum).clamp(0.0, 1.0);
    return (ratioA: ratioA, ratioB: ratioB);
  }

  /// Compares [activityA] and [activityB] and produces an
  /// [ActivityComparisonResult] with exact `A - B` deltas and 60-point
  /// distance-normalized elevation curves.
  static ActivityComparisonResult compare(
    HikeSummary activityA,
    HikeSummary activityB, {
    List<double>? elevationProfileA,
    List<double>? elevationProfileB,
    ActivitySegmentSummary? segmentSummaryA,
    ActivitySegmentSummary? segmentSummaryB,
    double? lossAM,
    double? lossBM,
    double? topSpeedAKmh,
    double? topSpeedBKmh,
    Duration? activeDurationA,
    Duration? activeDurationB,
    int? runsA,
    int? runsB,
  }) {
    final distA = _sanitizeNonNegative(activityA.distanceM);
    final distB = _sanitizeNonNegative(activityB.distanceM);

    final gainA = _sanitizeNonNegative(activityA.elevationGainM);
    final gainB = _sanitizeNonNegative(activityB.elevationGainM);

    final resolvedLossA = _resolveLossM(
      explicitLossM: lossAM,
      segmentSummary: segmentSummaryA,
      elevationProfile: elevationProfileA,
      track: activityA.track,
    );
    final resolvedLossB = _resolveLossM(
      explicitLossM: lossBM,
      segmentSummary: segmentSummaryB,
      elevationProfile: elevationProfileB,
      track: activityB.track,
    );

    final resolvedSpeedA = _resolveTopSpeedKmh(
      explicitSpeedKmh: topSpeedAKmh,
      segmentSummary: segmentSummaryA,
    );
    final resolvedSpeedB = _resolveTopSpeedKmh(
      explicitSpeedKmh: topSpeedBKmh,
      segmentSummary: segmentSummaryB,
    );

    final resolvedDurA = _resolveActiveDuration(
      explicitDuration: activeDurationA,
      segmentSummary: segmentSummaryA,
      durationS: activityA.durationS,
    );
    final resolvedDurB = _resolveActiveDuration(
      explicitDuration: activeDurationB,
      segmentSummary: segmentSummaryB,
      durationS: activityB.durationS,
    );

    final resolvedRunsA = _resolveRuns(
      explicitRuns: runsA,
      segmentSummary: segmentSummaryA,
    );
    final resolvedRunsB = _resolveRuns(
      explicitRuns: runsB,
      segmentSummary: segmentSummaryB,
    );

    final curveA = buildNormalizedElevationCurve(
      activityA,
      elevationProfile: elevationProfileA,
    );
    final curveB = buildNormalizedElevationCurve(
      activityB,
      elevationProfile: elevationProfileB,
    );

    return ActivityComparisonResult(
      distanceAM: distA,
      distanceBM: distB,
      distanceDeltaM: distA - distB,
      gainAM: gainA,
      gainBM: gainB,
      gainDeltaM: gainA - gainB,
      lossAM: resolvedLossA,
      lossBM: resolvedLossB,
      lossDeltaM: resolvedLossA - resolvedLossB,
      topSpeedAKmh: resolvedSpeedA,
      topSpeedBKmh: resolvedSpeedB,
      topSpeedDeltaKmh: resolvedSpeedA - resolvedSpeedB,
      activeDurationA: resolvedDurA,
      activeDurationB: resolvedDurB,
      activeDurationDelta: resolvedDurA - resolvedDurB,
      runsA: resolvedRunsA,
      runsB: resolvedRunsB,
      runsDelta: resolvedRunsA - resolvedRunsB,
      elevationCurveA: curveA,
      elevationCurveB: curveB,
    );
  }

  /// Extracts or synthesizes a `[0%..100%]` elevation curve of length
  /// [sampleCount] (default `60`) for [hike].
  static List<double> buildNormalizedElevationCurve(
    HikeSummary hike, {
    List<double>? elevationProfile,
    int sampleCount = kCurveSampleCount,
  }) {
    if (sampleCount <= 0) return const <double>[];

    if (elevationProfile != null) {
      final clean = elevationProfile.where((e) => e.isFinite).toList();
      if (clean.isNotEmpty) {
        return resampleElevationList(
          clean,
          sampleCount: sampleCount,
          fallbackGainM: _sanitizeNonNegative(hike.elevationGainM),
        );
      }
    }

    final trackWithEle = <({double lat, double lon, double ele})>[];
    for (final pt in hike.track) {
      final ele = pt.$3;
      if (pt.$1.isFinite && pt.$2.isFinite && ele != null && ele.isFinite) {
        trackWithEle.add((lat: pt.$1, lon: pt.$2, ele: ele));
      }
    }

    final fallbackGain = _sanitizeNonNegative(hike.elevationGainM);

    if (trackWithEle.isEmpty) {
      if (fallbackGain > 0.0) {
        return resampleElevationList(
          <double>[0.0, fallbackGain],
          sampleCount: sampleCount,
        );
      }
      return List<double>.unmodifiable(List<double>.filled(sampleCount, 0.0));
    }

    if (trackWithEle.length == 1) {
      final base = trackWithEle.first.ele;
      if (fallbackGain > 0.0) {
        return resampleElevationList(
          <double>[base, base + fallbackGain],
          sampleCount: sampleCount,
        );
      }
      return List<double>.unmodifiable(List<double>.filled(sampleCount, base));
    }

    final cumulativeDist = List<double>.filled(trackWithEle.length, 0.0);
    for (var i = 1; i < trackWithEle.length; i++) {
      final prev = trackWithEle[i - 1];
      final curr = trackWithEle[i];
      cumulativeDist[i] =
          cumulativeDist[i - 1] +
          haversineMeters(prev.lat, prev.lon, curr.lat, curr.lon);
    }

    final totalDist = cumulativeDist.last;
    if (totalDist <= 0.0) {
      return resampleElevationList(
        trackWithEle.map((p) => p.ele).toList(growable: false),
        sampleCount: sampleCount,
        fallbackGainM: fallbackGain,
      );
    }

    final sampled = List<double>.filled(sampleCount, trackWithEle.first.ele);
    var segIdx = 0;
    for (var i = 0; i < sampleCount; i++) {
      final fraction = sampleCount == 1 ? 0.0 : i / (sampleCount - 1);
      final targetDist = fraction * totalDist;
      while (segIdx < trackWithEle.length - 2 &&
          cumulativeDist[segIdx + 1] < targetDist) {
        segIdx++;
      }
      final d0 = cumulativeDist[segIdx];
      final d1 = cumulativeDist[segIdx + 1];
      final span = d1 - d0;
      final t = span > 0.0 ? ((targetDist - d0) / span).clamp(0.0, 1.0) : 0.0;
      final e0 = trackWithEle[segIdx].ele;
      final e1 = trackWithEle[segIdx + 1].ele;
      sampled[i] = e0 + (e1 - e0) * t;
    }

    return List<double>.unmodifiable(sampled);
  }

  /// Linearly resamples a raw list of finite [elevations] into [sampleCount]
  /// evenly spaced points across `[0%..100%]`.
  static List<double> resampleElevationList(
    List<double> elevations, {
    int sampleCount = kCurveSampleCount,
    double fallbackGainM = 0.0,
  }) {
    if (sampleCount <= 0) return const <double>[];
    final clean = elevations.where((e) => e.isFinite).toList(growable: false);
    if (clean.isEmpty) {
      final safeGain = _sanitizeNonNegative(fallbackGainM);
      if (safeGain > 0.0) {
        return resampleElevationList(
          <double>[0.0, safeGain],
          sampleCount: sampleCount,
        );
      }
      return List<double>.unmodifiable(List<double>.filled(sampleCount, 0.0));
    }
    if (clean.length == 1) {
      final base = clean.first;
      final safeGain = _sanitizeNonNegative(fallbackGainM);
      if (safeGain > 0.0) {
        return resampleElevationList(
          <double>[base, base + safeGain],
          sampleCount: sampleCount,
        );
      }
      return List<double>.unmodifiable(List<double>.filled(sampleCount, base));
    }
    if (sampleCount == 1) {
      return List<double>.unmodifiable(<double>[clean.first]);
    }

    final result = List<double>.filled(sampleCount, clean.first);
    final lastIdx = clean.length - 1;
    for (var i = 0; i < sampleCount; i++) {
      final pos = (i / (sampleCount - 1)) * lastIdx;
      final low = pos.floor().clamp(0, lastIdx);
      final high = pos.ceil().clamp(0, lastIdx);
      final t = pos - low;
      result[i] = clean[low] + (clean[high] - clean[low]) * t;
    }
    return List<double>.unmodifiable(result);
  }

  static double _sanitizeNonNegative(double value) =>
      value.isFinite && value > 0.0 ? value : 0.0;

  static double _resolveLossM({
    required double? explicitLossM,
    required ActivitySegmentSummary? segmentSummary,
    required List<double>? elevationProfile,
    required List<(double lat, double lon, double? ele)> track,
  }) {
    if (explicitLossM != null && explicitLossM.isFinite && explicitLossM >= 0) {
      return explicitLossM;
    }
    if (segmentSummary != null) {
      if (segmentSummary.segments.isNotEmpty) {
        var total = 0.0;
        for (final seg in segmentSummary.segments) {
          if (seg.elevationLossM.isFinite && seg.elevationLossM > 0) {
            total += seg.elevationLossM;
          }
        }
        return total;
      }
      if (segmentSummary.totalRunDescentM.isFinite &&
          segmentSummary.totalRunDescentM > 0) {
        return segmentSummary.totalRunDescentM;
      }
    }
    if (elevationProfile != null && elevationProfile.length >= 2) {
      return _sumElevationDrops(
        elevationProfile.where((e) => e.isFinite),
      );
    }
    return _sumElevationDrops(
      track.map((pt) => pt.$3).whereType<double>().where((e) => e.isFinite),
    );
  }

  static double _sumElevationDrops(Iterable<double> elevations) {
    double? prev;
    var loss = 0.0;
    for (final ele in elevations) {
      if (prev != null && ele < prev) {
        loss += prev - ele;
      }
      prev = ele;
    }
    return loss;
  }

  static double _resolveTopSpeedKmh({
    required double? explicitSpeedKmh,
    required ActivitySegmentSummary? segmentSummary,
  }) {
    if (explicitSpeedKmh != null &&
        explicitSpeedKmh.isFinite &&
        explicitSpeedKmh >= 0) {
      return explicitSpeedKmh;
    }
    if (segmentSummary != null &&
        segmentSummary.topSpeedKmh.isFinite &&
        segmentSummary.topSpeedKmh >= 0) {
      return segmentSummary.topSpeedKmh;
    }
    return 0.0;
  }

  static Duration _resolveActiveDuration({
    required Duration? explicitDuration,
    required ActivitySegmentSummary? segmentSummary,
    required double? durationS,
  }) {
    if (explicitDuration != null && explicitDuration >= Duration.zero) {
      return explicitDuration;
    }
    if (segmentSummary != null &&
        segmentSummary.activeDuration > Duration.zero) {
      return segmentSummary.activeDuration;
    }
    if (durationS != null && durationS.isFinite && durationS > 0.0) {
      return Duration(seconds: durationS.round());
    }
    return Duration.zero;
  }

  static int _resolveRuns({
    required int? explicitRuns,
    required ActivitySegmentSummary? segmentSummary,
  }) {
    if (explicitRuns != null && explicitRuns >= 0) {
      return explicitRuns;
    }
    if (segmentSummary != null && segmentSummary.runCount >= 0) {
      return segmentSummary.runCount;
    }
    return 0;
  }
}
