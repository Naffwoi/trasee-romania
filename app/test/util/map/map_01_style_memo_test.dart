import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/overlay_style_diff.dart';
import 'package:hiiko/util/region/proxy_style_rewriter.dart';

void main() {
  group('MAP-01 proxy_style_rewriter & overlay_style_diff', () {
    Map<String, dynamic> sampleStyle() => <String, dynamic>{
      'version': 8,
      'glyphs': 'https://tiles.example/glyphs/{fontstack}/{range}.pbf',
      'sprite': 'https://tiles.example/sprite',
      'sources': <String, dynamic>{
        'openmaptiles': <String, dynamic>{
          'type': 'vector',
          'url': 'https://tiles.example/v3.json',
        },
        'terrain': <String, dynamic>{
          'type': 'raster-dem',
          'url': 'https://tiles.example/dem.json',
        },
        'gibsTrueColor': <String, dynamic>{
          'type': 'raster',
          'tiles': <String>['https://gibs.example/{z}/{y}/{x}.jpg'],
          'attribution': 'NASA GIBS',
        },
      },
      'layers': <dynamic>[
        <String, dynamic>{
          'id': 'gibs-layer',
          'type': 'raster',
          'source': 'gibsTrueColor',
        },
      ],
    };

    test('rewriteStyleForProxy(mutateInPlace: true) mutates decoded map without cloning', () {
      final decoded = sampleStyle();
      final rewritten = rewriteStyleForProxy(
        decoded,
        proxyBaseUrl: 'http://127.0.0.1:4242',
        dark: true,
        mutateInPlace: true,
      );

      expect(identical(rewritten, decoded), isTrue);
      expect(rewritten['sprite'], 'http://127.0.0.1:4242/sprite/dark');
      final sources = rewritten['sources'] as Map<String, dynamic>;
      expect(
        (sources['openmaptiles'] as Map<String, dynamic>)['tiles'],
        ['http://127.0.0.1:4242/vector/{z}/{x}/{y}.pbf'],
      );
      expect(
        (sources['terrain'] as Map<String, dynamic>)['tiles'],
        ['http://127.0.0.1:4242/dem/{z}/{x}/{y}.png'],
      );
    });

    test('rewriteStyleForProxy default (mutateInPlace: false) deep-copies input', () {
      final original = sampleStyle();
      final rewritten = rewriteStyleForProxy(
        original,
        proxyBaseUrl: 'http://127.0.0.1:4242',
      );
      expect(identical(rewritten, original), isFalse);
      expect(original['sprite'], 'https://tiles.example/sprite');
    });

    test('overlayAttributionsFromStyleMap matches overlayAttributionsFromStyleJson', () {
      final decoded = sampleStyle();
      final fromMap = overlayAttributionsFromStyleMap(decoded);
      final fromJson = overlayAttributionsFromStyleJson(jsonEncode(decoded));
      expect(fromMap, ['NASA GIBS']);
      expect(fromMap, fromJson);
    });
  });
}
