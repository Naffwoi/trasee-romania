import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/models/map_style_sources.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/map_style_sources_provider.dart';

class _StubLocalSettings extends LocalSettingsNotifier {
  @override
  LocalSettingsEntity build() => LocalSettingsEntity(themeMode: 'system');
}

class _StubStyleSources extends MapStyleSourcesNotifier {
  @override
  Future<MapStyleSources> build() async => MapStyleSources.fromJson(const {
    'tileUrl': 'https://tiles.example/{z}/{x}/{y}.pbf',
    'glyphUrl': 'https://tiles.example/fonts/{fontstack}/{range}.pbf',
    'spriteUrl': 'https://tiles.example/sprites/v4',
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final entry in <String, ({String bg, String water})>{
    'assets/map/hiiko_light.json': (bg: '#EEF2EC', water: '#C8DCE3'),
    'assets/map/hiiko_dark.json': (bg: '#0F1A17', water: '#19323E'),
  }.entries) {
    test('${entry.key} uses hiiko terrain palette, low hillshade, and Romanian labels', () {
      final file = File(entry.key);
      expect(file.existsSync(), isTrue);
      final jsonMap = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final layers = (jsonMap['layers'] as List).cast<Map<String, dynamic>>();

      final background = layers.firstWhere((l) => l['id'] == 'background');
      expect((background['paint'] as Map)['background-color'], entry.value.bg);

      final water = layers.firstWhere((l) => l['id'] == 'water');
      expect((water['paint'] as Map)['fill-color'], entry.value.water);

      final hillshade = layers.firstWhere((l) => l['type'] == 'hillshade');
      final exag = (hillshade['paint'] as Map)['hillshade-exaggeration'] as List;
      expect((exag.last as num).toDouble(), lessThanOrEqualTo(0.15));

      final pois = layers.firstWhere((l) => l['id'] == 'pois');
      final poisText = jsonEncode(pois['filter']);
      expect(poisText, isNot(contains('supermarket')));
      expect(poisText, contains('peak'));

      final encoded = jsonEncode(jsonMap);
      expect(encoded, contains('name:ro'));
      expect(encoded, isNot(contains('name:en')));
    });
  }

  test('mapStyleJsonProvider swaps light to dark style when platformBrightness changes', () async {
    final container = ProviderContainer(
      overrides: [
        localSettingsProvider.overrideWith(_StubLocalSettings.new),
        mapStyleSourcesProvider.overrideWith(_StubStyleSources.new),
      ],
    );
    addTearDown(container.dispose);

    container.read(platformBrightnessProvider.notifier).setBrightness(Brightness.light);
    final lightStyle = jsonDecode(
      await container.read(mapStyleJsonProvider.future),
    ) as Map<String, dynamic>;
    final lightBg = (lightStyle['layers'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((l) => l['id'] == 'background');
    expect((lightBg['paint'] as Map)['background-color'], '#EEF2EC');

    container.read(platformBrightnessProvider.notifier).setBrightness(Brightness.dark);
    final darkStyle = jsonDecode(
      await container.read(mapStyleJsonProvider.future),
    ) as Map<String, dynamic>;
    final darkBg = (darkStyle['layers'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((l) => l['id'] == 'background');
    expect((darkBg['paint'] as Map)['background-color'], '#0F1A17');
  });
}
