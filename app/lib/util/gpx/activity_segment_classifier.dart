import 'dart:math' as math;

import 'package:gpx/gpx.dart' hide GpxReader;
import 'package:hiiko/util/gpx/conversion.dart' show haversineMeters;
import 'package:hiiko/util/gpx/gps_track_cropper.dart'
    show GpsTrackCropper, TimedNavTrackPoint;
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ActivitySportMode;

export 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ActivitySportMode;

/// Semantic activity phase detected along a GPS track (`CK-2`, `DK-2`).
enum ActivitySegmentKind {
  ascentHike,
  ascentSkinning,
  descentRun,
  lift,
  pause,
  vehicleDrive;

  /// Whether this phase represents active human-powered movement (excluding
  /// pauses, mechanical lifts, and motorized driving).
  bool get isActive =>
      this != ActivitySegmentKind.pause &&
      this != ActivitySegmentKind.vehicleDrive &&
      this != ActivitySegmentKind.lift;
}

/// Contiguous classified slice of a GPS track (`CK-2`).
///
/// Segment bounds `[startIndex .. endIndex]` are **inclusive** point indices
/// covering edge intervals `(i - 1) -> i`. Across a non-empty summary:
/// - `segments.first.startIndex == 0`
/// - `segments[k + 1].startIndex == segments[k].endIndex`
/// - `segments.last.endIndex == points.length - 1`
/// - Every segment has `endIndex > startIndex` (`>= 2` points), so
///   [GpsTrackCropper.preview] and [GpsTrackCropper.cropGpx] can slice any
///   segment directly without dropping points.
class ClassifiedActivitySegment {
  const ClassifiedActivitySegment({
    required this.id,
    required this.kind,
    required this.startIndex,
    required this.endIndex,
    required this.startDistanceM,
    required this.endDistanceM,
    required this.elevationGainM,
    required this.elevationLossM,
    required this.duration,
    required this.avgSpeedMps,
    required this.maxSpeedMps,
  });

  final String id;
  final ActivitySegmentKind kind;
  final int startIndex;
  final int endIndex;
  final double startDistanceM;
  final double endDistanceM;
  final double elevationGainM;
  final double elevationLossM;
  final Duration duration;
  final double avgSpeedMps;
  final double maxSpeedMps;

  double get distanceM => math.max(0.0, endDistanceM - startDistanceM);
  double get netElevationM => elevationGainM - elevationLossM;

  ClassifiedActivitySegment copyWith({
    String? id,
    ActivitySegmentKind? kind,
    int? startIndex,
    int? endIndex,
    double? startDistanceM,
    double? endDistanceM,
    double? elevationGainM,
    double? elevationLossM,
    Duration? duration,
    double? avgSpeedMps,
    double? maxSpeedMps,
  }) {
    return ClassifiedActivitySegment(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      startIndex: startIndex ?? this.startIndex,
      endIndex: endIndex ?? this.endIndex,
      startDistanceM: startDistanceM ?? this.startDistanceM,
      endDistanceM: endDistanceM ?? this.endDistanceM,
      elevationGainM: elevationGainM ?? this.elevationGainM,
      elevationLossM: elevationLossM ?? this.elevationLossM,
      duration: duration ?? this.duration,
      avgSpeedMps: avgSpeedMps ?? this.avgSpeedMps,
      maxSpeedMps: maxSpeedMps ?? this.maxSpeedMps,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ClassifiedActivitySegment &&
        other.id == id &&
        other.kind == kind &&
        other.startIndex == startIndex &&
        other.endIndex == endIndex &&
        other.startDistanceM == startDistanceM &&
        other.endDistanceM == endDistanceM &&
        other.elevationGainM == elevationGainM &&
        other.elevationLossM == elevationLossM &&
        other.duration == duration &&
        other.avgSpeedMps == avgSpeedMps &&
        other.maxSpeedMps == maxSpeedMps;
  }

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    startIndex,
    endIndex,
    startDistanceM,
    endDistanceM,
    elevationGainM,
    elevationLossM,
    duration,
    avgSpeedMps,
    maxSpeedMps,
  );
}

/// Aggregated telemetry and timeline breakdown for a classified track (`CK-2`).
class ActivitySegmentSummary {
  const ActivitySegmentSummary({
    required this.segments,
    required this.runCount,
    required this.liftCount,
    required this.totalRunDescentM,
    required this.totalAscentM,
    required this.topSpeedKmh,
    required this.activeDuration,
    required this.vehicleDuration,
  });

  static const ActivitySegmentSummary empty = ActivitySegmentSummary(
    segments: <ClassifiedActivitySegment>[],
    runCount: 0,
    liftCount: 0,
    totalRunDescentM: 0.0,
    totalAscentM: 0.0,
    topSpeedKmh: 0.0,
    activeDuration: Duration.zero,
    vehicleDuration: Duration.zero,
  );

