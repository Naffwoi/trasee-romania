import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Offset, WidgetsBinding;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/trail_layer.dart';
import 'package:hiiko/components/navigation/off_trail_sheet.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/services/navigation/nav_map_geojson.dart';
import 'package:hiiko/util/map/polyline_simplify.dart';
import 'package:hiiko/util/navigation/backtrack_route.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/sun_calc.dart';
import 'package:hiiko/util/region/proxy_style_rewriter.dart';

typedef GeoJsonSourceUpdater = Future<void> Function(String id, String data);

/// Owns map style composition/swapping, GeoJSON serialization and native source
/// updates for the recorded breadcrumb, off-trail reroute, SOS rescue route,
/// trail outline, and raster terrain-intel layers.
class NavMapSourcesController {
  NavMapSourcesController({
    required this._mapController,
    required this._isUiVisible,
    required this._proxyBaseUrl,
    required this._isDarkMode,
    required this._currentBaseStyleJson,
    required this._currentTrail,
    this._fallbackRoutePoints,
    this._updateGeoJsonOverride,
  });

  static const TrailLayer _trailLayer = TrailLayer();
  static const int breadcrumbTailMax = 250;
  static const double navCasingWidth = 8.5;
  static const double navRouteWidth = 5.0;

  final ml.MapController? Function() _mapController;
  final bool Function() _isUiVisible;
  final String Function() _proxyBaseUrl;
  final bool Function() _isDarkMode;
  final String? Function() _currentBaseStyleJson;
  final Trail? Function() _currentTrail;
  final List<ml.Geographic> Function()? _fallbackRoutePoints;
  final GeoJsonSourceUpdater? _updateGeoJsonOverride;

  ml.StyleController? _loadedStyle;
  bool _trailLayerAdded = false;
  bool _trailDrawnFromFallback = false;
  int _frozenCount = 0;
  String? _lastStyleJson;
  String? _appliedStyleJson;
  String? _composeBaseInput;
  String? _composeOutput;

  ml.StyleController? get loadedStyle => _loadedStyle;
  int get frozenCount => _frozenCount;
  String? get lastStyleJson => _lastStyleJson;

  /// Composes the style JSON to hand to the map, always via
  /// [rewriteStyleForProxy]. Returns null while [baseJson] is still resolving.
  String? composeStyle(String? baseJson) {
    if (baseJson == null) return null;
    try {
      final decoded = jsonDecode(baseJson) as Map<String, dynamic>;
      final offlineStyle = rewriteStyleForProxy(
        decoded,
        proxyBaseUrl: _proxyBaseUrl(),
        dark: _isDarkMode(),
      );
      return jsonEncode(offlineStyle);
    } catch (e) {
      debugPrint('NavigationScreen: offline style rewrite failed — $e');
      return null;
    }
  }

  /// Memoizes [composeStyle] across identical [baseJson] references and caches
  /// the last valid composed JSON so transient reloads keep the mounted style.
  String? resolveStyleJson(String? baseJson) {
    if (!identical(baseJson, _composeBaseInput)) {
      _composeBaseInput = baseJson;
      _composeOutput = composeStyle(baseJson);
    }
    final composed = _composeOutput;
    if (composed != null) {
      _lastStyleJson = composed;
      _appliedStyleJson ??= composed;
    }
    return _lastStyleJson;
  }

  /// Recomposes the (proxy-rewritten) style from current state and swaps it
  /// onto the mounted controller in place.
  void swapStyle() {
    final controller = _mapController();
    if (controller == null) return;
    final baseJson = _currentBaseStyleJson();
    final json = composeStyle(baseJson);
    if (json != null && json != _appliedStyleJson) {
      _appliedStyleJson = json;
      _lastStyleJson = json;
      controller.setStyle(json);
    }
  }

  /// JSON-encodes the breadcrumb as a single LineString Feature, or an empty
  /// FeatureCollection below 2 points (RFC 7946 §3.1.4). Points with a
  /// missing or non-finite coordinate are skipped (Wave F E5: a NaN crumb
  /// must not make `jsonEncode` throw inside the tail push).
  static String breadcrumbGeoJson(List<Wpt> pts) => encodeBreadcrumbGeoJson(pts);

