import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/util/geo/geo_math.dart' show kEarthRadiusM;
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

const double _degToRad = math.pi / 180.0;
const double _radToDeg = 180.0 / math.pi;
const double _metersPerDegLat = _degToRad * kEarthRadiusM;

/// Offline DEM slope-angle and aspect avalanche exposure report for a route (`CK-7`).
@immutable
class RouteAvalancheExposureReport {
  const RouteAvalancheExposureReport({
    required this.totalDistanceM,
    required this.meters27To29Deg,
    required this.meters30To34Deg,
    required this.meters35To44Deg,
    required this.meters45PlusDeg,
    required this.maxSlopeDeg,
    required this.dominantHighExposureAspect,
    required this.hasDemCoverage,
  });

  static const RouteAvalancheExposureReport empty =
      RouteAvalancheExposureReport(
        totalDistanceM: 0.0,
        meters27To29Deg: 0.0,
        meters30To34Deg: 0.0,
        meters35To44Deg: 0.0,
        meters45PlusDeg: 0.0,
        maxSlopeDeg: 0.0,
        dominantHighExposureAspect: null,
        hasDemCoverage: false,
      );

  final double totalDistanceM;
  final double meters27To29Deg;
  final double meters30To34Deg;
  final double meters35To44Deg;
  final double meters45PlusDeg;
  final double maxSlopeDeg;

  /// Dominant 8-wind downslope aspect (`'N'`, `'NE'`, `'E'`, `'SE'`, `'S'`,
  /// `'SW'`, `'W'`, `'NW'`) across `>= 30°` segments, or `null` when no
  /// `>= 30°` exposure exists or DEM coverage is absent.
  final String? dominantHighExposureAspect;
  final bool hasDemCoverage;

  /// Total route distance in meters across slopes `>= 30°`.
  double get metersIn30PlusDeg =>
      meters30To34Deg + meters35To44Deg + meters45PlusDeg;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RouteAvalancheExposureReport &&
        other.totalDistanceM == totalDistanceM &&
        other.meters27To29Deg == meters27To29Deg &&
        other.meters30To34Deg == meters30To34Deg &&
        other.meters35To44Deg == meters35To44Deg &&
        other.meters45PlusDeg == meters45PlusDeg &&
        other.maxSlopeDeg == maxSlopeDeg &&
        other.dominantHighExposureAspect == dominantHighExposureAspect &&
        other.hasDemCoverage == hasDemCoverage;
  }

  @override
  int get hashCode => Object.hash(
    totalDistanceM,
    meters27To29Deg,
    meters30To34Deg,
    meters35To44Deg,
    meters45PlusDeg,
    maxSlopeDeg,
    dominantHighExposureAspect,
    hasDemCoverage,
  );
}

/// Pure-Dart offline route avalanche terrain exposure analyzer backed by
/// [DemTileGrid] (`CK-7`).
class RouteAvalancheExposureAnalyzer {
  const RouteAvalancheExposureAnalyzer._();

  static const double defaultResampleStepM = 25.0;
  static const double defaultGradientStepM = 30.0;

  static const List<String> _compassWinds = <String>[
    'N',
    'NE',
    'E',
    'SE',
    'S',
    'SW',
    'W',
    'NW',
  ];

