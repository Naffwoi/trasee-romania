import 'package:gpx/gpx.dart' show Gpx, Wpt;
import 'package:hiiko/util/gpx/conversion.dart'
    show hasUsablePosition, haversineMeters;

const double _kLoopThresholdM = 200.0;

List<Wpt> _usableTrackOrRoutePoints(Gpx gpx) {
  final trackPts = gpx.trks
      .expand((t) => t.trksegs)
      .expand((s) => s.trkpts)
      .where(hasUsablePosition)
      .toList();
  if (trackPts.isNotEmpty) return trackPts;

  return gpx.rtes
      .expand((r) => r.rtepts)
      .where(hasUsablePosition)
      .toList();
}

bool isLoop(Gpx gpx) {
  final points = _usableTrackOrRoutePoints(gpx);
  if (points.length < 2) return false;
  final dist = haversineMeters(points.first, points.last);
  return dist.isFinite && dist <= _kLoopThresholdM;
}
