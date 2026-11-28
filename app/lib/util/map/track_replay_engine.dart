import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:hiiko/util/geo/geo_math.dart'
    show bearingDeg, haversineMeters;
import 'package:hiiko/util/gpx/activity_segment_classifier.dart'
    show ActivitySegmentKind, ClassifiedActivitySegment;
import 'package:hiiko/util/gpx/gps_track_cropper.dart'
    show TimedNavTrackPoint;
import 'package:hiiko/util/map/terrain_3d.dart'
    show FlyoverCameraSpec, flyoverCameraForProgress, kTerrain3dSupported;

/// Heatmap color encoding mode for [TrackReplayEngine.buildHeatmapGeoJson].
enum ReplayHeatmapColorMode { speed, slope }

/// Evaluated telemetry and 3D camera state at the active replay cursor (`K3-1`).
@immutable
class TrackReplaySample {
  const TrackReplaySample({
    required this.pointIndex,
    required this.lat,
    required this.lon,
    required this.eleM,
    required this.speedKmh,
    required this.gradePct,
    required this.segmentKind,
    required this.camera,
  });

  final int pointIndex;
  final double lat;
  final double lon;
  final double eleM;
  final double speedKmh;
  final double gradePct;
  final ActivitySegmentKind segmentKind;
  final FlyoverCameraSpec camera;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TrackReplaySample &&
        other.pointIndex == pointIndex &&
        other.lat == lat &&
        other.lon == lon &&
        other.eleM == eleM &&
        other.speedKmh == speedKmh &&
        other.gradePct == gradePct &&
        other.segmentKind == segmentKind &&
        other.camera.lat == camera.lat &&
        other.camera.lon == camera.lon &&
        other.camera.bearingDeg == camera.bearingDeg &&
        other.camera.pitchDeg == camera.pitchDeg &&
        other.camera.zoom == camera.zoom;
  }

  @override
  int get hashCode => Object.hash(
    pointIndex,
    lat,
    lon,
    eleM,
    speedKmh,
    gradePct,
    segmentKind,
    camera.lat,
    camera.lon,
    camera.bearingDeg,
    camera.pitchDeg,
    camera.zoom,
  );
}

class _TrackEdgeInfo {
  const _TrackEdgeInfo({
    required this.distM,
    required this.speedKmh,
    required this.gradePct,
    required this.kind,
    required this.bearingDeg,
  });

  final double distM;
  final double speedKmh;
  final double gradePct;
  final ActivitySegmentKind kind;
  final double bearingDeg;
}

class _SpanVertex {
  const _SpanVertex({
    required this.pointIndex,
    required this.lat,
    required this.lon,
    required this.eleM,
    required this.spanCumDistM,
    required this.globalCumDistM,
    required this.segBearingDeg,
    required this.speedKmh,
    required this.gradePct,
    required this.kind,
  });

  final int pointIndex;
  final double lat;
  final double lon;
  final double eleM;
  final double spanCumDistM;
  final double globalCumDistM;
  final double segBearingDeg;
  final double speedKmh;
  final double gradePct;
  final ActivitySegmentKind kind;
}

class _ActiveSpan {
  const _ActiveSpan({
    required this.vertices,
    required this.startGlobalDistM,
    required this.endGlobalDistM,
  });

  final List<_SpanVertex> vertices;
  final double startGlobalDistM;
  final double endGlobalDistM;

  double get spanLengthM => math.max(0.0, endGlobalDistM - startGlobalDistM);
}

/// Stateful GPS track replay engine supporting 3D flyover camera evaluation,
/// lift/pause skipping over classified segments, playback speed multipliers
/// (`1x`, `2x`, `4x`), and speed/slope GeoJSON heatmap generation (`K3-1`).
class TrackReplayEngine extends ChangeNotifier {
  TrackReplayEngine({
    required List<TimedNavTrackPoint> points,
    required List<ClassifiedActivitySegment> segments,
    double playbackSpeed = 1.0,
    this._skipLiftsAndPauses = false,
    this._colorMode = ReplayHeatmapColorMode.speed,
    this.baseDuration = const Duration(seconds: 15),
    this.bearingSmoothingHalfWindowM = 120.0,
    this.terrainSupported = kTerrain3dSupported,
  }) : points = List<TimedNavTrackPoint>.unmodifiable(points),
       segments = List<ClassifiedActivitySegment>.unmodifiable(segments),
       _playbackSpeed =
           playbackSpeed.isFinite && playbackSpeed > 0 ? playbackSpeed : 1.0 {
    _edges = _computeEdges(this.points, this.segments);
    _rebuildTimeline();
    _updateSampleForProgress();
  }

