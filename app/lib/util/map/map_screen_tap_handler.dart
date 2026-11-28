import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:gpx/gpx.dart' show Wpt;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/cluster_trail_picker_sheet.dart';
import 'package:hiiko/components/map/drop_pin_nearby_trails_sheet.dart';
import 'package:hiiko/components/map/rail_station_layer.dart';
import 'package:hiiko/components/map/selected_trail_report_markers.dart';
import 'package:hiiko/components/map/trail_endpoint_markers.dart';
import 'package:hiiko/components/map/trail_layer.dart' show TrailLayer;
import 'package:hiiko/components/route_planner/travel_profile_sheet.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/route_travel_bucket.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/map_camera_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/provider/trail/trail_polyline_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/gpx/conversion.dart' show haversineMeters;
import 'package:hiiko/util/map/cluster_tap_target.dart';
import 'package:hiiko/util/map/explore_cluster_tap.dart';
import 'package:hiiko/util/map/reliable_fit_bounds.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/map/zoom_step.dart';

/// Style layer definition for the currently selected explore trail.
const TrailLayer kExploreTrailLayer = TrailLayer(
  sourceId: 'explore-trail',
  casingLayerId: 'explore-trail-casing',
  routeLayerId: 'explore-trail-route',
  arrowsLayerId: 'explore-trail-arrows',
);

/// Serializes removing and re-adding the selected trail polyline on [style].
Future<void> syncExploreTrailLine({
  required Future<void> previousSync,
  required ml.StyleController? style,
  required List<ml.Geographic>? points,
  required bool Function() isStillValid,
  required bool Function() isSamePoints,
}) {
  if (style == null) return previousSync;
  return previousSync.then((_) async {
    if (!isStillValid()) return;
    await kExploreTrailLayer.remove(style);
    if (!isStillValid()) return;
    if (points != null && points.length >= 2 && isSamePoints()) {
      await kExploreTrailLayer.addPoints(
        style,
        points,
        routeColor: HiikoTokens.forest,
      );
    }
  }).catchError((Object e) {
    debugPrint('map_screen: failed to sync selected trail line — $e');
  });
}

/// Mutable camera gesture state shared between [MapScreen] zoom controls and
/// MapLibre event handling.
class MapCameraGestureState {
  double? zoomTarget;
  bool capZoomAfterClusterFit = false;
}

/// Collects [trailId] plus any other unclustered trail markers overlapping or
/// sharing the same trailhead spot (within 250 m or 32 screen px) so the
/// RD2-5 "1 din N" pager can step through them.
List<String> collectOverlappingTrailIds({
  required String trailId,
  required List<dynamic> features,
  Offset? Function(ml.Geographic)? toScreenLocation,
}) {
  final coordsById = <String, ({double lat, double lon})>{};

  for (final feature in features) {
    if (feature is! Map) continue;
    final props = feature['properties'];
    final geom = feature['geometry'];
    if (props is! Map || geom is! Map) continue;
    final pointCount = props['point_count'];
    if (pointCount is! num || pointCount.toInt() != 1) continue;
    final id = props['id'];
    final coords = geom['coordinates'];
    if (id is! String || id.isEmpty || coords is! List || coords.length < 2) {
      continue;
    }
    coordsById[id] = (
      lat: (coords[1] as num).toDouble(),
      lon: (coords[0] as num).toDouble(),
    );
  }

  final anchor = coordsById[trailId];
  if (anchor == null) return <String>[trailId];

  Offset? anchorScreen;
  if (toScreenLocation != null) {
    try {
      anchorScreen = toScreenLocation(
        ml.Geographic(lat: anchor.lat, lon: anchor.lon),
      );
    } catch (_) {}
  }

  final ids = <String>[trailId];
  for (final entry in coordsById.entries) {
    if (entry.key == trailId) continue;
    final distM = haversineMeters(
      Wpt(lat: anchor.lat, lon: anchor.lon),
      Wpt(lat: entry.value.lat, lon: entry.value.lon),
    );
    var overlapsScreen = false;
    if (anchorScreen != null && toScreenLocation != null) {
      try {
        final pt = toScreenLocation(
          ml.Geographic(lat: entry.value.lat, lon: entry.value.lon),
        );
        if (pt != null && (pt - anchorScreen).distance <= 32.0) {
          overlapsScreen = true;
        }
      } catch (_) {}
    }
    if (distM <= 250.0 || overlapsScreen) {
      ids.add(entry.key);
    }
  }
  return ids;
}

