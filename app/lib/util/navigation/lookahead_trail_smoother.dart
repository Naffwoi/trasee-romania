import 'dart:math' as math;

import 'package:hiiko/util/navigation/nav_fix.dart';

/// Visual-only 3-point lookahead smoother with corridor soft-pull and
/// switchback segment-window protection (DI-3, CI-4).
///
/// Never modifies `rawBreadcrumb`; used exclusively to populate
/// `FilteredFix.displayLat/displayLon` for the map dot and camera.
class LookaheadTrailSmoother {
  LookaheadTrailSmoother({
    this.minLookaheadCount = 3,
    this.maxSnapCorridorM = 28.0,
    this.softPullFactor = 0.55,
  });

  final int minLookaheadCount;
  final double maxSnapCorridorM;
  final double softPullFactor;

  final List<NavFix> _window = <NavFix>[];

  static const List<double> _kernel3 = <double>[0.25, 0.50, 0.25];

  /// Retains up to [minLookaheadCount] valid fixes and returns the visually
  /// smoothed coordinate once the window is full, or `null` before then.
  ({double lat, double lon})? smooth({
    required NavFix fix,
    List<({double lat, double lon})>? trailPolyline,
    int? activeSegmentHintIndex,
  }) {
    if (!fix.isValid) return null;

    _window.add(fix);
    while (_window.length > minLookaheadCount) {
      _window.removeAt(0);
    }
    if (_window.length < minLookaheadCount) return null;

    final n = _window.length;
    final anchor = _window[n ~/ 2];
    final smoothFrame = LocalFrame(anchor.lat, anchor.lon);

    var eastSum = 0.0;
    var northSum = 0.0;
    var weightSum = 0.0;

    for (var i = 0; i < n; i++) {
      final sample = _window[i];
      final temporalW = n == 3
          ? _kernel3[i]
          : 1.0 - ((i - (n - 1) / 2.0).abs() / (n / 2.0 + 0.5));
      final accW = 1.0 / math.max(1.0, sample.accuracyM);
      final w = temporalW * accW;
      eastSum += smoothFrame.east(sample.lon) * w;
      northSum += smoothFrame.north(sample.lat) * w;
      weightSum += w;
    }

    final latSmooth = weightSum > 0
        ? smoothFrame.lat(northSum / weightSum)
        : anchor.lat;
    final lonSmooth = weightSum > 0
        ? smoothFrame.lon(eastSum / weightSum)
        : anchor.lon;

    if (trailPolyline == null || trailPolyline.length < 2) {
      return (lat: latSmooth, lon: lonSmooth);
    }

    final maxSeg = trailPolyline.length - 2;
    final int startSeg;
    final int endSeg;
    if (activeSegmentHintIndex != null) {
      final hint = activeSegmentHintIndex.clamp(0, maxSeg);
      startSeg = math.max(0, hint - 12);
      endSeg = math.min(maxSeg, hint + 25);
    } else {
      startSeg = 0;
      endSeg = maxSeg;
    }

    final projFrame = LocalFrame(latSmooth, lonSmooth);
    var bestDistM = double.infinity;
    var bestEastM = 0.0;
    var bestNorthM = 0.0;

    for (var i = startSeg; i <= endSeg; i++) {
      final a = trailPolyline[i];
      final b = trailPolyline[i + 1];
      if (!a.lat.isFinite ||
          !a.lon.isFinite ||
          !b.lat.isFinite ||
          !b.lon.isFinite) {
        continue;
      }
      final ax = projFrame.east(a.lon);
      final ay = projFrame.north(a.lat);
      final bx = projFrame.east(b.lon);
      final by = projFrame.north(b.lat);

      final abx = bx - ax;
      final aby = by - ay;
      final len2 = abx * abx + aby * aby;
      final t = len2 > 0
          ? (-(ax * abx + ay * aby) / len2).clamp(0.0, 1.0)
          : 0.0;
      final px = ax + t * abx;
      final py = ay + t * aby;
      final distM = math.sqrt(px * px + py * py);
      if (distM < bestDistM) {
        bestDistM = distM;
        bestEastM = px;
        bestNorthM = py;
      }
    }

    if (bestDistM > maxSnapCorridorM || !bestDistM.isFinite) {
      return (lat: latSmooth, lon: lonSmooth);
    }

    final alpha = (softPullFactor * (1.0 - (bestDistM / maxSnapCorridorM) * 0.4))
        .clamp(0.0, 1.0);
    return (
      lat: projFrame.lat(bestNorthM * alpha),
      lon: projFrame.lon(bestEastM * alpha),
    );
  }

  void reset() {
    _window.clear();
  }
}
