import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show NavTrackPoint;
import 'package:hiiko/util/navigation/trail_maneuver_synthesizer.dart';

/// DF-9 / main plan: closer than this, the hiker is already on the new
/// trail; the route starts at the nearest trail point (the matcher snaps).
const double kTrailSwitchDirectJoinM = 50.0;

/// Beyond this the switch is refused (owner decision 2026-11-22: 3 km, about
/// an hour on foot). `computeValhallaAccessRoute` switches to car costing at
/// 8 km, far above this.
const double kTrailSwitchMaxApproachM = 3000.0;

/// Spacing of the straight-line fallback, so the matcher, the ETA and the
/// off-trail gate see a normal route density.
const double kTrailSwitchStraightStepM = 25.0;

/// Consecutive points closer than this are merged (router joins duplicate
/// the end point; zero-length segments break grade and bearing).
const double kTrailSwitchDedupeM = 1.0;

/// A router answer whose last point is farther than this from the join is
/// a route to somewhere else (Valhalla snapped to a far road): rejected.
const double kTrailSwitchApproachEndToleranceM = 200.0;

/// Maneuver lead, the same 30 m navigation_provider uses to advance.
const double kTrailSwitchManeuverLeadM = 30.0;

/// DEM corridor prefetch before the terrain router: long enough for a few
/// tiles on a mountain connection, short enough to keep the dialog snappy.
const Duration kTrailSwitchDemPrefetchTimeout = Duration(seconds: 5);

/// Written by G3 (contract file table). G6 only reads it, never writes or
/// deletes it.
const String kActiveRouteOverrideFileName = 'active_route_override.json';

typedef SwitchPoint = ({double lat, double lon, double ele});

double trailSwitchHaversineM(
  double lat1,
  double lon1,
  double lat2,
  double lon2,
) => haversineMeters(lat1, lon1, lat2, lon2);

bool _validLatLon(double lat, double lon) =>
    lat.isFinite && lon.isFinite && lat.abs() <= 90 && lon.abs() <= 180;

class TrackProjection {
  const TrackProjection({
    required this.segmentIndex,
    required this.t,
    required this.lat,
    required this.lon,
    required this.ele,
    required this.distanceM,
  });

  /// The foot lies on segment [segmentIndex] → [segmentIndex] + 1.
  final int segmentIndex;
  final double t; // 0..1 along that segment
  final double lat;
  final double lon;
  final double ele;
  final double distanceM; // from the user to the foot

  SwitchPoint get point => (lat: lat, lon: lon, ele: ele);
}

/// Nearest point of [track] to (lat, lon), on segments, not only vertices.
/// Uses a local flat projection around the user (fine below 5 km).
TrackProjection? projectOntoTrack(
  double lat,
  double lon,
  List<NavTrackPoint> track,
) {
  if (!_validLatLon(lat, lon) || track.isEmpty) return null;
  if (track.length == 1) {
    final p = track.first;
    if (!_validLatLon(p.lat, p.lon)) return null;
    return TrackProjection(
      segmentIndex: 0,
      t: 0,
      lat: p.lat,
      lon: p.lon,
      ele: p.ele,
      distanceM: trailSwitchHaversineM(lat, lon, p.lat, p.lon),
    );
  }
  const mPerDegLat = 111320.0;
  final mPerDegLon = mPerDegLat * math.cos(lat * math.pi / 180);
  TrackProjection? best;
  for (var i = 0; i < track.length - 1; i++) {
    final a = track[i];
    final b = track[i + 1];
    if (!_validLatLon(a.lat, a.lon) || !_validLatLon(b.lat, b.lon)) continue;
    final ax = (a.lon - lon) * mPerDegLon;
    final ay = (a.lat - lat) * mPerDegLat;
    final dx = (b.lon - a.lon) * mPerDegLon;
    final dy = (b.lat - a.lat) * mPerDegLat;
    final len2 = dx * dx + dy * dy;
    final rawT = len2 <= 0 ? 0.0 : -(ax * dx + ay * dy) / len2;
    final t = rawT < 0 ? 0.0 : (rawT > 1 ? 1.0 : rawT);
    final pLat = a.lat + (b.lat - a.lat) * t;
    final pLon = a.lon + (b.lon - a.lon) * t;
    final aEle = a.ele.isFinite ? a.ele : 0.0;
    final bEle = b.ele.isFinite ? b.ele : aEle;
    final pEle = aEle + (bEle - aEle) * t;
    final d = trailSwitchHaversineM(lat, lon, pLat, pLon);
    if (best == null || d < best.distanceM) {
      best = TrackProjection(
        segmentIndex: i,
        t: t,
        lat: pLat,
        lon: pLon,
        ele: pEle,
        distanceM: d,
      );
    }
  }
  return best;
}