/// Resolves the candidate trails inside a tapped cluster bubble from [loaded].
List<TrailSearchResult> trailsForClusterBubble({
  required List<TrailSearchResult> loaded,
  required ml.Geographic tapPoint,
  required ClusterBox? box,
  required int? pointCount,
}) {
  if (loaded.isEmpty) return const <TrailSearchResult>[];

  const padDeg = 0.002;
  final inBox = loaded.where((t) {
    if (box != null) {
      return t.geo.lng >= box.west - padDeg &&
          t.geo.lng <= box.east + padDeg &&
          t.geo.lat >= box.south - padDeg &&
          t.geo.lat <= box.north + padDeg;
    }
    final distM = haversineMeters(
      Wpt(lat: tapPoint.lat, lon: tapPoint.lon),
      Wpt(lat: t.geo.lat, lon: t.geo.lng),
    );
    return distM <= 300.0;
  }).toList();

  final candidates = inBox.isNotEmpty
      ? inBox
      : List<TrailSearchResult>.from(loaded);
  candidates.sort((a, b) {
    final da = haversineMeters(
      Wpt(lat: tapPoint.lat, lon: tapPoint.lon),
      Wpt(lat: a.geo.lat, lon: a.geo.lng),
    );
    final db = haversineMeters(
      Wpt(lat: tapPoint.lat, lon: tapPoint.lon),
      Wpt(lat: b.geo.lat, lon: b.geo.lng),
    );
    return da.compareTo(db);
  });
  if (inBox.isNotEmpty) return candidates;
  final cap = math.min(math.max(pointCount ?? 10, 1), 20);
  return candidates.take(cap).toList(growable: false);
}

/// Synthesizes fallback [TrailSearchResult] entries for unclustered features
/// whose trails are not yet in the list query results.
List<TrailSearchResult> buildMarkerLookupTrails({
  required List<dynamic> features,
  required List<TrailSearchResult> trails,
  required List<Category> categories,
  required List<Subcategory> subcategories,
}) {
  final existingIds = {for (final t in trails) t.id};
  final synthesized = <TrailSearchResult>[];

  for (final feature in features) {
    if (feature is! Map) continue;
    final props = feature['properties'];
    if (props is! Map) continue;
    final pointCount = props['point_count'];
    if (pointCount is! num || pointCount.toInt() != 1) continue;
    final trailId = props['id'];
    if (trailId is! String ||
        trailId.isEmpty ||
        !existingIds.add(trailId)) {
      continue;
    }

    final rawSubId = props['subcategory_id'];
    final subId = rawSubId is String && rawSubId.isNotEmpty ? rawSubId : null;
    String? catId;
    if (subId != null) {
      catId = subcategories.firstWhereOrNull((s) => s.id == subId)?.category;
    }
    final rawIcon = props['category_icon'];
    if (catId == null && rawIcon is String && rawIcon.trim().isNotEmpty) {
      final target = rawIcon.trim().startsWith('fa-')
          ? rawIcon.trim().substring(3)
          : rawIcon.trim();
      catId = categories.firstWhereOrNull((c) {
        final cIcon = (c.icon ?? '').trim();
        final norm = cIcon.startsWith('fa-') ? cIcon.substring(3) : cIcon;
        return norm == target;
      })?.id;
    }

    synthesized.add(
      TrailSearchResult.mock().copyWith(
        id: trailId,
        categoryId: catId,
        subcategoryId: subId,
      ),
    );
  }

  if (synthesized.isEmpty) return trails;
  return [...trails, ...synthesized];
}