  /// JSON-encodes an off-trail or rescue reroute as a single LineString
  /// Feature, or an empty FeatureCollection when null / below 2 points.
  static String offTrailGeoJson(OffTrailRerouteResult? reroute) =>
      encodeOffTrailGeoJson(reroute);

  /// JSON-encodes all available off-trail return candidates while the Abatere
  /// sheet is open (green backtrack, orange shortest, blue minClimb), or only
  /// the single chosen candidate once the sheet is closed (DD-3.9).
  static String offTrailCandidatesGeoJson({
    required bool sheetOpen,
    required OffTrailReturnChoice selectedChoice,
    BacktrackRoute? backtrack,
    OffTrailRerouteResult? shortest,
    OffTrailRerouteResult? minClimb,
  }) => encodeOffTrailCandidatesGeoJson(
    sheetOpen: sheetOpen,
    selectedChoice: selectedChoice,
    backtrack: backtrack,
    shortest: shortest,
    minClimb: minClimb,
  );

  /// Pushes the breadcrumb across `breadcrumb` (frozen) and `breadcrumb-tail`
  /// (growing remainder with 1 overlap point), bounding per-fix serialization
  /// to O([breadcrumbTailMax]).
  void pushBreadcrumbSources(List<Wpt> pts) {
    final override = _updateGeoJsonOverride;
    final style = _mapController()?.style;
    if (override == null && style == null) return;
    if (pts.length - _frozenCount >= breadcrumbTailMax) {
      // Wave F E5: the frozen part goes to native simplified (3 m, ≤ 2 000
      // points); the stored breadcrumb is untouched. `_frozenCount` keeps
      // counting unsimplified points so the tail logic is unchanged.
      final data = breadcrumbGeoJson(simplifyBreadcrumbForMap(pts));
      final fut = override != null
          ? override('breadcrumb', data)
          : style!.updateGeoJsonSource(id: 'breadcrumb', data: data);
      fut.catchError((Object e) {
        debugPrint('NavigationScreen: failed to update breadcrumb — $e');
      });
      _frozenCount = pts.length;
    }
    final tailStart = _frozenCount == 0 ? 0 : _frozenCount - 1;
    final tailData = breadcrumbGeoJson(pts.sublist(tailStart));
    final tailFut = override != null
        ? override('breadcrumb-tail', tailData)
        : style!.updateGeoJsonSource(id: 'breadcrumb-tail', data: tailData);
    tailFut.catchError((Object e) {
      debugPrint('NavigationScreen: failed to update breadcrumb tail — $e');
    });
  }

  void pushOffTrailSource(OffTrailRerouteResult? reroute) {
    if (!_isUiVisible()) return;
    final override = _updateGeoJsonOverride;
    final style = _mapController()?.style ?? _loadedStyle;
    if (override == null && style == null) return;
    final data = offTrailGeoJson(reroute);
    final fut = override != null
        ? override('off-trail-reroute', data)
        : style!.updateGeoJsonSource(id: 'off-trail-reroute', data: data);
    fut.catchError((Object e) {
      debugPrint('NavigationScreen: failed to update off-trail reroute — $e');
    });
  }

  /// Pushes pre-serialized off-trail GeoJSON produced by the terrain worker.
  void pushOffTrailGeoJson(String geoJsonString) {
    if (!_isUiVisible()) return;
    final override = _updateGeoJsonOverride;
    final style = _mapController()?.style ?? _loadedStyle;
    if (override == null && style == null) return;
    final fut = override != null
        ? override('off-trail-reroute', geoJsonString)
        : style!.updateGeoJsonSource(
            id: 'off-trail-reroute',
            data: geoJsonString,
          );
    fut.catchError((Object _) {});
  }

  /// Pushes either all 3 candidate return lines (when [sheetOpen] is true) or
  /// only the single [selectedChoice] line onto `'off-trail-reroute'`.
  void pushOffTrailCandidates({
    required bool sheetOpen,
    required OffTrailReturnChoice selectedChoice,
    BacktrackRoute? backtrack,
    OffTrailRerouteResult? shortest,
    OffTrailRerouteResult? minClimb,
  }) {
    final data = offTrailCandidatesGeoJson(
      sheetOpen: sheetOpen,
      selectedChoice: selectedChoice,
      backtrack: backtrack,
      shortest: shortest,
      minClimb: minClimb,
    );
    pushOffTrailGeoJson(data);
  }

