import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/components/base/platform_view_pop_guard.dart';
import 'package:hiiko/components/base/hiiko_attribution.dart';
import 'package:hiiko/components/map/map_ui_controls.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/util/map/overlay_style_diff.dart';
import 'package:hiiko/util/map/romania_bounds.dart';
import 'package:hiiko/util/region/proxy_style_rewriter.dart';

/// A lightweight, trail-agnostic native MapLibre GL map host.
///
/// Renders the basemap from [mapStyleJsonProvider] rewritten through the
/// loopback `TileProxyServer` (matching `TrailMap`, H-2 F-09 / S0-6) so
/// downloaded `.pmtiles` regions serve both online and offline, and swaps
/// light/dark styles live via [ml.MapController.setStyle]. Bounds/camera work
/// stays imperative in each caller's `onStyleLoaded` — this host only exposes
/// the seams (`layers`, `children`, `onStyleLoaded`, `onMapEvent`,
/// `onMapCreated`) callers build on.
///
/// Used by `list_detail_map_screen.dart`, `list_detail_screen.dart`'s
/// `_ListMap`, and `map_screen.dart` — screens that render N trails
/// (or none) rather than a single trail's track.
class TrailCollectionMap extends ConsumerStatefulWidget {
  /// Set when this map is mounted inside a scrolling parent.
  ///
  /// Selects the Android platform-view composition mode — see the build site.
  /// Init-only: it is read once, when the native view is created, so flipping
  /// it on a live map has no effect.
  final bool embedded;
  final ml.Geographic? initCenter;
  final double? initZoom;
  final bool disabled;
  final void Function(ml.MapController controller)? onMapCreated;
  final void Function(ml.StyleController style)? onStyleLoaded;
  final void Function(ml.MapEvent event)? onMapEvent;

  /// Declarative style layers (e.g. [ml.PolylineLayer]) forwarded to
  /// [ml.MapLibreMap.layers]. Note: despite the name, [ml.MapLibreMap.layers]
  /// is typed `List<Layer>` (native style-layer builders), not Flutter
  /// widgets — distinct from [children] below.
  final List<ml.Layer>? layers;
  final List<Widget>? children;

  const TrailCollectionMap({
    super.key,
    this.initCenter,
    this.initZoom,
    this.disabled = false,
    this.embedded = false,
    this.onMapCreated,
    this.onStyleLoaded,
    this.onMapEvent,
    this.layers,
    this.children,
  });

  @override
  ConsumerState<TrailCollectionMap> createState() => _TrailCollectionMapState();
}

