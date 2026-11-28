// ignore_for_file: depend_on_referenced_packages
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/trail_layer.dart';

class _AddedIcon {
  const _AddedIcon({
    required this.id,
    required this.iconData,
    required this.size,
    required this.color,
  });

  final String id;
  final IconData iconData;
  final int size;
  final Color color;
}

class _RecordingStyleController extends ml.StyleController {
  final sources = <ml.Source>[];
  final layers = <ml.StyleLayer>[];
  final icons = <_AddedIcon>[];
  final removedLayers = <String>[];
  final removedSources = <String>[];

  @override
  Future<void> addSource(ml.Source source) async {
    sources.add(source);
  }

  @override
  Future<void> addLayer(
    ml.StyleLayer layer, {
    String? belowLayerId,
    String? aboveLayerId,
    int? atIndex,
  }) async {
    layers.add(layer);
  }

  @override
  Future<void> addImageFromIconData({
    required String id,
    required IconData iconData,
    int size = 200,
    Color color = const Color(0xFF000000),
  }) async {
    icons.add(
      _AddedIcon(id: id, iconData: iconData, size: size, color: color),
    );
  }

  @override
  Future<void> removeLayer(String id) async {
    removedLayers.add(id);
  }

  @override
  Future<void> removeSource(String id) async {
    removedSources.add(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  const points = <ml.Geographic>[
    ml.Geographic(lat: 45.585, lon: 24.6407),
    ml.Geographic(lat: 45.6006, lon: 24.6521),
  ];

  test(
    'addPoints draws 7px casing, 4px route, and minZoom 10 white arrows',
    () async {
      final style = _RecordingStyleController();
      const trailLayer = TrailLayer();

      await trailLayer.addPoints(style, points);

      expect(kTrailCasingWidth, 7);
      expect(kTrailRouteWidth, 4);

      expect(style.sources, hasLength(1));
      expect(style.layers, hasLength(3));

      final casing = style.layers[0] as ml.LineStyleLayer;
      expect(casing.id, 'trail-casing');
      expect(casing.layout['line-join'], 'round');
      expect(casing.paint['line-color'], '#ffffff');
      expect(casing.paint['line-width'], kTrailCasingWidth);
      expect(casing.paint['line-opacity'], 0.9);

      final route = style.layers[1] as ml.LineStyleLayer;
      expect(route.id, 'trail-route');
      expect(route.layout['line-join'], 'round');
      expect(route.paint['line-width'], kTrailRouteWidth);

      expect(style.icons, hasLength(1));
      expect(style.icons.single.color, Colors.white);

      final arrows = style.layers[2] as ml.SymbolStyleLayer;
      expect(arrows.id, 'trail-arrows');
      expect(arrows.minZoom, 10);
      expect(arrows.layout['symbol-placement'], 'line');
      expect(arrows.layout['icon-rotation-alignment'], 'map');
      expect(arrows.layout['icon-allow-overlap'], isTrue);
      expect(arrows.layout['icon-size'], 0.6);
      expect(arrows.layout['symbol-spacing'], [
        'interpolate',
        ['linear'],
        ['zoom'],
        10,
        220,
        14,
        120,
        17,
        90,
      ]);
    },
  );

  test(
    'addArrows uses minZoom 10, icon-size 0.6, white icon, and denser spacing',
    () async {
      final style = _RecordingStyleController();
      const trailLayer = TrailLayer();

      await trailLayer.addArrows(style, [points]);

      expect(style.icons, hasLength(1));
      expect(style.icons.single.color, Colors.white);

      final arrows = style.layers.single as ml.SymbolStyleLayer;
      expect(arrows.minZoom, 10);
      expect(arrows.layout['symbol-placement'], 'line');
      expect(arrows.layout['icon-rotation-alignment'], 'map');
      expect(arrows.layout['icon-allow-overlap'], isTrue);
      expect(arrows.layout['icon-size'], 0.6);
    },
  );

  test('trailPolylineLayers uses kTrailCasingWidth and kTrailRouteWidth', () {
    final polylines = <ml.Feature<ml.LineString>>[
      ml.Feature(
        geometry: ml.LineString.from([
          const ml.Geographic(lat: 45.585, lon: 24.6407),
          const ml.Geographic(lat: 45.6006, lon: 24.6521),
        ]),
      ),
    ];

    final layers = trailPolylineLayers(polylines);
    expect(layers, hasLength(2));

    final casing = layers[0] as ml.PolylineLayer;
    final route = layers[1] as ml.PolylineLayer;
    expect(casing.width, kTrailCasingWidth);
    expect(route.width, kTrailRouteWidth);
  });
}