  void pushRescueSource(OffTrailRerouteResult? rescueRoute) {
    if (!_isUiVisible()) return;
    final override = _updateGeoJsonOverride;
    final style = _mapController()?.style ?? _loadedStyle;
    if (override == null && style == null) return;
    final data = offTrailGeoJson(rescueRoute);
    final fut = override != null
        ? override('sos-rescue-route', data)
        : style!.updateGeoJsonSource(id: 'sos-rescue-route', data: data);
    fut.catchError((Object e) {
      debugPrint('NavigationScreen: failed to update sos-rescue-route — $e');
    });
  }

  /// Resets per-style state at the start of `_onStyleLoaded`.
  void beginStyleLoad(ml.StyleController style) {
    _loadedStyle = style;
    _trailLayerAdded = false;
    _trailDrawnFromFallback = false;
    _trailFaded = false;
    _activeRouteLayersAdded = false;
  }

  /// The native map was destroyed (G6: hike minimised). Forget its style so
  /// no push falls back to a dead StyleController; the next map's
  /// [beginStyleLoad] + init* calls re-add everything.
  void detachStyle() {
    _loadedStyle = null;
    _trailLayerAdded = false;
    _trailDrawnFromFallback = false;
  }

  /// Adds the trail outline (from GPX or fallback shape) if not yet added on
  /// the active style, upgrading from fallback when GPX finishes loading.
  Future<void> addTrailOutline(ml.StyleController style) async {
    final trail = _currentTrail();
    if (trail?.expand?.gpx != null &&
        (!_trailLayerAdded || _trailDrawnFromFallback)) {
      if (_trailDrawnFromFallback) await _trailLayer.remove(style);
      _trailLayerAdded = true;
      _trailDrawnFromFallback = false;
      await _trailLayer.add(style, trail!, casingWidth: navCasingWidth, routeWidth: navRouteWidth);
    } else if (!_trailLayerAdded) {
      final fallback = _fallbackRoutePoints?.call();
      if (fallback != null && fallback.length >= 2) {
        _trailLayerAdded = true;
        _trailDrawnFromFallback = true;
        await _trailLayer.addPoints(style, fallback, casingWidth: navCasingWidth, routeWidth: navRouteWidth);
      }
    }
    await _applyActiveRouteOverride(style);
  }

  static const String activeRouteSourceId = 'active-route-override';
  static const String activeRouteCasingLayerId = 'active-route-override-casing';
  static const String activeRouteLineLayerId = 'active-route-override-line';
  static const double fadedTrailOpacity = 0.4;

  List<NavTrackPoint>? _activeRoute;
  bool _trailFaded = false;
  bool _activeRouteLayersAdded = false;

  static String activeRouteGeoJson(List<NavTrackPoint>? route) =>
      encodeActiveRouteGeoJson(route);

  /// Draws [route] as the active line and fades the GPX trail; called from the
  /// controller's `activeRouteOverride` listener (Integration) and re-applied
  /// on every style load by [addTrailOutline].
  Future<void> setActiveRouteOverride(List<NavTrackPoint>? route) async {
    _activeRoute = route;
    final style = _loadedStyle;
    if (style == null) return;
    await _applyActiveRouteOverride(style);
  }