class _TrailCollectionMapState extends ConsumerState<TrailCollectionMap>
    with PlatformViewPopGuard<TrailCollectionMap> {
  ml.MapController? _controller;
  ml.StyleController? _style;
  Future<void> _diffSync = Future<void>.value();

  /// Buffers a style-loaded event that arrives before [_controller] is set.
  /// The native platform channel does not always fire `onMapCreated` before
  /// `onStyleLoaded` despite the package docs implying that order — callers
  /// that call back into [ml.MapController] from `onStyleLoaded` (e.g.
  /// `fitBounds`) would silently no-op on a still-null controller otherwise.
  ml.StyleController? _pendingStyle;

  /// The last successfully-resolved (proxy-rewritten) style JSON. Cached so a
  /// provider refresh (e.g. a theme toggle) never drops us back to the loading
  /// state and remounts the map — the live swap goes through
  /// [ml.MapController.setStyle] instead (mirrors `TrailMap`'s approach).
  String? _lastStyleJson;
  String? _appliedStyleJson;
  String? _composedBaseJson;
  String? _composedProxyBaseUrl;
  bool? _composedDark;
  String? _offlineFallbackStyleJson;
  bool _offlineFallbackLoading = false;
  int _attributionRefreshToken = 0;
  List<String> _overlayAttributions = const <String>[];
  bool _hasInitializedAttributions = false;

  /// Cached [ml.MapOptions] + the `disabled` value it was built for --
  /// see the build-site comment.
  ml.MapOptions? _mapOptions;
  bool? _mapOptionsDisabled;

  String? _readProxyBaseUrl() {
    try {
      final url = ref.read(tileProxyBaseUrlProvider);
      return url.startsWith('http://127.0.0.1:') ? url : null;
    } catch (_) {
      return null;
    }
  }

  bool _readIsDark() {
    try {
      return effectiveBrightness(
            ref.read(themeModeProvider),
            ref.read(platformBrightnessProvider),
          ) ==
          Brightness.dark;
    } catch (_) {
      return Theme.of(context).brightness == Brightness.dark;
    }
  }

  /// Rewrites [baseJson] through [rewriteStyleForProxy] when the loopback
  /// `TileProxyServer` is available so downloaded `.pmtiles` archives serve
  /// tiles both online and offline (H-2 F-09 / S0-6). Falls back to [baseJson]
  /// untouched when no proxy URL is wired (e.g. bare widget tests).
  String? _composeStyle(String? baseJson) {
    if (baseJson == null) return null;
    final proxyBaseUrl = _readProxyBaseUrl();
    if (proxyBaseUrl == null) return baseJson;
    final dark = _readIsDark();
    if (_lastStyleJson != null &&
        (identical(baseJson, _composedBaseJson) ||
            baseJson == _composedBaseJson) &&
        proxyBaseUrl == _composedProxyBaseUrl &&
        dark == _composedDark) {
      return _lastStyleJson;
    }
    try {
      final decoded = jsonDecode(baseJson);
      if (decoded is! Map<String, dynamic>) return baseJson;
      final rewritten = rewriteStyleForProxy(
        decoded,
        proxyBaseUrl: proxyBaseUrl,
        dark: dark,
        mutateInPlace: true,
      );
      final encoded = jsonEncode(rewritten);
      _composedBaseJson = baseJson;
      _composedProxyBaseUrl = proxyBaseUrl;
      _composedDark = dark;
      return encoded;
    } catch (e) {
      debugPrint('TrailCollectionMap: proxy style rewrite failed — $e');
      return baseJson;
    }
  }

  void _ensureOfflineFallbackLoaded() {
    if (_offlineFallbackLoading || _offlineFallbackStyleJson != null) return;
    final proxyBaseUrl = _readProxyBaseUrl();
    if (proxyBaseUrl == null) return;
    _offlineFallbackLoading = true;
    final dark = _readIsDark();
    final assetPath = dark
        ? 'assets/map/hiiko_dark.json'
        : 'assets/map/hiiko_light.json';
    unawaited(
      rootBundle.loadString(assetPath).then(
        (raw) {
          if (!mounted) return;
          final composed = _composeStyle(raw);
          setState(() {
            _offlineFallbackLoading = false;
            _offlineFallbackStyleJson = composed;
          });
        },
        onError: (_) {
          if (mounted) {
            setState(() => _offlineFallbackLoading = false);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Live style swap: when the style JSON changes (theme toggle), swap the
    // style in place on the already-mounted map — no remount, no flash.
    ref.listen(mapStyleJsonProvider, (_, next) {
      if (next.hasValue && !next.isLoading) _swapStyle();
    });

    final baseAsync = ref.watch(mapStyleJsonProvider);
    final baseJson = baseAsync.value;
    final error = baseAsync.error;

    final composed = _composeStyle(baseJson) ?? _offlineFallbackStyleJson;
    if (composed != null) _lastStyleJson = composed;
    final styleJson = _lastStyleJson;

    if (styleJson == null) {
      if (error != null) {
        if (_readProxyBaseUrl() != null) {
          _ensureOfflineFallbackLoaded();
          return ColoredBox(color: Theme.of(context).colorScheme.surface);
        }
        return Center(child: Text(error.toString()));
      }
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }

    if (!_hasInitializedAttributions) {
      _hasInitializedAttributions = true;
      _overlayAttributions = overlayAttributionsFromStyleJson(styleJson);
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

  void _swapStyle() {
    final controller = _controller;
    if (controller == null) return;
    final baseJson = ref.read(mapStyleJsonProvider).value;
    final json = _composeStyle(baseJson);
    if (json != null && json != _appliedStyleJson) {
      final style = _style;
      final prevJson = _appliedStyleJson;
      final diff =
          kOverlayDiffEnabled && style != null && prevJson != null
          ? overlayStyleDiff(oldJson: prevJson, newJson: json)
          : null;
      _appliedStyleJson = json;
      _lastStyleJson = json;
      if (diff != null && style != null) {
        _diffSync = _diffSync.then(
          (_) => _applyOverlayDiff(style, diff, fallbackJson: json),
        );
        return;
      }
      _overlayAttributions = overlayAttributionsFromStyleJson(json);
      _attributionRefreshToken++;
      controller.setStyle(json);
    }
  }

  Future<void> _applyOverlayDiff(
    ml.StyleController style,
    OverlayStyleDiff diff, {
    required String fallbackJson,
  }) async {
    try {
      for (final id in diff.removeLayerIds) {
        await style.removeLayer(id);
      }
      for (final id in diff.removeSourceIds) {
        await style.removeSource(id);
      }
      for (final e in diff.addSources.entries) {
        await style.addSource(
          ml.RasterSource(
            id: e.key,
            tiles: (e.value['tiles'] as List?)?.cast<String>(),
            tileSize: (e.value['tileSize'] as num?)?.toInt() ?? 512,
            maxZoom: (e.value['maxzoom'] as num?)?.toDouble() ?? 22,
            bounds:
                (e.value['bounds'] as List?)
                    ?.cast<num>()
                    .map((v) => v.toDouble())
                    .toList() ??
                const <double>[-180, -85.051129, 180, 85.051129],
            attribution: e.value['attribution'] as String?,
          ),
        );
      }
      for (final addition in diff.addLayers) {
        final l = addition.layer;
        final rawPaint = l['paint'] as Map?;
        await style.addLayer(
          ml.RasterStyleLayer(
            id: l['id'] as String,
            sourceId: l['source'] as String,
            paint: rawPaint == null
                ? const <String, Object>{}
                : <String, Object>{
                    for (final entry in rawPaint.entries)
                      if (entry.value != null)
                        entry.key.toString(): entry.value as Object,
                  },
          ),
          belowLayerId: addition.belowLayerId,
        );
      }
      if (mounted) {
        setState(() {
          _overlayAttributions = overlayAttributionsFromStyleJson(fallbackJson);
          _attributionRefreshToken++;
        });
      }
    } catch (e) {
      debugPrint('overlay diff failed, reloading style: $e');
      if (mounted) {
        setState(() {
          _overlayAttributions = overlayAttributionsFromStyleJson(fallbackJson);
          _attributionRefreshToken++;
        });
        _controller?.setStyle(fallbackJson);
      }
    }
  }

  Widget _buildMap(BuildContext context, String styleJson) {
    // See [PlatformViewPopGuard] — drop the native surface as the pop begins
    // so it cannot outlive the transition.
    if (platformViewPopping) {
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }

    // Cached on the `disabled` flip — see TrailMap's identical cache for why
    // (MapOptions has no value equality; a fresh instance per build
    // re-issues the plugin's option JNI setters on every rebuild).
    if (_mapOptions == null || _mapOptionsDisabled != widget.disabled) {
      _mapOptionsDisabled = widget.disabled;
      _appliedStyleJson ??= styleJson;
      _mapOptions = ml.MapOptions(
        initStyle: styleJson,
        initCenter: safeInitCenter(
          [widget.initCenter],
          fallback: const ml.Geographic(lat: 45.9, lon: 25.0),
        ),
        initZoom: safeInitZoom(widget.initZoom, fallback: 6.5),
        minZoom: kRomaniaMinZoom,
        maxBounds: romaniaCameraBounds(),
        gestures: widget.disabled
            ? const ml.MapGestures.none()
            : const ml.MapGestures.all(),
        androidForegroundLoadColor: Theme.of(context).colorScheme.surface,
        // See TrailMap for why an interactive map takes SurfaceView + `hc`
        // and an embedded one takes TextureView + `tlhc_hc`.
        androidTextureMode: widget.embedded,
        androidMode: widget.embedded
            ? ml.AndroidPlatformViewMode.tlhc_hc
            : ml.AndroidPlatformViewMode.hc,
      );
    }

    return HiikoAttributionScope(
      refreshToken: _attributionRefreshToken,
      extraAttributions: _overlayAttributions,
      child: ml.MapLibreMap(
        options: _mapOptions!,
        onMapCreated: (controller) {
          _controller = controller;
          widget.onMapCreated?.call(controller);
          final pending = _pendingStyle;
          if (pending != null) {
            _pendingStyle = null;
            widget.onStyleLoaded?.call(pending);
          }
          if (_lastStyleJson != null && _lastStyleJson != _appliedStyleJson) {
            _swapStyle();
          }
        },
        onStyleLoaded: (style) {
          _style = style;
          if (_controller == null) {
            _pendingStyle = style;
            return;
          }
          widget.onStyleLoaded?.call(style);
        },
        onEvent: (event) => widget.onMapEvent?.call(event),
        layers: widget.layers ?? const [],
        children:
            widget.children ??
            [
              const HiikoMapScalebar(),
              HiikoAttribution(
                refreshToken: _attributionRefreshToken,
                extraAttributions: _overlayAttributions,
              ),
            ],
      ),
    );
  }
}
