import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/map_layers_sheet.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/models/map_style_sources.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/map_style_sources_provider.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/map/mapillary_tiles.dart';
import 'package:hiiko/util/map/raster_layer_composer.dart';

Map<String, dynamic> _minimalBaseStyle() => <String, dynamic>{
  'version': 8,
  'sources': <String, dynamic>{},
  'layers': <Map<String, dynamic>>[
    {'id': 'bg', 'type': 'background'},
    {'id': 'labels', 'type': 'symbol', 'source': 'x'},
  ],
};

class _InMemoryLocalSettings extends LocalSettingsNotifier {
  _InMemoryLocalSettings([LocalSettingsEntity? initial])
    : _entity = initial ?? LocalSettingsEntity();

  final LocalSettingsEntity _entity;

  LocalSettingsEntity _clone() => LocalSettingsEntity(
    showSalvamontLayer: _entity.showSalvamontLayer,
    showAvalancheSlope: _entity.showAvalancheSlope,
    showSolarShadows: _entity.showSolarShadows,
    mapBaseStyle: _entity.mapBaseStyle,
    mapOverlaysJson: _entity.mapOverlaysJson,
  );

  @override
  LocalSettingsEntity build() => _clone();

  @override
  Future<void> toggleMapOverlay(String overlayKey, bool enabled) async {
    final map = decodeMapOverlaysJson(_entity.mapOverlaysJson);
    map[overlayKey] = enabled;
    _entity.mapOverlaysJson = jsonEncode(map);
    state = _clone();
  }
}

