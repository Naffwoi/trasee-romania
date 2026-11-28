import 'dart:math' as math;

import 'package:gpx/gpx.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show NavTrackPoint, extractNavTrackPoints;
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ClimbsAutoSwitchMode;

export 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ClimbsAutoSwitchMode;

/// Categorized climb/descent severity derived from length and steepness (`CJ-11`).
enum ClimbDifficultyGrade { easy, moderate, hard, alpine }

/// A detected sustained climb (or descent when `isDescent == true`) along a
/// trail (`DJ-12`, `CJ-11`).
class DetectedClimbSegment {
  const DetectedClimbSegment({
    required this.index,
    required this.startDistanceM,
    required this.endDistanceM,
    required this.lengthM,
    required this.elevationGainM,
    required this.avgGradePct,
    required this.maxGradePct,
    required this.score,
    required this.grade,
    required this.isDescent,
    this.points = const <NavTrackPoint>[],
  });

  /// 1-based index across the detected segment list.
  final int index;
  final double startDistanceM;
  final double endDistanceM;
  final double lengthM;

  /// Cumulative vertical gain along this segment (or vertical drop when
  /// [isDescent] is `true`).
  final double elevationGainM;

  /// Positive steepness magnitude in percent (`|netEleDelta| / lengthM * 100`).
  final double avgGradePct;

  /// Peak smoothed step steepness magnitude in percent within this segment.
  final double maxGradePct;

  /// Difficulty score `lengthM * pow(avgGradePct, 1.5)`.
  final double score;
  final ClimbDifficultyGrade grade;
  final bool isDescent;

  /// Optional smoothed track points spanning `[startDistanceM, endDistanceM]`
  /// used for sparkline rendering and non-linear remaining ascent calculation.
  final List<NavTrackPoint> points;

  DetectedClimbSegment copyWith({int? index}) => DetectedClimbSegment(
    index: index ?? this.index,
    startDistanceM: startDistanceM,
    endDistanceM: endDistanceM,
    lengthM: lengthM,
    elevationGainM: elevationGainM,
    avgGradePct: avgGradePct,
    maxGradePct: maxGradePct,
    score: score,
    grade: grade,
    isDescent: isDescent,
    points: points,
  );
}

/// Live user progress within an active [DetectedClimbSegment].
class ActiveClimbProgress {
  const ActiveClimbProgress({
    required this.segment,
    required this.climbIndex,
    required this.totalClimbs,
    required this.progress,
    required this.remainingDistanceM,
    required this.remainingAscentM,
    required this.coveredDistanceM,
  });

  final DetectedClimbSegment segment;

  /// 1-based ordinal among segments of the same direction (`isDescent`).
  final int climbIndex;

  /// Total count of segments of the same direction (`isDescent`).
  final int totalClimbs;

  /// Normalized progress in `[0.0, 1.0]`.
  final double progress;
  final double remainingDistanceM;
  final double remainingAscentM;
  final double coveredDistanceM;
}

/// Result of evaluating auto-switch behavior when entering or traversing
/// climb/descent segments (`ClimbsAutoSwitchMode`).
class ClimbAutoSwitchResult {
  const ClimbAutoSwitchResult({
    required this.shouldOpenClimbView,
    this.triggeredSegment,
    this.activeClimb,
  });

  final bool shouldOpenClimbView;
  final DetectedClimbSegment? triggeredSegment;
  final ActiveClimbProgress? activeClimb;
}

/// Waypoint ahead of the user's current along-track position.
class UpcomingWaypoint {
  const UpcomingWaypoint({
    required this.waypoint,
    required this.distanceFromStartM,
    required this.distanceAheadM,
  });

  final Waypoint waypoint;
  final double distanceFromStartM;
  final double distanceAheadM;
}

class _IndexRun {
  const _IndexRun(this.startIdx, this.endIdx);

  final int startIdx;
  final int endIdx;
}

/// Detects sustained climbs (and optional descents) from smoothed
/// [NavTrackPoint] samples, tracks live progress, evaluates auto-drawer
/// triggers, and lists upcoming waypoints (`DJ-12`, `CJ-11`).
class ClimbSegmentDetector {
  const ClimbSegmentDetector();

  static const double minSequenceGradePct = 3.0;
  static const double maxMergeDescentM = 20.0;
  static const double maxMergeGapM = 150.0;
  static const double minClimbLengthM = 400.0;
  static const double minClimbGainM = 80.0;
  static const double minAvgGradePct = 5.0;

  static const double easyScoreThreshold = 15000.0;
  static const double moderateScoreThreshold = 45000.0;
  static const double hardScoreThreshold = 110000.0;

