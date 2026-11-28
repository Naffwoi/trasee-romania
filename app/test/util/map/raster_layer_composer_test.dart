import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/raster_layer_composer.dart';

Map<String, dynamic> _minimalBaseStyle() => <String, dynamic>{
  'version': 8,
  'sources': <String, dynamic>{},
  'layers': <Map<String, dynamic>>[
    {'id': 'bg', 'type': 'background'},
    {'id': 'labels', 'type': 'symbol', 'source': 'x'},
  ],
};

void main() {
  group('composeSatelliteAndRasterOverlays', () {
    test('uses explicit satelliteDate in GIBS True Color URL', () {
      final style = composeSatelliteAndRasterOverlays(
        _minimalBaseStyle(),
        baseMode: 'default',
        activeOverlays: const {'dailySatellite'},
        satelliteDate: '2026-11-19',
      );
      final sources = style['sources'] as Map<String, dynamic>;
      final tiles = (sources['gibsTrueColor'] as Map)['tiles'] as List;
      final url = tiles.first as String;

      expect(url, contains('/default/2026-11-19/GoogleMapsCompatible_Level9/'));
      expect(url, isNot(contains('/default/default/')));
    });

    test('throws ArgumentError when satelliteDate is "default" and GIBS overlay is active', () {
      expect(
        () => composeSatelliteAndRasterOverlays(
          _minimalBaseStyle(),
          baseMode: 'default',
          activeOverlays: const {'dailySatellite'},
          satelliteDate: 'default',
        ),
        throwsArgumentError,
      );
      expect(
        () => composeSatelliteAndRasterOverlays(
          _minimalBaseStyle(),
          baseMode: 'default',
          activeOverlays: const {'snowCover'},
          satelliteDate: 'default',
        ),
        throwsArgumentError,
      );
    });

    test('does not throw for "default" satelliteDate when only non-GIBS overlays are active', () {
      final style = composeSatelliteAndRasterOverlays(
        _minimalBaseStyle(),
        baseMode: 'default',
        activeOverlays: const {'waymarkedHiking'},
        satelliteDate: 'default',
      );
      final sources = style['sources'] as Map<String, dynamic>;
      expect(sources.containsKey('waymarkedHiking'), isTrue);
    });

    test('attaches Romania raster bounds to all overlay sources and not base rasters', () {
      final style = composeSatelliteAndRasterOverlays(
        _minimalBaseStyle(),
        baseMode: 'esri_satellite',
        activeOverlays: const {
          'snowCover',
          'dailySatellite',
          'waymarkedHiking',
          'forestDisturbance',
          'weatherRadar',
        },
        rainViewerTileTemplate:
            'https://tilecache.rainviewer.com/v2/radar/abc/256/{z}/{x}/{y}/2/1_1.png',
        satelliteDate: '2026-11-19',
      );
      final sources = style['sources'] as Map<String, dynamic>;

      const expectedBounds = [19.8, 43.3, 30.3, 48.6];
      for (final id in const [
        'gibsSnowCover',
        'gibsTrueColor',
        'waymarkedHiking',
        'gfwDisturbance',
        'rainViewerRadar',
      ]) {
        expect(
          (sources[id] as Map)['bounds'],
          expectedBounds,
          reason: 'source $id should have Romania bounds',
        );
      }

      expect(
        (sources['esriWorldImagery'] as Map).containsKey('bounds'),
        isFalse,
      );
    });

    test('omits rainViewerRadar source and layer when template is null', () {
      final style = composeSatelliteAndRasterOverlays(
        _minimalBaseStyle(),
        baseMode: 'default',
        activeOverlays: const {'weatherRadar'},
        rainViewerTileTemplate: null,
      );
      final sources = style['sources'] as Map<String, dynamic>;
      final layers = style['layers'] as List;

      expect(sources.containsKey('rainViewerRadar'), isFalse);
      expect(
        layers.any((l) => l is Map && l['id'] == 'rainViewerRadar'),
        isFalse,
      );
    });
  });
}
