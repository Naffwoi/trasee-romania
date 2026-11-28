import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/geo/geo_math.dart'
    show bearingDeg, haversineMeters;
import 'package:hiiko/util/map/terrain_3d.dart';

/// Camera + along-track cursor frame emitted during a 15-second trail flyover
/// (`I4-2`, `DI-13`).
@immutable
class FlyoverCameraFrame {
  const FlyoverCameraFrame({
    required this.progress,
    required this.distanceM,
    required this.lat,
    required this.lon,
    required this.bearingDeg,
    required this.pitchDeg,
    required this.zoom,
  });

  final double progress;
  final double distanceM;
  final double lat;
  final double lon;
  final double bearingDeg;
  final double pitchDeg;
  final double zoom;
}

double _haversineMeters(double lat1, double lon1, double lat2, double lon2) =>
    haversineMeters(lat1, lon1, lat2, lon2);

double _forwardBearingDeg(double lat1, double lon1, double lat2, double lon2) =>
    bearingDeg(lat1, lon1, lat2, lon2);

class _ArcVertex {
  const _ArcVertex({
    required this.lat,
    required this.lon,
    required this.cumDistM,
    required this.segBearingDeg,
  });

  final double lat;
  final double lon;
  final double cumDistM;
  final double segBearingDeg;
}

/// Drives a smooth 15-second camera flyover along a trail polyline (`I4-2`),
/// resampling uniformly by cumulative arc-length, smoothing camera bearing over
/// a `±120 m` window via circular vector integration, and halting immediately
/// on manual map gestures (`CameraChangeReason.apiGesture`).
class TrailFlyoverController {
  TrailFlyoverController({
    required TickerProvider vsync,
    required List<({double lat, double lon})> points,
    required this.onCameraFrame,
    this.onCompleted,
    this.duration = const Duration(seconds: 15),
    this.bearingSmoothingHalfWindowM = 120.0,
    this.terrainSupported = kTerrain3dSupported,
  }) : _vertices = _buildArcTable(points) {
    _anim = AnimationController(vsync: vsync, duration: duration)
      ..addListener(_onTick)
      ..addStatusListener(_onStatus);
  }

  final void Function(FlyoverCameraFrame frame) onCameraFrame;
  final VoidCallback? onCompleted;
  final Duration duration;
  final double bearingSmoothingHalfWindowM;
  final bool terrainSupported;

  final List<_ArcVertex> _vertices;
  late final AnimationController _anim;
  final ValueNotifier<bool> _isPlaying = ValueNotifier<bool>(false);
  bool _disposed = false;

  bool get isPlaying => _isPlaying.value;

  double get totalDistanceM =>
      _vertices.isEmpty ? 0.0 : _vertices.last.cumDistM;

  static List<_ArcVertex> _buildArcTable(List<({double lat, double lon})> raw) {
    if (raw.isEmpty) return const [];
    final out = <_ArcVertex>[];
    var cum = 0.0;
    for (var i = 0; i < raw.length; i++) {
      final curr = raw[i];
      if (i > 0) {
        final prev = raw[i - 1];
        final hop = _haversineMeters(prev.lat, prev.lon, curr.lat, curr.lon);
        if (hop.isFinite && hop > 0.05) {
          cum += hop;
        } else {
          continue;
        }
      }
      final nextIdx = i + 1 < raw.length ? i + 1 : i;
      final prevIdx = i > 0 ? i - 1 : 0;
      final bearing = nextIdx != prevIdx
          ? _forwardBearingDeg(
              raw[i < raw.length - 1 ? i : prevIdx].lat,
              raw[i < raw.length - 1 ? i : prevIdx].lon,
              raw[nextIdx].lat,
              raw[nextIdx].lon,
            )
          : 0.0;
      out.add(
        _ArcVertex(
          lat: curr.lat,
          lon: curr.lon,
          cumDistM: cum,
          segBearingDeg: bearing,
        ),
      );
    }
    if (out.length == 1) {
      out.add(
        _ArcVertex(
          lat: out.first.lat,
          lon: out.first.lon,
          cumDistM: 0.0,
          segBearingDeg: 0.0,
        ),
      );
    }
    return out;
  }

