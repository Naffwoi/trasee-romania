import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/util/route/track_position_matcher.dart';

/// Maximum along-route distance (metres) ahead of the hiker for triggering
/// the live hazard-ahead prompt and background notification (`RD11-2`).
const double kHazardAheadAlongRouteMeters = 500.0;

/// Maximum cross-track corridor half-width (metres) from the active polyline
/// for a report to be treated as belonging to the hiker's route.
const double kHazardAheadCorridorMeters = 60.0;

/// Straight-line fallback trigger radius (metres) when neither a
/// [TrackPositionMatcher] nor along-track distances are available.
const double kHazardMapTapFallbackMeters = 150.0;

/// Finds the nearest visible, non-dismissed hazard report ahead of the hiker.
///
/// - When [trackMatcher] is provided, projects each report onto the polyline,
///   rejects reports outside [maxCorridorMeters] (`60 m`) or behind the user
///   (`proj.alongTrackMeters < userAlong`), and accepts `0 <= deltaAlong <= 500 m`.
/// - Without [trackMatcher], if both [userAlongM] and `report.alongTrackM` are
///   present, accepts `0 <= report.alongTrackM - userAlongM <= 500 m`.
/// - Otherwise falls back to great-circle straight-line distance `<= 150 m`.
({TrailReportModel report, double distanceM})? findNearestHazardAhead({
  required List<TrailReportModel> reports,
  required ml.Geographic userFix,
  required DateTime now,
  TrackPositionMatcher? trackMatcher,
  double? userAlongM,
  Set<String> dismissedIds = const <String>{},
  double maxAheadMeters = kHazardAheadAlongRouteMeters,
  double maxCorridorMeters = kHazardAheadCorridorMeters,
  double fallbackStraightLineMeters = kHazardMapTapFallbackMeters,
}) {
  if (reports.isEmpty) return null;

  final double? resolvedUserAlong;
  if (trackMatcher != null) {
    resolvedUserAlong = (userAlongM != null && userAlongM.isFinite)
        ? userAlongM
        : trackMatcher.projectAlongTrack(userFix);
    if (resolvedUserAlong == null || !resolvedUserAlong.isFinite) {
      return null;
    }
  } else {
    resolvedUserAlong =
        (userAlongM != null && userAlongM.isFinite) ? userAlongM : null;
  }

  TrailReportModel? bestReport;
  double bestDistance = double.infinity;

  for (final r in reports) {
    if (dismissedIds.contains(r.id)) continue;
    if (!r.category.isHazard) continue;
    if (!r.isVisibleAt(now)) continue;
    if (!r.lat.isFinite || !r.lon.isFinite) continue;

    final double candidateDist;
    if (trackMatcher != null) {
      final proj = trackMatcher.nearestProjection(
        ml.Geographic(lat: r.lat, lon: r.lon),
      );
      if (proj == null) continue;
      if (!proj.crossTrackMeters.isFinite || !proj.alongTrackMeters.isFinite) {
        continue;
      }
      if (proj.crossTrackMeters > maxCorridorMeters) continue;
      final deltaAlong = proj.alongTrackMeters - resolvedUserAlong!;
      if (deltaAlong < 0.0 || deltaAlong > maxAheadMeters) continue;
      candidateDist = deltaAlong;
    } else if (resolvedUserAlong != null &&
        r.alongTrackM != null &&
        r.alongTrackM!.isFinite) {
      final deltaAlong = r.alongTrackM! - resolvedUserAlong;
      if (deltaAlong < 0.0 || deltaAlong > maxAheadMeters) continue;
      candidateDist = deltaAlong;
    } else {
      final d = ml.SphericalGreatCircle(
        userFix,
      ).distanceTo(ml.Geographic(lat: r.lat, lon: r.lon));
      if (!d.isFinite || d > fallbackStraightLineMeters) continue;
      candidateDist = d;
    }

    if (candidateDist < bestDistance) {
      bestReport = r;
      bestDistance = candidateDist;
    }
  }

  if (bestReport == null) return null;
  return (report: bestReport, distanceM: bestDistance);
}
