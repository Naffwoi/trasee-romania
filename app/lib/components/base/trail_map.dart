import 'package:hiiko/components/map/map_ui_controls.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/base/platform_view_pop_guard.dart';
import 'package:hiiko/components/base/hiiko_attribution.dart';
import 'package:hiiko/components/map/location_follow_controller.dart';
import 'package:hiiko/components/map/location_marker_layer.dart';
import 'package:hiiko/components/map/salvamont_map_layer.dart';
import 'package:hiiko/components/map/trail_layer.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/location_tracking_mode_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/util/map/overlay_style_diff.dart';
import 'package:hiiko/util/map/reliable_fit_bounds.dart';
import 'package:hiiko/util/map/romania_bounds.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/map/zoom_step.dart';
import 'package:hiiko/util/region/proxy_style_rewriter.dart';

/// Native MapLibre GL map host for a single [Trail]. Swaps light/dark styles
/// live via [ml.MapController.setStyle] (no remount/flash) and hosts the
/// elevation-scrub and interim-location markers.
///
/// Single-trail detail views only — use `TrailCollectionMap` for screens
/// showing a collection of trails.
class TrailMap extends ConsumerStatefulWidget {
  final Trail trail;

  /// Hands the native [ml.MapController] back to the caller once created.
  final void Function(ml.MapController controller)? onMapCreated;

  final bool disabled;

  /// Set when this map is mounted inside a scrolling parent.
  ///
  /// Selects the Android platform-view composition mode — see the build site.
  /// Init-only: it is read once, when the native view is created, so flipping
  /// it on a live map has no effect.
  final bool embedded;
  final List<Widget>? controls;
  final ml.Geographic? elevationMarkerPosition;
  final EdgeInsets initialCameraFitPadding;

  final bool showTrail;
  final bool showLocation;
  final ValueNotifier<LocationTrackingMode>? trackingMode;
  final Waypoint? selectedWaypoint;

  final void Function(ml.Geographic point)? onTap;
  final void Function(ml.MapEvent event)? onMapEvent;
  final void Function(Waypoint wp)? onWaypointTap;
  final void Function(Waypoint wp, ml.Geographic point)? onWaypointDragEnd;

  const TrailMap({
    super.key,
    required this.trail,
    this.onMapCreated,
    this.onTap,
    this.onWaypointTap,
    this.onWaypointDragEnd,
    this.onMapEvent,
    this.disabled = false,
    this.embedded = false,
    this.controls = const [],
    this.showTrail = true,
    this.showLocation = false,
    this.trackingMode,
    this.selectedWaypoint,
    this.elevationMarkerPosition,
    this.initialCameraFitPadding = const EdgeInsets.all(40),
  });

  @override
  ConsumerState<TrailMap> createState() => _TrailMapState();
}

