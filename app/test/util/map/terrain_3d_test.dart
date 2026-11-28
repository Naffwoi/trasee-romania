import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/rail_station_layer.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/util/map/terrain_3d.dart';

void main() {
  const sampleStyle = '''
{
  "version": 8,
  "sources": {
    "hillshadeSource": {
      "type": "raster-dem",
      "url": "https://tiles.mapterhorn.com/tilejson.json"
    }
  },
  "layers": [
    {
      "id": "background",
      "type": "background",
      "paint": {"background-color": "#f1f3f0"}
    },
    {
      "id": "hillshade",
      "type": "hillshade",
      "source": "hillshadeSource",
      "paint": {
        "hillshade-exaggeration": [
          "interpolate",
          ["linear"],
          ["zoom"],
          7.5,
          0,
          9.5,
          0.5
        ]
      }
    }
  ]
}
''';

  group('withTerrain', () {
    test('returns input unchanged when on is false', () {
      expect(
        withTerrain(sampleStyle, on: false, terrainSupported: true),
        same(sampleStyle),
      );
      expect(
        withTerrain(sampleStyle, on: false, terrainSupported: false),
        same(sampleStyle),
      );
    });

    test('adds terrain with hillshadeSource when terrainSupported is true', () {
      final result = withTerrain(sampleStyle, on: true, terrainSupported: true);
      final decoded = jsonDecode(result) as Map<String, dynamic>;
      final terrain = decoded['terrain'] as Map<String, dynamic>?;
      expect(terrain, isNotNull);
      expect(terrain!['source'], 'hillshadeSource');
      expect(terrain['exaggeration'], 1.3);
    });

    test(
      'raises hillshade-exaggeration to 0.8 and omits terrain when terrainSupported is false',
      () {
        final result = withTerrain(
          sampleStyle,
          on: true,
          terrainSupported: false,
        );
        final decoded = jsonDecode(result) as Map<String, dynamic>;
        expect(decoded.containsKey('terrain'), isFalse);

        final layers = (decoded['layers'] as List).cast<Map<String, dynamic>>();
        final hillshade = layers.firstWhere((l) => l['id'] == 'hillshade');
        final paint = hillshade['paint'] as Map<String, dynamic>;
        expect(paint['hillshade-exaggeration'], 0.8);
      },
    );

    test('kTerrain3dSupported reflects Step 0 spike result (false)', () {
      expect(kTerrain3dSupported, isFalse);
    });
  });

  group('Map3dHint', () {
    testWidgets('shows once per session when map3dProvider turns on', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ro'),
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: Center(child: Map3dHint())),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Două degete în sus înclină harta.'), findsNothing);

      // Turning 3D on shows the hint
      container.read(map3dProvider.notifier).set(true);
      await tester.pump();
      expect(find.text('Două degete în sus înclină harta.'), findsOneWidget);

      // Tapping dismisses it permanently for the session
      await tester.tap(find.byKey(const ValueKey('map-3d-hint-chip')));
      await tester.pump();
      expect(find.text('Două degete în sus înclină harta.'), findsNothing);

      // Re-toggling 3D does not show it a second time
      container.read(map3dProvider.notifier).set(false);
      await tester.pump();
      container.read(map3dProvider.notifier).set(true);
      await tester.pump();
      expect(find.text('Două degete în sus înclină harta.'), findsNothing);
    });
  });
}
