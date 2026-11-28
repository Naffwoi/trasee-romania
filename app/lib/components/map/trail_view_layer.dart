import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:collection/collection.dart';
import 'package:gpx/gpx.dart' show Gpx;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/util/gpx/conversion.dart' show hasUsablePosition;

/// Tap hit result from [TrailViewLayer.handleTap].
class TrailViewTapResult {
  const TrailViewTapResult({this.photo, this.highlight});

  final TrailViewPhoto? photo;
  final TrailHighlight? highlight;

  bool get isEmpty => photo == null && highlight == null;
}

/// Owns the MapLibre GL style sources and layers for Trail View photos
/// (`trail-view-points`, green `#16A34A` circles with 2px white border) and
/// segment-type highlights (`trail-highlights-segments`, `#0EA5E9` lines).
class TrailViewLayer {
  TrailViewLayer({
    this.pointsSourceId = kPointsSourceId,
    this.pointsLayerId = kPointsLayerId,
    this.segmentsSourceId = kSegmentsSourceId,
    this.segmentsLayerId = kSegmentsLayerId,
  });

  static const String kPointsSourceId = 'trail-view-points';
  static const String kPointsLayerId = 'trail-view-points';
  static const String kSegmentsSourceId = 'trail-highlights-segments';
  static const String kSegmentsLayerId = 'trail-highlights-segments';

  static const String kTrailViewGreenHex = '#1F5A4E';
  static const String kHighlightSegmentSkyHex = '#0EA5E9';

  final String pointsSourceId;
  final String pointsLayerId;
  final String segmentsSourceId;
  final String segmentsLayerId;

  bool _added = false;
  ml.StyleController? _style;
  String? _lastPointsJson;
  String? _lastSegmentsJson;
  List<TrailViewPhoto> _lastPhotos = const [];
  List<TrailHighlight> _lastHighlights = const [];

  void _forget() {
    _style = null;
    _lastPointsJson = null;
    _lastSegmentsJson = null;
  }

  static List<ml.Geographic> _extractTrackPoints(
    Gpx? trackGpx,
    List<ml.Geographic>? trackPoints,
  ) {
    if (trackPoints != null && trackPoints.length >= 2) {
      return trackPoints;
    }
    if (trackGpx == null) return const [];
    final pts = <ml.Geographic>[];
    for (final trk in trackGpx.trks) {
      for (final seg in trk.trksegs) {
        for (final w in seg.trkpts) {
          if (hasUsablePosition(w)) {
            pts.add(ml.Geographic(lat: w.lat!, lon: w.lon!));
          }
        }
      }
    }
    if (pts.length >= 2) return pts;
    for (final rte in trackGpx.rtes) {
      for (final w in rte.rtepts) {
        if (hasUsablePosition(w)) {
          pts.add(ml.Geographic(lat: w.lat!, lon: w.lon!));
        }
      }
    }
    return pts;
  }

  static List<ml.Geographic> _sliceTrackRange(
    List<ml.Geographic> track,
    double startM,
    double endM,
  ) {
    if (track.length < 2) return const [];
    final lo = math.min(startM, endM);
    final hi = math.max(startM, endM);
    final out = <ml.Geographic>[];
    var cumDist = 0.0;

    for (var i = 1; i < track.length; i++) {
      final a = track[i - 1];
      final b = track[i];
      final segLen = ml.SphericalGreatCircle(a).distanceTo(b);
      final segStart = cumDist;
      final segEnd = cumDist + segLen;

      if (segEnd >= lo && segStart <= hi && segLen > 0) {
        if (out.isEmpty) {
          final tStart = ((lo - segStart) / segLen).clamp(0.0, 1.0);
          out.add(
            ml.Geographic(
              lat: a.lat + (b.lat - a.lat) * tStart,
              lon: a.lon + (b.lon - a.lon) * tStart,
            ),
          );
        }
        if (segEnd <= hi) {
          out.add(b);
        } else {
          final tEnd = ((hi - segStart) / segLen).clamp(0.0, 1.0);
          out.add(
            ml.Geographic(
              lat: a.lat + (b.lat - a.lat) * tEnd,
              lon: a.lon + (b.lon - a.lon) * tEnd,
            ),
          );
          break;
        }
      }
      cumDist = segEnd;
    }
    return out.length >= 2 ? out : const [];
  }

