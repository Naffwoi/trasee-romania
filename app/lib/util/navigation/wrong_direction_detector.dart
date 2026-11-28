import 'dart:math' as math;

import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/util/gpx/conversion.dart' show hasUsablePosition;
import 'package:hiiko/util/gpx/gpx.dart' show GpxMappingUtils;
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show NavTrackPoint, extractNavTrackPoints;
import 'package:hiiko/util/navigation/nav_fix.dart' show navDistanceM;
import 'package:hiiko/util/navigation/trail_maneuver_synthesizer.dart';

/// Immutable snapshot of wrong-direction detection state (`CJ-4`).
class WrongDirectionSnapshot {
  const WrongDirectionSnapshot({
    required this.isWrongDirection,
    required this.consecutiveReverseFixes,
    required this.cumulativeReverseMeters,
  });

  final bool isWrongDirection;
  final int consecutiveReverseFixes;
  final double cumulativeReverseMeters;
}

/// Detects sustained travel in the reverse direction along an active trail
/// while guarding against tight switchbacks/hairpins (`DJ-5`, `CJ-4`).
class WrongDirectionDetector {
  WrongDirectionDetector({
    this.minReverseMeters = 60.0,
    this.minConsecutiveFixes = 4,
    this.hairpinGuardRadiusM = 25.0,
    this.cooldown = const Duration(seconds: 120),
  });

  static const double forwardResetDeltaM = 4.0;
  static const double reverseStepDeltaM = 3.0;

  final double minReverseMeters;
  final int minConsecutiveFixes;
  final double hairpinGuardRadiusM;
  final Duration cooldown;

  double? _anchorLat;
  double? _anchorLon;
  double? _anchorAlongM;
  double? _prevAlongM;
  int _consecutiveReverseFixes = 0;
  double _lastCumulativeReverseMeters = 0.0;
  bool _suppressedForSession = false;
  DateTime? _lastPromptedAt;

  /// Evaluates a matched GPS fix along the active trail.
  WrongDirectionSnapshot evaluate({
    required double alongTrackM,
    required double crossTrackM,
    required bool isOffTrail,
    required double userLat,
    required double userLon,
    required DateTime timestamp,
  }) {
    if (!alongTrackM.isFinite || !userLat.isFinite || !userLon.isFinite) {
      return WrongDirectionSnapshot(
        isWrongDirection: false,
        consecutiveReverseFixes: _consecutiveReverseFixes,
        cumulativeReverseMeters: _lastCumulativeReverseMeters,
      );
    }

    if (_suppressedForSession) {
      return const WrongDirectionSnapshot(
        isWrongDirection: false,
        consecutiveReverseFixes: 0,
        cumulativeReverseMeters: 0.0,
      );
    }

    if (isOffTrail) {
      // Pause incrementing while off-trail so brief excursions never cause
      // false reversal alerts or wipe out the current anchor.
      return WrongDirectionSnapshot(
        isWrongDirection: false,
        consecutiveReverseFixes: _consecutiveReverseFixes,
        cumulativeReverseMeters: _lastCumulativeReverseMeters,
      );
    }

    if (_anchorAlongM == null || _prevAlongM == null) {
      _resetAnchor(userLat, userLon, alongTrackM);
      return const WrongDirectionSnapshot(
        isWrongDirection: false,
        consecutiveReverseFixes: 0,
        cumulativeReverseMeters: 0.0,
      );
    }

    if (alongTrackM > _prevAlongM! + forwardResetDeltaM) {
      _resetAnchor(userLat, userLon, alongTrackM);
      return const WrongDirectionSnapshot(
        isWrongDirection: false,
        consecutiveReverseFixes: 0,
        cumulativeReverseMeters: 0.0,
      );
    }

    if (alongTrackM < _prevAlongM! - reverseStepDeltaM) {
      _prevAlongM = alongTrackM;
      final distFromAnchorM = navDistanceM(
        _anchorLat!,
        _anchorLon!,
        userLat,
        userLon,
      );
      if (distFromAnchorM.isFinite && distFromAnchorM >= hairpinGuardRadiusM) {
        _consecutiveReverseFixes++;
      }
    }

    final cumulativeReverseM = math.max(0.0, _anchorAlongM! - alongTrackM);
    _lastCumulativeReverseMeters = cumulativeReverseM;

    final inCooldown =
        _lastPromptedAt != null &&
        !timestamp.isBefore(_lastPromptedAt!) &&
        timestamp.difference(_lastPromptedAt!) < cooldown;

    final triggered =
        !inCooldown &&
        _consecutiveReverseFixes >= minConsecutiveFixes &&
        cumulativeReverseM >= minReverseMeters;

    return WrongDirectionSnapshot(
      isWrongDirection: triggered,
      consecutiveReverseFixes: _consecutiveReverseFixes,
      cumulativeReverseMeters: cumulativeReverseM,
    );
  }

