import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/overlay_style_diff.dart';
import 'package:hiiko/util/map/raster_layer_composer.dart';

Map<String, dynamic> _baseStyle() => <String, dynamic>{
  'version': 8,
  'sources': <String, dynamic>{
    'protomaps': <String, dynamic>{
      'type': 'vector',
      'tiles': ['https://example.com/vector/{z}/{x}/{y}.pbf'],
    },
  },
  'layers': <Map<String, dynamic>>[
    {'id': 'bg', 'type': 'background'},
    {'id': 'land', 'type': 'fill', 'source': 'protomaps'},
    {'id': 'labels', 'type': 'symbol', 'source': 'protomaps'},
  ],
};

String _composedJson({
  String baseMode = 'default',
  Set<String> activeOverlays = const {},
  String satelliteDate = '2026-11-19',
}) => jsonEncode(
  composeSatelliteAndRasterOverlays(
    _baseStyle(),
    baseMode: baseMode,
    activeOverlays: activeOverlays,
    satelliteDate: satelliteDate,
  ),
);

void main() {
  group('overlayStyleDiff', () {
    test('kOverlayDiffEnabled is true', () {
      expect(kOverlayDiffEnabled, isTrue);
    });

    test('same base with one overlay added returns additive diff below labels', () {
      final oldJson = _composedJson();
      final newJson = _composedJson(activeOverlays: const {'snowCover'});

      final diff = overlayStyleDiff(oldJson: oldJson, newJson: newJson);

      expect(diff, isNotNull);
      expect(diff!.removeLayerIds, isEmpty);
      expect(diff.removeSourceIds, isEmpty);
      expect(diff.addSources.keys, ['gibsSnowCover']);
      expect(diff.addLayers.single.id, 'gibsSnowCover');
      expect(diff.addLayers.single.belowLayerId, 'labels');
    });

    test('adding dailySatellite when snowCover is active places gibsTrueColor below gibsSnowCover', () {
      final withSnow = _composedJson(activeOverlays: const {'snowCover'});
      final withSnowAndTrueColor = _composedJson(
        activeOverlays: const {'snowCover', 'dailySatellite'},
      );

      final diff = overlayStyleDiff(
        oldJson: withSnow,
        newJson: withSnowAndTrueColor,
      );

      expect(diff, isNotNull);
      expect(diff!.removeLayerIds, isEmpty);
      expect(diff.addLayers.single.id, 'gibsTrueColor');
      expect(diff.addLayers.single.belowLayerId, 'gibsSnowCover');
    });

    test('adding waymarkedHiking when snowCover is active places it below first symbol layer', () {
      final withSnow = _composedJson(activeOverlays: const {'snowCover'});
      final withSnowAndHiking = _composedJson(
        activeOverlays: const {'snowCover', 'waymarkedHiking'},
      );

      final diff = overlayStyleDiff(
        oldJson: withSnow,
        newJson: withSnowAndHiking,
      );

      expect(diff, isNotNull);
      expect(diff!.removeLayerIds, isEmpty);
      expect(diff.addLayers.single.id, 'waymarkedHiking');
      expect(diff.addLayers.single.belowLayerId, 'labels');
    });

    test('adding two overlays together orders additions top-to-bottom so anchors exist', () {
      final oldJson = _composedJson();
      final newJson = _composedJson(
        activeOverlays: const {'dailySatellite', 'snowCover'},
      );

      final diff = overlayStyleDiff(oldJson: oldJson, newJson: newJson);

      expect(diff, isNotNull);
      expect(
        diff!.addLayers.map((a) => (id: a.id, belowLayerId: a.belowLayerId)).toList(),
        [
          (id: 'gibsSnowCover', belowLayerId: 'labels'),
          (id: 'gibsTrueColor', belowLayerId: 'gibsSnowCover'),
        ],
      );
    });

    test('overlay removed returns removal diff', () {
      final oldJson = _composedJson(activeOverlays: const {'snowCover'});
      final newJson = _composedJson();

      final diff = overlayStyleDiff(oldJson: oldJson, newJson: newJson);

      expect(diff, isNotNull);
      expect(diff!.removeLayerIds, ['gibsSnowCover']);
      expect(diff.removeSourceIds, ['gibsSnowCover']);
      expect(diff.addSources, isEmpty);
      expect(diff.addLayers, isEmpty);
    });

    test('same overlay with new satellite date removes then adds', () {
      final oldJson = _composedJson(
        activeOverlays: const {'snowCover'},
        satelliteDate: '2026-11-19',
      );
      final newJson = _composedJson(
        activeOverlays: const {'snowCover'},
        satelliteDate: '2026-11-18',
      );

      final diff = overlayStyleDiff(oldJson: oldJson, newJson: newJson);

      expect(diff, isNotNull);
      expect(diff!.removeLayerIds, ['gibsSnowCover']);
      expect(diff.removeSourceIds, ['gibsSnowCover']);
      expect(diff.addSources.keys, ['gibsSnowCover']);
      expect(
        (diff.addSources['gibsSnowCover']!['tiles'] as List).first,
        contains('2026-11-18'),
      );
      expect(diff.addLayers.single.id, 'gibsSnowCover');
      expect(diff.addLayers.single.belowLayerId, 'labels');
    });

    test('base-map change returns null', () {
      final oldJson = _composedJson(baseMode: 'default');
      final newJson = _composedJson(baseMode: 'esri_satellite');

      final diff = overlayStyleDiff(oldJson: oldJson, newJson: newJson);

      expect(diff, isNull);
    });
  });
}