  final List<ClassifiedActivitySegment> segments;
  final int runCount;
  final int liftCount;
  final double totalRunDescentM;
  final double totalAscentM;
  final double topSpeedKmh;
  final Duration activeDuration;
  final Duration vehicleDuration;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ActivitySegmentSummary) return false;
    if (other.segments.length != segments.length) return false;
    for (var i = 0; i < segments.length; i++) {
      if (other.segments[i] != segments[i]) return false;
    }
    return other.runCount == runCount &&
        other.liftCount == liftCount &&
        other.totalRunDescentM == totalRunDescentM &&
        other.totalAscentM == totalAscentM &&
        other.topSpeedKmh == topSpeedKmh &&
        other.activeDuration == activeDuration &&
        other.vehicleDuration == vehicleDuration;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(segments),
    runCount,
    liftCount,
    totalRunDescentM,
    totalAscentM,
    topSpeedKmh,
    activeDuration,
    vehicleDuration,
  );
}

/// Deterministic offline classifier separating hike/skinning ascents,
/// ski/snowboard descent runs, mechanical lifts, pauses, and motorized vehicle
/// segments (`CK-2`, `DK-2`).
class ActivitySegmentClassifier {
  const ActivitySegmentClassifier._();

  static const double kPauseMaxSpeedMps = 0.45;
  static const Duration kPauseMinDuration = Duration(seconds: 45);

  static const double kVehicleMinSpeedMps = 9.5;
  static const Duration kVehicleMinDuration = Duration(seconds: 30);
  static const Duration kVehicleMaxStopGap = Duration(seconds: 30);
  static const double kVehicleMaxClimbRatePct = 12.0;
  static const double kVehicleWinterMinGradePct = -8.0;

  static const double kLiftMinSpeedMps = 2.0;
  static const double kLiftMaxSpeedMps = 7.5;
  static const double kLiftMinGainM = 25.0;
  static const double kLiftMinAbsGradePct = 8.0;
  static const double kLiftMinStraightness = 0.92;

  static const double kDescentMinSpeedMps = 3.0;
  static const double kDescentMinDropM = 25.0;
  static const Duration kShortSegmentMergeDuration = Duration(seconds: 15);
  static const double kMaxPlausibleSpeedMps = 55.0;
  static const double kNoTimeMinReversalEleM = 15.0;

  /// Classifies [gpx] by extracting trackpoints via
  /// [GpsTrackCropper.extractTrackPoints] and delegating to [classify].
  static ActivitySegmentSummary classifyFromGpx(
    Gpx gpx, {
    ActivitySportMode sportMode = ActivitySportMode.hiking,
  }) {
    final points = GpsTrackCropper.extractTrackPoints(gpx);
    return classify(points, sportMode: sportMode);
  }

  /// Classifies [points] into contiguous [ClassifiedActivitySegment] spans and
  /// aggregates summary telemetry (`CK-2`).
  static ActivitySegmentSummary classify(
    List<TimedNavTrackPoint> points, {
    ActivitySportMode sportMode = ActivitySportMode.hiking,
  }) {
    final n = points.length;
    if (n < 2) return ActivitySegmentSummary.empty;

    final metrics = _TrackEdgeMetrics.compute(points);
    if (!metrics.hasValidTimestamps) {
      return _classifyWithoutTimestamps(points, metrics);
    }

    final edgeKind = List<ActivitySegmentKind?>.filled(n, null);

    // 1. Motorized vehicle segments (highest priority, even mid-track).
    _markVehicleSegments(points, metrics, edgeKind, sportMode);

    // 2. Sustained stationary pauses.
    _markPauseSegments(metrics, edgeKind);

    // 3. Mechanical lifts (winter snow modes only).
    if (sportMode.isWinterSnow) {
      _markLiftSegments(points, metrics, edgeKind);
    }

    // 4. Ski / snowboard descent runs (winter snow modes only).
    if (sportMode.isWinterSnow) {
      _markDescentRunSegments(points, metrics, edgeKind);
    }

    // 5. Remaining active edges -> ascentSkinning or ascentHike.
    _fillRemainingActiveEdges(points, metrics, edgeKind, sportMode);

    // 6. Group contiguous edges into spans and merge short < 15 s transitions.
    final spans = _buildAndCoalesceSpans(points, metrics, edgeKind);

    final segments = _materializeSegments(
      points,
      metrics,
      spans,
      hasValidTimestamps: true,
    );
    return summarizeSegments(segments, hasValidSpeeds: true);
  }

  /// Aggregates [ActivitySegmentSummary] totals from an ordered list of
  /// classified segments. Also reusable by timeline editors (`CK-3`).
  static ActivitySegmentSummary summarizeSegments(
    List<ClassifiedActivitySegment> segments, {
    bool hasValidSpeeds = true,
  }) {
    var runCount = 0;
    var liftCount = 0;
    var totalRunDescentM = 0.0;
    var totalAscentM = 0.0;
    var topSpeedMps = 0.0;
    var activeDuration = Duration.zero;
    var vehicleDuration = Duration.zero;

    for (final seg in segments) {
      switch (seg.kind) {
        case ActivitySegmentKind.descentRun:
          runCount++;
          totalRunDescentM += seg.elevationLossM;
          totalAscentM += seg.elevationGainM;
          activeDuration += seg.duration;
          if (hasValidSpeeds && seg.maxSpeedMps > topSpeedMps) {
            topSpeedMps = seg.maxSpeedMps;
          }
        case ActivitySegmentKind.ascentHike:
        case ActivitySegmentKind.ascentSkinning:
          totalAscentM += seg.elevationGainM;
          activeDuration += seg.duration;
          if (hasValidSpeeds && seg.maxSpeedMps > topSpeedMps) {
            topSpeedMps = seg.maxSpeedMps;
          }
        case ActivitySegmentKind.lift:
          liftCount++;
        case ActivitySegmentKind.pause:
          break;
        case ActivitySegmentKind.vehicleDrive:
          vehicleDuration += seg.duration;
      }
    }

    return ActivitySegmentSummary(
      segments: List<ClassifiedActivitySegment>.unmodifiable(segments),
      runCount: runCount,
      liftCount: liftCount,
      totalRunDescentM: totalRunDescentM,
      totalAscentM: totalAscentM,
      topSpeedKmh: hasValidSpeeds ? topSpeedMps * 3.6 : 0.0,
      activeDuration: activeDuration,
      vehicleDuration: vehicleDuration,
    );
  }