  /// Pure evaluation of the camera frame at normalized [progress] in `[0..1]`.
  FlyoverCameraFrame frameAtProgress(double progress) {
    final p = progress.clamp(0.0, 1.0);
    if (_vertices.isEmpty) {
      return const FlyoverCameraFrame(
        progress: 0,
        distanceM: 0,
        lat: 0,
        lon: 0,
        bearingDeg: 0,
        pitchDeg: 60,
        zoom: 14.3,
      );
    }
    final total = totalDistanceM;
    final targetDist = p * total;
    final pos = _interpolatePosition(targetDist);
    final bearing = _smoothedBearingAt(targetDist);
    final cam = flyoverCameraForProgress(
      lat: pos.lat,
      lon: pos.lon,
      bearingDeg: bearing,
      totalDistanceM: total,
      terrainSupported: terrainSupported,
    );

    return FlyoverCameraFrame(
      progress: p,
      distanceM: targetDist,
      lat: cam.lat,
      lon: cam.lon,
      bearingDeg: cam.bearingDeg,
      pitchDeg: cam.pitchDeg,
      zoom: cam.zoom,
    );
  }

  ({double lat, double lon}) _interpolatePosition(double distM) {
    if (_vertices.length < 2 || distM <= 0) {
      return (lat: _vertices.first.lat, lon: _vertices.first.lon);
    }
    if (distM >= _vertices.last.cumDistM) {
      return (lat: _vertices.last.lat, lon: _vertices.last.lon);
    }
    var lo = 0;
    var hi = _vertices.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (_vertices[mid].cumDistM <= distM) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final a = _vertices[lo];
    final b = _vertices[hi];
    final span = b.cumDistM - a.cumDistM;
    final t = span > 0 ? (distM - a.cumDistM) / span : 0.0;
    return (
      lat: a.lat + (b.lat - a.lat) * t,
      lon: a.lon + (b.lon - a.lon) * t,
    );
  }

  double _smoothedBearingAt(double centerDistM) {
    if (_vertices.length < 2 || totalDistanceM <= 0) return 0.0;
    final winStart = math.max(0.0, centerDistM - bearingSmoothingHalfWindowM);
    final winEnd = math.min(
      totalDistanceM,
      centerDistM + bearingSmoothingHalfWindowM,
    );

    var sumCos = 0.0;
    var sumSin = 0.0;
    // Binary-search the first segment whose end exceeds winStart (O(log N)).
    var lo = 0;
    var hi = _vertices.length - 2;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_vertices[mid + 1].cumDistM <= winStart) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    for (var i = lo; i < _vertices.length - 1; i++) {
      final segStart = _vertices[i].cumDistM;
      final segEnd = _vertices[i + 1].cumDistM;
      if (segEnd <= winStart) continue;
      if (segStart >= winEnd) break;

      final overlap = math.min(segEnd, winEnd) - math.max(segStart, winStart);
      if (overlap <= 0) continue;

      final rad = _vertices[i].segBearingDeg * math.pi / 180.0;
      sumCos += math.cos(rad) * overlap;
      sumSin += math.sin(rad) * overlap;
    }

    if (sumCos.abs() < 1e-9 && sumSin.abs() < 1e-9) {
      return _vertices.first.segBearingDeg;
    }
    final deg = math.atan2(sumSin, sumCos) * 180.0 / math.pi;
    return (deg + 360.0) % 360.0;
  }

  void _onTick() {
    if (_disposed || !_isPlaying.value) return;
    onCameraFrame(frameAtProgress(_anim.value));
  }

  void _onStatus(AnimationStatus status) {
    if (_disposed) return;
    if (status == AnimationStatus.completed && _isPlaying.value) {
      _isPlaying.value = false;
      onCameraFrame(frameAtProgress(1.0));
      onCompleted?.call();
    }
  }

  /// Starts the 15-second flyover from the trailhead (`progress = 0.0`).
  void start() {
    if (_disposed || _vertices.length < 2) return;
    _isPlaying.value = true;
    onCameraFrame(frameAtProgress(0.0));
    _anim.forward(from: 0.0);
  }

  /// Stops playback cleanly at the current position.
  void stop() {
    if (_disposed || !_isPlaying.value) return;
    _isPlaying.value = false;
    _anim.stop(canceled: true);
  }

  /// Halts flyover immediately when the user manually drags or pinches the map.
  void pauseOnUserGesture() => stop();

  /// Convenience hook for `MapEventStartMoveCamera`: stops only on
  /// `CameraChangeReason.apiGesture`.
  void handleCameraMoveReason(ml.CameraChangeReason reason) {
    if (reason == ml.CameraChangeReason.apiGesture) {
      pauseOnUserGesture();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _isPlaying.value = false;
    _anim.dispose();
    _isPlaying.dispose();
  }
}
