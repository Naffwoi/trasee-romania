import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/map/safe_camera.dart';

/// Result of DD-1.10 Step 0 spike on MapLibre Native iOS 6.29.0 / Android 13.5+:
/// MapLibre Native does not support root 3D `terrain` DEM mesh yet; 3D mode
/// uses tilted relief (pitch 60°, hillshade exaggeration fallback).
const bool kTerrain3dSupported = false;

@immutable
class FlyoverCameraSpec {
  const FlyoverCameraSpec({
    required this.lat,
    required this.lon,
    required this.bearingDeg,
    required this.pitchDeg,
    required this.zoom,
  });

  final double lat;
  final double lon;
  final double bearingDeg;
  final double pitchDeg;
  final double zoom;
}

/// Computes the 3D/2.5D camera target (`DI-13`) for a given point and smoothed
/// tangent [bearingDeg] along a trail of [totalDistanceM].
FlyoverCameraSpec flyoverCameraForProgress({
  required double lat,
  required double lon,
  required double bearingDeg,
  required double totalDistanceM,
  bool terrainSupported = kTerrain3dSupported,
}) {
  final safeDistKm = math.max(totalDistanceM, 1000.0) / 1000.0;
  final zoom = (14.75 - math.log(safeDistKm) * 0.25).clamp(12.8, 15.2);
  final pitchDeg = terrainSupported ? 62.0 : 60.0;
  final normalizedBearing = ((bearingDeg % 360.0) + 360.0) % 360.0;
  return FlyoverCameraSpec(
    lat: lat,
    lon: lon,
    bearingDeg: normalizedBearing,
    pitchDeg: pitchDeg,
    zoom: zoom,
  );
}

Future<void> apply3dCamera(ml.MapController c, bool on) async {
  try {
    await c.safeAnimateCamera(
      pitch: on ? 60 : 0,
      nativeDuration: const Duration(milliseconds: 600),
      tag: 'terrain_3d',
    );
  } catch (_) {}
}

String withTerrain(
  String styleJson, {
  required bool on,
  required bool terrainSupported,
}) {
  if (!on) return styleJson;

  final doc = jsonDecode(styleJson) as Map<String, dynamic>;
  if (terrainSupported) {
    doc['terrain'] = <String, Object?>{
      'source': 'hillshadeSource',
      'exaggeration': 1.3,
    };
  } else {
    final layers = doc['layers'];
    if (layers is List) {
      for (final layer in layers) {
        if (layer is Map<String, dynamic> &&
            (layer['id'] == 'hillshade' || layer['type'] == 'hillshade')) {
          final paint =
              (layer['paint'] as Map<String, dynamic>?) ?? <String, dynamic>{};
          paint['hillshade-exaggeration'] = 0.8;
          layer['paint'] = paint;
        }
      }
    }
  }
  return jsonEncode(doc);
}

/// Applies tilted/3D terrain styling (via [withTerrain]) and, when
/// [sunAzimuthDeg] is finite, aligns every MapLibre `hillshade` layer's
/// `hillshade-illumination-direction` to `((sunAzimuthDeg % 360) + 360) % 360`.
String withTerrainAndSun(
  String styleJson, {
  required bool on,
  required bool terrainSupported,
  double? sunAzimuthDeg,
}) {
  final hasSun = sunAzimuthDeg != null && sunAzimuthDeg.isFinite;
  final baseJson = on
      ? withTerrain(
          styleJson,
          on: true,
          terrainSupported: terrainSupported,
        )
      : styleJson;
  if (!hasSun) return baseJson;

  final normalizedAz = ((sunAzimuthDeg % 360.0) + 360.0) % 360.0;
  final doc = jsonDecode(baseJson) as Map<String, dynamic>;
  final layers = doc['layers'];
  if (layers is List) {
    for (final layer in layers) {
      if (layer is Map<String, dynamic> &&
          (layer['id'] == 'hillshade' || layer['type'] == 'hillshade')) {
        final paint =
            (layer['paint'] as Map<String, dynamic>?) ?? <String, dynamic>{};
        paint['hillshade-illumination-direction'] = normalizedAz;
        layer['paint'] = paint;
      }
    }
  }
  return jsonEncode(doc);
}