  static ActivitySegmentSummary _classifyWithoutTimestamps(
    List<TimedNavTrackPoint> points,
    _TrackEdgeMetrics metrics,
  ) {
    final n = points.length;
    final hasAnyEle = points.any((p) => p.hasElevation && p.ele.isFinite);
    if (!hasAnyEle) {
      final seg = _buildSegment(
        id: 'seg_0',
        kind: ActivitySegmentKind.ascentHike,
        firstEdge: 1,
        lastEdge: n - 1,
        points: points,
        metrics: metrics,
        hasValidTimestamps: false,
      );
      return summarizeSegments([seg], hasValidSpeeds: false);
    }

    // Classify edges strictly by vertical direction; tiny reversals (< 15 m)
    // are folded into neighbors so altimeter noise does not fragment climbs.
    final spans = <_EdgeSpan>[];
    var currentKind =
        metrics.edgeDEle[1] < 0
            ? ActivitySegmentKind.descentRun
            : ActivitySegmentKind.ascentHike;
    var startEdge = 1;

    for (var i = 2; i < n; i++) {
      final dEle = metrics.edgeDEle[i];
      final nextKind =
          dEle == 0.0
              ? currentKind
              : (dEle < 0
                    ? ActivitySegmentKind.descentRun
                    : ActivitySegmentKind.ascentHike);
      if (nextKind != currentKind) {
        spans.add(_EdgeSpan(startEdge, i - 1, currentKind));
        startEdge = i;
        currentKind = nextKind;
      }
    }
    spans.add(_EdgeSpan(startEdge, n - 1, currentKind));

    // Merge tiny vertical noise reversals (< 15 m) when multiple spans exist.
    var merged = true;
    while (merged && spans.length > 1) {
      merged = false;
      for (var i = 0; i < spans.length; i++) {
        final span = spans[i];
        final dEleAbs =
            (points[span.lastEdge].ele - points[span.firstEdge - 1].ele).abs();
        if (dEleAbs < kNoTimeMinReversalEleM) {
          if (i > 0) {
            spans[i - 1] = _EdgeSpan(
              spans[i - 1].firstEdge,
              span.lastEdge,
              spans[i - 1].kind,
            );
          } else {
            spans[i + 1] = _EdgeSpan(
              span.firstEdge,
              spans[i + 1].lastEdge,
              spans[i + 1].kind,
            );
          }
          spans.removeAt(i);
          _mergeSameKindAdjacentSpans(spans);
          merged = true;
          break;
        }
      }
    }

    final segments = _materializeSegments(
      points,
      metrics,
      spans,
      hasValidTimestamps: false,
    );
    return summarizeSegments(segments, hasValidSpeeds: false);
  }