/// Converts a full [Trail] entity into a [TrailSearchResult] for map sheets
/// and selected-trail cards.
TrailSearchResult trailToSearchResult(Trail trail) {
  final double lat = trail.lat ?? (trail.minLat + trail.maxLat) / 2;
  final double lng = trail.lon ?? (trail.minLon + trail.maxLon) / 2;
  final hasStationCoords =
      trail.railStationLat != null &&
      trail.railStationLon != null &&
      (trail.railStationLat != 0 || trail.railStationLon != 0);
  return TrailSearchResult(
    id: trail.id,
    collectionId: trail.collectionId,
    author: trail.summaryAuthorActorId ?? '',
    authorName: trail.summaryAuthorName,
    authorAvatar: trail.summaryAuthorAvatar,
    name: trail.name,
    description: trail.description,
    location: trail.location ?? '',
    distance: trail.distance,
    elevationGain: trail.elevationGain,
    elevationLoss: trail.elevationLoss,
    duration: trail.duration,
    difficulty: trail.summaryDifficulty ?? 0,
    categoryId: trail.category,
    subcategoryId: trail.subcategory,
    completed: trail.completed,
    date: trail.date != null ? trail.date!.millisecondsSinceEpoch ~/ 1000 : 0,
    created: trail.created.millisecondsSinceEpoch ~/ 1000,
    public: trail.public,
    thumbnail: trail.summaryThumbnail,
    polyline: trail.polyline,
    likeCount: trail.likeCount,
    shares: trail.summaryShares,
    tags: trail.summaryTags,
    domain: trail.domain,
    iri: trail.iri,
    gpx: trail.gpx ?? '',
    geo: GeoLocation(lat: lat, lng: lng),
    trainAccessible: trail.trainAccessible,
    railStationName: trail.railStationName,
    railStationDistanceM: trail.railStationDistanceM,
    railStationLat: hasStationCoords ? trail.railStationLat : null,
    railStationLon: hasStationCoords ? trail.railStationLon : null,
    isWaterGorge: trail.isWaterGorge,
    isLoop: trail.isLoop,
    ratingAvg: trail.ratingAvg,
    ratingCount: trail.ratingCount,
  );
}

/// Converts a [TrailSearchResult] into a [Trail] for the drop-pin nearby sheet.
Trail searchResultToTrail(TrailSearchResult r) {
  final diff = r.difficulty >= 0 && r.difficulty < TrailDifficulty.values.length
      ? TrailDifficulty.values[r.difficulty]
      : null;
  final createdAt = r.created > 0
      ? DateTime.fromMillisecondsSinceEpoch(r.created * 1000, isUtc: true)
      : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  return Trail(
    id: r.id,
    collectionId: r.collectionId,
    name: r.name,
    description: r.description,
    location: r.location,
    distance: r.distance,
    elevationGain: r.elevationGain,
    elevationLoss: r.elevationLoss,
    duration: r.duration,
    difficulty: diff,
    lat: r.geo.lat,
    lon: r.geo.lng,
    public: r.public,
    completed: r.completed,
    polyline: r.polyline,
    likeCount: r.likeCount,
    tags: r.tags ?? const [],
    domain: r.domain,
    iri: r.iri,
    gpx: r.gpx,
    trainAccessible: r.trainAccessible,
    railStationName: r.railStationName,
    railStationDistanceM: r.railStationDistanceM,
    railStationLat: r.railStationLat,
    railStationLon: r.railStationLon,
    isWaterGorge: r.isWaterGorge,
    isLoop: r.isLoop,
    ratingAvg: r.ratingAvg,
    ratingCount: r.ratingCount,
    created: createdAt,
    updated: createdAt,
  );
}

/// Opens the nearby trails bottom sheet for a dropped pin [location].
Future<void> openDropPinNearbyTrails({
  required BuildContext context,
  required WidgetRef ref,
  required ml.Geographic location,
  required VoidCallback onPlanRoute,
}) async {
  final searchHits =
      ref
          .read(mapTrailSearchProvider(authorId: null, filterId: 'map'))
          .value ??
      const <TrailSearchResult>[];
  final extraTrails = searchHits.map(searchResultToTrail).toList();
  await showDropPinNearbyTrailsSheet(
    context,
    pin: location,
    extraTrails: extraTrails,
    onPlanRoute: onPlanRoute,
  );
}

/// Prompts for travel profile and pushes `/route-planner` anchored at
/// [location].
Future<void> planRouteFromLocation({
  required BuildContext context,
  required ml.Geographic location,
  required bool Function() isMounted,
}) async {
  final bucket = await showTravelProfileSheet(context);
  if (!isMounted() || bucket == null) return;
  if (!context.mounted) return;
  context.push(
    '/route-planner',
    extra: {
      'travelProfile': bucket.costing,
      'costingOptions': bucket.costingOptions,
      'lat': location.lat,
      'lon': location.lon,
      'anchorAtCenter': true,
    },
  );
}