/// Raw points → NavTrackPoints with cumulative haversine distance and grade
/// (only over > 0.5 m, clamped ±100 %, like extractNavTrackPoints). Drops
/// invalid coordinates and points within [kTrailSwitchDedupeM] of the last.
List<NavTrackPoint> buildNavTrackPoints(List<SwitchPoint> raw) {
  final out = <NavTrackPoint>[];
  SwitchPoint? prev;
  var dist = 0.0;
  for (final p in raw) {
    if (!_validLatLon(p.lat, p.lon)) continue;
    final ele = p.ele.isFinite ? p.ele : (prev?.ele ?? 0.0);
    if (prev == null) {
      out.add(
        NavTrackPoint(
          lat: p.lat,
          lon: p.lon,
          ele: ele,
          distanceM: 0,
          gradePct: 0,
        ),
      );
      prev = (lat: p.lat, lon: p.lon, ele: ele);
      continue;
    }
    final d = trailSwitchHaversineM(prev.lat, prev.lon, p.lat, p.lon);
    if (!d.isFinite || d < kTrailSwitchDedupeM) continue;
    dist += d;
    final grade = d > 0.5
        ? ((ele - prev.ele) / d * 100).clamp(-100.0, 100.0).toDouble()
        : 0.0;
    out.add(
      NavTrackPoint(
        lat: p.lat,
        lon: p.lon,
        ele: ele,
        distanceM: dist,
        gradePct: grade,
      ),
    );
    prev = (lat: p.lat, lon: p.lon, ele: ele);
  }
  return out;
}

/// The trail from the join point to its end (Valhalla's target list).
List<NavTrackPoint> trailTailFrom(
  TrackProjection join,
  List<NavTrackPoint> track,
) => buildNavTrackPoints([
  join.point,
  for (final p in track.skip(join.segmentIndex + 1))
    (lat: p.lat, lon: p.lon, ele: p.ele),
]);

/// approach (user → join), then the new trail from the join to its end.
List<NavTrackPoint> composeSwitchedRoute({
  required List<SwitchPoint> approach,
  required TrackProjection join,
  required List<NavTrackPoint> track,
}) => buildNavTrackPoints([
  ...approach,
  join.point,
  for (final p in track.skip(join.segmentIndex + 1))
    (lat: p.lat, lon: p.lon, ele: p.ele),
]);

/// Straight line from [from] to the join, every [kTrailSwitchStraightStepM].
List<SwitchPoint> straightApproach(SwitchPoint from, TrackProjection join) {
  final d = trailSwitchHaversineM(from.lat, from.lon, join.lat, join.lon);
  final steps = math.max(1, (d / kTrailSwitchStraightStepM).ceil());
  final fromEle = from.ele.isFinite ? from.ele : join.ele;
  return [
    for (var i = 0; i <= steps; i++)
      (
        lat: from.lat + (join.lat - from.lat) * i / steps,
        lon: from.lon + (join.lon - from.lon) * i / steps,
        ele: fromEle + (join.ele - fromEle) * i / steps,
      ),
  ];
}

enum TrailSwitchApproach { none, valhalla, terrain, straight }

enum TrailSwitchFailure { noPosition, tooFar, badTrail }

class TrailSwitchPlan {
  const TrailSwitchPlan._({
    this.route = const [],
    this.approach = TrailSwitchApproach.none,
    this.approachM = 0,
    this.failure,
    this.distanceToTrailM,
  });

  const TrailSwitchPlan.failed(
    TrailSwitchFailure failure, {
    double? distanceToTrailM,
  }) : this._(failure: failure, distanceToTrailM: distanceToTrailM);