  static void _markVehicleSegments(
    List<TimedNavTrackPoint> points,
    _TrackEdgeMetrics metrics,
    List<ActivitySegmentKind?> edgeKind,
    ActivitySportMode sportMode,
  ) {
    final n = points.length;

    bool isDriveCandidateEdge(int i, {required bool useRaw}) {
      final speed = useRaw ? metrics.rawSpeed[i] : metrics.smoothSpeed[i];
      if (speed < kVehicleMinSpeedMps || speed > kMaxPlausibleSpeedMps) {
        return false;
      }
      final grade = metrics.localGradePct[i];
      if (grade >= kVehicleMaxClimbRatePct) return false;
      if (sportMode.isWinterSnow && grade <= kVehicleWinterMinGradePct) {
        return false;
      }
      return true;
    }

    // Find candidate runs where smoothed speed hits >= 9.5 m/s.
    final candidates = <_EdgeSpan>[];
    var i = 1;
    while (i < n) {
      if (edgeKind[i] == null && isDriveCandidateEdge(i, useRaw: false)) {
        final start = i;
        while (i < n &&
            edgeKind[i] == null &&
            isDriveCandidateEdge(i, useRaw: false)) {
          i++;
        }
        candidates.add(_EdgeSpan(start, i - 1, ActivitySegmentKind.vehicleDrive));
      } else {
        i++;
      }
    }
    if (candidates.isEmpty) return;

    // Expand boundaries across immediate adjacent edges that satisfy raw speed,
    // compensating for 3-edge window attenuation at sharp road transitions.
    for (var idx = 0; idx < candidates.length; idx++) {
      var first = candidates[idx].firstEdge;
      var last = candidates[idx].lastEdge;
      while (first > 1 &&
          edgeKind[first - 1] == null &&
          isDriveCandidateEdge(first - 1, useRaw: true)) {
        first--;
      }
      while (last + 1 < n &&
          edgeKind[last + 1] == null &&
          isDriveCandidateEdge(last + 1, useRaw: true)) {
        last++;
      }
      candidates[idx] = _EdgeSpan(first, last, ActivitySegmentKind.vehicleDrive);
    }

    // Bridge brief traffic stops <= 30 s between drive legs.
    final bridged = <_EdgeSpan>[candidates.first];
    for (var k = 1; k < candidates.length; k++) {
      final prev = bridged.last;
      final curr = candidates[k];
      if (curr.firstEdge <= prev.lastEdge + 1) {
        bridged[bridged.length - 1] = _EdgeSpan(
          prev.firstEdge,
          math.max(prev.lastEdge, curr.lastEdge),
          ActivitySegmentKind.vehicleDrive,
        );
        continue;
      }
      final gapStart = prev.lastEdge + 1;
      final gapEnd = curr.firstEdge - 1;
      final gapDur = metrics.spanDuration(gapStart, gapEnd);
      if (gapDur <= kVehicleMaxStopGap &&
          _isValidRoadGrade(points, metrics, prev.firstEdge, curr.lastEdge, sportMode)) {
        bridged[bridged.length - 1] = _EdgeSpan(
          prev.firstEdge,
          curr.lastEdge,
          ActivitySegmentKind.vehicleDrive,
        );
      } else {
        bridged.add(curr);
      }
    }

    // Confirm duration >= 30 s and road-compatible overall grade.
    for (final span in bridged) {
      final dur = metrics.spanDuration(span.firstEdge, span.lastEdge);
      if (dur < kVehicleMinDuration) continue;
      if (!_isValidRoadGrade(
        points,
        metrics,
        span.firstEdge,
        span.lastEdge,
        sportMode,
      )) {
        continue;
      }
      // Trim trailing/leading edges whose raw speed wasn't sustained driving
      // (avoid pulling a slow walking edge into the car segment).
      var first = span.firstEdge;
      var last = span.lastEdge;
      while (first < last && metrics.rawSpeed[first] < 7.0) {
        first++;
      }
      while (last > first && metrics.rawSpeed[last] < 7.0) {
        last--;
      }
      if (metrics.spanDuration(first, last) < kVehicleMinDuration) continue;

      final dist = metrics.spanDistance(first, last);
      final sec = metrics.spanDuration(first, last).inMilliseconds / 1000.0;
      if (sec <= 0) continue;
      // Moving average over fast edges must exceed threshold (allows <= 30s stop).
      var fastDist = 0.0;
      var fastSec = 0.0;
      for (var e = first; e <= last; e++) {
        if (metrics.rawSpeed[e] >= 7.0) {
          fastDist += metrics.edgeDistM[e];
          fastSec += metrics.edgeDtSec[e];
        }
      }
      final movingAvg = fastSec > 0 ? fastDist / fastSec : dist / sec;
      if (movingAvg < kVehicleMinSpeedMps) continue;

      for (var e = first; e <= last; e++) {
        edgeKind[e] = ActivitySegmentKind.vehicleDrive;
      }
    }
  }

  static bool _isValidRoadGrade(
    List<TimedNavTrackPoint> points,
    _TrackEdgeMetrics metrics,
    int firstEdge,
    int lastEdge,
    ActivitySportMode sportMode,
  ) {
    final dist = metrics.spanDistance(firstEdge, lastEdge);
    if (dist <= 1.0) return true;
    final dElev = metrics.spanElevationDelta(points, firstEdge, lastEdge);
    final gradePct = (dElev / dist) * 100.0;
    if (gradePct >= kVehicleMaxClimbRatePct) return false;
    if (sportMode.isWinterSnow && gradePct <= kVehicleWinterMinGradePct) {
      return false;
    }
    return true;
  }

  static void _markPauseSegments(
    _TrackEdgeMetrics metrics,
    List<ActivitySegmentKind?> edgeKind,
  ) {
    final n = metrics.pointCount;
    var i = 1;
    while (i < n) {
      if (edgeKind[i] == null && metrics.smoothSpeed[i] < kPauseMaxSpeedMps) {
        final start = i;
        while (i < n &&
            edgeKind[i] == null &&
            metrics.smoothSpeed[i] < kPauseMaxSpeedMps) {
          i++;
        }
        var first = start;
        var last = i - 1;
        while (first > 1 &&
            edgeKind[first - 1] == null &&
            metrics.rawSpeed[first - 1] < kPauseMaxSpeedMps) {
          first--;
        }
        while (last + 1 < n &&
            edgeKind[last + 1] == null &&
            metrics.rawSpeed[last + 1] < kPauseMaxSpeedMps) {
          last++;
        }
        while (first < last && metrics.rawSpeed[first] >= kPauseMaxSpeedMps) {
          first++;
        }
        while (last > first && metrics.rawSpeed[last] >= kPauseMaxSpeedMps) {
          last--;
        }
        final dur = metrics.spanDuration(first, last);
        if (dur >= kPauseMinDuration) {
          final avg = metrics.spanAvgSpeed(first, last);
          if (avg < kPauseMaxSpeedMps) {
            for (var e = first; e <= last; e++) {
              edgeKind[e] = ActivitySegmentKind.pause;
            }
          }
        }
      } else {
        i++;
      }
    }
  }

