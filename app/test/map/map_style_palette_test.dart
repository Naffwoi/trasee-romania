import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/raster_layer_composer.dart';

const List<(String, String)> _baselineLayerSchema = <(String, String)>[
  ('background', 'background'),
  ('earth', 'fill'),
  ('landcover', 'fill'),
  ('landuse_park', 'fill'),
  ('landuse_urban_green', 'fill'),
  ('landuse_hospital', 'fill'),
  ('landuse_industrial', 'fill'),
  ('landuse_school', 'fill'),
  ('landuse_beach', 'fill'),
  ('landuse_zoo', 'fill'),
  ('landuse_aerodrome', 'fill'),
  ('roads_runway', 'line'),
  ('roads_taxiway', 'line'),
  ('landuse_runway', 'fill'),
  ('water', 'fill'),
  ('water_stream', 'line'),
  ('water_river', 'line'),
  ('landuse_pedestrian', 'fill'),
  ('landuse_pier', 'fill'),
  ('hillshade', 'hillshade'),
  ('roads_tunnels_other_casing', 'line'),
  ('roads_tunnels_minor_casing', 'line'),
  ('roads_tunnels_link_casing', 'line'),
  ('roads_tunnels_major_casing', 'line'),
  ('roads_tunnels_highway_casing', 'line'),
  ('roads_tunnels_other', 'line'),
  ('roads_tunnels_minor', 'line'),
  ('roads_tunnels_link', 'line'),
  ('roads_tunnels_major', 'line'),
  ('roads_tunnels_highway', 'line'),
  ('buildings', 'fill'),
  ('roads_pier', 'line'),
  ('roads_minor_service_casing', 'line'),
  ('roads_minor_casing', 'line'),
  ('roads_link_casing', 'line'),
  ('roads_major_casing_late', 'line'),
  ('roads_highway_casing_late', 'line'),
  ('roads_other', 'line'),
  ('roads_link', 'line'),
  ('roads_minor_service', 'line'),
  ('roads_minor', 'line'),
  ('roads_major_casing_early', 'line'),
  ('roads_major', 'line'),
  ('roads_highway_casing_early', 'line'),
  ('roads_highway', 'line'),
  ('roads_rail', 'line'),
  ('boundaries_country', 'line'),
  ('boundaries', 'line'),
  ('roads_bridges_other_casing', 'line'),
  ('roads_bridges_link_casing', 'line'),
  ('roads_bridges_minor_casing', 'line'),
  ('roads_bridges_major_casing', 'line'),
  ('roads_bridges_other', 'line'),
  ('roads_bridges_minor', 'line'),
  ('roads_bridges_link', 'line'),
  ('roads_bridges_major', 'line'),
  ('roads_bridges_highway_casing', 'line'),
  ('roads_bridges_highway', 'line'),
  ('address_label', 'symbol'),
  ('water_waterway_label', 'symbol'),
  ('roads_oneway', 'symbol'),
  ('roads_labels_minor', 'symbol'),
  ('water_label_ocean', 'symbol'),
  ('earth_label_islands', 'symbol'),
  ('water_label_lakes', 'symbol'),
  ('roads_shields', 'symbol'),
  ('roads_labels_major', 'symbol'),
  ('pois', 'symbol'),
  ('places_subplace', 'symbol'),
  ('places_region', 'symbol'),
  ('places_locality', 'symbol'),
  ('places_country', 'symbol'),
];

const Set<String> _requiredProtomapsLandcoverKinds = <String>{
  'grassland',
  'barren',
  'scrub',
  'farmland',
  'glacier',
  'urban_area',
  'forest',
  'wood',
};

const Set<String> _lightLandcoverGreens = <String>{
  '#DDE9DF',
  '#D7E6DA',
  '#CFE0D2',
};

const Set<String> _greenLandcoverKinds = <String>{
  'grassland',
  'farmland',
  'scrub',
  'forest',
  'wood',
};

typedef _Rgb = ({double r, double g, double b});

final RegExp _hexPattern = RegExp(r'^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');
final RegExp _rgbaPattern = RegExp(
  r'^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)(?:\s*,\s*([\d.]+))?\s*\)$',
);
final RegExp _hslaPattern = RegExp(
  r'^hsla?\(\s*([\d.]+)\s*,\s*([\d.]+)%\s*,\s*([\d.]+)%(?:\s*,\s*([\d.]+))?\s*\)$',
);