  final List<NavTrackPoint> route;
  final TrailSwitchApproach approach;

  /// Metres from the start of [route] to the join point (0 = direct).
  final double approachM;
  final TrailSwitchFailure? failure;
  final double? distanceToTrailM;
}

Future<List<SwitchPoint>?> _safe(
  Future<List<SwitchPoint>?> Function() run,
) async {
  try {
    return await run();
  } catch (_) {
    return null;
  }
}

bool _usableApproach(List<SwitchPoint>? pts, TrackProjection join) {
  if (pts == null || pts.length < 2) return false;
  for (final p in pts) {
    if (!_validLatLon(p.lat, p.lon)) return false;
  }
  final end = pts.last;
  return trailSwitchHaversineM(end.lat, end.lon, join.lat, join.lon) <=
      kTrailSwitchApproachEndToleranceM;
}

/// Chooses the new active route. Order: direct join (≤ 50 m), Valhalla
/// (online), terrain router (DEM), straight line. Never throws.
Future<TrailSwitchPlan> planTrailSwitch({
  required double? userLat,
  required double? userLon,
  double? userEle,
  required List<NavTrackPoint> trailPoints,
  required bool online,
  required Future<List<SwitchPoint>?> Function(List<NavTrackPoint> tail)
  valhallaApproach,
  required Future<List<SwitchPoint>?> Function(TrackProjection join)
  terrainApproach,
}) async {
  if (userLat == null || userLon == null || !_validLatLon(userLat, userLon)) {
    return const TrailSwitchPlan.failed(TrailSwitchFailure.noPosition);
  }
  final track = trailPoints.where((p) => _validLatLon(p.lat, p.lon)).toList();
  if (track.length < 2) {
    return const TrailSwitchPlan.failed(TrailSwitchFailure.badTrail);
  }
  final join = projectOntoTrack(userLat, userLon, track);
  if (join == null) {
    return const TrailSwitchPlan.failed(TrailSwitchFailure.badTrail);
  }
  if (join.distanceM > kTrailSwitchMaxApproachM) {
    return TrailSwitchPlan.failed(
      TrailSwitchFailure.tooFar,
      distanceToTrailM: join.distanceM,
    );
  }

  final SwitchPoint user = (
    lat: userLat,
    lon: userLon,
    ele: userEle != null && userEle.isFinite ? userEle : join.ele,
  );
  var kind = TrailSwitchApproach.none;
  var approach = const <SwitchPoint>[];
  if (join.distanceM > kTrailSwitchDirectJoinM) {
    List<SwitchPoint>? found;
    if (online) {
      found = await _safe(() => valhallaApproach(trailTailFrom(join, track)));
      if (_usableApproach(found, join)) kind = TrailSwitchApproach.valhalla;
    }
    if (kind == TrailSwitchApproach.none) {
      found = await _safe(() => terrainApproach(join));
      if (_usableApproach(found, join)) kind = TrailSwitchApproach.terrain;
    }
    if (kind == TrailSwitchApproach.none) {
      found = straightApproach(user, join);
      kind = TrailSwitchApproach.straight;
    }
    approach = [user, ...found!];
  }

  final route = composeSwitchedRoute(
    approach: approach,
    join: join,
    track: track,
  );
  if (route.length < 2) {
    return const TrailSwitchPlan.failed(TrailSwitchFailure.badTrail);
  }
  final approachM = approach.isEmpty
      ? 0.0
      : buildNavTrackPoints([...approach, join.point]).last.distanceM;
  return TrailSwitchPlan._(
    route: route,
    approach: kind,
    approachM: approachM,
    distanceToTrailM: join.distanceM,
  );
}

class SwitchedGuidance {
  const SwitchedGuidance({required this.maneuvers, required this.startM});

  final List<NavigateManeuver> maneuvers;

  /// Along-route metres where each maneuver starts (same length as above).
  final List<double> startM;
}

