import 'dart:convert';

import 'package:maplibre/maplibre.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/util/geo/geo_math.dart' show projectPointOnSegment;

/// A stable, index-independent identity for a [RouteSegment], derived from
/// its bounding anchor ids rather than array position — indices drift under
/// insert/delete/reorder, but an anchor-id pair does not.
String segmentKey(String beforeAnchorId, String afterAnchorId) =>
    '${beforeAnchorId}_$afterAnchorId';

/// Serializes [segments] into a GeoJSON `FeatureCollection` string for
/// [RouteSegmentLayer]'s `GeoJsonSource`.
///
/// Each feature's `properties` carries [RouteSegment.beforeAnchorId]/
/// [RouteSegment.afterAnchorId] directly (not an index), so a tap handler
/// can read them without reconstructing a [segmentKey] string. `state`
/// (`'routed'`, `'straight'`, `'blocked'`, or `'offGrid'`) is used as the
/// `filter` discriminator by [RouteSegmentLayer]'s paint variants.
///
/// Coordinates use `[lon, lat]` ordering. An empty [segments] list produces
/// a valid `FeatureCollection` with an empty `features` array.
String buildSegmentsGeoJson(List<RouteSegment> segments) {
  return jsonEncode(<String, Object?>{
    'type': 'FeatureCollection',
    'features': <Map<String, Object?>>[
      for (final s in segments)
        <String, Object?>{
          'type': 'Feature',
          'properties': <String, Object?>{
            'beforeAnchorId': s.beforeAnchorId,
            'afterAnchorId': s.afterAnchorId,
            'state': s.state.name,
          },
          'geometry': <String, Object?>{
            'type': 'LineString',
            'coordinates': <List<double>>[
              for (final p in s.polyline) <double>[p.lon, p.lat],
            ],
          },
        },
    ],
  });
}

/// Whether [a] and [b] are known to produce the same [buildSegmentsGeoJson]
/// output, decided without encoding anything: same length and, per position,
/// the same anchor ids, the same state and the very same polyline list.
///
/// The fields the GeoJSON does not carry (durations, elevation profiles,
/// elevations, and typed spans) are ignored on purpose, so a segment that
/// only gained heights or surface metadata compares equal to its predecessor. The polyline is compared by identity of
/// the underlying list (the freezed view's `==`), O(1) per segment, so `false`
/// does not prove the GeoJSON differs - only `true` is a guarantee.
///
/// Keep this in step with [buildSegmentsGeoJson]: a field added to the GeoJSON
/// must be added here too (segment_test.dart cross-checks the two).
bool segmentsRenderIdentically(List<RouteSegment> a, List<RouteSegment> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final x = a[i];
    final y = b[i];
    if (x.beforeAnchorId != y.beforeAnchorId ||
        x.afterAnchorId != y.afterAnchorId ||
        x.state != y.state ||
        x.polyline != y.polyline) {
      return false;
    }
  }
  return true;
}

/// Splits [segment] into two, inserting [newAnchorId] as the shared boundary
/// anchor at the point on the existing polyline closest to [tapPoint].
///
/// Never calls Valhalla — a tap geometrically splits the already-rendered
/// path rather than re-routing. Both halves inherit [segment]'s state unchanged.
///
/// The nearest point is found by projecting [tapPoint] onto every sub-edge of
/// the polyline (not just snapping to a vertex), so a straight, 2-point
/// segment still splits at a genuine point between its endpoints.
(RouteSegment, RouteSegment) splitSegmentAt(
  RouteSegment segment,
  String newAnchorId,
  Geographic tapPoint,
) {
  final points = segment.polyline;

  var bestIndex = 1;
  var bestDistance = double.infinity;
  var splitPoint = points.length > 1 ? points[1] : tapPoint;

  for (var i = 0; i < points.length - 1; i++) {
    final projected = _closestPointOnSegment(
      points[i],
      points[i + 1],
      tapPoint,
    );
    final distance = SphericalGreatCircle(projected).distanceTo(tapPoint);
    if (distance < bestDistance) {
      bestDistance = distance;
      bestIndex = i + 1;
      splitPoint = projected;
    }
  }

  final firstPolyline = [...points.sublist(0, bestIndex), splitPoint];
  final secondPolyline = [splitPoint, ...points.sublist(bestIndex)];

  double? firstDuration;
  double? secondDuration;
  final totalDuration = segment.durationSeconds;
  if (totalDuration != null) {
    final firstLen = _polylineLengthMeters(firstPolyline);
    final secondLen = _polylineLengthMeters(secondPolyline);
    final totalLen = firstLen + secondLen;
    if (totalLen > 0) {
      firstDuration = totalDuration * (firstLen / totalLen);
      secondDuration = totalDuration * (secondLen / totalLen);
    } else {
      firstDuration = totalDuration * 0.5;
      secondDuration = totalDuration * 0.5;
    }
  }

  final first = RouteSegment(
    beforeAnchorId: segment.beforeAnchorId,
    afterAnchorId: newAnchorId,
    polyline: firstPolyline,
    state: segment.state,
    durationSeconds: firstDuration,
  );
  final second = RouteSegment(
    beforeAnchorId: newAnchorId,
    afterAnchorId: segment.afterAnchorId,
    polyline: secondPolyline,
    state: segment.state,
    durationSeconds: secondDuration,
  );
  return (first, second);
}

double _polylineLengthMeters(List<Geographic> points) {
  var total = 0.0;
  for (var i = 0; i < points.length - 1; i++) {
    total += SphericalGreatCircle(points[i]).distanceTo(points[i + 1]);
  }
  return total;
}

/// The closest point to [p] on the straight line between [a] and [b],
/// approximated via a local planar (equirectangular) projection — adequate
/// for the short, single-segment distances involved here.
Geographic _closestPointOnSegment(Geographic a, Geographic b, Geographic p) {
  final proj = projectPointOnSegment(p.lat, p.lon, a.lat, a.lon, b.lat, b.lon);
  return Geographic(lat: proj.lat, lon: proj.lon);
}
