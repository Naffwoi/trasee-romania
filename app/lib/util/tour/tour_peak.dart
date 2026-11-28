import 'package:gpx/gpx.dart' hide GpxReader;
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/util/gpx/conversion.dart' show parseGpxSafely;
import 'package:hiiko/util/gpx/gpx.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

/// Matched summit peak along a completed tour GPX track.
class TourPeak {
  const TourPeak({required this.name, required this.ele});

  final String name;
  final int ele;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TourPeak && name == other.name && ele == other.ele;

  @override
  int get hashCode => Object.hash(name, ele);

  @override
  String toString() => 'TourPeak(name: $name, ele: $ele)';
}

/// Finds the highest-elevation point on [gpx] and matches the nearest peak in
/// [finder] within [maxRadiusM] (default 80 m).
///
/// Returns `null` when the track has no finite elevation data or no catalog
/// peak lies within [maxRadiusM] of the highest point.
TourPeak? matchTourPeakFromGpx(
  Gpx gpx,
  OfflinePeakFinder finder, {
  double maxRadiusM = 80.0,
}) {
  final waypoints = gpx.allWaypoints;
  Wpt? highest;
  double? highestEle;

  for (final pt in waypoints) {
    final lat = pt.lat;
    final lon = pt.lon;
    final ele = pt.ele;
    if (lat == null || !lat.isFinite || lon == null || !lon.isFinite) continue;
    if (ele == null || !ele.isFinite) continue;
    if (highestEle == null || ele > highestEle) {
      highestEle = ele;
      highest = pt;
    }
  }

  if (highest == null) return null;

  final lat = highest.lat!;
  final lon = highest.lon!;
  final candidates = finder.queryWithinRadius(lat, lon, maxRadiusM: maxRadiusM);
  if (candidates.isEmpty) return null;

  final origin = SphericalGreatCircle(Geographic(lat: lat, lon: lon));
  PeakEntryModel? bestPeak;
  var bestDist = double.infinity;

  for (final candidate in candidates) {
    final dist = origin.distanceTo(
      Geographic(lat: candidate.lat, lon: candidate.lon),
    );
    if (!dist.isFinite || dist > maxRadiusM) continue;
    if (dist < bestDist ||
        (dist == bestDist &&
            bestPeak != null &&
            candidate.ele > bestPeak.ele)) {
      bestDist = dist;
      bestPeak = candidate;
    }
  }

  if (bestPeak == null) return null;
  return TourPeak(name: bestPeak.name, ele: bestPeak.ele);
}

final OfflinePeakFinder _sharedTourPeakFinder = OfflinePeakFinder();

/// Ensures [finder] (or the shared Carpathian peak catalog) is loaded and
/// returns the matched [TourPeak] within [maxRadiusM] for an already-parsed
/// [Gpx] track without re-parsing XML.
Future<TourPeak?> findTourPeakForGpx(
  Gpx? gpx, {
  OfflinePeakFinder? finder,
  double maxRadiusM = 80.0,
}) async {
  if (gpx == null) return null;
  final peakFinder = finder ?? _sharedTourPeakFinder;
  await peakFinder.ensureLoaded();
  return matchTourPeakFromGpx(gpx, peakFinder, maxRadiusM: maxRadiusM);
}

/// Parses [gpxData] safely, ensures [finder] (or the shared Carpathian peak
/// catalog) is loaded, and returns the matched [TourPeak] within [maxRadiusM].
Future<TourPeak?> findTourPeakForGpxData(
  String? gpxData, {
  OfflinePeakFinder? finder,
  double maxRadiusM = 80.0,
}) async {
  if (gpxData == null || gpxData.trim().isEmpty) return null;
  final Gpx gpx;
  try {
    gpx = parseGpxSafely(gpxData);
  } catch (_) {
    return null;
  }

  return findTourPeakForGpx(gpx, finder: finder, maxRadiusM: maxRadiusM);
}