  /// Builds the GeoJSON FeatureCollection for `trail-view-points`, combining
  /// Trail View photos and point-type highlights.
  static String buildPointsGeoJson({
    List<TrailViewPhoto> photos = const [],
    List<TrailHighlight> highlights = const [],
  }) {
    final features = <Map<String, Object?>>[
      for (final photo in photos)
        <String, Object?>{
          'type': 'Feature',
          'properties': <String, Object?>{
            'featureType': 'photo',
            'id': photo.id,
            if (photo.highlightId != null && photo.highlightId!.isNotEmpty)
              'highlightId': photo.highlightId,
            'season': photo.season.wireValue,
            'alongTrackM': photo.alongTrackM,
            'capturedMonth': photo.capturedMonth,
          },
          'geometry': <String, Object?>{
            'type': 'Point',
            'coordinates': <double>[photo.lon, photo.lat],
          },
        },
      for (final hl in highlights)
        if (hl.kind == TrailHighlightKind.point)
          <String, Object?>{
            'type': 'Feature',
            'properties': <String, Object?>{
              'featureType': 'highlight',
              'id': hl.id,
              'category': hl.category.wireValue,
              'title': hl.title,
            },
            'geometry': <String, Object?>{
              'type': 'Point',
              'coordinates': <double>[hl.lon, hl.lat],
            },
          },
    ];
    return jsonEncode(<String, Object?>{
      'type': 'FeatureCollection',
      'features': features,
    });
  }

  /// Builds the GeoJSON FeatureCollection for `trail-highlights-segments`.
  static String buildSegmentsGeoJson({
    List<TrailHighlight> highlights = const [],
    Gpx? trackGpx,
    List<ml.Geographic>? trackPoints,
  }) {
    final track = _extractTrackPoints(trackGpx, trackPoints);
    final features = <Map<String, Object?>>[];

    for (final hl in highlights) {
      if (hl.kind != TrailHighlightKind.segment) continue;
      final sliced = _sliceTrackRange(
        track,
        hl.alongTrackStartM,
        hl.alongTrackEndM,
      );
      if (sliced.length < 2) continue;
      features.add(<String, Object?>{
        'type': 'Feature',
        'properties': <String, Object?>{
          'featureType': 'segment',
          'id': hl.id,
          'category': hl.category.wireValue,
          'title': hl.title,
        },
        'geometry': <String, Object?>{
          'type': 'LineString',
          'coordinates': <List<double>>[
            for (final pt in sliced) <double>[pt.lon, pt.lat],
          ],
        },
      });
    }

    return jsonEncode(<String, Object?>{
      'type': 'FeatureCollection',
      'features': features,
    });
  }