  /// Records that a wrong-direction prompt was shown at [now] for cooldown
  /// enforcement.
  void markPrompted(DateTime now) {
    _lastPromptedAt = now;
  }

  /// Silences wrong-direction prompts for the remainder of the session.
  void suppressForSession() {
    _suppressedForSession = true;
  }

  /// Clears all reversal tracking, cooldown, and session suppression state.
  void reset() {
    _anchorLat = null;
    _anchorLon = null;
    _anchorAlongM = null;
    _prevAlongM = null;
    _consecutiveReverseFixes = 0;
    _lastCumulativeReverseMeters = 0.0;
    _suppressedForSession = false;
    _lastPromptedAt = null;
  }

  void _resetAnchor(double lat, double lon, double alongM) {
    _anchorLat = lat;
    _anchorLon = lon;
    _anchorAlongM = alongM;
    _prevAlongM = alongM;
    _consecutiveReverseFixes = 0;
    _lastCumulativeReverseMeters = 0.0;
  }
}

/// Output of [reverseActiveNavigationTrack] containing the reversed GPX,
/// updated waypoints, synthesized turn-by-turn response, and extracted points.
class ReversedNavigationTrackResult {
  const ReversedNavigationTrackResult({
    required this.gpx,
    required this.waypoints,
    required this.response,
    required this.navPoints,
    required this.totalDistanceM,
  });

  final Gpx gpx;
  final List<Waypoint> waypoints;
  final NavigateResponse response;
  final List<NavTrackPoint> navPoints;
  final double totalDistanceM;
}