  /// Semantic 4-band heatmap palette (`#22C55E` -> `#F59E0B` -> `#EF4444` -> `#8B5CF6`).
  static const String kColorLow = '#22C55E';
  static const String kColorModerate = '#F59E0B';
  static const String kColorHigh = '#EF4444';
  static const String kColorExtreme = '#8B5CF6';

  final List<TimedNavTrackPoint> points;
  final List<ClassifiedActivitySegment> segments;
  final Duration baseDuration;
  final double bearingSmoothingHalfWindowM;
  final bool terrainSupported;

  late final List<_TrackEdgeInfo> _edges;
  List<_ActiveSpan> _activeSpans = const [];
  List<_SpanVertex> _flatVertices = const [];
  double _totalActiveDistM = 0.0;

  double _progress = 0.0;
  double _playbackSpeed;
  bool _skipLiftsAndPauses;
  ReplayHeatmapColorMode _colorMode;
  TrackReplaySample? _activePoint;
  bool _disposed = false;

  /// Normalized replay progress in `[0.0, 1.0]`.
  double get progress => _progress;
  set progress(double value) => seek(value);

  /// Current active point index in [points], or `0` when no active sample exists.
  int get replayIndex => _activePoint?.pointIndex ?? 0;

  /// Current playback speed multiplier (e.g. `1.0`, `2.0`, `4.0`).
  double get playbackSpeed => _playbackSpeed;
  set playbackSpeed(double value) {
    if (!value.isFinite || value <= 0 || value == _playbackSpeed) return;
    _playbackSpeed = value;
    _notify();
  }

  /// When `true`, skips `lift`, `pause`, and `vehicleDrive` segments during replay.
  bool get skipLiftsAndPauses => _skipLiftsAndPauses;
  set skipLiftsAndPauses(bool value) {
    if (value == _skipLiftsAndPauses) return;
    _skipLiftsAndPauses = value;
    _rebuildTimeline();
    _updateSampleForProgress();
    _notify();
  }

  /// Active heatmap color mode (`speed` vs `slope`).
  ReplayHeatmapColorMode get colorMode => _colorMode;
  set colorMode(ReplayHeatmapColorMode value) {
    if (value == _colorMode) return;
    _colorMode = value;
    _notify();
  }

  /// Currently evaluated replay sample at [progress], or `null` if [points] is
  /// empty or all segments were filtered out.
  TrackReplaySample? get activePoint => _activePoint;

  /// Cumulative distance in meters across the active replay timeline.
  double get totalActiveDistanceM => _totalActiveDistM;

  /// Maps speed in `km/h` to the semantic 4-band hex color.
  static String colorForSpeedKmh(double speedKmh) {
    final v = speedKmh.isFinite ? math.max(0.0, speedKmh) : 0.0;
    if (v < 10.0) return kColorLow;
    if (v < 25.0) return kColorModerate;
    if (v < 45.0) return kColorHigh;
    return kColorExtreme;
  }

  /// Converts signed percentage grade (`rise / run * 100`) to absolute slope angle in degrees.
  static double slopeDegreesFromGradePct(double gradePct) {
    if (!gradePct.isFinite) return 0.0;
    return math.atan(gradePct.abs() / 100.0) * 180.0 / math.pi;
  }

  /// Maps grade percentage (`slope` in degrees: `<15°`, `15..25°`, `25..35°`, `>=35°`)
  /// to the semantic 4-band hex color.
  static String colorForSlopeGradePct(double gradePct) {
    final deg = slopeDegreesFromGradePct(gradePct);
    if (deg < 15.0) return kColorLow;
    if (deg < 25.0) return kColorModerate;
    if (deg < 35.0) return kColorHigh;
    return kColorExtreme;
  }

  /// Seeks directly to [nextProgress] clamped to `[0.0, 1.0]` and updates [activePoint].
  void seek(double nextProgress) {
    final clamped = nextProgress.isFinite ? nextProgress.clamp(0.0, 1.0) : 0.0;
    _progress = clamped;
    _updateSampleForProgress();
    _notify();
  }

  /// Resets replay cursor to the start (`progress = 0.0`).
  void reset() => seek(0.0);

  /// Advances [progress] over elapsed wall-clock delta [dt] scaled by [playbackSpeed].
  void advance(Duration dt) {
    if (dt <= Duration.zero || baseDuration <= Duration.zero) return;
    final delta =
        (dt.inMicroseconds / baseDuration.inMicroseconds) * _playbackSpeed;
    if (!delta.isFinite || delta <= 0) return;
    seek(_progress + delta);
  }