  Future<void> _applyActiveRouteOverride(ml.StyleController style) async {
    final route = _activeRoute;
    if (route == null || route.length < 2) return;
    const round = <String, Object>{'line-cap': 'round', 'line-join': 'round'};
    if (_trailLayerAdded && !_trailFaded) {
      _trailFaded = true;
      for (final id in const <String>['trail-arrows', 'trail-route', 'trail-casing']) {
        try {
          await style.removeLayer(id);
        } catch (_) {}
      }
      await _addLayerSafely(
        style,
        const ml.LineStyleLayer(
          id: 'trail-casing',
          sourceId: 'trail',
          layout: round,
          paint: <String, Object>{
            'line-color': '#ffffff',
            'line-width': kTrailCasingWidth,
            'line-opacity': 0.9 * fadedTrailOpacity,
          },
        ),
      );
      await _addLayerSafely(
        style,
        const ml.LineStyleLayer(
          id: 'trail-route',
          sourceId: 'trail',
          layout: round,
          paint: <String, Object>{
            'line-color': '#1F5A4E',
            'line-width': kTrailRouteWidth,
            'line-opacity': fadedTrailOpacity,
          },
        ),
      );
    }
    final data = activeRouteGeoJson(route);
    if (_activeRouteLayersAdded) {
      try {
        await style.updateGeoJsonSource(id: activeRouteSourceId, data: data);
      } catch (e) {
        debugPrint('NavigationScreen: failed to update active route — $e');
      }
      return;
    }
    _activeRouteLayersAdded = true;
    try {
      await style.addSource(ml.GeoJsonSource(id: activeRouteSourceId, data: data));
    } catch (_) {
      await style.updateGeoJsonSource(id: activeRouteSourceId, data: data);
    }
    await _addLayerSafely(
      style,
      const ml.LineStyleLayer(
        id: activeRouteCasingLayerId,
        sourceId: activeRouteSourceId,
        layout: round,
        paint: <String, Object>{'line-color': '#ffffff', 'line-width': navCasingWidth, 'line-opacity': 0.9},
      ),
    );
    await _addLayerSafely(
      style,
      const ml.LineStyleLayer(
        id: activeRouteLineLayerId,
        sourceId: activeRouteSourceId,
        layout: round,
        paint: <String, Object>{'line-color': '#1F5A4E', 'line-width': navRouteWidth},
      ),
    );
  }

  /// Below the breadcrumb when it exists (so the walked line stays on top),
  /// else on top of everything (first style load: breadcrumb not added yet,
  /// it is added right after and lands above anyway).
  Future<void> _addLayerSafely(ml.StyleController style, ml.StyleLayer layer) async {
    try {
      await style.addLayer(layer, belowLayerId: 'breadcrumb-route');
    } catch (_) {
      try {
        await style.addLayer(layer);
      } catch (e) {
        debugPrint('NavigationScreen: failed to add ${layer.id} — $e');
      }
    }
  }

  Future<void> initBreadcrumbLayers(
    ml.StyleController style,
    List<Wpt> breadcrumb,
  ) async {
    await style.addSource(
      ml.GeoJsonSource(
        id: 'breadcrumb',
        data: breadcrumbGeoJson(simplifyBreadcrumbForMap(breadcrumb)),
      ),
    );
    _frozenCount = breadcrumb.length;
    await style.addSource(
      ml.GeoJsonSource(
        id: 'breadcrumb-tail',
        data: breadcrumbGeoJson(const <Wpt>[]),
      ),
    );
    const breadcrumbPaint = {'line-color': '#DC2626', 'line-width': 3.5};
    const breadcrumbLayout = {'line-cap': 'round', 'line-join': 'round'};
    await style.addLayer(
      const ml.LineStyleLayer(
        id: 'breadcrumb-route',
        sourceId: 'breadcrumb',
        paint: breadcrumbPaint,
        layout: breadcrumbLayout,
      ),
    );
    await style.addLayer(
      const ml.LineStyleLayer(
        id: 'breadcrumb-route-tail',
        sourceId: 'breadcrumb-tail',
        paint: breadcrumbPaint,
        layout: breadcrumbLayout,
      ),
    );
  }

  Future<void> initOffTrailLayers(
    ml.StyleController style,
    OffTrailRerouteResult? offTrail,
  ) async {
    await style.addSource(
      ml.GeoJsonSource(
        id: 'off-trail-reroute',
        data: offTrailGeoJson(offTrail),
      ),
    );
    await style.addLayer(
      const ml.LineStyleLayer(
        id: 'off-trail-reroute-casing',
        sourceId: 'off-trail-reroute',
        layout: <String, Object>{'line-cap': 'round', 'line-join': 'round'},
        paint: <String, Object>{'line-color': '#FFFFFF', 'line-width': 6.0},
      ),
    );
    await style.addLayer(
      const ml.LineStyleLayer(
        id: 'off-trail-reroute',
        sourceId: 'off-trail-reroute',
        layout: <String, Object>{'line-cap': 'round', 'line-join': 'round'},
        paint: <String, Object>{
          'line-color': <Object>[
            'coalesce',
            <Object>['get', 'color'],
            '#B45309',
          ],
          'line-width': <Object>[
            'case',
            <Object>[
              '==',
              <Object>['get', 'selected'],
              true,
            ],
            4.5,
            3.5,
          ],
        },
      ),
    );
  }