/// Maneuvers for the switched route: one „walk to the trail” maneuver for
/// the approach, then the synthesized trail maneuvers (G6 reads only
/// instruction / length / type from them; their beginShapeIndex refers to
/// the synthesizer's own shape and is never used).
SwitchedGuidance buildSwitchedGuidance({
  required List<NavTrackPoint> route,
  required double approachM,
  required String approachInstruction,
  required String localeCode,
}) {
  if (route.length < 2) {
    return const SwitchedGuidance(maneuvers: [], startM: []);
  }
  var idx = 0;
  while (idx < route.length - 1 && route[idx].distanceM < approachM - 0.01) {
    idx++;
  }
  final base = route[idx].distanceM;
  final tail = [
    for (final p in route.skip(idx))
      NavTrackPoint(
        lat: p.lat,
        lon: p.lon,
        ele: p.ele,
        distanceM: p.distanceM - base,
        gradePct: p.gradePct,
      ),
  ];
  final synth = tail.length >= 2
      ? TrailManeuverSynthesizer.fromNavPoints(
          tail,
          localeCode: localeCode,
        ).maneuvers
      : const <NavigateManeuver>[];
  final maneuvers = <NavigateManeuver>[];
  final starts = <double>[];
  if (approachM > 0) {
    maneuvers.add(
      NavigateManeuver(
        instruction: approachInstruction,
        length: approachM / 1000,
        beginShapeIndex: 0,
      ),
    );
    starts.add(0);
  }
  var along = base;
  for (final m in synth) {
    maneuvers.add(m);
    starts.add(along);
    if (m.length.isFinite && m.length > 0) along += m.length * 1000;
  }
  return SwitchedGuidance(maneuvers: maneuvers, startM: starts);
}

/// Index of the maneuver to show at [alongM] metres along the switched
/// route: advances [kTrailSwitchManeuverLeadM] early, never goes back.
int switchedManeuverIndex(List<double> startM, double alongM, int current) {
  if (startM.isEmpty) return 0;
  var idx = 0;
  for (var i = 0; i < startM.length; i++) {
    if (startM[i] <= alongM + kTrailSwitchManeuverLeadM) {
      idx = i;
    } else {
      break;
    }
  }
  return math.max(idx, current).clamp(0, startM.length - 1);
}

class SwitchedTrailOverride {
  const SwitchedTrailOverride({
    required this.trailId,
    required this.trailName,
    required this.points,
    this.reason = 'switchTrail',
  });

  final String trailId;
  final String trailName;
  final List<NavTrackPoint> points;
  final String reason;

  bool get hasTurnByTurnSteps => reason == 'switchTrail';
}

/// Reads G3's override file content; non-null only for a switched trail.
SwitchedTrailOverride? parseSwitchedTrailOverride(String source) {
  try {
    final json = jsonDecode(source);
    if (json is! Map) return null;
    final reason = json['reason'];
    if (reason is! String ||
        (reason != 'switchTrail' && reason != 'alternatePath')) {
      return null;
    }
    final id = json['trailId'];
    final name = json['trailName'];
    final pts = json['points'];
    if (id is! String || id.isEmpty || pts is! List) return null;
    final raw = <SwitchPoint>[];
    for (final p in pts) {
      if (p is! List || p.length < 2) return null;
      final lat = p[0];
      final lon = p[1];
      final ele = p.length > 2 ? p[2] : null;
      if (lat is! num || lon is! num) return null;
      raw.add((
        lat: lat.toDouble(),
        lon: lon.toDouble(),
        ele: ele is num ? ele.toDouble() : double.nan,
      ));
    }
    final points = buildNavTrackPoints(raw);
    if (points.length < 2) return null;
    return SwitchedTrailOverride(
      trailId: id,
      trailName: name is String ? name : '',
      points: points,
      reason: reason,
    );
  } catch (_) {
    return null;
  }
}

Future<SwitchedTrailOverride?> readSwitchedTrailOverride({
  Future<Directory> Function()? documentsDir,
}) async {
  try {
    final dir = await (documentsDir ?? getApplicationDocumentsDirectory)();
    final file = File('${dir.path}/$kActiveRouteOverrideFileName');
    if (!await file.exists()) return null;
    return parseSwitchedTrailOverride(await file.readAsString());
  } catch (_) {
    return null;
  }
}