  /// Computes climb difficulty score `lengthM * pow(avgGradePct, 1.5)`.
  static double computeScore(double lengthM, double avgGradePct) {
    if (!lengthM.isFinite ||
        !avgGradePct.isFinite ||
        lengthM <= 0 ||
        avgGradePct <= 0) {
      return 0.0;
    }
    return lengthM * math.pow(avgGradePct, 1.5);
  }

  /// Maps a climb [score] into [ClimbDifficultyGrade] tiers (`CJ-11`).
  static ClimbDifficultyGrade classifyScore(double score) {
    if (!score.isFinite || score < easyScoreThreshold) {
      return ClimbDifficultyGrade.easy;
    }
    if (score < moderateScoreThreshold) return ClimbDifficultyGrade.moderate;
    if (score < hardScoreThreshold) return ClimbDifficultyGrade.hard;
    return ClimbDifficultyGrade.alpine;
  }

  /// Detects sustained climbs (and descents when [includeDescents] is `true`)
  /// over smoothed [points].
  static List<DetectedClimbSegment> detect(
    List<NavTrackPoint> points, {
    bool includeDescents = false,
    double minSequenceGradePct = ClimbSegmentDetector.minSequenceGradePct,
    double maxMergeDescentM = ClimbSegmentDetector.maxMergeDescentM,
    double maxMergeGapM = ClimbSegmentDetector.maxMergeGapM,
    double minLengthM = ClimbSegmentDetector.minClimbLengthM,
    double minElevationGainM = ClimbSegmentDetector.minClimbGainM,
    double minAvgGradePct = ClimbSegmentDetector.minAvgGradePct,
  }) {
    final clean = _sanitizePoints(points);
    if (clean.length < 2) return const <DetectedClimbSegment>[];

    final segments = <DetectedClimbSegment>[
      ..._detectDirectional(
        cleanPoints: clean,
        isDescent: false,
        minSequenceGradePct: minSequenceGradePct,
        maxMergeCounterMoveM: maxMergeDescentM,
        maxMergeGapM: maxMergeGapM,
        minLengthM: minLengthM,
        minVerticalM: minElevationGainM,
        minAvgGradePct: minAvgGradePct,
      ),
      if (includeDescents)
        ..._detectDirectional(
          cleanPoints: clean,
          isDescent: true,
          minSequenceGradePct: minSequenceGradePct,
          maxMergeCounterMoveM: maxMergeDescentM,
          maxMergeGapM: maxMergeGapM,
          minLengthM: minLengthM,
          minVerticalM: minElevationGainM,
          minAvgGradePct: minAvgGradePct,
        ),
    ];

    segments.sort((a, b) {
      final cmp = a.startDistanceM.compareTo(b.startDistanceM);
      if (cmp != 0) return cmp;
      return a.endDistanceM.compareTo(b.endDistanceM);
    });

    return List<DetectedClimbSegment>.unmodifiable([
      for (var i = 0; i < segments.length; i++)
        segments[i].copyWith(index: i + 1),
    ]);
  }

  /// Convenience entry point that extracts smoothed [NavTrackPoint]s from
  /// [gpx] and runs [detect].
  static List<DetectedClimbSegment> detectFromGpx(
    Gpx gpx, {
    bool includeDescents = false,
  }) {
    return detect(
      extractNavTrackPoints(gpx),
      includeDescents: includeDescents,
    );
  }

  /// Returns live progress for the climb/descent containing [alongTrackM], or
  /// `null` when the hiker is outside every segment.
  static ActiveClimbProgress? activeClimbAt(
    List<DetectedClimbSegment> climbs,
    double alongTrackM, {
    bool climbsOnly = false,
  }) {
    if (climbs.isEmpty || !alongTrackM.isFinite) return null;

    final candidates = climbsOnly
        ? climbs.where((c) => !c.isDescent).toList(growable: false)
        : climbs;
    if (candidates.isEmpty) return null;

    DetectedClimbSegment? matched;
    // Prefer half-open [start, end) so touching segments transition cleanly.
    for (final c in candidates) {
      if (alongTrackM >= c.startDistanceM && alongTrackM < c.endDistanceM) {
        matched = c;
        break;
      }
    }
    matched ??= _firstClosedMatch(candidates, alongTrackM);
    if (matched == null) return null;

    final peers = climbs
        .where((c) => c.isDescent == matched!.isDescent)
        .toList(growable: false);
    final peerIdx = peers.indexWhere((c) => c.index == matched!.index);
    final climbIndex = peerIdx >= 0 ? peerIdx + 1 : matched.index;
    final totalClimbs = peers.isNotEmpty ? peers.length : candidates.length;

    final len = matched.lengthM > 0
        ? matched.lengthM
        : math.max(0.0, matched.endDistanceM - matched.startDistanceM);
    final covered = (alongTrackM - matched.startDistanceM).clamp(0.0, len);
    final remainingDist = (matched.endDistanceM - alongTrackM).clamp(0.0, len);
    final progress = len > 0 ? (covered / len).clamp(0.0, 1.0) : 1.0;
    final remainingAscent = _computeRemainingVerticalM(
      matched,
      alongTrackM,
      progress,
    );

    return ActiveClimbProgress(
      segment: matched,
      climbIndex: climbIndex,
      totalClimbs: totalClimbs,
      progress: progress,
      remainingDistanceM: remainingDist,
      remainingAscentM: remainingAscent,
      coveredDistanceM: covered,
    );
  }