_Rgb? _parseColor(String raw) {
  final s = raw.trim();
  final hex = _hexPattern.firstMatch(s);
  if (hex != null) {
    final digits = hex.group(1)!;
    if (digits.length == 3) {
      final r = int.parse('${digits[0]}${digits[0]}', radix: 16).toDouble();
      final g = int.parse('${digits[1]}${digits[1]}', radix: 16).toDouble();
      final b = int.parse('${digits[2]}${digits[2]}', radix: 16).toDouble();
      return (r: r, g: g, b: b);
    }
    final r = int.parse(digits.substring(0, 2), radix: 16).toDouble();
    final g = int.parse(digits.substring(2, 4), radix: 16).toDouble();
    final b = int.parse(digits.substring(4, 6), radix: 16).toDouble();
    return (r: r, g: g, b: b);
  }
  final rgba = _rgbaPattern.firstMatch(s);
  if (rgba != null) {
    return (
      r: double.parse(rgba.group(1)!),
      g: double.parse(rgba.group(2)!),
      b: double.parse(rgba.group(3)!),
    );
  }
  final hsla = _hslaPattern.firstMatch(s);
  if (hsla != null) {
    final h = (double.parse(hsla.group(1)!) % 360) / 360.0;
    final sat = double.parse(hsla.group(2)!) / 100.0;
    final l = double.parse(hsla.group(3)!) / 100.0;
    return _hslToRgb(h, sat, l);
  }
  return null;
}

_Rgb _hslToRgb(double h, double s, double l) {
  if (s == 0) {
    final v = l * 255.0;
    return (r: v, g: v, b: v);
  }
  double hue2rgb(double p, double q, double t) {
    var nt = t;
    if (nt < 0) nt += 1;
    if (nt > 1) nt -= 1;
    if (nt < 1 / 6) return p + (q - p) * 6 * nt;
    if (nt < 1 / 2) return q;
    if (nt < 2 / 3) return p + (q - p) * (2 / 3 - nt) * 6;
    return p;
  }

  final q = l < 0.5 ? l * (1 + s) : l + s - l * s;
  final p = 2 * l - q;
  return (
    r: hue2rgb(p, q, h + 1 / 3) * 255.0,
    g: hue2rgb(p, q, h) * 255.0,
    b: hue2rgb(p, q, h - 1 / 3) * 255.0,
  );
}

String _toHex(_Rgb rgb) {
  String ch(double v) =>
      v.round().clamp(0, 255).toRadixString(16).padLeft(2, '0').toUpperCase();
  return '#${ch(rgb.r)}${ch(rgb.g)}${ch(rgb.b)}';
}

({double hue, double hsvSat, double hslSat, double lightness}) _analyzeHueSat(
  _Rgb rgb,
) {
  final rn = rgb.r / 255.0;
  final gn = rgb.g / 255.0;
  final bn = rgb.b / 255.0;
  final cMax = math.max(rn, math.max(gn, bn));
  final cMin = math.min(rn, math.min(gn, bn));
  final delta = cMax - cMin;

  var hue = 0.0;
  if (delta > 0) {
    if (cMax == rn) {
      hue = 60.0 * (((gn - bn) / delta) % 6.0);
    } else if (cMax == gn) {
      hue = 60.0 * (((bn - rn) / delta) + 2.0);
    } else {
      hue = 60.0 * (((rn - gn) / delta) + 4.0);
    }
    if (hue < 0) hue += 360.0;
  }

  final hsvSat = cMax == 0 ? 0.0 : delta / cMax;
  final lightness = (cMax + cMin) / 2.0;
  final hslSat = delta == 0
      ? 0.0
      : delta / (1.0 - (2.0 * lightness - 1.0).abs());
  return (hue: hue, hsvSat: hsvSat, hslSat: hslSat, lightness: lightness);
}

bool _isInGoldYellowBand(_Rgb rgb) {
  final stats = _analyzeHueSat(rgb);
  if (stats.hue < 35.0 || stats.hue > 60.0) return false;
  return stats.hsvSat > 0.3 || stats.hslSat > 0.3;
}

void _collectPaintColors(
  Object? node,
  String path,
  List<(String path, String raw, _Rgb rgb)> out,
) {
  if (node is String) {
    final parsed = _parseColor(node);
    if (parsed != null) {
      out.add((path, node, parsed));
    }
  } else if (node is List) {
    for (var i = 0; i < node.length; i++) {
      _collectPaintColors(node[i], '$path[$i]', out);
    }
  } else if (node is Map) {
    for (final entry in node.entries) {
      _collectPaintColors(entry.value, '$path.${entry.key}', out);
    }
  }
}

