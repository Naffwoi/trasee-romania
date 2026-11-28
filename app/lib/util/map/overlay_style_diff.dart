import 'dart:convert';

/// Feature flag for applying raster overlay changes incrementally via
/// [overlayStyleDiff] instead of reloading the entire MapLibre style.
const bool kOverlayDiffEnabled = true;

/// Source and layer IDs owned by raster overlays in `raster_layer_composer.dart`.
const Set<String> kOverlayIds = <String>{
  'gibsTrueColor',
  'gibsSnowCover',
  'gfwDisturbance',
  'rainViewerRadar',
  'waymarkedHiking',
};

/// One raster overlay layer to add, paired with the [belowLayerId] anchor that
/// keeps the composer's z-order intact.
class OverlayLayerAddition {
  const OverlayLayerAddition({
    required this.layer,
    this.belowLayerId,
  });

  final Map<String, dynamic> layer;
  final String? belowLayerId;

  String get id => layer['id'] as String;
}

/// An incremental overlay-only diff between two MapLibre style JSON strings.
class OverlayStyleDiff {
  const OverlayStyleDiff({
    required this.removeLayerIds,
    required this.removeSourceIds,
    required this.addSources,
    required this.addLayers,
  });

  final List<String> removeLayerIds;
  final List<String> removeSourceIds;
  final Map<String, Map<String, dynamic>> addSources;
  final List<OverlayLayerAddition> addLayers;

  bool get isEmpty =>
      removeLayerIds.isEmpty &&
      removeSourceIds.isEmpty &&
      addSources.isEmpty &&
      addLayers.isEmpty;
}

/// Extracts `attribution` strings for active raster overlays ([kOverlayIds])
/// directly from a composed MapLibre style JSON string, because sources added
/// at runtime lose their `attribution` field on Android.
List<String> overlayAttributionsFromStyleJson(String? styleJson) {
  if (styleJson == null || styleJson.isEmpty) return const <String>[];
  final Object? decoded;
  try {
    decoded = jsonDecode(styleJson);
  } catch (_) {
    return const <String>[];
  }
  if (decoded is! Map) return const <String>[];
  return overlayAttributionsFromStyleMap(decoded);
}

/// Extracts `attribution` strings for active raster overlays ([kOverlayIds])
/// from an already-decoded MapLibre style map without re-parsing JSON.
List<String> overlayAttributionsFromStyleMap(Map<dynamic, dynamic> decoded) {
  final sources = decoded['sources'];
  if (sources is! Map) return const <String>[];

  final orderedIds = <String>[];
  final layers = decoded['layers'];
  if (layers is List) {
    for (final raw in layers) {
      if (raw is Map) {
        final srcId = raw['source'];
        if (srcId is String &&
            kOverlayIds.contains(srcId) &&
            !orderedIds.contains(srcId)) {
          orderedIds.add(srcId);
        }
      }
    }
  }
  for (final key in sources.keys) {
    if (key is String &&
        kOverlayIds.contains(key) &&
        !orderedIds.contains(key)) {
      orderedIds.add(key);
    }
  }

  final seen = <String>{};
  final credits = <String>[];
  for (final id in orderedIds) {
    final src = sources[id];
    if (src is Map) {
      final attr = src['attribution'];
      if (attr is String && attr.trim().isNotEmpty && seen.add(attr)) {
        credits.add(attr);
      }
    }
  }
  return credits;
}