/// Deep-copies and reverses [source] tracks/routes, recomputes waypoint
/// `distanceFromStart` from the new start (sorted ascending), and synthesizes
/// reversed turn-by-turn maneuvers without mutating any input objects.
ReversedNavigationTrackResult reverseActiveNavigationTrack(
  Gpx source,
  List<Waypoint> waypoints, {
  String localeCode = 'ro',
}) {
  final reversedTrks = <Trk>[
    for (final trk in source.trks.reversed)
      Trk(
        name: trk.name,
        cmt: trk.cmt,
        desc: trk.desc,
        src: trk.src,
        links: List<Link>.of(trk.links),
        number: trk.number,
        type: trk.type,
        extensions: Map<String, Object>.of(trk.extensions),
        trksegs: <Trkseg>[
          for (final seg in trk.trksegs.reversed)
            Trkseg(
              trkpts: <Wpt>[for (final pt in seg.trkpts.reversed) _copyWpt(pt)],
              extensions: Map<String, Object>.of(seg.extensions),
            ),
        ],
      ),
  ];

  final reversedRtes = <Rte>[
    for (final rte in source.rtes.reversed)
      Rte(
        name: rte.name,
        cmt: rte.cmt,
        desc: rte.desc,
        src: rte.src,
        links: List<Link>.of(rte.links),
        number: rte.number,
        type: rte.type,
        extensions: Map<String, Object>.of(rte.extensions),
        rtepts: <Wpt>[for (final pt in rte.rtepts.reversed) _copyWpt(pt)],
      ),
  ];

  final reversedGpx = Gpx()
    ..version = source.version
    ..creator = source.creator
    ..metadata = source.metadata != null ? _copyMetadata(source.metadata!) : null
    ..wpts = <Wpt>[for (final w in source.wpts) _copyWpt(w)]
    ..rtes = reversedRtes
    ..trks = reversedTrks
    ..extensions = Map<String, Object>.of(source.extensions);

  final navPoints = extractNavTrackPoints(reversedGpx);
  final totalDistanceM = navPoints.isNotEmpty
      ? navPoints.last.distanceM
      : _computeRouteDistanceFallback(reversedRtes);

  final reversedWaypoints = <Waypoint>[
    for (final wp in waypoints)
      wp.copyWith(
        distanceFromStart: _reversedWaypointDistance(
          wp: wp,
          totalDistM: totalDistanceM,
          reversedGpx: reversedGpx,
        ),
      ),
  ]..sort((a, b) {
      final da = a.distanceFromStart;
      final db = b.distanceFromStart;
      if (da == null && db == null) return 0;
      if (da == null) return 1;
      if (db == null) return -1;
      return da.compareTo(db);
    });

  final response = TrailManeuverSynthesizer.fromGpx(
    reversedGpx,
    waypoints: reversedWaypoints,
    localeCode: localeCode,
  );

  return ReversedNavigationTrackResult(
    gpx: reversedGpx,
    waypoints: reversedWaypoints,
    response: response,
    navPoints: navPoints,
    totalDistanceM: totalDistanceM,
  );
}

double? _reversedWaypointDistance({
  required Waypoint wp,
  required double totalDistM,
  required Gpx reversedGpx,
}) {
  final oldDist = wp.distanceFromStart;
  if (oldDist != null && oldDist.isFinite && totalDistM > 0.0) {
    return (totalDistM - oldDist).clamp(0.0, totalDistM).toDouble();
  }
  if (wp.lat.isFinite && wp.lon.isFinite) {
    return reversedGpx.distanceFromStartTo(
      Geographic(lat: wp.lat, lon: wp.lon),
    );
  }
  return oldDist;
}

double _computeRouteDistanceFallback(List<Rte> rtes) {
  final pts = rtes
      .expand((r) => r.rtepts)
      .where(hasUsablePosition)
      .toList(growable: false);
  if (pts.length < 2) return 0.0;
  var total = 0.0;
  for (var i = 1; i < pts.length; i++) {
    final d = SphericalGreatCircle(
      Geographic(lat: pts[i - 1].lat!, lon: pts[i - 1].lon!),
    ).distanceTo(Geographic(lat: pts[i].lat!, lon: pts[i].lon!));
    if (d.isFinite) total += d;
  }
  return total;
}

Wpt _copyWpt(Wpt p) => Wpt(
  lat: p.lat,
  lon: p.lon,
  ele: p.ele,
  time: p.time,
  magvar: p.magvar,
  geoidheight: p.geoidheight,
  name: p.name,
  cmt: p.cmt,
  desc: p.desc,
  src: p.src,
  links: List<Link>.of(p.links),
  sym: p.sym,
  type: p.type,
  fix: p.fix,
  sat: p.sat,
  hdop: p.hdop,
  vdop: p.vdop,
  pdop: p.pdop,
  ageofdgpsdata: p.ageofdgpsdata,
  dgpsid: p.dgpsid,
  extensions: Map<String, Object>.of(p.extensions),
);

Metadata _copyMetadata(Metadata m) => Metadata(
  name: m.name,
  desc: m.desc,
  author: m.author,
  copyright: m.copyright,
  links: List<Link>.of(m.links),
  time: m.time,
  keywords: m.keywords,
  bounds: m.bounds,
  extensions: Map<String, Object>.of(m.extensions),
);
