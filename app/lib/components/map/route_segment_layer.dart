import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/trail_layer.dart'
    show kTrailCasingWidth, kTrailRouteWidth;
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/util/route/segment.dart';

/// Owns the native MapLibre GL style layers/source that draw the route
/// planner's segment lines: one `GeoJsonSource` feeding four `state`-
/// filtered `LineStyleLayer`s (routed/straight/blocked/offGrid) plus one
/// invisible, wide hit-test layer spanning all states.
///
/// Not a widget — a small stateful helper a screen calls into from its own
/// `onStyleLoaded`/mutation-listener lifecycle.
class RouteSegmentLayer {
  RouteSegmentLayer({
    this.sourceId = 'route-segments',
    this.hitLayerId = 'route-segments-hit',
  });

  final String sourceId;
  final String hitLayerId;

  static const _routedCasingLayerId = 'route-segments-routed-casing';
  static const _routedLayerId = 'route-segments-routed';
  static const _straightLayerId = 'route-segments-straight';
  static const _blockedLayerId = 'route-segments-blocked';
  static const _offGridLayerId = 'route-segments-offgrid';

  bool _added = false;

  // What the native source holds after the last successful add/upload, so an
  // update that would change nothing can be skipped. An upload hands MapLibre
  // the WHOLE route as one string over JNI and makes it re-parse and re-tile
  // it: about 2 ms at rest and up to 27 ms inside an anchor-creation burst on
  // a Pixel for a ~570-point route. A creation emits four state changes that
  // touch the segments, two of which only attach elevations to geometry the
  // map already shows, so half of the uploads used to be byte-identical.
  ml.StyleController? _style;
  List<RouteSegment>? _segments;
  String? _data;

  void _forget() {
    _segments = null;
    _data = null;
  }

  /// Draws/updates the segment lines for [segments].
  ///
  /// On first call, adds the `GeoJsonSource` and all six style layers (draw
  /// order: routed casing under routed, so 2px of white shows as an
  /// outline). On subsequent calls, updates the existing source's data in
  /// place via [ml.StyleController.updateGeoJsonSource] to avoid flicker -
  /// unless [segments] would draw exactly what [style] already shows (e.g. a
  /// segment that only gained elevations), in which case nothing is encoded or
  /// uploaded.
  Future<void> update(
    ml.StyleController style,
    List<RouteSegment> segments,
  ) async {
    // A different StyleController is a different native style: it has none of
    // our layers yet, so it is never skipped.
    final shown =
        _added &&
        identical(style, _style) &&
        _segments != null &&
        _data != null;

    // Cheap check first (ids, state, polyline identity): skips the encode too.
    if (shown && segmentsRenderIdentically(_segments!, segments)) {
      _segments = segments;
      return;
    }

    final data = buildSegmentsGeoJson(segments);

    // Safety net for the same drawing rebuilt into fresh lists (e.g. a segment
    // re-routed to the path it already had).
    if (shown && data == _data) {
      _segments = segments;
      return;
    }

    if (!_added || !identical(style, _style)) {
      await style.addSource(ml.GeoJsonSource(id: sourceId, data: data));

      await style.addLayer(
        ml.LineStyleLayer(
          id: _routedCasingLayerId,
          sourceId: sourceId,
          filter: const [
            '==',
            ['get', 'state'],
            'routed',
          ],
          layout: const <String, Object>{
            'line-cap': 'round',
            'line-join': 'round',
          },
          paint: const <String, Object>{
            'line-color': '#ffffff',
            'line-width': kTrailCasingWidth,
          },
        ),
      );
      await style.addLayer(
        ml.LineStyleLayer(
          id: _routedLayerId,
          sourceId: sourceId,
          filter: const [
            '==',
            ['get', 'state'],
            'routed',
          ],
          layout: const <String, Object>{
            'line-cap': 'round',
            'line-join': 'round',
          },
          paint: const <String, Object>{
            'line-color': '#1F5A4E',
            'line-width': kTrailRouteWidth,
          },
        ),
      );
      await style.addLayer(
        ml.LineStyleLayer(
          id: _straightLayerId,
          sourceId: sourceId,
          filter: const [
            '==',
            ['get', 'state'],
            'straight',
          ],
          layout: const <String, Object>{
            'line-cap': 'round',
            'line-join': 'round',
          },
          paint: const <String, Object>{
            'line-color': '#1F5A4E',
            'line-width': 3,
            'line-opacity': 0.55,
          },
        ),
      );
      await style.addLayer(
        ml.LineStyleLayer(
          id: _blockedLayerId,
          sourceId: sourceId,
          filter: const [
            '==',
            ['get', 'state'],
            'blocked',
          ],
          layout: const <String, Object>{
            'line-cap': 'round',
            'line-join': 'round',
          },
          paint: const <String, Object>{
            'line-color': '#EF5350',
            'line-width': 3,
            'line-dasharray': [2, 2],
          },
        ),
      );
      await style.addLayer(
        ml.LineStyleLayer(
          id: _offGridLayerId,
          sourceId: sourceId,
          filter: const [
            '==',
            ['get', 'state'],
            'offGrid',
          ],
          layout: const <String, Object>{
            'line-cap': 'round',
            'line-join': 'round',
          },
          paint: const <String, Object>{
            'line-color': '#D97706',
            'line-width': 3.5,
            'line-dasharray': [2.0, 2.0],
          },
        ),
      );

      // Invisible wide tap-detection layer, unfiltered so it matches
      // segments in every state — the visible lines are too thin (3-5px) to
      // tap reliably, so a tap handler queries this 24px layer instead via
      // `featuresAtPoint(point, layerIds: [hitLayerId])`.
      //
      // line-opacity is 0.01, not 0: native featuresAtPoint implementations
      // skip fully transparent (opacity: 0) layers entirely, so taps would
      // silently miss. 0.01 is visually indistinguishable but stays queryable.
      await style.addLayer(
        ml.LineStyleLayer(
          id: hitLayerId,
          sourceId: sourceId,
          paint: const <String, Object>{
            'line-color': '#000000',
            'line-width': 24,
            'line-opacity': 0.01,
          },
        ),
      );

      _added = true;
      _style = style;
      _segments = segments;
      _data = data;
      return;
    }

    // Already added — update the source's data in place rather than
    // removing/re-adding the source or layers.
    _style = style;
    _segments = segments;
    _data = data;
    try {
      await style.updateGeoJsonSource(id: sourceId, data: data);
    } catch (_) {
      // Unknown whether the native side took it: forget what we think it
      // shows, so the next update uploads instead of being skipped.
      _forget();
      rethrow;
    }
  }

  /// Removes the layers/source added by [update], in reverse order. Safe to
  /// call even if [update] was never called — each removal is individually
  /// guarded since removeLayer/removeSource throw on an unknown id.
  Future<void> remove(ml.StyleController style) async {
    for (final id in [
      hitLayerId,
      _offGridLayerId,
      _blockedLayerId,
      _straightLayerId,
      _routedLayerId,
      _routedCasingLayerId,
    ]) {
      try {
        await style.removeLayer(id);
      } catch (_) {}
    }
    try {
      await style.removeSource(sourceId);
    } catch (_) {}
    _added = false;
    _style = null;
    _forget();
  }
}