  /// Evaluates whether entering a climb/descent at [alongTrackM] should
  /// auto-open the live climb view under [mode], triggering at most once per
  /// segment index in [previouslyTriggeredIndices] without mutating the input
  /// set.
  static ClimbAutoSwitchResult evaluateAutoSwitch(
    ClimbsAutoSwitchMode mode,
    List<DetectedClimbSegment> climbs,
    double alongTrackM,
    Set<int> previouslyTriggeredIndices,
  ) {
    final activeAll = activeClimbAt(climbs, alongTrackM, climbsOnly: false);
    if (mode == ClimbsAutoSwitchMode.off) {
      return ClimbAutoSwitchResult(
        shouldOpenClimbView: false,
        activeClimb: activeAll,
      );
    }

    final climbsOnly = mode == ClimbsAutoSwitchMode.climbsOnly;
    final activeForMode = climbsOnly
        ? activeClimbAt(climbs, alongTrackM, climbsOnly: true)
        : activeAll;
    if (activeForMode == null) {
      return ClimbAutoSwitchResult(
        shouldOpenClimbView: false,
        activeClimb: activeAll,
      );
    }

    final segment = activeForMode.segment;
    if (climbsOnly && segment.isDescent) {
      return ClimbAutoSwitchResult(
        shouldOpenClimbView: false,
        activeClimb: activeAll,
      );
    }

    if (previouslyTriggeredIndices.contains(segment.index)) {
      return ClimbAutoSwitchResult(
        shouldOpenClimbView: false,
        activeClimb: activeForMode,
      );
    }

    return ClimbAutoSwitchResult(
      shouldOpenClimbView: true,
      triggeredSegment: segment,
      activeClimb: activeForMode,
    );
  }

  /// Returns up to [limit] waypoints located ahead of [alongTrackM], ordered
  /// by ascending distance ahead.
  static List<UpcomingWaypoint> upcomingWaypointsAhead(
    List<Waypoint> waypoints,
    double alongTrackM, {
    int limit = 3,
  }) {
    if (waypoints.isEmpty || limit <= 0 || !alongTrackM.isFinite) {
      return const <UpcomingWaypoint>[];
    }

    final effectiveAlong = math.max(0.0, alongTrackM);
    final entries = <UpcomingWaypoint>[];
    for (final wp in waypoints) {
      final dist = wp.distanceFromStart;
      if (dist == null || !dist.isFinite || dist < effectiveAlong) {
        continue;
      }
      entries.add(
        UpcomingWaypoint(
          waypoint: wp,
          distanceFromStartM: dist,
          distanceAheadM: dist - effectiveAlong,
        ),
      );
    }

    entries.sort((a, b) {
      final cmp = a.distanceFromStartM.compareTo(b.distanceFromStartM);
      if (cmp != 0) return cmp;
      return a.waypoint.listKey.compareTo(b.waypoint.listKey);
    });

    if (entries.length <= limit) {
      return List<UpcomingWaypoint>.unmodifiable(entries);
    }
    return List<UpcomingWaypoint>.unmodifiable(entries.take(limit));
  }

  static DetectedClimbSegment? _firstClosedMatch(
    List<DetectedClimbSegment> candidates,
    double alongTrackM,
  ) {
    for (final c in candidates) {
      if (alongTrackM >= c.startDistanceM && alongTrackM <= c.endDistanceM) {
        return c;
      }
    }
    return null;
  }

  static List<NavTrackPoint> _sanitizePoints(List<NavTrackPoint> points) {
    final clean = <NavTrackPoint>[];
    for (final p in points) {
      if (!p.lat.isFinite ||
          !p.lon.isFinite ||
          !p.ele.isFinite ||
          !p.distanceM.isFinite) {
        continue;
      }
      if (clean.isEmpty || p.distanceM - clean.last.distanceM > 0.01) {
        clean.add(p);
      }
    }
    return clean;
  }