Map<String, dynamic> _layerById(Map<String, dynamic> style, String id) {
  final layers = style['layers'] as List<dynamic>;
  return layers
      .cast<Map<String, dynamic>>()
      .firstWhere((l) => l['id'] == id);
}

Map<String, String> _parseLandcoverMatch(Map<String, dynamic> style) {
  final landcover = _layerById(style, 'landcover');
  final paint = landcover['paint'] as Map<String, dynamic>;
  final expr = paint['fill-color'] as List<dynamic>;
  expect(expr[0], 'match');
  expect(expr[1], <dynamic>['get', 'kind']);
  // MapLibre `match` expression: ['match', input, k1, v1, ..., kn, vn, fallback]
  expect(expr.length.isOdd, isTrue, reason: 'match expression needs fallback');

  final mapping = <String, String>{};
  for (var i = 2; i < expr.length - 1; i += 2) {
    final label = expr[i];
    final colorRaw = expr[i + 1] as String;
    final parsed = _parseColor(colorRaw);
    expect(parsed, isNotNull, reason: 'valid color for landcover $label');
    final hex = _toHex(parsed!);
    if (label is String) {
      mapping[label] = hex;
    } else if (label is List) {
      for (final item in label) {
        mapping[item as String] = hex;
      }
    }
  }
  return mapping;
}

