import 'dart:convert';

import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/map/track_replay_engine.dart';

/// Owns the native MapLibre GL style sources and layers that render a
/// [TrackReplayEngine]'s speed/slope heatmap polyline (`GeoJsonSource` +
/// `LineStyleLayer` using `['get', 'color']`) and the live replay cursor
/// (`CircleStyleLayer`) (`K3-1`).
///
/// Designed as a lifecycle helper matching [RouteSegmentLayer] and
/// [TrailViewLayer]: call [update] from `onStyleLoaded` / engine listener
/// ticks and [remove] on disposal.
class TrackReplayHeatmapLayer {
  TrackReplayHeatmapLayer({
    this.heatmapSourceId = kHeatmapSourceId,
    this.casingLayerId = kCasingLayerId,
    this.heatmapLayerId = kHeatmapLayerId,
    this.cursorSourceId = kCursorSourceId,
    this.cursorLayerId = kCursorLayerId,
    this.lineWidth = 5.0,
    this.casingWidth = 7.5,
  });

  static const String kHeatmapSourceId = 'track-replay-heatmap';
  static const String kCasingLayerId = 'track-replay-heatmap-casing';
  static const String kHeatmapLayerId = 'track-replay-heatmap-line';
  static const String kCursorSourceId = 'track-replay-cursor';
  static const String kCursorLayerId = 'track-replay-cursor-circle';

  final String heatmapSourceId;
  final String casingLayerId;
  final String heatmapLayerId;
  final String cursorSourceId;
  final String cursorLayerId;
  final double lineWidth;
  final double casingWidth;

  bool _added = false;
  ml.StyleController? _style;
  String? _lastHeatmapJson;
  String? _lastCursorJson;

  void _forget() {
    _style = null;
    _lastHeatmapJson = null;
    _lastCursorJson = null;
  }

  /// Encodes [sample] as a single-point GeoJSON `FeatureCollection` string
  /// (or an empty `FeatureCollection` when `sample == null`).
  static String buildCursorGeoJson(TrackReplaySample? sample) {
    if (sample == null || !sample.lat.isFinite || !sample.lon.isFinite) {
      return '{"type":"FeatureCollection","features":[]}';
    }
    return jsonEncode(<String, dynamic>{
      'type': 'FeatureCollection',
      'features': <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'Feature',
          'properties': <String, dynamic>{
            'pointIndex': sample.pointIndex,
            'eleM': sample.eleM,
            'speedKmh': sample.speedKmh,
            'gradePct': sample.gradePct,
            'segmentKind': sample.segmentKind.name,
          },
          'geometry': <String, dynamic>{
            'type': 'Point',
            'coordinates': <double>[sample.lon, sample.lat],
          },
        },
      ],
    });
  }

  /// Adds or updates the heatmap polyline and active replay cursor in [style].
  ///
  /// Only uploads sources whose encoded GeoJSON changed since the last upload
  /// on the same [ml.StyleController], keeping per-tick cursor updates fast.
  Future<void> update(
    ml.StyleController style,
    TrackReplayEngine engine, {
    ReplayHeatmapColorMode? colorMode,
  }) async {
    final heatmapJson = jsonEncode(
      engine.buildHeatmapGeoJson(mode: colorMode),
    );
    final cursorJson = buildCursorGeoJson(engine.activePoint);

    if (!_added || !identical(style, _style)) {
      await style.addSource(
        ml.GeoJsonSource(id: heatmapSourceId, data: heatmapJson),
      );
      await style.addLayer(
        ml.LineStyleLayer(
          id: casingLayerId,
          sourceId: heatmapSourceId,
          layout: const <String, Object>{
            'line-cap': 'round',
            'line-join': 'round',
          },
          paint: <String, Object>{
            'line-color': '#0F172A',
            'line-width': casingWidth,
            'line-opacity': 0.35,
          },
        ),
      );
      await style.addLayer(
        ml.LineStyleLayer(
          id: heatmapLayerId,
          sourceId: heatmapSourceId,
          layout: const <String, Object>{
            'line-cap': 'round',
            'line-join': 'round',
          },
          paint: <String, Object>{
            'line-color': const <Object>['get', 'color'],
            'line-width': lineWidth,
            'line-opacity': 0.92,
          },
        ),
      );

      await style.addSource(
        ml.GeoJsonSource(id: cursorSourceId, data: cursorJson),
      );
      await style.addLayer(
        ml.CircleStyleLayer(
          id: cursorLayerId,
          sourceId: cursorSourceId,
          paint: const <String, Object>{
            'circle-radius': 7.5,
            'circle-color': '#FFFFFF',
            'circle-stroke-color': '#0F172A',
            'circle-stroke-width': 3.0,
          },
        ),
      );

      _added = true;
      _style = style;
      _lastHeatmapJson = heatmapJson;
      _lastCursorJson = cursorJson;
      return;
    }

    _style = style;
    try {
      if (heatmapJson != _lastHeatmapJson) {
        await style.updateGeoJsonSource(
          id: heatmapSourceId,
          data: heatmapJson,
        );
        _lastHeatmapJson = heatmapJson;
      }
      if (cursorJson != _lastCursorJson) {
        await style.updateGeoJsonSource(
          id: cursorSourceId,
          data: cursorJson,
        );
        _lastCursorJson = cursorJson;
      }
    } catch (_) {
      _added = false;
      _forget();
      rethrow;
    }
  }

  /// Fast-path cursor update when only [sample] changed during playback ticks.
  Future<void> updateCursor(
    ml.StyleController style,
    TrackReplaySample? sample,
  ) async {
    if (!_added || !identical(style, _style)) return;
    final cursorJson = buildCursorGeoJson(sample);
    if (cursorJson == _lastCursorJson) return;
    try {
      await style.updateGeoJsonSource(id: cursorSourceId, data: cursorJson);
      _lastCursorJson = cursorJson;
    } catch (_) {
      _added = false;
      _forget();
      rethrow;
    }
  }

  /// Removes all layers and sources added by [update] in reverse order.
  Future<void> remove(ml.StyleController style) async {
    for (final layerId in [cursorLayerId, heatmapLayerId, casingLayerId]) {
      try {
        await style.removeLayer(layerId);
      } catch (_) {}
    }
    for (final sourceId in [cursorSourceId, heatmapSourceId]) {
      try {
        await style.removeSource(sourceId);
      } catch (_) {}
    }
    _added = false;
    _forget();
  }
}