  Future<void> initRescueLayers(
    ml.StyleController style,
    OffTrailRerouteResult? rescueRoute,
  ) async {
    await style.addSource(
      ml.GeoJsonSource(
        id: 'sos-rescue-route',
        data: offTrailGeoJson(rescueRoute),
      ),
    );
    await style.addLayer(
      const ml.LineStyleLayer(
        id: 'sos-rescue-route-casing',
        sourceId: 'sos-rescue-route',
        layout: <String, Object>{'line-cap': 'round', 'line-join': 'round'},
        paint: <String, Object>{'line-color': '#FFFFFF', 'line-width': 8.0},
      ),
    );
    await style.addLayer(
      const ml.LineStyleLayer(
        id: 'sos-rescue-route-line',
        sourceId: 'sos-rescue-route',
        layout: <String, Object>{'line-cap': 'round', 'line-join': 'round'},
        paint: <String, Object>{
          'line-color': '#EF4444',
          'line-width': 4.5,
          'line-dasharray': [1.5, 1.2],
        },
      ),
    );
  }

  Future<void> syncTerrainIntelLayers({
    ml.StyleController? style,
    required bool showAvalancheSlope,
    required bool showSolarShadows,
    required DateTime solarTime,
    required ml.Geographic center,
  }) async {
    final targetStyle = style ?? _loadedStyle;
    if (targetStyle == null) return;

    final String proxyBase;
    try {
      proxyBase = _proxyBaseUrl();
    } catch (_) {
      return;
    }
    if (proxyBase.isEmpty) return;

    Future<void> safeRemove(String layerId, String sourceId) async {
      try {
        await targetStyle.removeLayer(layerId);
      } catch (_) {}
      try {
        await targetStyle.removeSource(sourceId);
      } catch (_) {}
    }

    await safeRemove('avalanche-slope-layer', 'avalanche-slope');
    if (showAvalancheSlope) {
      await targetStyle.addSource(
        ml.RasterSource(
          id: 'avalanche-slope',
          tiles: ['$proxyBase/slope/{z}/{x}/{y}.png'],
          tileSize: 256,
          minZoom: 12,
          maxZoom: 13,
        ),
      );
      await targetStyle.addLayer(
        const ml.RasterStyleLayer(
          id: 'avalanche-slope-layer',
          sourceId: 'avalanche-slope',
          paint: {'raster-opacity': 0.62},
        ),
      );
    }

    await safeRemove('solar-shadows-layer', 'solar-shadows');
    if (showSolarShadows) {
      final sun = getSunPosition(solarTime, center.lat, center.lon);
      await targetStyle.addSource(
        ml.RasterSource(
          id: 'solar-shadows',
          tiles: [
            '$proxyBase/shade/{z}/{x}/{y}.png?az=${sun.azimuthDeg.round()}&alt=${sun.altitudeDeg.round()}',
          ],
          tileSize: 256,
          minZoom: 12,
          maxZoom: 13,
        ),
      );
      await targetStyle.addLayer(
        const ml.RasterStyleLayer(
          id: 'solar-shadows-layer',
          sourceId: 'solar-shadows',
          paint: {'raster-opacity': 0.78},
        ),
      );
    }
  }

  static const List<String> pathLayerIds = <String>[
    'roads_other',
    'roads_tunnels_other',
    'roads_bridges_other',
    'roads_minor',
  ];
  static const double pathCacheRadiusM = 3000.0;
  static const int maxPathVertices = 6000;

  final Map<String, List<ml.Geographic>> _pathCache =
      <String, List<ml.Geographic>>{};