  /// Builds a valid GeoJSON `FeatureCollection` dividing the track polyline into
  /// colored `LineString` segments by [mode] (defaults to [colorMode]).
  Map<String, dynamic> buildHeatmapGeoJson({ReplayHeatmapColorMode? mode}) {
    final activeMode = mode ?? _colorMode;
    final features = <Map<String, dynamic>>[];

    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      if (!a.lat.isFinite ||
          !a.lon.isFinite ||
          !b.lat.isFinite ||
          !b.lon.isFinite) {
        continue;
      }
      final edge = _edges[i];
      final hexColor = activeMode == ReplayHeatmapColorMode.speed
          ? colorForSpeedKmh(edge.speedKmh)
          : colorForSlopeGradePct(edge.gradePct);

      features.add(<String, dynamic>{
        'type': 'Feature',
        'properties': <String, dynamic>{
          'color': hexColor,
          'speedKmh': double.parse(edge.speedKmh.toStringAsFixed(2)),
          'gradePct': double.parse(edge.gradePct.toStringAsFixed(2)),
          'segmentKind': edge.kind.name,
        },
        'geometry': <String, dynamic>{
          'type': 'LineString',
          'coordinates': <List<double>>[
            <double>[a.lon, a.lat],
            <double>[b.lon, b.lat],
          ],
        },
      });
    }

    return <String, dynamic>{
      'type': 'FeatureCollection',
      'features': features,
    };
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  static List<_TrackEdgeInfo> _computeEdges(
    List<TimedNavTrackPoint> points,
    List<ClassifiedActivitySegment> segments,
  ) {
    final n = points.length;
    if (n == 0) return const [];

    // Pre-map each edge index (1..n-1) to its covering segment.
    final edgeSegment = List<ClassifiedActivitySegment?>.filled(n, null);
    for (final seg in segments) {
      final lo = math.max(1, seg.startIndex + 1);
      final hi = math.min(n - 1, seg.endIndex);
      for (var e = lo; e <= hi; e++) {
        edgeSegment[e] = seg;
      }
    }

    final edges = List<_TrackEdgeInfo>.filled(
      n,
      const _TrackEdgeInfo(
        distM: 0.0,
        speedKmh: 0.0,
        gradePct: 0.0,
        kind: ActivitySegmentKind.ascentHike,
        bearingDeg: 0.0,
      ),
    );

    for (var i = 1; i < n; i++) {
      final prev = points[i - 1];
      final curr = points[i];

      var d = haversineMeters(prev.lat, prev.lon, curr.lat, curr.lon);
      if (!d.isFinite) {
        final fallback = curr.distanceM - prev.distanceM;
        d = fallback.isFinite && fallback > 0 ? fallback : 0.0;
      }

      final seg = edgeSegment[i];
      final kind = seg?.kind ?? ActivitySegmentKind.ascentHike;

      var speedKmh = 0.0;
      final tPrev = prev.time;
      final tCurr = curr.time;
      if (tPrev != null && tCurr != null) {
        final dtSec = tCurr.difference(tPrev).inMicroseconds / 1e6;
        if (dtSec > 0) {
          speedKmh = (d / dtSec) * 3.6;
        }
      } else if (seg != null && seg.avgSpeedMps.isFinite && seg.avgSpeedMps > 0) {
        speedKmh = seg.avgSpeedMps * 3.6;
      }
      if (!speedKmh.isFinite || speedKmh < 0) speedKmh = 0.0;

      var gradePct = 0.0;
      if (d > 0.5 &&
          prev.hasElevation &&
          curr.hasElevation &&
          prev.ele.isFinite &&
          curr.ele.isFinite) {
        gradePct = ((curr.ele - prev.ele) / d) * 100.0;
      } else if (curr.gradePct.isFinite) {
        gradePct = curr.gradePct;
      }

      final brg = d > 0.05
          ? bearingDeg(prev.lat, prev.lon, curr.lat, curr.lon)
          : (i > 1 ? edges[i - 1].bearingDeg : 0.0);

      edges[i] = _TrackEdgeInfo(
        distM: d,
        speedKmh: speedKmh,
        gradePct: gradePct,
        kind: kind,
        bearingDeg: brg,
      );
    }

    // Backfill edge 0 with edge 1's kind/telemetry for convenience when n >= 2.
    if (n >= 2) {
      edges[0] = edges[1];
    } else if (segments.isNotEmpty) {
      edges[0] = _TrackEdgeInfo(
        distM: 0.0,
        speedKmh: 0.0,
        gradePct: points[0].gradePct.isFinite ? points[0].gradePct : 0.0,
        kind: segments.first.kind,
        bearingDeg: 0.0,
      );
    }

    return edges;
  }

