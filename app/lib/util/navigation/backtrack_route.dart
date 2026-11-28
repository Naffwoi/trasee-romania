import 'dart:math' as math;

import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';

/// Walk-back path along the hiker's own recorded breadcrumb to the most recent
/// on-trail point within [maxBackM] (DD-3.9 "Pe unde ai venit").
class BacktrackRoute {
  const BacktrackRoute({
    required this.points,
    required this.offTrailPoints,
    required this.rejoinPoint,
    required this.distanceM,
    required this.estimatedSeconds,
    required this.ascentM,
    required this.descentM,
    required this.maxSlopeDeg,
    required this.initialBearingDeg,
  });

  /// Reversed breadcrumb coordinates starting at the current tip and ending at
  /// [rejoinPoint].
  final List<Geographic> points;
  final List<OffTrailPoint> offTrailPoints;
  final Geographic rejoinPoint;
  final double distanceM;
  final int estimatedSeconds;
  final double ascentM;
  final double descentM;
  final double maxSlopeDeg;
  final double initialBearingDeg;

  int get toblerSeconds => estimatedSeconds;

  OffTrailRerouteResult toRerouteResult({
    double rejoinAlongTrackM = 0.0,
    String instruction = '',
  }) {
    final rejoinEle = offTrailPoints.isEmpty ? 0.0 : offTrailPoints.last.ele;
    return OffTrailRerouteResult(
      mode: OffTrailMode.shortestSafe,
      points: offTrailPoints,
      rejoinPoint: rejoinPoint,
      rejoinAlongTrackM: rejoinAlongTrackM,
      rejoinEleM: rejoinEle,
      distanceM: distanceM,
      estimatedSeconds: estimatedSeconds,
      ascentM: ascentM,
      descentM: descentM,
      maxSlopeDeg: maxSlopeDeg,
      avoidedSteepHazard: false,
      initialBearingDeg: initialBearingDeg,
      instruction: instruction,
      slopeAdvice: '',
    );
  }
}

BacktrackRoute? computeBacktrackRoute({
  required List<Wpt> breadcrumb,
  required double Function(double lat, double lon) crossTrackM,
  double onTrailM = 25,
  double maxBackM = 1000,
  ElevationSampler? sampler,
}) {
  if (breadcrumb.length < 2) return null;

  bool isValidWpt(Wpt w) =>
      w.lat != null &&
      w.lon != null &&
      w.lat!.isFinite &&
      w.lon!.isFinite;

  final reversedWpts = <Wpt>[];
  Geographic? prevGeo;
  var cumDistM = 0.0;
  var foundRejoin = false;

  for (var i = breadcrumb.length - 1; i >= 0; i--) {
    final w = breadcrumb[i];
    if (!isValidWpt(w)) continue;
    final curr = Geographic(lat: w.lat!, lon: w.lon!);
    if (prevGeo == null) {
      prevGeo = curr;
      reversedWpts.add(w);
      continue;
    }

    final hopM = SphericalGreatCircle(prevGeo).distanceTo(curr);
    if (hopM.isFinite && hopM > 0) {
      cumDistM += hopM;
    }
    if (cumDistM > maxBackM) {
      return null;
    }
    reversedWpts.add(w);
    prevGeo = curr;

    final ct = crossTrackM(curr.lat, curr.lon);
    if (ct.isFinite && ct <= onTrailM) {
      foundRejoin = true;
      break;
    }
  }

  if (!foundRejoin || cumDistM <= 0 || reversedWpts.length < 2) {
    return null;
  }

  double? resolveEle(Wpt w) {
    final wEle = w.ele;
    if (wEle != null && wEle.isFinite) return wEle;
    final sampled = sampler?.call(w.lat!, w.lon!);
    if (sampled != null && sampled.isFinite) return sampled;
    return null;
  }

  final geos = <Geographic>[];
  final offPts = <OffTrailPoint>[];
  var distAcc = 0.0;
  var ascentM = 0.0;
  var descentM = 0.0;
  var maxSlopeDeg = 0.0;
  var totalSeconds = 0.0;
  double? prevEle;

  for (var k = 0; k < reversedWpts.length; k++) {
    final w = reversedWpts[k];
    final g = Geographic(lat: w.lat!, lon: w.lon!);
    geos.add(g);
    final ele = resolveEle(w);
    var gradePct = 0.0;

    if (k > 0) {
      final segDist = SphericalGreatCircle(geos[k - 1]).distanceTo(g);
      final cleanSeg = segDist.isFinite && segDist > 0 ? segDist : 0.0;
      distAcc += cleanSeg;

      var slopeRatio = 0.0;
      if (prevEle != null && ele != null) {
        final dEle = ele - prevEle;
        if (dEle > 0) {
          ascentM += dEle;
        } else if (dEle < 0) {
          descentM += -dEle;
        }
        if (cleanSeg > 0.5) {
          slopeRatio = dEle / cleanSeg;
          gradePct = slopeRatio * 100.0;
          final deg = (math.atan(slopeRatio.abs()) * 180.0 / math.pi);
          if (deg > maxSlopeDeg) maxSlopeDeg = deg;
        }
      }

      if (cleanSeg > 0) {
        final speedMs = math.max(0.15, toblerSpeedKmh(slopeRatio) / 3.6);
        totalSeconds += cleanSeg / speedMs;
      }
    }

    if (ele != null) {
      prevEle = ele;
    }
    offPts.add(
      OffTrailPoint(
        lat: g.lat,
        lon: g.lon,
        ele: ele ?? prevEle ?? 0.0,
        distanceM: distAcc,
        gradePct: gradePct,
      ),
    );
  }

  final initialBearing = bearingDegrees(
    geos.first.lat,
    geos.first.lon,
    geos[1].lat,
    geos[1].lon,
  );

  return BacktrackRoute(
    points: List<Geographic>.unmodifiable(geos),
    offTrailPoints: List<OffTrailPoint>.unmodifiable(offPts),
    rejoinPoint: geos.last,
    distanceM: distAcc,
    estimatedSeconds: math.max(1, totalSeconds.round()),
    ascentM: ascentM,
    descentM: descentM,
    maxSlopeDeg: maxSlopeDeg,
    initialBearingDeg: initialBearing,
  );
}