class _StubStyleSources extends MapStyleSourcesNotifier {
  @override
  Future<MapStyleSources> build() async => const MapStyleSources(
    tileUrl: 'https://tiles.example.test/{z}/{x}/{y}.pbf',
    glyphUrl: 'https://glyphs.example.test/{fontstack}/{range}.pbf',
    spriteUrl: 'https://sprites.example.test/v4',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(resetRainViewerStateForTest);

  group('applyMapillaryCoverageOverlay', () {
    test('is a complete no-op when token is empty or whitespace', () {
      for (final token in const ['', '   ', '\t\n']) {
        final sources = <String, dynamic>{};
        final layers = <Map<String, dynamic>>[];

        final applied = applyMapillaryCoverageOverlay(
          sources,
          layers,
          token: token,
        );

        expect(applied, isFalse);
        expect(sources, isEmpty);
        expect(layers, isEmpty);
      }
    });

    test('adds mapillaryCoverage vector source and #4A9183 sequence/image layers at minzoom 14 when token is non-empty', () {
      final sources = <String, dynamic>{};
      final layers = <Map<String, dynamic>>[];

      final applied = applyMapillaryCoverageOverlay(
        sources,
        layers,
        token: 'MLY|12345|secret',
      );

      expect(applied, isTrue);
      expect(sources.containsKey(kMapillarySourceId), isTrue);

      final src = sources[kMapillarySourceId] as Map<String, dynamic>;
      expect(src['type'], 'vector');
      expect(src['minzoom'], 14);
      expect(src['maxzoom'], 14);
      final tiles = src['tiles'] as List;
      expect(tiles, hasLength(1));
      expect(
        tiles.single as String,
        contains('tiles.mapillary.com/maps/vtp/mly1_public/2/{z}/{x}/{y}'),
      );
      expect(
        tiles.single as String,
        contains('access_token=MLY%7C12345%7Csecret'),
      );

      expect(layers, hasLength(2));
      final seqLayer = layers[0];
      expect(seqLayer['id'], kMapillarySequenceLayerId);
      expect(seqLayer['type'], 'line');
      expect(seqLayer['source'], kMapillarySourceId);
      expect(seqLayer['source-layer'], 'sequence');
      expect(seqLayer['minzoom'], 14);
      expect((seqLayer['paint'] as Map)['line-color'], '#4A9183');

      final imgLayer = layers[1];
      expect(imgLayer['id'], kMapillaryImageLayerId);
      expect(imgLayer['type'], 'circle');
      expect(imgLayer['source'], kMapillarySourceId);
      expect(imgLayer['source-layer'], 'image');
      expect(imgLayer['minzoom'], 14);
      expect((imgLayer['paint'] as Map)['circle-color'], '#4A9183');
    });
  });

  group('composeSatelliteAndRasterOverlays fieldPhotos integration', () {
    test('does not add fieldPhotos to kOrderedRasterOverlayKeys or maxActiveMapOverlays count', () {
      expect(kOrderedRasterOverlayKeys, isNot(contains('fieldPhotos')));
      expect(maxActiveMapOverlays, 3);
      expect(
        countActiveMapOverlays(
          overlaysMap: const <String, dynamic>{
            'snowCover': true,
            'dailySatellite': true,
            'weatherRadar': true,
            'fieldPhotos': true,
          },
        ),
        3,
      );
    });

    test('gates mapillaryCoverage on non-empty mapillaryToken and places layers below first symbol', () {
      final noTokenStyle = composeSatelliteAndRasterOverlays(
        _minimalBaseStyle(),
        baseMode: 'default',
        activeOverlays: const {'fieldPhotos'},
        mapillaryToken: '',
      );
      expect(
        (noTokenStyle['sources'] as Map).containsKey(kMapillarySourceId),
        isFalse,
      );

      final withTokenStyle = composeSatelliteAndRasterOverlays(
        _minimalBaseStyle(),
        baseMode: 'default',
        activeOverlays: const {'fieldPhotos'},
        mapillaryToken: 'token-abc',
      );
      final sources = withTokenStyle['sources'] as Map<String, dynamic>;
      expect(sources.containsKey(kMapillarySourceId), isTrue);

      final layers = (withTokenStyle['layers'] as List)
          .cast<Map<String, dynamic>>();
      final seqIdx = layers.indexWhere((l) => l['id'] == kMapillarySequenceLayerId);
      final imgIdx = layers.indexWhere((l) => l['id'] == kMapillaryImageLayerId);
      final labelIdx = layers.indexWhere((l) => l['id'] == 'labels');
      expect(seqIdx, greaterThan(0));
      expect(imgIdx, seqIdx + 1);
      expect(imgIdx, lessThan(labelIdx));
    });

    test('enforceMaxOverlays preserves 3 raster overlays AND fieldPhotos', () {
      final composed = composeSatelliteAndRasterOverlays(
        _minimalBaseStyle(),
        baseMode: 'default',
        activeOverlays: const {
          'snowCover',
          'dailySatellite',
          'waymarkedHiking',
          'fieldPhotos',
        },
        satelliteDate: '2026-11-24',
        enforceMaxOverlays: true,
        mapillaryToken: 'token-xyz',
      );
      final sources = composed['sources'] as Map<String, dynamic>;
      expect(sources.containsKey('gibsSnowCover'), isTrue);
      expect(sources.containsKey('gibsTrueColor'), isTrue);
      expect(sources.containsKey('waymarkedHiking'), isTrue);
      expect(sources.containsKey(kMapillarySourceId), isTrue);
    });
  });

  group('mapStyleJsonProvider fieldPhotos wiring', () {
    ProviderContainer makeStyleContainer({required bool fieldPhotosEnabled}) =>
        ProviderContainer(
          overrides: [
            themeModeProvider.overrideWithValue(ThemeMode.light),
            mapStyleSourcesProvider.overrideWith(_StubStyleSources.new),
            localSettingsProvider.overrideWith(
              () => _InMemoryLocalSettings(
                LocalSettingsEntity(
                  mapOverlaysJson: jsonEncode(<String, dynamic>{
                    'fieldPhotos': fieldPhotosEnabled,
                  }),
                ),
              ),
            ),
          ],
        );

    test('omits mapillaryCoverage when token is empty and includes it when token is configured', () async {
      debugMapillaryTokenOverride = '';
      final emptyContainer = makeStyleContainer(fieldPhotosEnabled: true);
      addTearDown(emptyContainer.dispose);
      final styleEmpty = await emptyContainer.read(mapStyleJsonProvider.future);
      final decodedEmpty = jsonDecode(styleEmpty) as Map<String, dynamic>;
      expect(
        (decodedEmpty['sources'] as Map).containsKey(kMapillarySourceId),
        isFalse,
      );

      debugMapillaryTokenOverride = 'test-mly-token';
      final validContainer = makeStyleContainer(fieldPhotosEnabled: true);
      addTearDown(validContainer.dispose);
      final styleValid = await validContainer.read(mapStyleJsonProvider.future);
      final decodedValid = jsonDecode(styleValid) as Map<String, dynamic>;
      final sources = decodedValid['sources'] as Map<String, dynamic>;
      expect(sources.containsKey(kMapillarySourceId), isTrue);
      final layers = (decodedValid['layers'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        layers.any(
          (l) =>
              l['id'] == kMapillarySequenceLayerId &&
              (l['paint'] as Map)['line-color'] == '#4A9183' &&
              l['minzoom'] == 14,
        ),
        isTrue,
      );
      expect(
        layers.any(
          (l) =>
              l['id'] == kMapillaryImageLayerId &&
              (l['paint'] as Map)['circle-color'] == '#4A9183' &&
              l['minzoom'] == 14,
        ),
        isTrue,
      );
    });
  });

  group('MapLayersSheet fieldPhotos toggle', () {
    testWidgets(
      'Hartă tab shows layers-toggle-fieldPhotos OFF by default and persists toggle independently of 3-overlay cap',
      (tester) async {
        final ro = AppLocalizationsRo();
        final notifier = _InMemoryLocalSettings(
          LocalSettingsEntity(
            mapOverlaysJson: jsonEncode(const {
              'snowCover': true,
              'dailySatellite': true,
              'weatherRadar': true,
            }),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [localSettingsProvider.overrideWith(() => notifier)],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: const Scaffold(body: MapLayersSheet()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final toggleFinder = find.byKey(
          const ValueKey('layers-toggle-fieldPhotos'),
        );
        expect(toggleFinder, findsOneWidget);
        expect(find.text(ro.layers_field_photos), findsOneWidget);
        expect(find.text(ro.layers_field_photos_subtitle), findsOneWidget);

        final switchWidget = tester.widget<Switch>(
          find.descendant(of: toggleFinder, matching: find.byType(Switch)),
        );
        expect(switchWidget.value, isFalse);

        await tester.ensureVisible(toggleFinder);
        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();

        final ov = decodeMapOverlaysJson(notifier.state.mapOverlaysJson);
        expect(ov['fieldPhotos'], isTrue);
        expect(find.text(ro.mapLayersMaxOverlaysToast(3)), findsNothing);
      },
    );
  });
}