/// Loads trail metadata (when absent from list results) and polyline for
/// [trailId], fitting the camera to the resolved polyline.
void loadSelectedTrailDetails({
  required WidgetRef ref,
  required BuildContext context,
  required String trailId,
  required bool hasMatchedTrail,
  required bool Function() isStillSelected,
  required ml.MapController? Function() getController,
  required void Function(TrailSearchResult) onTrailLoaded,
  required void Function() onTrailLoadError,
  required void Function(List<ml.Geographic>?) onPolylineLoaded,
}) {
  if (!hasMatchedTrail) {
    ref.read(trailProvider(trailId).future).then(
      (trail) {
        if (!isStillSelected()) return;
        onTrailLoaded(trailToSearchResult(trail));
      },
      onError: (Object e, StackTrace _) {
        debugPrint('map_screen: failed to load trail "$trailId" — $e');
        if (!isStillSelected()) return;
        onTrailLoadError();
      },
    );
  }

  ref.read(trailPolylineProvider(trailId).future).then(
    (polyline) {
      if (!isStillSelected()) return;
      if (polyline != null) {
        if (!context.mounted) return;
        final media = MediaQuery.paddingOf(context);
        getController()?.fitBoundsKeepingRotation(
          bounds: ml.LngLatBounds.fromPoints(polyline),
          padding: EdgeInsets.fromLTRB(
            40,
            media.top + 136,
            40,
            media.bottom + 276,
          ),
          nativeDuration: const Duration(milliseconds: 750),
        );
      }
      onPolylineLoaded(polyline);
    },
    onError: (Object e, StackTrace _) {
      debugPrint('map_screen: failed to load polyline for "$trailId" — $e');
    },
  );
}

/// Builds MapLibre style layers and overlay markers for the selected trail.
({List<ml.Layer> mapLayers, List<ml.Marker> overlayMarkers})
buildSelectedTrailMapOverlays({
  required BuildContext context,
  required WidgetRef ref,
  required TrailSearchResult? selectedTrail,
  required List<ml.Geographic>? selectedPolyline,
  required bool isDark,
}) {
  final selectedHasStation =
      selectedTrail != null &&
      selectedTrail.railStationLat != null &&
      selectedTrail.railStationLon != null &&
      (selectedTrail.railStationLat != 0 || selectedTrail.railStationLon != 0);
  final stationWalkLayers = selectedHasStation
      ? railWalkLayers(selectedTrail)
      : const <ml.Layer>[];
  final stationMarkers = selectedHasStation
      ? railStationMarkers(context, selectedTrail)
      : const <ml.Marker>[];
  final endpointMarkers = selectedPolyline == null
      ? const <ml.Marker>[]
      : trailEndpointMarkers(selectedPolyline);
  final selectedLiveSummary =
      (selectedTrail != null && isLiveSummaryTrailId(selectedTrail.id))
      ? ref
            .watch(
              trailLiveSummaryProvider(
                TrailLiveKey(
                  selectedTrail.id,
                  lat: selectedTrail.geo.lat,
                  lon: selectedTrail.geo.lng,
                ),
              ),
            )
            .value
      : null;
  final reportMarkers = selectedLiveSummary == null
      ? const <ml.Marker>[]
      : selectedTrailReportMarkers(
          selectedLiveSummary.reports,
          now: ref.watch(trailLiveClockProvider)(),
          isDark: isDark,
        );
  return (
    mapLayers: <ml.Layer>[...stationWalkLayers],
    overlayMarkers: <ml.Marker>[
      ...stationMarkers,
      ...endpointMarkers,
      ...reportMarkers,
    ],
  );
}

