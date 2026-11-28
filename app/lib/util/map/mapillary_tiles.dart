/// Compile-time Mapillary API token passed via `--dart-define=MAPILLARY_TOKEN=...`.
///
/// Never printed, logged, or hardcoded in the repository.
const String kMapillaryToken = String.fromEnvironment('MAPILLARY_TOKEN');

/// MapLibre vector source ID for Mapillary street-level coverage (`MPL-4`).
const String kMapillarySourceId = 'mapillaryCoverage';

/// MapLibre line layer ID for Mapillary capture sequences.
const String kMapillarySequenceLayerId = 'mapillary-sequence';

/// MapLibre circle layer ID for individual Mapillary image points.
const String kMapillaryImageLayerId = 'mapillary-image';

/// Hiiko cabinet teal accent used for Mapillary coverage lines and points.
const String kMapillaryLineColorHex = '#4A9183';

/// Minimum zoom level at which Mapillary `mly1_public` vector tiles load.
const int kMapillaryMinZoom = 14;

/// Native tile zoom level for Mapillary `mly1_public` vector tiles.
const int kMapillaryMaxZoom = 14;

/// Adds the Mapillary coverage vector source (`mly1_public/2/{z}/{x}/{y}`) and
/// its `sequence` (line) and `image` (circle) layers to [sources] and
/// [overlayLayers] ONLY when [token] is non-empty after trimming.
///
/// Returns `true` when the overlay was added, `false` when skipped as a no-op.
bool applyMapillaryCoverageOverlay(
  Map<String, dynamic> sources,
  List<Map<String, dynamic>> overlayLayers, {
  required String token,
}) {
  final trimmed = token.trim();
  if (trimmed.isEmpty) {
    return false;
  }

  sources[kMapillarySourceId] = <String, dynamic>{
    'type': 'vector',
    'tiles': <String>[
      'https://tiles.mapillary.com/maps/vtp/mly1_public/2/{z}/{x}/{y}?access_token=${Uri.encodeQueryComponent(trimmed)}',
    ],
    'minzoom': kMapillaryMinZoom,
    'maxzoom': kMapillaryMaxZoom,
    'attribution': '© Mapillary (CC BY-SA 4.0)',
  };

  overlayLayers.addAll(<Map<String, dynamic>>[
    <String, dynamic>{
      'id': kMapillarySequenceLayerId,
      'type': 'line',
      'source': kMapillarySourceId,
      'source-layer': 'sequence',
      'minzoom': kMapillaryMinZoom,
      'layout': <String, dynamic>{
        'line-cap': 'round',
        'line-join': 'round',
      },
      'paint': <String, dynamic>{
        'line-color': kMapillaryLineColorHex,
        'line-width': 2.0,
        'line-opacity': 0.72,
      },
    },
    <String, dynamic>{
      'id': kMapillaryImageLayerId,
      'type': 'circle',
      'source': kMapillarySourceId,
      'source-layer': 'image',
      'minzoom': kMapillaryMinZoom,
      'paint': <String, dynamic>{
        'circle-color': kMapillaryLineColorHex,
        'circle-radius': 4.0,
        'circle-stroke-color': '#FFFFFF',
        'circle-stroke-width': 1.25,
        'circle-opacity': 0.9,
      },
    },
  ]);

  return true;
}