  static List<DetectedClimbSegment> _detectDirectional({
    required List<NavTrackPoint> cleanPoints,
    required bool isDescent,
    required double minSequenceGradePct,
    required double maxMergeCounterMoveM,
    required double maxMergeGapM,
    required double minLengthM,
    required double minVerticalM,
    required double minAvgGradePct,
  }) {
    final runs = <_IndexRun>[];
    int? runStart;
    for (var i = 1; i < cleanPoints.length; i++) {
      final dDist = cleanPoints[i].distanceM - cleanPoints[i - 1].distanceM;
      final dEle = cleanPoints[i].ele - cleanPoints[i - 1].ele;
      final directionalGrade = ((isDescent ? -dEle : dEle) / dDist) * 100.0;
      if (directionalGrade >= minSequenceGradePct) {
        runStart ??= i - 1;
      } else if (runStart != null) {
        runs.add(_IndexRun(runStart, i - 1));
        runStart = null;
      }
    }
    if (runStart != null) {
      runs.add(_IndexRun(runStart, cleanPoints.length - 1));
    }

    if (runs.isEmpty) return const <DetectedClimbSegment>[];

    final merged = <_IndexRun>[runs.first];
    for (var i = 1; i < runs.length; i++) {
      final prev = merged.last;
      final next = runs[i];
      final gapM =
          cleanPoints[next.startIdx].distanceM -
          cleanPoints[prev.endIdx].distanceM;
      var counterMoveM = 0.0;
      for (var k = prev.endIdx + 1; k <= next.startIdx; k++) {
        final dEle = cleanPoints[k].ele - cleanPoints[k - 1].ele;
        final counter = isDescent ? dEle : -dEle;
        if (counter > 0) counterMoveM += counter;
      }

      if (gapM < maxMergeGapM && counterMoveM < maxMergeCounterMoveM) {
        merged[merged.length - 1] = _IndexRun(prev.startIdx, next.endIdx);
      } else {
        merged.add(next);
      }
    }

    final results = <DetectedClimbSegment>[];
    for (final run in merged) {
      final startPt = cleanPoints[run.startIdx];
      final endPt = cleanPoints[run.endIdx];
      final lengthM = endPt.distanceM - startPt.distanceM;
      if (lengthM < minLengthM) continue;

      var verticalGainM = 0.0;
      var maxGradePct = 0.0;
      for (var k = run.startIdx + 1; k <= run.endIdx; k++) {
        final dDist = cleanPoints[k].distanceM - cleanPoints[k - 1].distanceM;
        final dEle = cleanPoints[k].ele - cleanPoints[k - 1].ele;
        final directionalDelta = isDescent ? -dEle : dEle;
        if (directionalDelta > 0) verticalGainM += directionalDelta;
        final stepGrade = (directionalDelta / dDist) * 100.0;
        if (stepGrade > maxGradePct) maxGradePct = stepGrade;
      }

      final netDelta = isDescent
          ? (startPt.ele - endPt.ele)
          : (endPt.ele - startPt.ele);
      final avgGradePct = (netDelta / lengthM) * 100.0;
      if (verticalGainM < minVerticalM || avgGradePct < minAvgGradePct) {
        continue;
      }

      if (maxGradePct < avgGradePct) maxGradePct = avgGradePct;
      final score = computeScore(lengthM, avgGradePct);
      results.add(
        DetectedClimbSegment(
          index: results.length + 1,
          startDistanceM: startPt.distanceM,
          endDistanceM: endPt.distanceM,
          lengthM: lengthM,
          elevationGainM: verticalGainM,
          avgGradePct: avgGradePct,
          maxGradePct: maxGradePct,
          score: score,
          grade: classifyScore(score),
          isDescent: isDescent,
          points: List<NavTrackPoint>.unmodifiable(
            cleanPoints.sublist(run.startIdx, run.endIdx + 1),
          ),
        ),
      );
    }

    return results;
  }

  static double _computeRemainingVerticalM(
    DetectedClimbSegment segment,
    double alongTrackM,
    double progress,
  ) {
    if (alongTrackM <= segment.startDistanceM) return segment.elevationGainM;
    if (alongTrackM >= segment.endDistanceM) return 0.0;

    final pts = segment.points;
    if (pts.length < 2) {
      return segment.elevationGainM * (1.0 - progress);
    }

    var remaining = 0.0;
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1];
      final b = pts[i];
      if (b.distanceM <= alongTrackM) continue;
      final dEle = b.ele - a.ele;
      final delta = segment.isDescent ? -dEle : dEle;
      if (delta <= 0) continue;

      if (a.distanceM >= alongTrackM) {
        remaining += delta;
      } else {
        final span = b.distanceM - a.distanceM;
        final frac = span > 0 ? (b.distanceM - alongTrackM) / span : 0.0;
        remaining += delta * frac.clamp(0.0, 1.0);
      }
    }

    return remaining.clamp(0.0, segment.elevationGainM);
  }
}