/// Handles double-tap zoom, cluster/map click selection, and camera idle events
/// on the main explore map.
void handleMapScreenEvent({
  required ml.MapEvent event,
  required BuildContext context,
  required WidgetRef ref,
  required ml.MapController? controller,
  required MapCameraGestureState gestureState,
  required bool hasSelection,
  required bool hasSelectedTrail,
  required VoidCallback onClearSelectionAndLocation,
  required VoidCallback onClearSelectedTrail,
  required void Function(String trailId) onSelectTrail,
  required void Function(ml.Geographic point) onSelectLocation,
  required VoidCallback onOpenSheetToMedium,
  required void Function(ml.LngLatBounds bounds) onTriggerSheetSearch,
  required VoidCallback onSearchVisibleRegion,
}) {
  if (event is ml.MapEventDoubleClick) {
    if (controller == null) return;
    unawaited(
      controller.safeAnimateCamera(
        center: event.point,
        zoom: nextZoom(controller.getCamera().zoom, zoomIn: true),
        nativeDuration: kZoomTapDuration,
        tag: 'map_double_tap',
      ),
    );
    return;
  }

  if (event is ml.MapEventClick) {
    if (controller == null) return;

    final clusterHits = controller.featuresAtPoint(
      event.screenPoint,
      layerIds: const ['clusters'],
    );
    if (clusterHits.isNotEmpty) {
      final props = clusterHits.first.properties;
      final box = clusterBoxFromProperties(props);
      final pointCount = clusterPointCountFromProperties(props);
      final currentZoom = controller.getCamera().zoom;

      if (shouldOpenClusterPicker(currentZoom: currentZoom, box: box)) {
        if (hasSelection) {
          onClearSelectionAndLocation();
        }
        final loaded =
            ref
                .read(mapTrailSearchProvider(authorId: null, filterId: 'map'))
                .value ??
            const <TrailSearchResult>[];
        final clusterTrails = trailsForClusterBubble(
          loaded: loaded,
          tapPoint: event.point,
          box: box,
          pointCount: pointCount,
        );
        if (clusterTrails.isNotEmpty) {
          unawaited(
            showClusterTrailPickerSheet(
              context,
              trails: clusterTrails,
              onSelect: (t) => onSelectTrail(t.id),
            ),
          );
        } else {
          onOpenSheetToMedium();
          onTriggerSheetSearch(controller.getVisibleRegion());
        }
        return;
      }

      if (box != null) {
        gestureState.capZoomAfterClusterFit = true;
        final media = MediaQuery.paddingOf(context);
        controller.fitBoundsKeepingRotation(
          bounds: ml.LngLatBounds(
            longitudeWest: box.west,
            latitudeSouth: box.south,
            longitudeEast: box.east,
            latitudeNorth: box.north,
          ),
          padding: EdgeInsets.fromLTRB(
            48,
            media.top + 136,
            48,
            media.bottom + 276,
          ),
          nativeDuration: const Duration(milliseconds: 500),
        );
      } else {
        gestureState.capZoomAfterClusterFit = false;
        unawaited(
          controller.safeAnimateCamera(
            center: event.point,
            zoom: cappedClusterTapZoom(currentZoom),
            nativeDuration: const Duration(milliseconds: 400),
            tag: 'map_cluster',
          ),
        );
      }
      if (shouldOpenListAfterClusterTap(pointCount: pointCount)) {
        // The sheet stays hidden while a card is selected, so
        // drop the selection before opening the list.
        if (hasSelection) {
          onClearSelectionAndLocation();
        }
        onOpenSheetToMedium();
      }
      return;
    }

    if (hasSelectedTrail) {
      onOpenSheetToMedium();
      onClearSelectedTrail();
      return;
    }
    onSelectLocation(event.point);
    return;
  }

  if (event is ml.MapEventCameraIdle) {
    gestureState.zoomTarget = null;
    final camera = controller?.getCamera();
    if (gestureState.capZoomAfterClusterFit) {
      gestureState.capZoomAfterClusterFit = false;
      if (camera != null && camera.zoom > kClusterMaxTapZoom) {
        unawaited(
          controller!.safeAnimateCamera(
            center: camera.center,
            zoom: kClusterMaxTapZoom,
            nativeDuration: const Duration(milliseconds: 200),
            tag: 'map_cluster_cap',
          ),
        );
        return;
      }
    }
    if (camera != null) {
      ref.read(mapCameraProvider.notifier).save(camera.center, camera.zoom);
    }
    onSearchVisibleRegion();
  }
}

/// Reads the current cluster features for [MapScreen] safely.
List<dynamic> readMapClusterFeatures(WidgetRef ref) {
  final clusterData = ref
      .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
      .value;
  return (clusterData?['features'] as List<dynamic>?) ?? const [];
}