/// Computes an incremental overlay diff between [oldJson] and [newJson].
///
/// Returns `null` if anything outside [kOverlayIds] changed (e.g. base map,
/// theme/sprite, terrain, non-overlay sources or layers), signalling that a
/// full `setStyle` reload is required.
OverlayStyleDiff? overlayStyleDiff({
  required String oldJson,
  required String newJson,
}) {
  final Map<String, dynamic> oldStyle;
  final Map<String, dynamic> newStyle;
  try {
    final decodedOld = jsonDecode(oldJson);
    final decodedNew = jsonDecode(newJson);
    if (decodedOld is! Map<String, dynamic> ||
        decodedNew is! Map<String, dynamic>) {
      return null;
    }
    oldStyle = decodedOld;
    newStyle = decodedNew;
  } catch (_) {
    return null;
  }

  // Compare all top-level keys other than sources and layers.
  final topKeys = <String>{...oldStyle.keys, ...newStyle.keys}
    ..remove('sources')
    ..remove('layers');
  for (final key in topKeys) {
    if (!oldStyle.containsKey(key) ||
        !newStyle.containsKey(key) ||
        !_deepEquals(oldStyle[key], newStyle[key])) {
      return null;
    }
  }

  final oldSourcesRaw = oldStyle['sources'];
  final newSourcesRaw = newStyle['sources'];
  if (oldSourcesRaw is! Map || newSourcesRaw is! Map) return null;
  final oldSources = Map<String, dynamic>.from(oldSourcesRaw);
  final newSources = Map<String, dynamic>.from(newSourcesRaw);

  // Compare non-overlay sources.
  final oldNonOverlaySourceKeys = oldSources.keys
      .where((k) => !kOverlayIds.contains(k))
      .toSet();
  final newNonOverlaySourceKeys = newSources.keys
      .where((k) => !kOverlayIds.contains(k))
      .toSet();
  if (oldNonOverlaySourceKeys.length != newNonOverlaySourceKeys.length ||
      !oldNonOverlaySourceKeys.containsAll(newNonOverlaySourceKeys)) {
    return null;
  }
  for (final key in oldNonOverlaySourceKeys) {
    if (!_deepEquals(oldSources[key], newSources[key])) {
      return null;
    }
  }

  final oldLayersRaw = oldStyle['layers'];
  final newLayersRaw = newStyle['layers'];
  if (oldLayersRaw is! List || newLayersRaw is! List) return null;

  final oldNonOverlayLayers = <Map<String, dynamic>>[];
  final oldOverlayLayers = <String, Map<String, dynamic>>{};
  final oldOverlayOrder = <String>[];
  for (final raw in oldLayersRaw) {
    if (raw is! Map) return null;
    final layer = Map<String, dynamic>.from(raw);
    final id = layer['id'];
    if (id is String && kOverlayIds.contains(id)) {
      oldOverlayLayers[id] = layer;
      oldOverlayOrder.add(id);
    } else {
      oldNonOverlayLayers.add(layer);
    }
  }

  final newNonOverlayLayers = <Map<String, dynamic>>[];
  final newOverlayLayers = <String, Map<String, dynamic>>{};
  final newOverlayOrder = <String>[];
  final newLayerIds = <String>[];
  for (final raw in newLayersRaw) {
    if (raw is! Map) return null;
    final layer = Map<String, dynamic>.from(raw);
    final id = layer['id'];
    if (id is String) {
      newLayerIds.add(id);
    }
    if (id is String && kOverlayIds.contains(id)) {
      newOverlayLayers[id] = layer;
      newOverlayOrder.add(id);
    } else {
      newNonOverlayLayers.add(layer);
    }
  }

  // Compare non-overlay layers in order.
  if (oldNonOverlayLayers.length != newNonOverlayLayers.length) {
    return null;
  }
  for (var i = 0; i < oldNonOverlayLayers.length; i++) {
    if (!_deepEquals(oldNonOverlayLayers[i], newNonOverlayLayers[i])) {
      return null;
    }
  }

  // Compute overlay removals and additions.
  final removeLayerIds = <String>[];
  final removeSourceIds = <String>[];
  final addSources = <String, Map<String, dynamic>>{};
  final addLayers = <OverlayLayerAddition>[];

  final removedOrChanged = <String>{};
  for (final id in oldOverlayOrder) {
    final inNew = newOverlayLayers.containsKey(id);
    final srcSame = _deepEquals(oldSources[id], newSources[id]);
    final layerSame =
        inNew && _deepEquals(oldOverlayLayers[id], newOverlayLayers[id]);
    if (!inNew || !srcSame || !layerSame) {
      removedOrChanged.add(id);
      removeLayerIds.add(id);
      if (oldSources.containsKey(id)) {
        removeSourceIds.add(id);
      }
    }
  }
  // Catch any orphaned overlay source without a matching layer in oldStyle.
  for (final id in oldSources.keys) {
    if (!kOverlayIds.contains(id) || removeSourceIds.contains(id)) continue;
    if (!newSources.containsKey(id) ||
        !_deepEquals(oldSources[id], newSources[id])) {
      removeSourceIds.add(id);
    }
  }

  String? firstSymbolId;
  for (final layer in newNonOverlayLayers) {
    if (layer['type'] == 'symbol') {
      firstSymbolId = layer['id'] as String?;
      break;
    }
  }

  // Overlays already on the map that remain untouched by this diff.
  final presentOverlays = <String>{
    for (final id in newOverlayOrder)
      if (oldOverlayLayers.containsKey(id) && !removedOrChanged.contains(id))
        id,
  };

  // Add layers from top of the stack down to bottom so that any overlay above
  // the current one (its `belowLayerId` anchor) already exists on the map.
  for (var i = newOverlayOrder.length - 1; i >= 0; i--) {
    final id = newOverlayOrder[i];
    final inOld = oldOverlayLayers.containsKey(id);
    if (!inOld || removedOrChanged.contains(id)) {
      final src = newSources[id];
      if (src is Map) {
        addSources[id] = Map<String, dynamic>.from(src);
      }

      String? anchorId;
      final posInNew = newLayerIds.indexOf(id);
      if (posInNew >= 0) {
        for (var k = posInNew + 1; k < newLayerIds.length; k++) {
          final candidate = newLayerIds[k];
          if (presentOverlays.contains(candidate)) {
            anchorId = candidate;
            break;
          }
        }
      }
      anchorId ??= firstSymbolId;

      addLayers.add(
        OverlayLayerAddition(
          layer: newOverlayLayers[id]!,
          belowLayerId: anchorId,
        ),
      );
      presentOverlays.add(id);
    }
  }

  return OverlayStyleDiff(
    removeLayerIds: removeLayerIds,
    removeSourceIds: removeSourceIds,
    addSources: addSources,
    addLayers: addLayers,
  );
}

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