  static void _markLiftSegments(
    List<TimedNavTrackPoint> points,
    _TrackEdgeMetrics metrics,
    List<ActivitySegmentKind?> edgeKind,
  ) {
    final n = points.length;

    bool isLiftEdge(int i, {required bool useRaw}) {
      final speed = useRaw ? metrics.rawSpeed[i] : metrics.smoothSpeed[i];
      if (speed < kLiftMinSpeedMps || speed > kLiftMaxSpeedMps) return false;
      return metrics.localGradePct[i] >= 5.0 || metrics.edgeDEle[i] > 0;
    }

    var i = 1;
    while (i < n) {
      if (edgeKind[i] == null && isLiftEdge(i, useRaw: false)) {
        final start = i;
        while (i < n &&
            edgeKind[i] == null &&
            isLiftEdge(i, useRaw: false)) {
          i++;
        }
        var first = start;
        var last = i - 1;
        while (first > 1 &&
            edgeKind[first - 1] == null &&
            isLiftEdge(first - 1, useRaw: true)) {
          first--;
        }
        while (last + 1 < n &&
            edgeKind[last + 1] == null &&
            isLiftEdge(last + 1, useRaw: true)) {
          last++;
        }
        while (first < last &&
            (metrics.rawSpeed[first] < kLiftMinSpeedMps ||
                metrics.rawSpeed[first] > kLiftMaxSpeedMps ||
                metrics.edgeDEle[first] <= 0)) {
          first++;
        }
        while (last > first &&
            (metrics.rawSpeed[last] < kLiftMinSpeedMps ||
                metrics.rawSpeed[last] > kLiftMaxSpeedMps ||
                metrics.edgeDEle[last] <= 0)) {
          last--;
        }

        final pathM = metrics.spanDistance(first, last);
        final avgSpeed = metrics.spanAvgSpeed(first, last);
        final dElev = metrics.spanElevationDelta(points, first, last);
        final gradePct = pathM > 0 ? (dElev / pathM) * 100.0 : 0.0;
        final chordM = haversineMeters(
          points[first - 1].toWpt(),
          points[last].toWpt(),
        );
        final straightness =
            pathM > 0 && chordM.isFinite
                ? (chordM / pathM).clamp(0.0, 1.0)
                : 0.0;

        if (avgSpeed >= kLiftMinSpeedMps &&
            avgSpeed <= kLiftMaxSpeedMps &&
            dElev >= kLiftMinGainM &&
            gradePct.abs() >= kLiftMinAbsGradePct &&
            straightness >= kLiftMinStraightness) {
          for (var e = first; e <= last; e++) {
            edgeKind[e] = ActivitySegmentKind.lift;
          }
        }
      } else {
        i++;
      }
    }
  }

  static void _markDescentRunSegments(
    List<TimedNavTrackPoint> points,
    _TrackEdgeMetrics metrics,
    List<ActivitySegmentKind?> edgeKind,
  ) {
    final n = points.length;

    bool isDescentEdge(int i, {required bool useRaw}) {
      final speed = useRaw ? metrics.rawSpeed[i] : metrics.smoothSpeed[i];
      if (speed < kDescentMinSpeedMps) return false;
      final dEle = metrics.edgeDEle[i];
      return useRaw
          ? (dEle < 0 || metrics.localGradePct[i] <= -2.0)
          : (metrics.localGradePct[i] <= -2.0 || dEle < 0);
    }

    final candidates = <_EdgeSpan>[];
    var i = 1;
    while (i < n) {
      if (edgeKind[i] == null && isDescentEdge(i, useRaw: false)) {
        final start = i;
        while (i < n &&
            edgeKind[i] == null &&
            isDescentEdge(i, useRaw: false)) {
          i++;
        }
        candidates.add(_EdgeSpan(start, i - 1, ActivitySegmentKind.descentRun));
      } else {
        i++;
      }
    }
    if (candidates.isEmpty) return;

    // Expand boundaries across sharp transitions using raw per-edge checks.
    for (var idx = 0; idx < candidates.length; idx++) {
      var first = candidates[idx].firstEdge;
      var last = candidates[idx].lastEdge;
      while (first > 1 &&
          edgeKind[first - 1] == null &&
          isDescentEdge(first - 1, useRaw: true)) {
        first--;
      }
      while (last + 1 < n &&
          edgeKind[last + 1] == null &&
          isDescentEdge(last + 1, useRaw: true)) {
        last++;
      }
      while (first < last &&
          (metrics.rawSpeed[first] < kDescentMinSpeedMps ||
              metrics.edgeDEle[first] > 0)) {
        first++;
      }
      while (last > first &&
          (metrics.rawSpeed[last] < kDescentMinSpeedMps ||
              metrics.edgeDEle[last] > 0)) {
        last--;
      }
      candidates[idx] = _EdgeSpan(first, last, ActivitySegmentKind.descentRun);
    }

    // Coalesce brief < 15 s unclassified flats inside a single ski run.
    final coalesced = <_EdgeSpan>[candidates.first];
    for (var k = 1; k < candidates.length; k++) {
      final prev = coalesced.last;
      final curr = candidates[k];
      if (curr.firstEdge <= prev.lastEdge + 1) {
        coalesced[coalesced.length - 1] = _EdgeSpan(
          prev.firstEdge,
          math.max(prev.lastEdge, curr.lastEdge),
          ActivitySegmentKind.descentRun,
        );
        continue;
      }

      var gapClear = true;
      for (var e = prev.lastEdge + 1; e < curr.firstEdge; e++) {
        if (edgeKind[e] != null) {
          gapClear = false;
          break;
        }
      }
      final gapDur = metrics.spanDuration(prev.lastEdge + 1, curr.firstEdge - 1);
      final gapDEle = metrics.spanElevationDelta(
        points,
        prev.lastEdge + 1,
        curr.firstEdge - 1,
      );
      if (gapClear &&
          gapDur < kShortSegmentMergeDuration &&
          gapDEle < 10.0) {
        coalesced[coalesced.length - 1] = _EdgeSpan(
          prev.firstEdge,
          curr.lastEdge,
          ActivitySegmentKind.descentRun,
        );
      } else {
        coalesced.add(curr);
      }
    }

    for (final span in coalesced) {
      final dElev = metrics.spanElevationDelta(
        points,
        span.firstEdge,
        span.lastEdge,
      );
      final avgSpeed = metrics.spanAvgSpeed(span.firstEdge, span.lastEdge);
      if (dElev <= -kDescentMinDropM && avgSpeed >= kDescentMinSpeedMps) {
        for (var e = span.firstEdge; e <= span.lastEdge; e++) {
          edgeKind[e] = ActivitySegmentKind.descentRun;
        }
      }
    }
  }