class _TrailMapState extends ConsumerState<TrailMap>
    with PlatformViewPopGuard<TrailMap> {
  static const _trailLayer = TrailLayer();

  ml.MapController? _controller;

  /// Buffers a style-loaded event that arrives before [_controller] is set —
  /// the native channel doesn't always fire `onMapCreated` first despite docs.
  ml.StyleController? _pendingStyle;

  /// Last resolved style JSON, cached so a provider refresh (theme toggle)
  /// swaps in place via [ml.MapController.setStyle] instead of remounting.
  String? _lastStyleJson;
  String? _appliedStyleJson;

  /// Memoization key + derived attributions for [_composeStyle] (bounded to
  /// 1 entry, invalidated whenever baseJson / proxyBaseUrl / brightness changes).
  String? _composedBaseJson;
  String? _composedProxyBaseUrl;
  bool? _composedDark;
  List<String> _cachedOverlayAttributions = const <String>[];

  /// Cached [ml.MapOptions] + the `disabled` value it was built for --
  /// see the build-site comment.
  ml.MapOptions? _mapOptions;
  bool? _mapOptionsDisabled;

  @override
  Widget build(BuildContext context) {
    // Swap the style in place on theme toggle — no remount, no flash. Region
    // coverage is resolved by the loopback tile proxy per-tile,
    // so no separate region-change listener is needed here.
    ref.listen(mapStyleJsonProvider, (_, next) {
      if (next.hasValue && !next.isLoading) _swapStyle();
    });

    final baseAsync = ref.watch(mapStyleJsonProvider);
    final baseJson = baseAsync.value;
    final error = baseAsync.error;

    final composed = _composeStyle(baseJson);
    if (composed != null) _lastStyleJson = composed;
    final styleJson = _lastStyleJson;

    if (styleJson == null) {
      if (error != null) {
        return Center(child: Text(error.toString()));
      }
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }

    if (_controller != null &&
        composed != null &&
        composed != _appliedStyleJson) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _swapStyle();
      });
    }
    return _buildMap(context, styleJson);
  }

  /// Composes the style JSON, always via [rewriteStyleForProxy]. Returns null
  /// while [baseJson] is still resolving or the rewrite rejects it.
  ///
  /// Coverage is resolved per tile inside `tile_proxy_server.dart` — a
  /// downloaded region's archive when one covers the tile, a redirect upstream
  /// when none does. A map opened without service therefore picks up online
  /// tiles once the radio returns, with no widget-level mode to flip.
  String? _composeStyle(String? baseJson) {
    if (baseJson == null) return null;
    final proxyBaseUrl = ref.read(tileProxyBaseUrlProvider);
    Brightness? platformBrightness;
    try {
      platformBrightness = ref.read(platformBrightnessProvider);
    } catch (_) {
      platformBrightness = null;
    }
    final dark =
        effectiveBrightness(ref.read(themeModeProvider), platformBrightness) ==
        Brightness.dark;
    if (_lastStyleJson != null &&
        (identical(baseJson, _composedBaseJson) ||
            baseJson == _composedBaseJson) &&
        proxyBaseUrl == _composedProxyBaseUrl &&
        dark == _composedDark) {
      return _lastStyleJson;
    }
    try {
      final decoded = jsonDecode(baseJson) as Map<String, dynamic>;
      final offlineStyle = rewriteStyleForProxy(
        decoded,
        proxyBaseUrl: proxyBaseUrl,
        dark: dark,
        mutateInPlace: true,
      );
      final encoded = jsonEncode(offlineStyle);
      _composedBaseJson = baseJson;
      _composedProxyBaseUrl = proxyBaseUrl;
      _composedDark = dark;
      _cachedOverlayAttributions = overlayAttributionsFromStyleMap(
        offlineStyle,
      );
      return encoded;
    } catch (e) {
      debugPrint('TrailMap: offline style rewrite failed — $e');
      return null;
    }
  }

  void _swapStyle() {
    final controller = _controller;
    if (controller == null) return;
    final baseJson = ref.read(mapStyleJsonProvider).value;
    final json = _composeStyle(baseJson);
    if (json != null && json != _appliedStyleJson) {
      _appliedStyleJson = json;
      _lastStyleJson = json;
      controller.setStyle(json);
    }
  }

  Widget _buildMap(BuildContext context, String styleJson) {
    // Drop the native surface as the pop begins so it cannot outlive the
    // transition — see [PlatformViewPopGuard]. Same colour as the map's
    // androidForegroundLoadColor, so the swap reads as the map simply being
    // covered rather than as a flash.
    if (platformViewPopping) {
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }

    final center = safeInitCenter(
      [
        if (widget.trail.lat != null && widget.trail.lon != null)
          ml.Geographic(lat: widget.trail.lat!, lon: widget.trail.lon!),
      ],
      fallback: const ml.Geographic(lat: 45.9, lon: 25.0),
    );

    // Rebuilt only when `disabled` flips: `MapOptions` has no value
    // equality, so a fresh instance per build defeats the plugin's
    // `didUpdateWidget` early-out and re-issues its zoom/pitch JNI setters
    // on every rebuild of this host (sheet drags, elevation scrubs, theme
    // reads). Every other field is init-only; the gestures flip is the one
    // post-creation option change that must still propagate.
    if (_mapOptions == null || _mapOptionsDisabled != widget.disabled) {
      _mapOptionsDisabled = widget.disabled;
      _appliedStyleJson ??= styleJson;
      _mapOptions = ml.MapOptions(
        initStyle: styleJson,
        initCenter: center,
        initZoom: 18,
        minZoom: widget.disabled ? 0 : kRomaniaMinZoom,
        maxBounds: widget.disabled ? null : romaniaCameraBounds(),
        gestures: widget.disabled
            ? const ml.MapGestures.none()
            : const ml.MapGestures.all(),
        androidForegroundLoadColor: Theme.of(context).colorScheme.surface,
        // Two different workloads, two different composition modes.
        //
        // Full-screen, interactive (`embedded: false`): the map redraws on
        // every pan frame, so the cost that matters is per-map-frame.
        // MapLibre's texture mode renders into a TextureView, costing a
        // GPU→CPU→GPU copy per frame — measured at 76% of a core on the
        // TextureViewRend thread alone while panning. SurfaceView renders
        // direct. `hc` is required alongside it: with textureMode off, the
        // default `tlhc_vd` falls back to Virtual Display (its own slow
        // path), whereas Hybrid Composition keeps correct z-ordering for
        // the Flutter marker layers drawn over the map.
        //
        // Embedded in a scrollable (`embedded: true`): the camera is fixed,
        // so the map draws ~nothing after the initial fit and the texture
        // copy above is close to free — but `hc` resolves to
        // `initExpensiveAndroidView`, which hoists the map into the real
        // Android view hierarchy. That forces raster/platform-thread
        // synchronisation on every Flutter frame for as long as the view is
        // mounted, and pushes every widget painted after it (elevation
        // profile, waypoint timeline, the screen's bottom action bar) into
        // Android overlay surfaces whose overlap region is recomputed on
        // each scrolled pixel. The result was visibly stuttery scrolling on
        // the trail detail screen that DevTools reported as jank-free,
        // because none of that cost lands on a thread the frame chart
        // measures. TextureView + `tlhc_hc` composites the map as an
        // ordinary texture layer inside the Flutter scene instead: it
        // scrolls in lockstep with the content around it, with no overlay
        // and no per-frame thread handshake. `tlhc_hc` (not `tlhc_vd`)
        // keeps Hybrid Composition as the fallback for API < 23.
        androidTextureMode: widget.embedded,
        androidMode: widget.embedded
            ? ml.AndroidPlatformViewMode.tlhc_hc
            : ml.AndroidPlatformViewMode.hc,
      );
    }

    return ml.MapLibreMap(
      options: _mapOptions!,
      onMapCreated: (controller) {
        _controller = controller;
        widget.onMapCreated?.call(controller);
        final pending = _pendingStyle;
        if (pending != null) {
          _pendingStyle = null;
          _onStyleLoaded(pending);
        }
        if (_lastStyleJson != null && _lastStyleJson != _appliedStyleJson) {
          _swapStyle();
        }
      },
      onStyleLoaded: (style) {
        if (_controller == null) {
          _pendingStyle = style;
          return;
        }
        _onStyleLoaded(style);
      },
      onEvent: (event) {
        widget.onMapEvent?.call(event);
        if (event is ml.MapEventDoubleClick && !widget.disabled) {
          final c = _controller;
          if (c != null) {
            c.safeAnimateCamera(
              center: event.point,
              zoom: nextZoom(c.getCamera().zoom, zoomIn: true),
              nativeDuration: kZoomTapDuration,
              tag: 'trail_map_double_tap',
            );
          }
        }
        if (event is ml.MapEventClick) {
          widget.onTap?.call(event.point);
        }
      },
      layers: const [],
      children: [
        // Tappable waypoint + start/finish markers, with a 36px proximity nudge.
        if (widget.showTrail && widget.trail.expand?.gpx != null)
          TrailMarkerLayer(
            trail: widget.trail,
            selectedWaypoint: widget.selectedWaypoint,
            onWaypointTap: widget.onWaypointTap,
            onWaypointDragEnd: widget.onWaypointDragEnd,
          ),

        if (widget.elevationMarkerPosition != null) _buildElevationMarker(),

        if (!widget.disabled)
          SalvamontMapLayer(
            refLat: widget.trail.lat,
            refLon: widget.trail.lon,
            isTrailRef: true,
          ),

        if (widget.showLocation) const LocationMarkerLayer(),
        if (widget.trackingMode != null)
          LocationFollowController(trackingMode: widget.trackingMode!),

        if (!widget.embedded) const HiikoMapScalebar(alignment: Alignment.topLeft),
        HiikoAttribution(
          alignment: widget.embedded ? Alignment.bottomLeft : Alignment.topLeft,
          padding: widget.embedded
              ? const EdgeInsets.symmetric(horizontal: 8, vertical: 8)
              : const EdgeInsets.symmetric(horizontal: 10, vertical: 44),
          extraAttributions: _cachedOverlayAttributions,
        ),

        Align(
          alignment: Alignment.topRight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: widget.controls ?? const [],
          ),
        ),
      ],
    );
  }

  /// Runs the initial camera fit and (re)adds the trail track, buffered via
  /// [_pendingStyle] if `onStyleLoaded` fires before `onMapCreated`.
  void _onStyleLoaded(ml.StyleController style) {
    _fitInitialCamera().ignore();
    // Re-add track + arrows after every style load — setStyle drops them.
    if (widget.showTrail && widget.trail.expand?.gpx != null) {
      _trailLayer.add(style, widget.trail).ignore();
    }
  }

  /// Reacts to [TrailMap.showTrail] flipping and to the trail's track being
  /// replaced in place (e.g. after a route-planner edit) — `_onStyleLoaded`
  /// only re-runs on a style swap, not a plain widget rebuild, so neither
  /// case would otherwise reach the mounted native GL layer.
  @override
  void didUpdateWidget(covariant TrailMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final style = _controller?.style;
    if (style == null) return;

    if (oldWidget.showTrail != widget.showTrail) {
      if (widget.showTrail && widget.trail.expand?.gpx != null) {
        _trailLayer.add(style, widget.trail).ignore();
      } else {
        _trailLayer.remove(style).ignore();
      }
      return;
    }

    // Identity compare: only a route edit produces a new Gpx instance;
    // unrelated trail edits keep the same gpx reference via copyWith.
    if (widget.showTrail &&
        !identical(oldWidget.trail.expand?.gpx, widget.trail.expand?.gpx)) {
      _trailLayer.remove(style).then((_) {
        if (widget.trail.expand?.gpx != null) {
          _trailLayer.add(style, widget.trail).ignore();
        }
      }).ignore();
      _fitInitialCamera().ignore();
    }
  }

  Future<void> _fitInitialCamera() async {
    final controller = _controller;
    if (controller == null) return;

    // `min/max_lat/lon` are populated on every trail record, so read
    // bounds directly rather than deriving them from the GPX track.
    final bounds = widget.trail.bounds;
    final hasExtent =
        bounds.latitudeNorth != bounds.latitudeSouth ||
        bounds.longitudeEast != bounds.longitudeWest;

    if (hasExtent) {
      // Duration.zero is avoided: the Android binding passes it to
      // `animateCamera` as null, which throws.
      // fitBoundsReliably: the first fit after style load silently no-ops on iOS.
      await fitBoundsReliably(
        controller,
        bounds: bounds,
        padding: widget.initialCameraFitPadding,
        nativeDuration: const Duration(milliseconds: 1),
      );
    } else {
      await controller.safeMoveCamera(
        center: ml.Geographic(
          lat: widget.trail.lat ?? 0,
          lon: widget.trail.lon ?? 0,
        ),
        zoom: 18,
        tag: 'trail_map',
      );
    }
  }

  /// Elevation-profile scrub marker, driven by [TrailMap.elevationMarkerPosition].
  Widget _buildElevationMarker() {
    return ml.WidgetLayer(
      markers: [
        ml.Marker(
          point: widget.elevationMarkerPosition!,
          size: const Size(12, 12),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .2),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
              border: Border.all(color: Colors.black, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}
