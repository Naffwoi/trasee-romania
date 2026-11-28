import 'dart:math' as math;

import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/util/gpx/conversion.dart' show parseGpxSafely;
import 'package:hiiko/util/navigation/alternate_route_detector.dart'
    show AlternateRouteDetector, destinationNameFromTrailName;
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show EtaCalculator, NavTrackPoint, extractNavTrackPoints;
import 'package:hiiko/util/navigation/trail_switch_route.dart'
    show TrackProjection, projectOntoTrack, trailTailFrom;

/// 3-state machine for calm path-change detection onto another catalog trail
/// (`RD4-4` / D4).
enum PathChangeStage { onRoute, maybeOtherPath, prompt }

/// Proposal surfaced when the hiker has consistently walked along another
/// catalog trail and crossed the RD4-4 confirmation thresholds.
class PathChangeProposal {
  const PathChangeProposal({
    required this.trail,
    required this.destinationName,
    required this.estimatedRemaining,
    required this.extraMinutes,
    required this.previewPoints,
  });

  final Trail trail;
  final String destinationName;
  final Duration estimatedRemaining;
  final int extraMinutes;
  final List<NavTrackPoint> previewPoints;
}

/// Immutable snapshot of [PathChangeStateMachine] state.
class PathChangeSnapshot {
  const PathChangeSnapshot({
    required this.stage,
    this.candidateTrailId,
    this.consecutiveFixes = 0,
    this.dwellDuration = Duration.zero,
    this.proposal,
  });

  const PathChangeSnapshot.onRoute()
    : stage = PathChangeStage.onRoute,
      candidateTrailId = null,
      consecutiveFixes = 0,
      dwellDuration = Duration.zero,
      proposal = null;

  final PathChangeStage stage;
  final String? candidateTrailId;
  final int consecutiveFixes;
  final Duration dwellDuration;
  final PathChangeProposal? proposal;
}

