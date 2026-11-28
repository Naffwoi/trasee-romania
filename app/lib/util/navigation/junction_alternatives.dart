import 'dart:math' as math;

import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/util/gpx/conversion.dart' show parseGpxSafely;
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show EtaCalculator, NavTrackPoint, extractNavTrackPoints;
import 'package:hiiko/util/navigation/trail_switch_route.dart'
    show TrackProjection, projectOntoTrack, trailTailFrom;

/// Minimum remaining distance along a candidate massif-pack trail after the
/// upcoming junction for it to qualify as an alternative (`RD4-2`).
const double kMinJunctionRemainingM = 150.0;

/// Offline massif-pack junction alternative ahead on the active route (`RD4-2`).
class JunctionAlternative {
  const JunctionAlternative({
    required this.trail,
    required this.junctionPoint,
    required this.distanceToJunctionM,
    required this.extraMinutes,
    required this.estimatedTotalMinutes,
    required this.previewPoints,
  });

  final Trail trail;
  final ml.Geographic junctionPoint;
  final double distanceToJunctionM;
  final int extraMinutes;
  final int estimatedTotalMinutes;
  final List<NavTrackPoint> previewPoints;
}

class _ActiveSample {
  const _ActiveSample({
    required this.lat,
    required this.lon,
    required this.alongM,
  });

  final double lat;
  final double lon;
  final double alongM;
}

/// Pure offline lookup of up to [maxResults] alternative trails from the
/// downloaded [massifPackTrails] that meet [activePoints] within
/// `[alongTrackM, alongTrackM + lookaheadM]` and [junctionRadiusM].
///
/// Uses [extractNavTrackPoints] and [EtaCalculator.fromPoints] with Tobler
/// slope costing and [paceFactor]; makes zero network or external routing calls.
List<JunctionAlternative> alternativesAt({
  required ml.Geographic position,
  required double alongTrackM,
  required List<NavTrackPoint> activePoints,
  required String activeTrailId,
  required List<Trail> massifPackTrails,
  double paceFactor = 1.0,
  bool isCycling = false,
  double lookaheadM = 400.0,
  double junctionRadiusM = 45.0,
  int maxResults = 2,
}) {
  if (activePoints.length < 2 ||
      massifPackTrails.isEmpty ||
      maxResults <= 0 ||
      !position.lat.isFinite ||
      !position.lon.isFinite ||
      !alongTrackM.isFinite ||
      !lookaheadM.isFinite ||
      lookaheadM <= 0.0 ||
      !junctionRadiusM.isFinite ||
      junctionRadiusM <= 0.0) {
    return const <JunctionAlternative>[];
  }

  final activeTotalM = activePoints.last.distanceM;
  if (!activeTotalM.isFinite || activeTotalM <= 0.0) {
    return const <JunctionAlternative>[];
  }

  final windowStartM = alongTrackM.clamp(0.0, activeTotalM);
  final windowEndM = math.min(activeTotalM, windowStartM + lookaheadM);
  final stepM = math.min(20.0, math.max(5.0, junctionRadiusM * 0.5));
  final activeSamples = _sampleActiveWindow(
    activePoints,
    windowStartM,
    windowEndM,
    stepM,
  );
  if (activeSamples.isEmpty) return const <JunctionAlternative>[];

  // Bounding box of the active lookahead window expanded by junctionRadiusM + margin.
  var winMinLat = activeSamples.first.lat;
  var winMaxLat = activeSamples.first.lat;
  var winMinLon = activeSamples.first.lon;
  var winMaxLon = activeSamples.first.lon;
  for (final s in activeSamples) {
    if (s.lat < winMinLat) winMinLat = s.lat;
    if (s.lat > winMaxLat) winMaxLat = s.lat;
    if (s.lon < winMinLon) winMinLon = s.lon;
    if (s.lon > winMaxLon) winMaxLon = s.lon;
  }
  final midLatRad = ((winMinLat + winMaxLat) * 0.5) * math.pi / 180.0;
  final padM = junctionRadiusM + 50.0;
  final padLat = padM / 111320.0;
  final padLon = padM / (111320.0 * math.max(0.05, math.cos(midLatRad)));
  winMinLat -= padLat;
  winMaxLat += padLat;
  winMinLon -= padLon;
  winMaxLon += padLon;

  final effectivePace =
      (paceFactor.isFinite && paceFactor > 0.0) ? paceFactor : 1.0;
  final activeEta = EtaCalculator.fromPoints(
    activePoints,
    isCycling: isCycling,
    initialPaceFactor: effectivePace,
  );
  final activeBaseAtStart = activeEta.baseSecondsAt(windowStartM);
  final activeBaseAtEnd = activeEta.baseSecondsAt(activeTotalM);
  final activeRemainingSec =
      math.max(0.0, activeBaseAtEnd - activeBaseAtStart) * activeEta.paceFactor;

  final candidates = <JunctionAlternative>[];

  for (final trail in massifPackTrails) {
    if (trail.id == activeTrailId) continue;

    final candPoints = _extractTrailNavPoints(trail);
    if (candPoints.length < 2) continue;

    if (!_intersectsWindow(
      candPoints,
      winMinLat: winMinLat,
      winMaxLat: winMaxLat,
      winMinLon: winMinLon,
      winMaxLon: winMaxLon,
    )) {
      continue;
    }

    final hit = _findFirstJunctionHit(
      activeSamples: activeSamples,
      candPoints: candPoints,
      junctionRadiusM: junctionRadiusM,
    );
    if (hit == null) continue;

    final previewPoints = trailTailFrom(hit.projection, candPoints);
    if (previewPoints.length < 2 ||
        previewPoints.last.distanceM < kMinJunctionRemainingM) {
      continue;
    }

    final activeToJunctionSec =
        math.max(0.0, activeEta.baseSecondsAt(hit.alongM) - activeBaseAtStart) *
        activeEta.paceFactor;
    final altEta = EtaCalculator.fromPoints(
      previewPoints,
      isCycling: isCycling,
      initialPaceFactor: effectivePace,
    );
    final altTailSec =
        altEta.baseSecondsAt(altEta.totalDistanceM) * altEta.paceFactor;
    final altTotalSec = activeToJunctionSec + altTailSec;
    final deltaSec = altTotalSec - activeRemainingSec;

    candidates.add(
      JunctionAlternative(
        trail: trail,
        junctionPoint: ml.Geographic(
          lat: hit.projection.lat,
          lon: hit.projection.lon,
        ),
        distanceToJunctionM: math.max(0.0, hit.alongM - windowStartM),
        extraMinutes: deltaSec.isFinite ? (deltaSec / 60.0).round() : 0,
        estimatedTotalMinutes:
            altTotalSec.isFinite ? (altTotalSec / 60.0).round() : 0,
        previewPoints: List<NavTrackPoint>.unmodifiable(previewPoints),
      ),
    );
  }

  candidates.sort((a, b) {
    final byExtra = a.extraMinutes.compareTo(b.extraMinutes);
    if (byExtra != 0) return byExtra;
    final byTotal = a.estimatedTotalMinutes.compareTo(b.estimatedTotalMinutes);
    if (byTotal != 0) return byTotal;
    final byDist = a.distanceToJunctionM.compareTo(b.distanceToJunctionM);
    if (byDist != 0) return byDist;
    return a.trail.id.compareTo(b.trail.id);
  });

  final capped = candidates.length > maxResults
      ? candidates.sublist(0, maxResults)
      : candidates;
  return List<JunctionAlternative>.unmodifiable(capped);
}

