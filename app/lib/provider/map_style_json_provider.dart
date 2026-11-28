import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/provider/map_style_sources_provider.dart';
import 'package:hiiko/util/map/mapillary_tiles.dart';
import 'package:hiiko/util/map/raster_layer_composer.dart';
import 'package:hiiko/util/map/satellite_date.dart';
import 'package:hiiko/util/map/terrain_3d.dart';

part 'map_style_json_provider.g.dart';

String? _cachedRainViewerTemplate;
DateTime? _cachedRainViewerAt;
DateTime? _rainViewerFailedAt;

@visibleForTesting
Future<Map<String, dynamic>?> Function()? debugRainViewerFetcher;

@visibleForTesting
DateTime Function()? debugRainViewerNow;

@visibleForTesting
String? debugMapillaryTokenOverride;

@visibleForTesting
void resetRainViewerStateForTest() {
  _cachedRainViewerTemplate = null;
  _cachedRainViewerAt = null;
  _rainViewerFailedAt = null;
  debugRainViewerFetcher = null;
  debugRainViewerNow = null;
  debugMapillaryTokenOverride = null;
}

Future<String?> _resolveRainViewerTemplate() async {
  final now = (debugRainViewerNow ?? DateTime.now)();
  if (_cachedRainViewerTemplate != null &&
      _cachedRainViewerAt != null &&
      now.difference(_cachedRainViewerAt!) < const Duration(minutes: 5)) {
    return _cachedRainViewerTemplate;
  }
  if (_rainViewerFailedAt != null &&
      now.difference(_rainViewerFailedAt!) < const Duration(seconds: 60)) {
    return _cachedRainViewerTemplate;
  }
  try {
    final Map<String, dynamic>? data;
    if (debugRainViewerFetcher != null) {
      data = await debugRainViewerFetcher!();
    } else {
      final res = await Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 5),
        ),
      ).get<Map<String, dynamic>>(
        'https://api.rainviewer.com/public/weather-maps.json',
      );
      data = res.data;
    }
    final host = data?['host'] as String?;
    final past = (data?['radar'] as Map?)?['past'] as List?;
    if (host != null && past != null && past.isNotEmpty) {
      final latest = past.last;
      final latestPath = latest is Map ? latest['path'] as String? : null;
      if (latestPath != null && latestPath.isNotEmpty) {
        _cachedRainViewerTemplate = '$host$latestPath/256/{z}/{x}/{y}/2/1_1.png';
        _cachedRainViewerAt = now;
        _rainViewerFailedAt = null;
        return _cachedRainViewerTemplate;
      }
    }
    _rainViewerFailedAt = now;
  } catch (e) {
    debugPrint('RainViewer unavailable: $e');
    _rainViewerFailedAt = now;
    return _cachedRainViewerTemplate;
  }
  return _cachedRainViewerTemplate;
}

class PlatformBrightnessNotifier extends Notifier<Brightness> {
  @override
  Brightness build() =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness;

  void setBrightness(Brightness brightness) {
    if (state != brightness) state = brightness;
  }
}

final platformBrightnessProvider =
    NotifierProvider<PlatformBrightnessNotifier, Brightness>(
      PlatformBrightnessNotifier.new,
    );

/// The app's single style-JSON provider. Loads the theme-appropriate
/// MapLibre style asset and substitutes the operator's
/// tile, glyph, and sprite endpoints from [mapStyleSourcesProvider], which
/// resolves from the network when reachable and from its persisted copy when
/// not — so this provider never blocks on connectivity.
///
/// Watches [themeModeProvider], [platformBrightnessProvider], and
/// base/overlay settings so the provider re-runs on theme or layer changes.
@Riverpod(keepAlive: true)
Future<String> mapStyleJson(Ref ref) async {
  final mode = ref.watch(themeModeProvider);
  final platformBrightness = mode == ThemeMode.system
      ? ref.watch(platformBrightnessProvider)
      : null;
  final (baseMode, overlaysRaw) = ref.watch(
    localSettingsProvider.select((s) => (s.mapBaseStyle, s.mapOverlaysJson)),
  );
  final sources = await ref.watch(mapStyleSourcesProvider.future);
  final brightness = effectiveBrightness(mode, platformBrightness);
  final assetPath = brightness == Brightness.dark
      ? 'assets/map/hiiko_dark.json'
      : 'assets/map/hiiko_light.json';

  // spriteUrl is a theme-agnostic base (".../sprites/v4"); MapLibre resolves
  // "<sprite>@2x.png"/"<sprite>.json" etc. directly against it, so the
  // per-theme variant ("/light" or "/dark") must be appended here.
  final spriteVariant = brightness == Brightness.dark ? 'dark' : 'light';

  final raw = await rootBundle.loadString(assetPath);
  final substituted = raw
      .replaceAll('__TILE_URL__', sources.tileUrl)
      .replaceAll('__GLYPH_URL__', sources.glyphUrl)
      .replaceAll('__SPRITE_URL__', '${sources.spriteUrl}/$spriteVariant');

  final ovMap = decodeMapOverlaysJson(overlaysRaw);
  final activeOverlays = <String>{
    for (final key in const [
      'snowCover',
      'dailySatellite',
      'weatherRadar',
      'forestDisturbance',
      'waymarkedHiking',
      'fieldPhotos',
    ])
      if (ovMap[key] == true) key,
  };
  final satelliteDate = resolveSatelliteDate(
    (ovMap['satelliteDate'] as String?) ?? 'default',
    DateTime.now().toUtc(),
  );

  String styleJson;
  if (baseMode == 'default' && activeOverlays.isEmpty) {
    styleJson = substituted;
  } else {
    final rainViewerTpl = activeOverlays.contains('weatherRadar')
        ? await _resolveRainViewerTemplate()
        : null;

    final composed = composeSatelliteAndRasterOverlays(
      jsonDecode(substituted) as Map<String, dynamic>,
      baseMode: baseMode,
      activeOverlays: activeOverlays,
      rainViewerTileTemplate: rainViewerTpl,
      satelliteDate: satelliteDate,
      mapillaryToken: debugMapillaryTokenOverride ?? kMapillaryToken,
    );
    styleJson = jsonEncode(composed);
  }

  if (kTerrain3dSupported) {
    final is3d = ref.watch(map3dProvider);
    if (is3d) {
      styleJson = withTerrain(
        styleJson,
        on: true,
        terrainSupported: kTerrain3dSupported,
      );
    }
  }
  return styleJson;
}

/// Resolves the effective [Brightness] for a given [ThemeMode], falling back
/// to the platform's current brightness when the mode is [ThemeMode.system].
Brightness effectiveBrightness(
  ThemeMode mode, [
  Brightness? platformBrightness,
]) {
  if (mode == ThemeMode.dark) return Brightness.dark;
  if (mode == ThemeMode.light) return Brightness.light;
  return platformBrightness ??
      WidgetsBinding.instance.platformDispatcher.platformBrightness;
}