/// Detects when a hiker who left their active trail (>= 35 m cross-track) is
/// deliberately walking on another catalog trail (<= 25 m cross-track for
/// >= 3 consecutive fixes AND >= 30 s dwell), surfacing a calm switch prompt
/// without touching off-trail D5 safety alerts or [AlternateRouteDetector].
class PathChangeStateMachine {
  PathChangeStateMachine({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const double minCrossTrackToActiveM = 35.0;
  static const double maxCrossTrackToOtherCatalogM = 25.0;
  static const int minConsecutiveFixes = 3;
  static const Duration minDwellDuration = Duration(seconds: 30);
  static const Duration declineSnooze = AlternateRouteDetector.declineSnooze;

  final DateTime Function() _clock;
  final Map<String, DateTime> _snoozedUntilByTrailId = <String, DateTime>{};

  PathChangeSnapshot _snapshot = const PathChangeSnapshot.onRoute();
  String? _trackingTrailId;
  DateTime? _firstFixAt;
  int _consecutiveFixes = 0;

  PathChangeSnapshot get snapshot => _snapshot;

  bool isTrailSnoozed(String trailId, {DateTime? now}) {
    final until = _snoozedUntilByTrailId[trailId];
    if (until == null) return false;
    final ts = now ?? _clock();
    if (!ts.isBefore(until)) {
      _snoozedUntilByTrailId.remove(trailId);
      return false;
    }
    return true;
  }

  /// Feeds one GPS observation and updates the 3-state machine.
  PathChangeSnapshot observe({
    required ml.Geographic position,
    required double crossTrackToActiveM,
    required String activeTrailId,
    required List<Trail> catalogTrails,
    double paceFactor = 1.0,
    bool isCycling = false,
    double? remainingPlannedSec,
    DateTime? now,
  }) {
    final ts = now ?? _clock();
    if (!position.lat.isFinite ||
        !position.lon.isFinite ||
        !crossTrackToActiveM.isFinite ||
        crossTrackToActiveM < minCrossTrackToActiveM) {
      return _resetToOnRoute();
    }

    final match = _nearestEligibleCatalogTrail(
      position: position,
      activeTrailId: activeTrailId,
      catalogTrails: catalogTrails,
      now: ts,
    );
    if (match == null) {
      // Not walking on any unsnoozed catalog trail — leave to D5 off-trail gate.
      return _resetToOnRoute();
    }

    if (_trackingTrailId != match.trail.id) {
      _trackingTrailId = match.trail.id;
      _firstFixAt = ts;
      _consecutiveFixes = 1;
    } else {
      _consecutiveFixes += 1;
      if (_firstFixAt == null || ts.isBefore(_firstFixAt!)) {
        _firstFixAt = ts;
      }
    }

    final dwell = ts.difference(_firstFixAt!);
    if (_consecutiveFixes < minConsecutiveFixes || dwell < minDwellDuration) {
      _snapshot = PathChangeSnapshot(
        stage: PathChangeStage.maybeOtherPath,
        candidateTrailId: match.trail.id,
        consecutiveFixes: _consecutiveFixes,
        dwellDuration: dwell,
      );
      return _snapshot;
    }

    final proposal = _buildProposal(
      trail: match.trail,
      points: match.points,
      projection: match.projection,
      paceFactor: paceFactor,
      isCycling: isCycling,
      remainingPlannedSec: remainingPlannedSec,
    );
    _snapshot = PathChangeSnapshot(
      stage: PathChangeStage.prompt,
      candidateTrailId: match.trail.id,
      consecutiveFixes: _consecutiveFixes,
      dwellDuration: dwell,
      proposal: proposal,
    );
    return _snapshot;
  }

  /// User accepted switching onto the proposed catalog trail.
  void acceptSwitch() {
    _resetToOnRoute();
  }

  /// User declined switching onto [trailId]; snoozes that trail for
  /// [declineSnooze] (15 min) and returns to [PathChangeStage.onRoute].
  void declineAndSnooze(String trailId, {DateTime? now}) {
    final ts = now ?? _clock();
    if (trailId.isNotEmpty) {
      _snoozedUntilByTrailId[trailId] = ts.add(declineSnooze);
    }
    _resetToOnRoute();
  }

  /// Resets in-flight detection state (preserving per-trail snoozes by default).
  void reset({bool clearSnoozes = false}) {
    if (clearSnoozes) _snoozedUntilByTrailId.clear();
    _resetToOnRoute();
  }

  PathChangeSnapshot _resetToOnRoute() {
    _trackingTrailId = null;
    _firstFixAt = null;
    _consecutiveFixes = 0;
    _snapshot = const PathChangeSnapshot.onRoute();
    return _snapshot;
  }

  ({Trail trail, List<NavTrackPoint> points, TrackProjection projection})?
  _nearestEligibleCatalogTrail({
    required ml.Geographic position,
    required String activeTrailId,
    required List<Trail> catalogTrails,
    required DateTime now,
  }) {
    final padM = maxCrossTrackToOtherCatalogM + 50.0;
    final padLat = padM / 111320.0;
    final cosLat = math.max(0.05, math.cos(position.lat * math.pi / 180.0));
    final padLon = padM / (111320.0 * cosLat);
    final minLat = position.lat - padLat;
    final maxLat = position.lat + padLat;
    final minLon = position.lon - padLon;
    final maxLon = position.lon + padLon;

    ({Trail trail, List<NavTrackPoint> points, TrackProjection projection})?
    best;

    for (final trail in catalogTrails) {
      if (trail.id.isEmpty || trail.id == activeTrailId) continue;
      if (isTrailSnoozed(trail.id, now: now)) continue;

      final points = _extractTrailNavPoints(trail);
      if (points.length < 2) continue;

      if (!_trackNearBox(
        points,
        minLat: minLat,
        maxLat: maxLat,
        minLon: minLon,
        maxLon: maxLon,
      )) {
        continue;
      }

      final proj = projectOntoTrack(position.lat, position.lon, points);
      if (proj == null || proj.distanceM > maxCrossTrackToOtherCatalogM) {
        continue;
      }
      if (best == null || proj.distanceM < best.projection.distanceM) {
        best = (trail: trail, points: points, projection: proj);
      }
    }
    return best;
  }

  PathChangeProposal _buildProposal({
    required Trail trail,
    required List<NavTrackPoint> points,
    required TrackProjection projection,
    required double paceFactor,
    required bool isCycling,
    required double? remainingPlannedSec,
  }) {
    final tail = trailTailFrom(projection, points);
    final previewPoints = tail.length >= 2
        ? tail
        : (points.length >= 2 ? points.sublist(points.length - 2) : points);

    final effectivePace =
        (paceFactor.isFinite && paceFactor > 0.0) ? paceFactor : 1.0;
    final eta = EtaCalculator.fromPoints(
      previewPoints,
      isCycling: isCycling,
      initialPaceFactor: effectivePace,
    );
    final remSec = eta.baseSecondsAt(eta.totalDistanceM) * eta.paceFactor;
    final estimatedRemaining = Duration(
      seconds: remSec.isFinite ? math.max(0, remSec.round()) : 0,
    );
    final extraMinutes =
        (remainingPlannedSec != null &&
            remainingPlannedSec.isFinite &&
            remSec.isFinite)
        ? ((remSec - remainingPlannedSec) / 60.0).round()
        : 0;
    final destName = destinationNameFromTrailName(trail.name);

    return PathChangeProposal(
      trail: trail,
      destinationName: destName.isNotEmpty ? destName : trail.name.trim(),
      estimatedRemaining: estimatedRemaining,
      extraMinutes: extraMinutes,
      previewPoints: List<NavTrackPoint>.unmodifiable(previewPoints),
    );
  }

  static List<NavTrackPoint> _extractTrailNavPoints(Trail trail) {
    final parsed = trail.expand?.gpx;
    if (parsed != null) return extractNavTrackPoints(parsed);
    final rawXml = trail.expand?.gpxData;
    if (rawXml == null || rawXml.trim().isEmpty) return const <NavTrackPoint>[];
    try {
      return extractNavTrackPoints(parseGpxSafely(rawXml));
    } catch (_) {
      return const <NavTrackPoint>[];
    }
  }

  static bool _trackNearBox(
    List<NavTrackPoint> points, {
    required double minLat,
    required double maxLat,
    required double minLon,
    required double maxLon,
  }) {
    var tMinLat = double.infinity;
    var tMaxLat = double.negativeInfinity;
    var tMinLon = double.infinity;
    var tMaxLon = double.negativeInfinity;
    for (final p in points) {
      if (!p.lat.isFinite || !p.lon.isFinite) continue;
      if (p.lat < tMinLat) tMinLat = p.lat;
      if (p.lat > tMaxLat) tMaxLat = p.lat;
      if (p.lon < tMinLon) tMinLon = p.lon;
      if (p.lon > tMaxLon) tMaxLon = p.lon;
    }
    if (!tMinLat.isFinite) return false;
    return tMaxLat >= minLat &&
        tMinLat <= maxLat &&
        tMaxLon >= minLon &&
        tMinLon <= maxLon;
  }
}
