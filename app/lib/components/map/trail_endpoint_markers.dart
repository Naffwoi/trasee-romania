import 'package:flutter/material.dart';
import 'package:gpx/gpx.dart' show Wpt;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/gpx/conversion.dart' show haversineMeters;

/// Logical pixel diameter of the Explore start and finish endpoint markers.
const double kEndpointMarkerSize = 22;

const double _kLoopEndpointsThresholdMeters = 30.0;
const Color _kFinishColor = HiikoTokens.forest;

/// Builds start and finish [ml.Marker]s for a bare trail polyline [points].
///
/// Returns an empty list for fewer than two points, and omits the finish
/// marker when the endpoints are within 30 m (a loop) so the two pins do not
/// stack on top of each other.
List<ml.Marker> trailEndpointMarkers(List<ml.Geographic> points) {
  if (points.length < 2) return const <ml.Marker>[];

  final start = _endpointMarker(
    point: points.first,
    key: const ValueKey('explore-trail-start'),
    fillColor: Colors.white,
    borderColor: HiikoTokens.forest,
    borderWidth: 2.5,
    child: const Center(
      child: Icon(
        Icons.play_arrow_rounded,
        size: 13,
        color: HiikoTokens.forest,
      ),
    ),
  );

  final endpointDistanceM = haversineMeters(
    Wpt(lat: points.first.lat, lon: points.first.lon),
    Wpt(lat: points.last.lat, lon: points.last.lon),
  );
  if (endpointDistanceM.isFinite &&
      endpointDistanceM <= _kLoopEndpointsThresholdMeters) {
    return <ml.Marker>[start];
  }

  final finish = _endpointMarker(
    point: points.last,
    key: const ValueKey('explore-trail-end'),
    fillColor: _kFinishColor,
    borderColor: Colors.white,
    borderWidth: 2,
    child: const Center(
      child: Icon(
        Icons.flag_rounded,
        size: 12,
        color: Colors.white,
      ),
    ),
  );

  return <ml.Marker>[start, finish];
}

ml.Marker _endpointMarker({
  required ml.Geographic point,
  required Key key,
  required Color fillColor,
  required Color borderColor,
  required double borderWidth,
  Widget? child,
}) {
  return ml.Marker(
    point: point,
    size: const Size(kEndpointMarkerSize, kEndpointMarkerSize),
    child: Container(
      key: key,
      decoration: BoxDecoration(
        color: fillColor,
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: borderWidth),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .2),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    ),
  );
}