  static void _fillRemainingActiveEdges(
    List<TimedNavTrackPoint> points,
    _TrackEdgeMetrics metrics,
    List<ActivitySegmentKind?> edgeKind,
    ActivitySportMode sportMode,
  ) {
    final n = points.length;
    final canSkin =
        sportMode == ActivitySportMode.skiTouring ||
        sportMode == ActivitySportMode.alpineSki;

    var i = 1;
    while (i < n) {
      if (edgeKind[i] == null) {
        final start = i;
        while (i < n && edgeKind[i] == null) {
          i++;
        }
        final end = i - 1;
        final dElev = metrics.spanElevationDelta(points, start, end);
        final avgSpeed = metrics.spanAvgSpeed(start, end);
        final kind =
            (canSkin && dElev > 0 && avgSpeed >= kPauseMaxSpeedMps)
                ? ActivitySegmentKind.ascentSkinning
                : ActivitySegmentKind.ascentHike;
        for (var e = start; e <= end; e++) {
          edgeKind[e] = kind;
        }
      } else {
        i++;
      }
    }
  }

  static List<_EdgeSpan> _buildAndCoalesceSpans(
    List<TimedNavTrackPoint> points,
    _TrackEdgeMetrics metrics,
    List<ActivitySegmentKind?> edgeKind,
  ) {
    final n = points.length;
    final spans = <_EdgeSpan>[];
    var currentKind = edgeKind[1] ?? ActivitySegmentKind.ascentHike;
    var start = 1;

    for (var i = 2; i < n; i++) {
      final kind = edgeKind[i] ?? ActivitySegmentKind.ascentHike;
      if (kind != currentKind) {
        spans.add(_EdgeSpan(start, i - 1, currentKind));
        start = i;
        currentKind = kind;
      }
    }
    spans.add(_EdgeSpan(start, n - 1, currentKind));

    // Merge short < 15 s residual hike/skinning transitions into neighbors when
    // doing so reduces fragmentation without altering pause/lift/vehicle bounds.
    var changed = true;
    while (changed && spans.length > 1) {
      changed = false;
      for (var i = 0; i < spans.length; i++) {
        final span = spans[i];
        if (span.kind != ActivitySegmentKind.ascentHike &&
            span.kind != ActivitySegmentKind.ascentSkinning) {
          continue;
        }
        final dur = metrics.spanDuration(span.firstEdge, span.lastEdge);
        if (dur >= kShortSegmentMergeDuration) continue;

        final prev = i > 0 ? spans[i - 1] : null;
        final next = i + 1 < spans.length ? spans[i + 1] : null;

        if (prev != null && next != null && prev.kind == next.kind) {
          spans[i - 1] = _EdgeSpan(prev.firstEdge, next.lastEdge, prev.kind);
          spans.removeRange(i, i + 2);
          changed = true;
          break;
        }

        final target =
            (prev != null && prev.kind.isActive)
                ? i - 1
                : (next != null && next.kind.isActive ? i + 1 : -1);
        if (target != -1) {
          final targetSpan = spans[target];
          final dEleAbs =
              metrics
                  .spanElevationDelta(points, span.firstEdge, span.lastEdge)
                  .abs();
          if (targetSpan.kind == ActivitySegmentKind.ascentHike ||
              targetSpan.kind == ActivitySegmentKind.ascentSkinning ||
              dEleAbs < 5.0) {
            final lo = math.min(span.firstEdge, targetSpan.firstEdge);
            final hi = math.max(span.lastEdge, targetSpan.lastEdge);
            spans[target] = _EdgeSpan(lo, hi, targetSpan.kind);
            spans.removeAt(i);
            _mergeSameKindAdjacentSpans(spans);
            changed = true;
            break;
          }
        }
      }
    }

    _mergeSameKindAdjacentSpans(spans);
    return spans;
  }

