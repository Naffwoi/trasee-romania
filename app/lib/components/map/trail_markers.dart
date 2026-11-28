import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/category/category_icon.dart';
import 'package:hiiko/components/map/map_marker_gestures.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/subcategory.dart';

/// Saturation cap on rendered widget markers. Every marker in a
/// [ml.WidgetLayer] costs one JNI screen-projection per native camera frame
/// during a pan, so up to the search page size (100) of them made panning
/// measurably expensive. Beyond this many pins the map is visually saturated
/// anyway; denser areas are already folded into the native cluster circles
/// server-side, dropped trails remain in the result sheet, and zooming in
/// re-clusters. Approved trade-off (2026-08-08).
const _kMaxUnclusteredMarkers = 60;
const _kSpiderfyRadiusDeg = 0.00018;

/// Computes spiderfied (lat, lon) coordinates for co-located unclustered
/// features so stacked trailheads remain individually tappable on the map.
@visibleForTesting
List<({String trailId, double lat, double lon})> resolveUnclusteredMarkerPositions(
  List<dynamic> features,
) {
  final raw = <({String trailId, double lat, double lon})>[];
  final bucketCounts = <String, int>{};

  for (final feature in features) {
    if (raw.length >= _kMaxUnclusteredMarkers) break;
    if (feature is! Map) continue;
    final properties = feature['properties'];
    if (properties is! Map) continue;
    final pointCount = properties['point_count'];
    if (pointCount is! num || pointCount.toInt() != 1) continue;
    final trailId = properties['id'];
    if (trailId is! String) continue;
    final geometry = feature['geometry'];
    if (geometry is! Map) continue;
    final coordinates = geometry['coordinates'];
    if (coordinates is! List || coordinates.length < 2) continue;
    final lon = (coordinates[0] as num).toDouble();
    final lat = (coordinates[1] as num).toDouble();

    final key = '${(lat * 1e4).round()},${(lon * 1e4).round()}';
    bucketCounts[key] = (bucketCounts[key] ?? 0) + 1;
    raw.add((trailId: trailId, lat: lat, lon: lon));
  }

  final bucketSeen = <String, int>{};
  return raw.map((item) {
    final key = '${(item.lat * 1e4).round()},${(item.lon * 1e4).round()}';
    final total = bucketCounts[key] ?? 1;
    if (total <= 1) return item;
    final idx = bucketSeen[key] ?? 0;
    bucketSeen[key] = idx + 1;
    final angle = (2 * math.pi * idx) / total;
    final cosLat = math.cos(item.lat * math.pi / 180.0).abs().clamp(0.2, 1.0);
    return (
      trailId: item.trailId,
      lat: item.lat + _kSpiderfyRadiusDeg * math.sin(angle),
      lon: item.lon + (_kSpiderfyRadiusDeg * math.cos(angle)) / cosLat,
    );
  }).toList(growable: false);
}

/// Builds the category-icon markers for every unclustered (`point_count ==
/// 1`) feature in a cluster-endpoint `FeatureCollection`, capped at
/// [_kMaxUnclusteredMarkers].
///
/// Shared by `map_screen.dart` and `profile_trail_map_screen.dart` so the two
/// screens' marker rendering cannot silently drift apart.
List<ml.Marker> buildUnclusteredTrailMarkers({
  required List<dynamic> features,
  required List<TrailSearchResult> trails,
  required List<Category> categories,
  required List<Subcategory> subcategories,
  required BuildContext context,
  required void Function(String trailId) onTrailTap,
}) {
  final markers = <ml.Marker>[];
  final positions = resolveUnclusteredMarkerPositions(features);

  for (final pos in positions) {
    // The feature's id is untrusted input, so use firstWhereOrNull, not
    // firstWhere, so a missing match skips the marker instead of crashing.
    final trail = trails.firstWhereOrNull((t) => t.id == pos.trailId);
    if (trail == null) continue;
    final trailId = pos.trailId;
    final lat = pos.lat;
    final lon = pos.lon;

    final Category? category = trail.categoryId != null
        ? categories.firstWhereOrNull((c) => c.id == trail.categoryId)
        : null;
    final subcategory = trail.subcategoryId != null
        ? subcategories.firstWhereOrNull((s) => s.id == trail.subcategoryId)
        : null;

    markers.add(
      ml.Marker(
        point: ml.Geographic(lat: lat, lon: lon),
        size: const Size(36, 36),
        // MapMarkerGestures, not GestureDetector: the marker must stay
        // tappable without stealing the map's pan/pinch.
        child: MapMarkerGestures(
          onTap: () => onTrailTap(trailId),
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).primaryColor,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Center(
              child: trailCategoryIcon(
                category,
                subcategory: subcategory,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  return markers;
}

/// Single-entry memoization cache for [buildUnclusteredTrailMarkers] (bounded
/// to 1 marker list; invalidated whenever any input list identity or theme
/// primaryColor changes).
class UnclusteredTrailMarkersCache {
  List<dynamic>? _features;
  List<TrailSearchResult>? _trails;
  List<Category>? _categories;
  List<Subcategory>? _subcategories;
  Color? _primaryColor;
  List<ml.Marker>? _cached;

  List<ml.Marker> get({
    required List<dynamic> features,
    required List<TrailSearchResult> trails,
    required List<Category> categories,
    required List<Subcategory> subcategories,
    required BuildContext context,
    required void Function(String trailId) onTrailTap,
    List<TrailSearchResult> Function()? lookupTrailsBuilder,
  }) {
    final primaryColor = Theme.of(context).primaryColor;
    final cached = _cached;
    if (cached != null &&
        identical(_features, features) &&
        identical(_trails, trails) &&
        identical(_categories, categories) &&
        identical(_subcategories, subcategories) &&
        _primaryColor == primaryColor) {
      return cached;
    }
    final resolvedTrails =
        lookupTrailsBuilder != null ? lookupTrailsBuilder() : trails;
    final built = buildUnclusteredTrailMarkers(
      features: features,
      trails: resolvedTrails,
      categories: categories,
      subcategories: subcategories,
      context: context,
      onTrailTap: onTrailTap,
    );
    _features = features;
    _trails = trails;
    _categories = categories;
    _subcategories = subcategories;
    _primaryColor = primaryColor;
    _cached = built;
    return built;
  }
}
