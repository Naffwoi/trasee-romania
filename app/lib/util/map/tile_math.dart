import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:maplibre/maplibre.dart';

/// Maximum Web Mercator tile zoom supported by `/api/v1/trails/clusters/{z}/{x}/{y}`.
const int kMaxClusterTileZoom = 17;

/// Maximum number of cluster tiles fetched for a single viewport; if exceeded,
/// zoom steps down until the tile count fits or `z == 0`.
const int kMaxClusterTilesPerQuery = 16;

const double _kMaxMercatorLat = 85.0511287798066;

@immutable
class TileCoord {
  final int z;
  final int x;
  final int y;

  const TileCoord({required this.z, required this.x, required this.y});

  String get cacheKey => '$z/$x/$y';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TileCoord && z == other.z && x == other.x && y == other.y;

  @override
  int get hashCode => Object.hash(z, x, y);

  @override
  String toString() => 'TileCoord(z: $z, x: $x, y: $y)';
}

int _lngToTileX(double lng, int z) {
  final n = 1 << z;
  final clamped = lng.clamp(-180.0, 180.0);
  final mx = clamped / 360.0 + 0.5;
  return (mx * n).floor().clamp(0, n - 1);
}

int _latToTileY(double lat, int z) {
  final n = 1 << z;
  final clamped = lat.clamp(-_kMaxMercatorLat, _kMaxMercatorLat);
  final sin = math.sin(clamped * math.pi / 180.0);
  final my = (0.5 - (0.25 * math.log((1.0 + sin) / (1.0 - sin))) / math.pi)
      .clamp(0.0, 1.0);
  return (my * n).floor().clamp(0, n - 1);
}

double _wrapLongitude(double lng) {
  if (lng >= -180.0 && lng <= 180.0) return lng;
  return ((((lng + 180.0) % 360.0) + 360.0) % 360.0) - 180.0;
}

/// Normalizes a (possibly unwrapped, e.g. MapLibre `-190..-170`) longitude
/// range into one or two spans inside `[-180, 180]`.
List<(double, double)> _longitudeSpans(double west, double east) {
  var width = east - west;
  // Wrapped input crossing the antimeridian: `west > east` (e.g. 175 -> -175).
  if (width < 0 && west >= -180.0 && west <= 180.0 && east >= -180.0 && east <= 180.0) {
    width += 360.0;
  }
  if (!width.isFinite || width < 0) width = 0;
  if (width >= 360.0) return const <(double, double)>[(-180.0, 180.0)];
  final start = _wrapLongitude(west);
  final end = start + width;
  if (end <= 180.0) return <(double, double)>[(start, end)];
  return <(double, double)>[(start, 180.0), (-180.0, end - 360.0)];
}

/// Returns the Web Mercator tiles covering [bounds] at [zoom].
///
/// Zoom is floored and clamped to `[0, 17]`. If more than 16 tiles would be
/// requested, zoom is repeatedly stepped down by 1 (down to 0) until `<= 16`
/// tiles cover the viewport. Antimeridian crossings (`longitudeWest >
/// longitudeEast`) are split into `[west, 180]` and `[-180, east]`.
List<TileCoord> tilesForBounds(LngLatBounds bounds, double zoom) {
  int z = zoom.isFinite ? zoom.floor().clamp(0, kMaxClusterTileZoom) : 0;

  final double southLat = math.min(bounds.latitudeSouth, bounds.latitudeNorth);
  final double northLat = math.max(bounds.latitudeSouth, bounds.latitudeNorth);

  final List<(double, double)> lngSpans = _longitudeSpans(
    bounds.longitudeWest,
    bounds.longitudeEast,
  );

  while (true) {
    final yMin = _latToTileY(northLat, z);
    final yMax = _latToTileY(southLat, z);
    final tiles = LinkedHashSet<TileCoord>();
    var exceeded = false;

    for (final (west, east) in lngSpans) {
      final xMin = _lngToTileX(west, z);
      final xMax = _lngToTileX(east, z);
      for (var x = xMin; x <= xMax; x++) {
        for (var y = yMin; y <= yMax; y++) {
          tiles.add(TileCoord(z: z, x: x, y: y));
          if (tiles.length > kMaxClusterTilesPerQuery && z > 0) {
            exceeded = true;
            break;
          }
        }
        if (exceeded) break;
      }
      if (exceeded) break;
    }

    if (!exceeded || z == 0) {
      return tiles.toList(growable: false);
    }
    z--;
  }
}