  static void _mergeSameKindAdjacentSpans(List<_EdgeSpan> spans) {
    for (var i = spans.length - 1; i > 0; i--) {
      if (spans[i].kind == spans[i - 1].kind) {
        spans[i - 1] = _EdgeSpan(
          spans[i - 1].firstEdge,
          spans[i].lastEdge,
          spans[i - 1].kind,
        );
        spans.removeAt(i);
      }
    }
  }

  static List<ClassifiedActivitySegment> _materializeSegments(
    List<TimedNavTrackPoint> points,
    _TrackEdgeMetrics metrics,
    List<_EdgeSpan> spans, {
    required bool hasValidTimestamps,
  }) {
    return List<ClassifiedActivitySegment>.generate(spans.length, (idx) {
      final span = spans[idx];
      return _buildSegment(
        id: 'seg_$idx',
        kind: span.kind,
        firstEdge: span.firstEdge,
        lastEdge: span.lastEdge,
        points: points,
        metrics: metrics,
        hasValidTimestamps: hasValidTimestamps,
      );
    }, growable: false);
  }

  static ClassifiedActivitySegment _buildSegment({
    required String id,
    required ActivitySegmentKind kind,
    required int firstEdge,
    required int lastEdge,
    required List<TimedNavTrackPoint> points,
    required _TrackEdgeMetrics metrics,
    required bool hasValidTimestamps,
  }) {
    final startIndex = firstEdge - 1;
    final endIndex = lastEdge;

    var gainM = 0.0;
    var lossM = 0.0;
    double? lastCommittedEle;

    for (var i = startIndex; i <= endIndex; i++) {
      final p = points[i];
      if (p.hasElevation && p.ele.isFinite) {
        if (lastCommittedEle == null) {
          lastCommittedEle = p.ele;
        } else {
          final delta = p.ele - lastCommittedEle;
          if (delta.abs() >= GpsTrackCropper.kElevationHysteresisM) {
            if (delta > 0) {
              gainM += delta;
            } else {
              lossM += -delta;
            }
            lastCommittedEle = p.ele;
          }
        }
      }
    }

    final duration =
        hasValidTimestamps
            ? metrics.spanDuration(firstEdge, lastEdge)
            : Duration.zero;
    final avgSpeedMps =
        hasValidTimestamps ? metrics.spanAvgSpeed(firstEdge, lastEdge) : 0.0;

    var maxSpeedMps = 0.0;
    if (hasValidTimestamps) {
      for (var e = firstEdge; e <= lastEdge; e++) {
        // Smooth within [firstEdge .. lastEdge] so an adjacent vehicleDrive
        // segment cannot bleed its speed into a neighboring run's top speed.
        final s = metrics.smoothedEdgeSpeed(
          e,
          minEdge: firstEdge,
          maxEdge: lastEdge,
        );
        if (s > maxSpeedMps &&
            s <= ActivitySegmentClassifier.kMaxPlausibleSpeedMps) {
          maxSpeedMps = s;
        }
      }
    }

    return ClassifiedActivitySegment(
      id: id,
      kind: kind,
      startIndex: startIndex,
      endIndex: endIndex,
      startDistanceM: metrics.cumDistM[startIndex],
      endDistanceM: metrics.cumDistM[endIndex],
      elevationGainM: gainM,
      elevationLossM: lossM,
      duration: duration,
      avgSpeedMps: avgSpeedMps,
      maxSpeedMps: maxSpeedMps,
    );
  }
}

class _EdgeSpan {
  const _EdgeSpan(this.firstEdge, this.lastEdge, this.kind);

  final int firstEdge;
  final int lastEdge;
  final ActivitySegmentKind kind;
}

class _TrackEdgeMetrics {
  const _TrackEdgeMetrics({
    required this.pointCount,
    required this.hasValidTimestamps,
    required this.cumDistM,
    required this.edgeDistM,
    required this.edgeDtSec,
    required this.edgeDEle,
    required this.rawSpeed,
    required this.smoothSpeed,
    required this.localGradePct,
  });

  final int pointCount;
  final bool hasValidTimestamps;
  final List<double> cumDistM;
  final List<double> edgeDistM;
  final List<double> edgeDtSec;
  final List<double> edgeDEle;
  final List<double> rawSpeed;
  final List<double> smoothSpeed;
  final List<double> localGradePct;