List<NavTrackPoint> _extractTrailNavPoints(Trail trail) {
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

bool _intersectsWindow(
  List<NavTrackPoint> points, {
  required double winMinLat,
  required double winMaxLat,
  required double winMinLon,
  required double winMaxLon,
}) {
  var minLat = double.infinity;
  var maxLat = double.negativeInfinity;
  var minLon = double.infinity;
  var maxLon = double.negativeInfinity;
  for (final p in points) {
    if (!p.lat.isFinite || !p.lon.isFinite) continue;
    if (p.lat < minLat) minLat = p.lat;
    if (p.lat > maxLat) maxLat = p.lat;
    if (p.lon < minLon) minLon = p.lon;
    if (p.lon > maxLon) maxLon = p.lon;
  }
  if (!minLat.isFinite) return false;
  return maxLat >= winMinLat &&
      minLat <= winMaxLat &&
      maxLon >= winMinLon &&
      minLon <= winMaxLon;
}

List<_ActiveSample> _sampleActiveWindow(
  List<NavTrackPoint> activePoints,
  double windowStartM,
  double windowEndM,
  double stepM,
) {
  final dists = <double>[windowStartM];
  if (windowEndM > windowStartM) {
    var d = windowStartM + stepM;
    while (d < windowEndM) {
      dists.add(d);
      d += stepM;
    }
    dists.add(windowEndM);
  }
  for (final p in activePoints) {
    if (p.distanceM > windowStartM && p.distanceM < windowEndM) {
      dists.add(p.distanceM);
    }
  }
  dists.sort();

  final samples = <_ActiveSample>[];
  double? lastD;
  for (final d in dists) {
    if (lastD != null && (d - lastD) < 0.5 && d != windowEndM) continue;
    final pt = _interpolatePoint(activePoints, d);
    samples.add(_ActiveSample(lat: pt.lat, lon: pt.lon, alongM: d));
    lastD = d;
  }
  return samples;
}

({double lat, double lon}) _interpolatePoint(
  List<NavTrackPoint> pts,
  double distM,
) {
  if (distM <= pts.first.distanceM) {
    return (lat: pts.first.lat, lon: pts.first.lon);
  }
  if (distM >= pts.last.distanceM) {
    return (lat: pts.last.lat, lon: pts.last.lon);
  }
  var lo = 0;
  var hi = pts.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) >> 1;
    if (pts[mid].distanceM <= distM) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final a = pts[lo];
  final b = pts[hi];
  final span = b.distanceM - a.distanceM;
  final t = span > 1e-6 ? ((distM - a.distanceM) / span).clamp(0.0, 1.0) : 0.0;
  return (lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t);
}

({double alongM, TrackProjection projection})? _findFirstJunctionHit({
  required List<_ActiveSample> activeSamples,
  required List<NavTrackPoint> candPoints,
  required double junctionRadiusM,
}) {
  final cluster = <({double alongM, TrackProjection projection})>[];
  for (final sample in activeSamples) {
    final proj = projectOntoTrack(sample.lat, sample.lon, candPoints);
    if (proj != null && proj.distanceM <= junctionRadiusM) {
      cluster.add((alongM: sample.alongM, projection: proj));
    } else if (cluster.isNotEmpty) {
      break;
    }
  }
  if (cluster.isEmpty) return null;

  var minDist = double.infinity;
  for (final entry in cluster) {
    if (entry.projection.distanceM < minDist) {
      minDist = entry.projection.distanceM;
    }
  }

  // Pick the last sample tied near the minimum distance: gives the exact point
  // for a crossing and the divergence/fork point for a shared trail stem.
  var chosen = cluster.first;
  for (final entry in cluster) {
    if (entry.projection.distanceM <= minDist + 2.0) {
      chosen = entry;
    }
  }
  return chosen;
}