  void _rebuildTimeline() {
    final n = points.length;
    if (n == 0) {
      _activeSpans = const [];
      _flatVertices = const [];
      _totalActiveDistM = 0.0;
      return;
    }

    if (n == 1) {
      final kind = _edges[0].kind;
      if (_skipLiftsAndPauses && segments.isNotEmpty && !kind.isActive) {
        _activeSpans = const [];
        _flatVertices = const [];
        _totalActiveDistM = 0.0;
        return;
      }
      final v = _SpanVertex(
        pointIndex: 0,
        lat: points[0].lat,
        lon: points[0].lon,
        eleM: points[0].ele.isFinite ? points[0].ele : 0.0,
        spanCumDistM: 0.0,
        globalCumDistM: 0.0,
        segBearingDeg: 0.0,
        speedKmh: 0.0,
        gradePct: points[0].gradePct.isFinite ? points[0].gradePct : 0.0,
        kind: kind,
      );
      _activeSpans = [
        _ActiveSpan(vertices: [v], startGlobalDistM: 0.0, endGlobalDistM: 0.0),
      ];
      _flatVertices = [v];
      _totalActiveDistM = 0.0;
      return;
    }

    bool isEdgeIncluded(int edgeIndex) {
      if (!_skipLiftsAndPauses || segments.isEmpty) return true;
      return _edges[edgeIndex].kind.isActive;
    }

    final spans = <_ActiveSpan>[];
    final flat = <_SpanVertex>[];
    var globalDist = 0.0;

    var e = 1;
    while (e < n) {
      if (!isEdgeIncluded(e)) {
        e++;
        continue;
      }
      final firstEdge = e;
      while (e < n && isEdgeIncluded(e)) {
        e++;
      }
      final lastEdge = e - 1;

      final spanStartGlobal = globalDist;
      var spanDist = 0.0;
      final vertices = <_SpanVertex>[];

      for (var ptIdx = firstEdge - 1; ptIdx <= lastEdge; ptIdx++) {
        if (ptIdx > firstEdge - 1) {
          final hop = _edges[ptIdx].distM;
          spanDist += hop;
          globalDist += hop;
        }
        final pt = points[ptIdx];
        final edgeForVertex = ptIdx == firstEdge - 1
            ? _edges[firstEdge]
            : _edges[ptIdx];
        final nextEdge = ptIdx < lastEdge
            ? _edges[ptIdx + 1]
            : _edges[ptIdx];

        final vertex = _SpanVertex(
          pointIndex: ptIdx,
          lat: pt.lat,
          lon: pt.lon,
          eleM: pt.ele.isFinite ? pt.ele : 0.0,
          spanCumDistM: spanDist,
          globalCumDistM: globalDist,
          segBearingDeg: nextEdge.bearingDeg,
          speedKmh: edgeForVertex.speedKmh,
          gradePct: edgeForVertex.gradePct,
          kind: edgeForVertex.kind,
        );
        vertices.add(vertex);
        flat.add(vertex);
      }

      spans.add(
        _ActiveSpan(
          vertices: vertices,
          startGlobalDistM: spanStartGlobal,
          endGlobalDistM: globalDist,
        ),
      );
    }

    _activeSpans = spans;
    _flatVertices = flat;
    _totalActiveDistM = globalDist;
  }