  static _TrackEdgeMetrics compute(List<TimedNavTrackPoint> points) {
    final n = points.length;
    final cumDistM = List<double>.filled(n, 0.0);
    final edgeDistM = List<double>.filled(n, 0.0);
    final edgeDtSec = List<double>.filled(n, 0.0);
    final edgeDEle = List<double>.filled(n, 0.0);
    final rawSpeed = List<double>.filled(n, 0.0);

    cumDistM[0] = points[0].distanceM.isFinite ? points[0].distanceM : 0.0;
    var validTimedEdges = 0;

    for (var i = 1; i < n; i++) {
      final prev = points[i - 1];
      final curr = points[i];

      var d = haversineMeters(prev.toWpt(), curr.toWpt());
      if (!d.isFinite) {
        final fallback = curr.distanceM - prev.distanceM;
        d = fallback.isFinite && fallback > 0 ? fallback : 0.0;
      }
      edgeDistM[i] = d;
      cumDistM[i] = cumDistM[i - 1] + d;

      if (prev.hasElevation &&
          curr.hasElevation &&
          prev.ele.isFinite &&
          curr.ele.isFinite) {
        edgeDEle[i] = curr.ele - prev.ele;
      }

      final tPrev = prev.time;
      final tCurr = curr.time;
      if (tPrev != null && tCurr != null) {
        final dt = tCurr.difference(tPrev).inMilliseconds / 1000.0;
        if (dt > 0) {
          edgeDtSec[i] = dt;
          rawSpeed[i] = d / dt;
          validTimedEdges++;
        }
      }
    }

    final hasValidTimestamps = validTimedEdges >= 2;
    final smoothSpeed = List<double>.filled(n, 0.0);
    final localGradePct = List<double>.filled(n, 0.0);

    for (var i = 1; i < n; i++) {
      final lo = math.max(1, i - 1);
      final hi = math.min(n - 1, i + 1);
      var winDist = 0.0;
      var winDEle = 0.0;
      for (var k = lo; k <= hi; k++) {
        winDist += edgeDistM[k];
        winDEle += edgeDEle[k];
      }

      if (winDist > 0.5) {
        localGradePct[i] = (winDEle / winDist) * 100.0;
      }

      if (hasValidTimestamps) {
        smoothSpeed[i] = _computeSmoothedSpeed(
          edgeDistM,
          edgeDtSec,
          rawSpeed,
          i,
          1,
          n - 1,
        );
      }
    }

    return _TrackEdgeMetrics(
      pointCount: n,
      hasValidTimestamps: hasValidTimestamps,
      cumDistM: cumDistM,
      edgeDistM: edgeDistM,
      edgeDtSec: edgeDtSec,
      edgeDEle: edgeDEle,
      rawSpeed: rawSpeed,
      smoothSpeed: smoothSpeed,
      localGradePct: localGradePct,
    );
  }

  double smoothedEdgeSpeed(int index, {int minEdge = 1, int? maxEdge}) {
    return _computeSmoothedSpeed(
      edgeDistM,
      edgeDtSec,
      rawSpeed,
      index,
      minEdge,
      maxEdge ?? (pointCount - 1),
    );
  }

  static double _computeSmoothedSpeed(
    List<double> edgeDistM,
    List<double> edgeDtSec,
    List<double> rawSpeed,
    int i,
    int minEdge,
    int maxEdge,
  ) {
    final lo = math.max(minEdge, i - 1);
    final hi = math.min(maxEdge, i + 1);
    var winDist = 0.0;
    var winDt = 0.0;
    for (var k = lo; k <= hi; k++) {
      winDist += edgeDistM[k];
      winDt += edgeDtSec[k];
    }
    final meanSpeed = winDt > 0 ? winDist / winDt : 0.0;
    if (i > minEdge && i < maxEdge) {
      final a = rawSpeed[i - 1];
      final b = rawSpeed[i];
      final c = rawSpeed[i + 1];
      final med = _median3(a, b, c);
      final max3 = math.max(a, math.max(b, c));
      // Suppress isolated single-edge GPS teleport glitches.
      return max3 > 2.5 * math.max(med, 1.0) ? med : meanSpeed;
    }
    return meanSpeed;
  }

  double spanDistance(int firstEdge, int lastEdge) {
    if (lastEdge < firstEdge) return 0.0;
    return math.max(0.0, cumDistM[lastEdge] - cumDistM[firstEdge - 1]);
  }

  Duration spanDuration(int firstEdge, int lastEdge) {
    if (lastEdge < firstEdge) return Duration.zero;
    var sec = 0.0;
    for (var e = firstEdge; e <= lastEdge; e++) {
      sec += edgeDtSec[e];
    }
    return Duration(milliseconds: (sec * 1000.0).round());
  }

  double spanAvgSpeed(int firstEdge, int lastEdge) {
    if (lastEdge < firstEdge) return 0.0;
    var sec = 0.0;
    for (var e = firstEdge; e <= lastEdge; e++) {
      sec += edgeDtSec[e];
    }
    if (sec <= 0) return 0.0;
    return spanDistance(firstEdge, lastEdge) / sec;
  }

  double spanElevationDelta(
    List<TimedNavTrackPoint> points,
    int firstEdge,
    int lastEdge,
  ) {
    if (lastEdge < firstEdge) return 0.0;
    final start = points[firstEdge - 1];
    final end = points[lastEdge];
    if (start.hasElevation &&
        end.hasElevation &&
        start.ele.isFinite &&
        end.ele.isFinite) {
      return end.ele - start.ele;
    }
    var sum = 0.0;
    for (var e = firstEdge; e <= lastEdge; e++) {
      sum += edgeDEle[e];
    }
    return sum;
  }

  static double _median3(double a, double b, double c) {
    if ((a >= b && a <= c) || (a <= b && a >= c)) return a;
    if ((b >= a && b <= c) || (b <= a && b >= c)) return b;
    return c;
  }
}

extension on TimedNavTrackPoint {
  Wpt toWpt() => Wpt(lat: lat, lon: lon);
}