  /// Analyzes [points] against offline [demTileGrid] elevations.
  ///
  /// Segments are resampled at `<= resampleStepM` (default `25 m`). At each
  /// sample midpoint, slope angle and downslope aspect are evaluated using a
  /// `3x3` Horn finite-difference stencil with `~30 m` meter steps adjusted by
  /// `cos(lat)`. Returns `hasDemCoverage: false` cleanly when [demTileGrid] is
  /// `null` or yields zero valid elevation samples.
  static RouteAvalancheExposureReport analyze(
    List<Geographic> points, {
    DemTileGrid? demTileGrid,
    double resampleStepM = defaultResampleStepM,
    double gradientStepM = defaultGradientStepM,
  }) {
    if (points.length < 2 ||
        !resampleStepM.isFinite ||
        resampleStepM <= 0 ||
        !gradientStepM.isFinite ||
        gradientStepM <= 0) {
      return RouteAvalancheExposureReport.empty;
    }

    var totalDistanceM = 0.0;
    final segments = <({Geographic a, Geographic b, double lengthM})>[];
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      if (!_isFinite(a) || !_isFinite(b)) continue;
      final segDist = SphericalGreatCircle(a).distanceTo(b);
      if (!segDist.isFinite || segDist <= 0) continue;
      totalDistanceM += segDist;
      segments.add((a: a, b: b, lengthM: segDist));
    }

    if (segments.isEmpty) {
      return RouteAvalancheExposureReport.empty;
    }

    if (demTileGrid == null) {
      return RouteAvalancheExposureReport(
        totalDistanceM: totalDistanceM,
        meters27To29Deg: 0.0,
        meters30To34Deg: 0.0,
        meters35To44Deg: 0.0,
        meters45PlusDeg: 0.0,
        maxSlopeDeg: 0.0,
        dominantHighExposureAspect: null,
        hasDemCoverage: false,
      );
    }

    var coveredSamples = 0;
    var meters27To29 = 0.0;
    var meters30To34 = 0.0;
    var meters35To44 = 0.0;
    var meters45Plus = 0.0;
    var maxSlopeDeg = 0.0;
    final aspectWeights = List<double>.filled(_compassWinds.length, 0.0);

    for (final seg in segments) {
      final steps = math.max(1, (seg.lengthM / resampleStepM).ceil());
      final subLen = seg.lengthM / steps;
      final dLat = seg.b.lat - seg.a.lat;
      final dLon = seg.b.lon - seg.a.lon;

      for (var k = 0; k < steps; k++) {
        final t = (k + 0.5) / steps;
        final sampleLat = seg.a.lat + dLat * t;
        final sampleLon = seg.a.lon + dLon * t;

        final terrain = _sampleSlopeAndAspect(
          demTileGrid,
          sampleLat,
          sampleLon,
          gradientStepM,
        );
        if (terrain == null) continue;

        coveredSamples++;
        final slopeDeg = terrain.slopeDeg;
        if (slopeDeg > maxSlopeDeg) {
          maxSlopeDeg = slopeDeg;
        }

        if (slopeDeg >= 45.0) {
          meters45Plus += subLen;
        } else if (slopeDeg >= 35.0) {
          meters35To44 += subLen;
        } else if (slopeDeg >= 30.0) {
          meters30To34 += subLen;
        } else if (slopeDeg >= 27.0) {
          meters27To29 += subLen;
        }

        if (slopeDeg >= 30.0 && terrain.aspectIdx != null) {
          aspectWeights[terrain.aspectIdx!] += subLen;
        }
      }
    }

    if (coveredSamples == 0) {
      return RouteAvalancheExposureReport(
        totalDistanceM: totalDistanceM,
        meters27To29Deg: 0.0,
        meters30To34Deg: 0.0,
        meters35To44Deg: 0.0,
        meters45PlusDeg: 0.0,
        maxSlopeDeg: 0.0,
        dominantHighExposureAspect: null,
        hasDemCoverage: false,
      );
    }

    String? dominantAspect;
    var bestWeight = 0.0;
    for (var i = 0; i < _compassWinds.length; i++) {
      if (aspectWeights[i] > bestWeight) {
        bestWeight = aspectWeights[i];
        dominantAspect = _compassWinds[i];
      }
    }

