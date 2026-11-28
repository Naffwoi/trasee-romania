import 'dart:math' as math;

/// Maximum zoom the map will animate to when tapping a cluster bubble.
const double kClusterMaxTapZoom = 15.5;

/// At or above this camera zoom, tapping a cluster opens the trail picker
/// directly instead of zooming closer.
const double kClusterPickerZoomThreshold = 14.5;

/// Degree span (~150 m) below which a cluster's trails are too close to
/// split usefully by zooming, so tapping opens the trail picker instead.
const double kClusterPickerSpanDeg = 0.0015;

/// Bounding box of all trails inside a map cluster, as sent by
/// `POST /search/trails/cluster` (`bbox_w/s/e/n`, degrees).
typedef ClusterBox = ({double west, double south, double east, double north});

double? _num(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

/// The box to frame when a cluster is tapped, or null when the server sent
/// none or every trail sits on one point (caller then zooms in instead).
ClusterBox? clusterBoxFromProperties(Map<Object?, Object?> props) {
  final w = _num(props['bbox_w']);
  final s = _num(props['bbox_s']);
  final e = _num(props['bbox_e']);
  final n = _num(props['bbox_n']);
  if (w == null || s == null || e == null || n == null) return null;
  if (w > e || s > n) return null;
  if (w == e && s == n) return null;
  return (west: w, south: s, east: e, north: n);
}

/// Returns the larger of width/height in degrees for [box], or `0.0` when null.
double clusterBoxMaxSpan(ClusterBox? box) {
  if (box == null) return 0.0;
  return math.max(box.east - box.west, box.north - box.south);
}

/// Returns true when tapping a cluster should open the "Alege traseul" picker
/// instead of zooming in further.
bool shouldOpenClusterPicker({
  required double currentZoom,
  required ClusterBox? box,
}) {
  if (currentZoom >= kClusterPickerZoomThreshold) return true;
  if (box != null && clusterBoxMaxSpan(box) < kClusterPickerSpanDeg) {
    return true;
  }
  return false;
}

/// Fallback zoom target when a cluster has no bounding box, capped at
/// [kClusterMaxTapZoom].
double cappedClusterTapZoom(double currentZoom) =>
    math.min(currentZoom + 3.0, kClusterMaxTapZoom);
