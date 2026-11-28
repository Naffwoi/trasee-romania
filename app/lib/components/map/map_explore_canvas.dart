import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/base/hiiko_attribution.dart';
import 'package:hiiko/components/base/trail_collection_map.dart';
import 'package:hiiko/components/map/cluster_layer.dart';
import 'package:hiiko/components/map/location_follow_controller.dart';
import 'package:hiiko/components/map/location_marker_layer.dart';
import 'package:hiiko/components/map/map_ui_controls.dart';
import 'package:hiiko/components/map/salvamont_map_layer.dart';
import 'package:hiiko/components/map/satellite_zoom_hint.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/location_tracking_mode_provider.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/provider/map_camera_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/util/map/romania_bounds.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/map/terrain_3d.dart';
import 'package:hiiko/util/map/zoom_step.dart';

/// Zoom used when centering on a specific point (GPS fix or saved home
/// location).
const double kMapPointZoom = 13.0;

/// Default Romania-centered fallback zoom when no other location is known.
const double kMapDefaultCountryZoom = 6.5;

/// Whether [lat], [lon] sits inside the platform camera bounds for Romania.
bool insideRomaniaCameraBounds(double lat, double lon) {
  final b = romaniaCameraBounds();
  return lat >= b.latitudeSouth &&
      lat <= b.latitudeNorth &&
      lon >= b.longitudeWest &&
      lon <= b.longitudeEast;
}

/// Resolves the fallback camera center and zoom for [MapScreen].
({ml.Geographic center, double zoom}) resolveExploreFallbackCamera({
  required double? settingsLat,
  required double? settingsLon,
  required ml.Geographic? resolvedGpsCenter,
}) {
  ml.Geographic center = const ml.Geographic(lat: 45.9, lon: 25.0);
  double zoom = kMapDefaultCountryZoom;
  if (settingsLat != null &&
      settingsLon != null &&
      isInsideRomania(settingsLat, settingsLon)) {
    center = ml.Geographic(lat: settingsLat, lon: settingsLon);
    zoom = kMapPointZoom;
  }
  if (resolvedGpsCenter != null &&
      isInsideRomania(resolvedGpsCenter.lat, resolvedGpsCenter.lon)) {
    center = resolvedGpsCenter;
    zoom = kMapPointZoom;
  }
  return (center: center, zoom: zoom);
}

/// Holds the one-shot GPS seed subscription and releases the receiver
/// idempotently on first fix or widget disposal.
class MapGpsSeedHandle {
  StreamSubscription<LocationMarkerPosition?>? _sub;
  ForegroundPositionStream? _notifier;

  void start({
    required WidgetRef ref,
    required ml.Geographic? Function() getResolvedGpsCenter,
    required ml.MapController? Function() getController,
    required void Function(ml.Geographic center, DateTime at, double accuracy)
        onSeedResolved,
  }) {
    final gpsSeedNotifier = ref.read(
      foregroundPositionStreamProvider.notifier,
    );
    _notifier = gpsSeedNotifier;
    gpsSeedNotifier.acquire();
    _sub = ref.read(foregroundPositionStreamProvider).listen((position) {
      if (position == null || getResolvedGpsCenter() != null) return;
      cancel();
      if (!isInsideRomania(position.latitude, position.longitude)) return;
      final center = ml.Geographic(
        lat: position.latitude,
        lon: position.longitude,
      );
      onSeedResolved(center, DateTime.now(), position.accuracy);
      ref
          .read(
            mapTrailSearchProvider(authorId: null, filterId: 'map').notifier,
          )
          .setNearestTo((lat: center.lat, lon: center.lon));
      final ctrl = getController();
      if (ctrl != null) {
        unawaited(
          ctrl.safeAnimateCamera(
            center: center,
            zoom: kMapPointZoom,
            nativeDuration: const Duration(milliseconds: 750),
            tag: 'map_gps',
          ),
        );
      }
    }, onError: (_) {});
  }

  void cancel() {
    final sub = _sub;
    final notifier = _notifier;
    if (sub == null && notifier == null) return;
    _sub = null;
    _notifier = null;
    sub?.cancel();
    notifier?.release();
  }
}

/// Hosts the native [TrailCollectionMap], marker layers, and canvas overlays
/// for [MapScreen].
class MapExploreCanvas extends ConsumerWidget {
  const MapExploreCanvas({
    super.key,
    required this.isNavHibernating,
    required this.mapCovered,
    required this.initialCenter,
    required this.initialZoom,
    required this.savedCamera,
    required this.fallbackCenter,
    required this.fallbackZoom,
    required this.topInset,
    required this.trackingMode,
    required this.unclusteredMarkers,
    required this.mapLayers,
    required this.overlayMarkers,
    required this.selectedLocation,
    required this.getController,
    required this.onMapCreated,
    required this.onStyleReady,
    required this.onClustersAdded,
    required this.onMapEvent,
  });