  /// Adds or updates the Trail View point and segment highlight layers on [style].
  Future<void> update(
    ml.StyleController style, {
    List<TrailViewPhoto> photos = const [],
    List<TrailHighlight> highlights = const [],
    Gpx? trackGpx,
    List<ml.Geographic>? trackPoints,
  }) async {
    _lastPhotos = List<TrailViewPhoto>.unmodifiable(photos);
    _lastHighlights = List<TrailHighlight>.unmodifiable(highlights);

    final pointsData = buildPointsGeoJson(
      photos: photos,
      highlights: highlights,
    );
    final segmentsData = buildSegmentsGeoJson(
      highlights: highlights,
      trackGpx: trackGpx,
      trackPoints: trackPoints,
    );

    final initializedForStyle = _added && identical(style, _style);
    if (initializedForStyle &&
        pointsData == _lastPointsJson &&
        segmentsData == _lastSegmentsJson) {
      return;
    }

    if (!initializedForStyle) {
      await style.addSource(
        ml.GeoJsonSource(id: segmentsSourceId, data: segmentsData),
      );
      await style.addLayer(
        ml.LineStyleLayer(
          id: segmentsLayerId,
          sourceId: segmentsSourceId,
          layout: const <String, Object>{
            'line-cap': 'round',
            'line-join': 'round',
          },
          paint: const <String, Object>{
            'line-color': kHighlightSegmentSkyHex,
            'line-width': 4.5,
            'line-opacity': 0.9,
          },
        ),
      );

      await style.addSource(
        ml.GeoJsonSource(id: pointsSourceId, data: pointsData),
      );
      await style.addLayer(
        ml.CircleStyleLayer(
          id: pointsLayerId,
          sourceId: pointsSourceId,
          paint: const <String, Object>{
            'circle-radius': 7.0,
            'circle-color': kTrailViewGreenHex,
            'circle-stroke-color': '#FFFFFF',
            'circle-stroke-width': 2.0,
          },
        ),
      );

      _added = true;
      _style = style;
      _lastPointsJson = pointsData;
      _lastSegmentsJson = segmentsData;
      return;
    }

    _style = style;
    try {
      if (segmentsData != _lastSegmentsJson) {
        await style.updateGeoJsonSource(
          id: segmentsSourceId,
          data: segmentsData,
        );
        _lastSegmentsJson = segmentsData;
      }
      if (pointsData != _lastPointsJson) {
        await style.updateGeoJsonSource(id: pointsSourceId, data: pointsData);
        _lastPointsJson = pointsData;
      }
    } catch (_) {
      _added = false;
      _forget();
      rethrow;
    }
  }

  /// Removes all sources and layers added by [update] in reverse order.
  Future<void> remove(ml.StyleController style) async {
    for (final layerId in [pointsLayerId, segmentsLayerId]) {
      try {
        await style.removeLayer(layerId);
      } catch (_) {}
    }
    for (final sourceId in [pointsSourceId, segmentsSourceId]) {
      try {
        await style.removeSource(sourceId);
      } catch (_) {}
    }
    _added = false;
    _forget();
  }

  /// Queries [controller] at [screenPoint] and returns the tapped
  /// [TrailViewPhoto] or [TrailHighlight], or `null` if nothing matched.
  TrailViewTapResult? handleTap(
    ml.MapController? controller,
    Offset screenPoint, {
    List<TrailViewPhoto>? photos,
    List<TrailHighlight>? highlights,
  }) {
    if (controller == null) return null;
    List<ml.RenderedFeature> hits;
    try {
      hits = controller.featuresAtPoint(
        screenPoint,
        layerIds: [pointsLayerId, segmentsLayerId],
      );
    } catch (_) {
      return null;
    }
    if (hits.isEmpty) return null;

    final props = hits.first.properties;
    final featureType = props['featureType']?.toString();
    final id = props['id']?.toString();
    if (id == null || id.isEmpty) return null;

    final photoPool = photos ?? _lastPhotos;
    final hlPool = highlights ?? _lastHighlights;

    if (featureType == 'photo') {
      final photo = photoPool.firstWhereOrNull((p) => p.id == id);
      if (photo == null) return null;
      final linkedHl = photo.highlightId != null
          ? hlPool.firstWhereOrNull((h) => h.id == photo.highlightId)
          : null;
      return TrailViewTapResult(photo: photo, highlight: linkedHl);
    }

    final hl = hlPool.firstWhereOrNull((h) => h.id == id);
    if (hl == null) return null;
    final linkedPhoto = photoPool.firstWhereOrNull((p) => p.highlightId == hl.id);
    return TrailViewTapResult(photo: linkedPhoto, highlight: hl);
  }
}