  void _updateSampleForProgress() {
    if (_activeSpans.isEmpty || _flatVertices.isEmpty) {
      _activePoint = null;
      return;
    }

    if (_totalActiveDistM <= 0.0) {
      final maxIdx = _flatVertices.length - 1;
      final pos = (_progress * maxIdx).round().clamp(0, maxIdx);
      final v = _flatVertices[pos];
      _activePoint = TrackReplaySample(
        pointIndex: v.pointIndex,
        lat: v.lat,
        lon: v.lon,
        eleM: v.eleM,
        speedKmh: v.speedKmh,
        gradePct: v.gradePct,
        segmentKind: v.kind,
        camera: flyoverCameraForProgress(
          lat: v.lat,
          lon: v.lon,
          bearingDeg: v.segBearingDeg,
          totalDistanceM: 0.0,
          terrainSupported: terrainSupported,
        ),
      );
      return;
    }

    final targetGlobalDist = _progress * _totalActiveDistM;
    final span = _findSpanForGlobalDist(targetGlobalDist);
    final localDist = (targetGlobalDist - span.startGlobalDistM).clamp(
      0.0,
      span.spanLengthM,
    );

    final vertices = span.vertices;
    if (vertices.length < 2 || span.spanLengthM <= 0.0) {
      final v = _progress >= 1.0 ? vertices.last : vertices.first;
      _activePoint = TrackReplaySample(
        pointIndex: v.pointIndex,
        lat: v.lat,
        lon: v.lon,
        eleM: v.eleM,
        speedKmh: v.speedKmh,
        gradePct: v.gradePct,
        segmentKind: v.kind,
        camera: flyoverCameraForProgress(
          lat: v.lat,
          lon: v.lon,
          bearingDeg: v.segBearingDeg,
          totalDistanceM: _totalActiveDistM,
          terrainSupported: terrainSupported,
        ),
      );
      return;
    }

    // Binary search edge in current contiguous span.
    var lo = 0;
    var hi = vertices.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (vertices[mid].spanCumDistM <= localDist) {
        lo = mid;
      } else {
        hi = mid;
      }
    }

    final a = vertices[lo];
    final b = vertices[hi];
    final segLen = b.spanCumDistM - a.spanCumDistM;
    final t = segLen > 0 ? ((localDist - a.spanCumDistM) / segLen).clamp(0.0, 1.0) : 0.0;

    final lat = a.lat + (b.lat - a.lat) * t;
    final lon = a.lon + (b.lon - a.lon) * t;
    final eleM = a.eleM + (b.eleM - a.eleM) * t;
    final pointIndex = _progress >= 1.0
        ? b.pointIndex
        : (t < 0.5 ? a.pointIndex : b.pointIndex);
    final activeEdge = _edges[b.pointIndex];
    final smoothedBearing = _smoothedBearingInSpan(span, localDist);

    _activePoint = TrackReplaySample(
      pointIndex: pointIndex,
      lat: lat,
      lon: lon,
      eleM: eleM,
      speedKmh: activeEdge.speedKmh,
      gradePct: activeEdge.gradePct,
      segmentKind: activeEdge.kind,
      camera: flyoverCameraForProgress(
        lat: lat,
        lon: lon,
        bearingDeg: smoothedBearing,
        totalDistanceM: _totalActiveDistM,
        terrainSupported: terrainSupported,
      ),
    );
  }

  _ActiveSpan _findSpanForGlobalDist(double targetGlobalDist) {
    if (_progress >= 1.0) return _activeSpans.last;
    if (_progress <= 0.0) return _activeSpans.first;
    for (var i = 0; i < _activeSpans.length; i++) {
      final span = _activeSpans[i];
      if (targetGlobalDist < span.endGlobalDistM ||
          i == _activeSpans.length - 1) {
        return span;
      }
    }
    return _activeSpans.last;
  }

  double _smoothedBearingInSpan(_ActiveSpan span, double centerDistM) {
    final vertices = span.vertices;
    final spanTotal = span.spanLengthM;
    if (vertices.length < 2 || spanTotal <= 0) return 0.0;

    final winStart = math.max(0.0, centerDistM - bearingSmoothingHalfWindowM);
    final winEnd = math.min(
      spanTotal,
      centerDistM + bearingSmoothingHalfWindowM,
    );

    var sumCos = 0.0;
    var sumSin = 0.0;

    var lo = 0;
    var hi = vertices.length - 2;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (vertices[mid + 1].spanCumDistM <= winStart) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }

    for (var i = lo; i < vertices.length - 1; i++) {
      final segStart = vertices[i].spanCumDistM;
      final segEnd = vertices[i + 1].spanCumDistM;
      if (segEnd <= winStart) continue;
      if (segStart >= winEnd) break;

      final overlap = math.min(segEnd, winEnd) - math.max(segStart, winStart);
      if (overlap <= 0) continue;

      final rad = vertices[i].segBearingDeg * math.pi / 180.0;
      sumCos += math.cos(rad) * overlap;
      sumSin += math.sin(rad) * overlap;
    }

    if (sumCos.abs() < 1e-9 && sumSin.abs() < 1e-9) {
      return vertices.first.segBearingDeg;
    }
    final deg = math.atan2(sumSin, sumCos) * 180.0 / math.pi;
    return (deg + 360.0) % 360.0;
  }
}