  final bool isNavHibernating;
  final ValueNotifier<bool> mapCovered;
  final ml.Geographic? initialCenter;
  final double? initialZoom;
  final MapCameraState? savedCamera;
  final ml.Geographic fallbackCenter;
  final double fallbackZoom;
  final double topInset;
  final ValueNotifier<LocationTrackingMode> trackingMode;
  final List<ml.Marker> unclusteredMarkers;
  final List<ml.Layer> mapLayers;
  final List<ml.Marker> overlayMarkers;
  final ml.Geographic? selectedLocation;
  final ml.MapController? Function() getController;
  final void Function(ml.MapController controller) onMapCreated;
  final void Function(ml.StyleController style) onStyleReady;
  final VoidCallback onClustersAdded;
  final void Function(ml.MapEvent event) onMapEvent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    if (isNavHibernating) {
      return ColoredBox(color: theme.colorScheme.surface);
    }

    return ValueListenableBuilder<bool>(
      valueListenable: mapCovered,
      builder: (context, covered, child) =>
          Offstage(offstage: covered, child: child),
      child: TrailCollectionMap(
        initCenter: safeInitCenter(
          [initialCenter, savedCamera?.center],
          fallback: fallbackCenter,
        ),
        initZoom: safeInitZoom(
          initialZoom ?? savedCamera?.zoom,
          fallback: fallbackZoom,
        ),
        onMapCreated: (controller) {
          onMapCreated(controller);
          if (ref.read(map3dProvider)) {
            unawaited(apply3dCamera(controller, true));
          }
        },
        onStyleLoaded: (style) async {
          onStyleReady(style);
          try {
            final data =
                ref
                    .read(
                      mapClusterSearchProvider(
                        authorId: null,
                        filterId: 'map',
                      ),
                    )
                    .value ??
                const {
                  'type': 'FeatureCollection',
                  'features': <Object>[],
                };
            await addClusterLayers(style, jsonEncode(data));
          } catch (e) {
            debugPrint('map_screen: failed to add cluster layers — $e');
          }
          onClustersAdded();
        },
        onMapEvent: onMapEvent,
        layers: mapLayers.isEmpty ? null : mapLayers,
        children: [
          if (unclusteredMarkers.isNotEmpty)
            ml.WidgetLayer(
              allowInteraction: true,
              markers: unclusteredMarkers,
            ),
          if (overlayMarkers.isNotEmpty)
            ml.WidgetLayer(
              allowInteraction: true,
              markers: overlayMarkers,
            ),
          if (selectedLocation != null)
            ml.WidgetLayer(
              markers: [
                ml.Marker(
                  point: selectedLocation!,
                  size: const Size(32, 40),
                  alignment: Alignment.bottomCenter,
                  child: FaIcon(
                    FontAwesomeIcons.locationDot,
                    size: 36,
                    color: theme.brightness == Brightness.light
                        ? theme.primaryColor
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          const SalvamontMapLayer(),
          const LocationMarkerLayer(),
          LocationFollowController(trackingMode: trackingMode),
          ...buildMapCanvasOverlays(
            topInset: topInset,
            trackingMode: trackingMode,
            getController: getController,
          ),
        ],
      ),
    );
  }
}

/// Builds the [TrailCollectionMap] child overlays (compass, scale bar,
/// attribution, and satellite zoom hint).
List<Widget> buildMapCanvasOverlays({
  required double topInset,
  required ValueNotifier<LocationTrackingMode> trackingMode,
  required ml.MapController? Function() getController,
}) {
  return [
    Positioned(
      top: topInset + 118,
      left: 16,
      child: HiikoMapCompass(
        hideIfRotatedNorth: true,
        padding: EdgeInsets.zero,
        alignment: Alignment.topLeft,
        onPressed: () {
          if (trackingMode.value == LocationTrackingMode.followHeadingUp) {
            trackingMode.value = LocationTrackingMode.followNorthUp;
          }
        },
      ),
    ),
    HiikoAttribution(
      alignment: Alignment.bottomLeft,
      padding: EdgeInsets.only(
        left: 10,
        bottom: kBottomNavigationBarHeight + 45,
      ),
    ),
    Positioned(
      left: 16,
      right: 16,
      top: topInset + 118,
      child: Consumer(
        builder: (context, ref, _) {
          try {
            ref.watch(localSettingsProvider);
          } catch (_) {
            return const SizedBox.shrink();
          }
          return SatelliteZoomHint(
            onZoomOut: () {
              unawaited(
                getController()?.safeAnimateCamera(
                  zoom: 8,
                  nativeDuration: kZoomTapDuration,
                  tag: 'map_satellite_hint',
                ),
              );
            },
          );
        },
      ),
    ),
  ];
}