  /// Mapped footpaths/tracks around [around] for the offline A* (C5): the
  /// rendered features on screen now, merged into a rolling cache so lines
  /// seen earlier (up to 3 km away) still count.
  List<List<ml.Geographic>> collectPathsAround(ml.Geographic around) {
    final controller = _mapController();
    if (controller != null && _isUiVisible()) {
      try {
        final view = WidgetsBinding.instance.platformDispatcher.views.first;
        final size = view.physicalSize / view.devicePixelRatio;
        final features = controller.featuresInRect(
          Offset.zero & size,
          layerIds: pathLayerIds,
        );
        for (final line in pathsFromRenderedFeatures(
          features,
          around,
          maxVertices: maxPathVertices * 2,
        )) {
          _pathCache[_lineKey(line)] = line;
        }
      } catch (e) {
        debugPrint('NavigationScreen: path query failed — $e');
      }
    }
    final kept = pathsFromRenderedFeatures(
      const <ml.RenderedFeature>[],
      around,
      extraLines: _pathCache.values,
    );
    _pathCache
      ..clear()
      ..addEntries(kept.map((l) => MapEntry(_lineKey(l), l)));
    return kept;
  }

  static String _lineKey(List<ml.Geographic> l) {
    String k(ml.Geographic g) =>
        '${g.lat.toStringAsFixed(6)},${g.lon.toStringAsFixed(6)}';
    final a = k(l.first);
    final b = k(l.last);
    return a.compareTo(b) <= 0 ? '$a|$b|${l.length}' : '$b|$a|${l.length}';
  }

  static bool _keepPathFeature(Map<String, Object?> p) {
    final kind = p['kind'];
    final detail = p['kind_detail'];
    if (kind == 'path') return true;
    if (kind == 'other') return detail != 'pier';
    if (kind == 'minor_road') return detail == 'track';
    return false;
  }

  /// Pure parser (tested): LineString / MultiLineString in lon/lat, kept
  /// kinds only, valid vertices only, lines with a vertex within [radiusM],
  /// deduplicated (tiles split lines), nearest lines first up to
  /// [maxVertices] vertices in total.
  static List<List<ml.Geographic>> pathsFromRenderedFeatures(
    List<ml.RenderedFeature> features,
    ml.Geographic around, {
    double radiusM = pathCacheRadiusM,
    int maxVertices = maxPathVertices,
    Iterable<List<ml.Geographic>> extraLines = const <List<ml.Geographic>>[],
  }) {
    final candidates = <String, (double, List<ml.Geographic>)>{};
    void consider(List<ml.Geographic> line) {
      if (line.length < 2) return;
      var best = double.infinity;
      for (final g in line) {
        final d = ml.SphericalGreatCircle(around).distanceTo(g);
        if (d < best) best = d;
      }
      if (best > radiusM) return;
      candidates[_lineKey(line)] = (best, line);
    }

    List<ml.Geographic>? parseLine(Object? coords) {
      if (coords is! List) return null;
      final out = <ml.Geographic>[];
      for (final c in coords) {
        if (c is! List || c.length < 2 || c[0] is! num || c[1] is! num) {
          continue;
        }
        final lon = (c[0] as num).toDouble();
        final lat = (c[1] as num).toDouble();
        if (!lat.isFinite ||
            !lon.isFinite ||
            lat.abs() > 85.05 ||
            lon.abs() > 180.0) {
          continue;
        }
        out.add(ml.Geographic(lat: lat, lon: lon));
      }
      return out.length >= 2 ? out : null;
    }

    for (final f in features) {
      if (!_keepPathFeature(f.properties)) continue;
      final geom = f.geometry;
      if (geom == null) continue;
      final type = geom['type'];
      final coords = geom['coordinates'];
      if (type == 'LineString') {
        final l = parseLine(coords);
        if (l != null) consider(l);
      } else if (type == 'MultiLineString' && coords is List) {
        for (final part in coords) {
          final l = parseLine(part);
          if (l != null) consider(l);
        }
      }
    }
    extraLines.forEach(consider);

    final sorted = candidates.values.toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    final out = <List<ml.Geographic>>[];
    var vertices = 0;
    for (final (_, line) in sorted) {
      if (vertices + line.length > maxVertices) break;
      out.add(line);
      vertices += line.length;
    }
    return out;
  }
}