Future<Map<String, dynamic>> _loadStyle(String assetPath) async {
  final raw = await rootBundle.loadString(assetPath);
  return jsonDecode(raw) as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const lightAsset = 'assets/map/hiiko_light.json';
  const darkAsset = 'assets/map/hiiko_dark.json';

  group('RD1-4 hiiko map style palette', () {
    test('light and dark styles preserve baseline sources and layer schema', () async {
      for (final asset in const <String>[lightAsset, darkAsset]) {
        final style = await _loadStyle(asset);
        final sources = style['sources'] as Map<String, dynamic>;
        expect(
          sources.keys.toList(),
          equals(const <String>['protomaps', 'hillshadeSource']),
          reason: '$asset sources must not change',
        );

        final layers = (style['layers'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(
          layers.length,
          _baselineLayerSchema.length,
          reason: '$asset layer count must match baseline',
        );
        final actualSchema = <(String, String)>[
          for (final l in layers) (l['id'] as String, l['type'] as String),
        ];
        expect(
          actualSchema,
          equals(_baselineLayerSchema),
          reason: '$asset layer IDs and types must match baseline',
        );
      }
    });

    test('background and earth colours match hiiko light and dark tokens', () async {
      final light = await _loadStyle(lightAsset);
      final dark = await _loadStyle(darkAsset);

      final lightBg =
          (_layerById(light, 'background')['paint'] as Map)['background-color']
              as String;
      final lightEarth =
          (_layerById(light, 'earth')['paint'] as Map)['fill-color'] as String;
      expect(_toHex(_parseColor(lightBg)!), '#EEF2EC');
      expect(_toHex(_parseColor(lightEarth)!), '#EEF2EC');

      final darkBg =
          (_layerById(dark, 'background')['paint'] as Map)['background-color']
              as String;
      final darkEarth =
          (_layerById(dark, 'earth')['paint'] as Map)['fill-color'] as String;
      expect(_toHex(_parseColor(darkBg)!), '#0F1A17');
      expect(_toHex(_parseColor(darkEarth)!), '#142620');
    });

    test('landcover match covers all 8 Protomaps kinds with hiiko greens', () async {
      final light = await _loadStyle(lightAsset);
      final dark = await _loadStyle(darkAsset);

      final lightKinds = _parseLandcoverMatch(light);
      final darkKinds = _parseLandcoverMatch(dark);

      expect(
        lightKinds.keys.toSet(),
        equals(_requiredProtomapsLandcoverKinds),
        reason: 'light landcover must cover all 8 Protomaps kinds',
      );
      expect(
        darkKinds.keys.toSet(),
        equals(_requiredProtomapsLandcoverKinds),
        reason: 'dark landcover must cover all 8 Protomaps kinds',
      );

      final usedLightGreens = <String>{};
      for (final kind in _greenLandcoverKinds) {
        final hex = lightKinds[kind]!;
        expect(
          _lightLandcoverGreens,
          contains(hex),
          reason: 'light landcover $kind ($hex) must use hiiko landcover greens',
        );
        usedLightGreens.add(hex);
      }
      expect(
        usedLightGreens,
        equals(_lightLandcoverGreens),
        reason: 'all three hiiko light greens should be used in landcover',
      );

      for (final kind in _greenLandcoverKinds) {
        final rgb = _parseColor(darkKinds[kind]!)!;
        final stats = _analyzeHueSat(rgb);
        expect(
          rgb.g > rgb.r && rgb.g >= rgb.b,
          isTrue,
          reason: 'dark landcover $kind (${darkKinds[kind]}) must be green-tinted',
        );
        expect(
          stats.lightness,
          lessThan(0.22),
          reason: 'dark landcover $kind (${darkKinds[kind]}) must be dark',
        );
      }
    });

    test('trail and path layers use hiiko forest (light) and dark primary (dark)', () async {
      final light = await _loadStyle(lightAsset);
      final dark = await _loadStyle(darkAsset);

      final lightPath =
          (_layerById(light, 'roads_other')['paint'] as Map)['line-color']
              as String;
      final lightBridgePath =
          (_layerById(light, 'roads_bridges_other')['paint'] as Map)['line-color']
              as String;
      final lightBridgeCasing =
          (_layerById(light, 'roads_bridges_other_casing')['paint']
                  as Map)['line-color']
              as String;
      final lightTunnelCasing =
          (_layerById(light, 'roads_tunnels_other_casing')['paint']
                  as Map)['line-color']
              as String;

      expect(_toHex(_parseColor(lightPath)!), '#1F5A4E');
      expect(_toHex(_parseColor(lightBridgePath)!), '#1F5A4E');
      expect(_toHex(_parseColor(lightBridgeCasing)!), '#FFFFFF');
      expect(_toHex(_parseColor(lightTunnelCasing)!), '#FFFFFF');

      final darkPath =
          (_layerById(dark, 'roads_other')['paint'] as Map)['line-color']
              as String;
      final darkBridgePath =
          (_layerById(dark, 'roads_bridges_other')['paint'] as Map)['line-color']
              as String;
      expect(_toHex(_parseColor(darkPath)!), '#6FB3A4');
      expect(_toHex(_parseColor(darkBridgePath)!), '#6FB3A4');
    });

    test('no paint colour in either style falls in gold/yellow hue band (35-60 deg, sat > 0.3)', () async {
      for (final asset in const <String>[lightAsset, darkAsset]) {
        final style = await _loadStyle(asset);
        final layers = (style['layers'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        final violations = <String>[];

        for (final layer in layers) {
          final id = layer['id'] as String;
          final colors = <(String, String, _Rgb)>[];
          _collectPaintColors(layer['paint'], 'paint', colors);
          for (final (path, raw, rgb) in colors) {
            if (_isInGoldYellowBand(rgb)) {
              final stats = _analyzeHueSat(rgb);
              violations.add(
                '$id.$path = $raw (hue=${stats.hue.toStringAsFixed(1)}, '
                'hsvS=${stats.hsvSat.toStringAsFixed(2)}, '
                'hslS=${stats.hslSat.toStringAsFixed(2)})',
              );
            }
          }
        }

        expect(
          violations,
          isEmpty,
          reason: '$asset has gold/yellow paint colours:\n${violations.join('\n')}',
        );
      }
    });

    test('composeSatelliteAndRasterOverlays removes all fill layers for satellite baseMode', () async {
      for (final asset in const <String>[lightAsset, darkAsset]) {
        final style = await _loadStyle(asset);
        for (final baseMode in const <String>[
          'esri_satellite',
          'sentinel2_cloudless',
        ]) {
          final composed = composeSatelliteAndRasterOverlays(
            style,
            baseMode: baseMode,
            activeOverlays: const <String>{},
          );
          final layers = (composed['layers'] as List<dynamic>)
              .cast<Map<String, dynamic>>();

          expect(
            layers.any((l) => l['type'] == 'fill'),
            isFalse,
            reason: '$asset + $baseMode must strip all fill layers (incl. landcover)',
          );
          expect(
            layers.any((l) => l['id'] == 'landcover'),
            isFalse,
            reason: '$asset + $baseMode must hide landcover',
          );
          expect(layers.first['id'], 'background');
          expect(layers[1]['type'], 'raster');
          expect(
            layers.any((l) => l['type'] == 'symbol'),
            isTrue,
            reason: '$asset + $baseMode must keep symbol labels over satellite',
          );
          expect(
            layers.any((l) => l['id'] == 'roads_other'),
            isTrue,
            reason: '$asset + $baseMode must keep path/trail lines over satellite',
          );
        }
      }
    });
  });
}