    return RouteAvalancheExposureReport(
      totalDistanceM: totalDistanceM,
      meters27To29Deg: meters27To29,
      meters30To34Deg: meters30To34,
      meters35To44Deg: meters35To44,
      meters45PlusDeg: meters45Plus,
      maxSlopeDeg: maxSlopeDeg,
      dominantHighExposureAspect: dominantAspect,
      hasDemCoverage: true,
    );
  }

  /// Convenience overload accepting `({double lat, double lon})` records.
  static RouteAvalancheExposureReport analyzeLatLon(
    List<({double lat, double lon})> points, {
    DemTileGrid? demTileGrid,
    double resampleStepM = defaultResampleStepM,
    double gradientStepM = defaultGradientStepM,
  }) {
    return analyze(
      [for (final pt in points) Geographic(lat: pt.lat, lon: pt.lon)],
      demTileGrid: demTileGrid,
      resampleStepM: resampleStepM,
      gradientStepM: gradientStepM,
    );
  }

  static bool _isFinite(Geographic g) => g.lat.isFinite && g.lon.isFinite;

  static ({double slopeDeg, int? aspectIdx})? _sampleSlopeAndAspect(
    DemTileGrid dem,
    double lat,
    double lon,
    double stepM,
  ) {
    final center = _finiteSample(dem, lat, lon);
    if (center == null) return null;

    final dLat = stepM / _metersPerDegLat;
    final cosLat = math.max(0.05, math.cos(lat * _degToRad));
    final dLon = stepM / (_metersPerDegLat * cosLat);

    final nw = _finiteSample(dem, lat + dLat, lon - dLon);
    final n = _finiteSample(dem, lat + dLat, lon);
    final ne = _finiteSample(dem, lat + dLat, lon + dLon);
    final w = _finiteSample(dem, lat, lon - dLon);
    final e = _finiteSample(dem, lat, lon + dLon);
    final sw = _finiteSample(dem, lat - dLat, lon - dLon);
    final s = _finiteSample(dem, lat - dLat, lon);
    final se = _finiteSample(dem, lat - dLat, lon + dLon);

    final double dzdEast;
    final double dzdNorth;

    if (nw != null &&
        n != null &&
        ne != null &&
        w != null &&
        e != null &&
        sw != null &&
        s != null &&
        se != null) {
      final inv8Step = 1.0 / (8.0 * stepM);
      dzdEast = ((ne + 2.0 * e + se) - (nw + 2.0 * w + sw)) * inv8Step;
      dzdNorth = ((nw + 2.0 * n + ne) - (sw + 2.0 * s + se)) * inv8Step;
    } else {
      dzdEast = _axisDerivative(neg: w, center: center, pos: e, stepM: stepM);
      dzdNorth = _axisDerivative(neg: s, center: center, pos: n, stepM: stepM);
    }

    final slopeDeg =
        math.atan(math.sqrt(dzdEast * dzdEast + dzdNorth * dzdNorth)) *
        _radToDeg;
    if (dzdEast == 0.0 && dzdNorth == 0.0) {
      return (slopeDeg: slopeDeg, aspectIdx: null);
    }

    // Downslope vector is (-dzdEast, -dzdNorth): direction the slope faces.
    final azimuthDeg =
        (math.atan2(-dzdEast, -dzdNorth) * _radToDeg + 360.0) % 360.0;
    final aspectIdx = ((azimuthDeg + 22.5) / 45.0).floor() % 8;
    return (slopeDeg: slopeDeg, aspectIdx: aspectIdx);
  }

  static double? _finiteSample(DemTileGrid dem, double lat, double lon) {
    final v = dem.sampleElevationAnyZoom(lat, lon);
    if (v == null || !v.isFinite) return null;
    return v;
  }

  static double _axisDerivative({
    required double? neg,
    required double center,
    required double? pos,
    required double stepM,
  }) {
    if (pos != null && neg != null) {
      return (pos - neg) / (2.0 * stepM);
    }
    if (pos != null) {
      return (pos - center) / stepM;
    }
    if (neg != null) {
      return (center - neg) / stepM;
    }
    return 0.0;
  }
}
