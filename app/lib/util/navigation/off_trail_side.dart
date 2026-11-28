import 'dart:math' as math;

import 'package:maplibre/maplibre.dart';

/// Which side of the hiker (facing forward along `segStart -> segEnd`) the
/// trail lies on, matching `AppLocalizations.off_trail_body_side(meters, side.name)`
/// ("The trail is {meters} m to your {side}" / "Traseul e la {meters} m, în {side} ta").
enum OffTrailSide { left, right, unknown }

const double _kMetersPerDegLat = 111320.0;
const double _kMinPerpendicularMeters = 5.0;
const double _kMinSegmentLengthMeters = 1e-3;

OffTrailSide sideOfTrail({
  required Geographic user,
  required Geographic segStart,
  required Geographic segEnd,
}) {
  if (!user.lat.isFinite ||
      !user.lon.isFinite ||
      !segStart.lat.isFinite ||
      !segStart.lon.isFinite ||
      !segEnd.lat.isFinite ||
      !segEnd.lon.isFinite) {
    return OffTrailSide.unknown;
  }

  final midLatRad = ((segStart.lat + segEnd.lat) * 0.5) * math.pi / 180.0;
  final cosLat = math.max(0.05, math.cos(midLatRad));
  final metersPerDegLon = _kMetersPerDegLat * cosLat;

  // Forward tangent vector along the trail segment (east = +x, north = +y).
  final tx = (segEnd.lon - segStart.lon) * metersPerDegLon;
  final ty = (segEnd.lat - segStart.lat) * _kMetersPerDegLat;
  final segLen = math.sqrt(tx * tx + ty * ty);
  if (segLen < _kMinSegmentLengthMeters) {
    return OffTrailSide.unknown;
  }

  // Vector from user toward segStart (pointing from hiker back to trail line).
  final vx = (segStart.lon - user.lon) * metersPerDegLon;
  final vy = (segStart.lat - user.lat) * _kMetersPerDegLat;

  // 2D cross product T x V:
  //   > 0 => V is counter-clockwise from T (to the hiker's LEFT)
  //   < 0 => V is clockwise from T (to the hiker's RIGHT)
  final cross = tx * vy - ty * vx;
  final perpDistM = cross.abs() / segLen;
  if (!perpDistM.isFinite || perpDistM < _kMinPerpendicularMeters) {
    return OffTrailSide.unknown;
  }

  return cross > 0 ? OffTrailSide.left : OffTrailSide.right;
}
