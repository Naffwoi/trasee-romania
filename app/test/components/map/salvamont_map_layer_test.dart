import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/salvamont_map_layer.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';

import 'map_test_harness.dart';

const _dataset = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [
    SalvamontPoint(
      id: 'base1',
      name: 'Baza Salvamont Bușteni',
      kind: SalvamontPointKind.base,
      permanence: SalvamontPermanence.always24x7,
      lat: 0.1,
      lon: 0.1,
      ele: 900,
      massif: 'Bucegi',
      countyCode: 'PH',
      serviceId: 'ph',
    ),
    SalvamontPoint(
      id: 'ref1',
      name: 'Refugiul Călțun',
      kind: SalvamontPointKind.refuge,
      permanence: SalvamontPermanence.shelterUnmanned,
      lat: -0.1,
      lon: -0.1,
      ele: 2135,
      massif: 'Făgăraș',
      countyCode: 'SB',
      serviceId: 'sb',
    ),
  ],
);

Widget _buildLayer({
  required double zoom,
  bool showLayer = true,
  bool forceVisible = false,
}) {
  return ProviderScope(
    overrides: [
      showSalvamontLayerProvider.overrideWithValue(showLayer),
      salvamontDatasetProvider.overrideWith((ref) async => _dataset),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 800,
          height: 600,
          child: MapHost(
            controller: FakeMapController(),
            camera: cameraFor(zoom: zoom),
            child: SalvamontMapLayer(forceVisible: forceVisible),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('SalvamontMapLayer — DE-5 zoom gates and badge sizes', () {
    testWidgets('hides all markers below zoom 9, shows bases from 9, and refuges from 11', (
      tester,
    ) async {
      await tester.pumpWidget(_buildLayer(zoom: 8.9));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('salvamont-marker-base1')), findsNothing);
      expect(find.byKey(const ValueKey('salvamont-marker-ref1')), findsNothing);

      await tester.pumpWidget(_buildLayer(zoom: 9.0));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('salvamont-marker-base1')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('salvamont-marker-ref1')), findsNothing);

      await tester.pumpWidget(_buildLayer(zoom: 10.9));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('salvamont-marker-base1')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('salvamont-marker-ref1')), findsNothing);

      await tester.pumpWidget(_buildLayer(zoom: 11.0));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('salvamont-marker-base1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('salvamont-marker-ref1')),
        findsOneWidget,
      );
    });

    testWidgets('renders 18px base badge and 16px refuge badge inside 32px tap target', (
      tester,
    ) async {
      await tester.pumpWidget(_buildLayer(zoom: 11.5));
      await tester.pumpAndSettle();

      expect(
        tester.getSize(find.byKey(const ValueKey('salvamont-badge-base1'))),
        const Size(18, 18),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('salvamont-marker-base1'))),
        const Size(32, 32),
      );

      expect(
        tester.getSize(find.byKey(const ValueKey('salvamont-badge-ref1'))),
        const Size(16, 16),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('salvamont-marker-ref1'))),
        const Size(32, 32),
      );
    });

    testWidgets('forceVisible bypasses toggle but still respects zoom gate', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildLayer(zoom: 8.5, showLayer: false, forceVisible: true),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('salvamont-marker-base1')), findsNothing);

      await tester.pumpWidget(
        _buildLayer(zoom: 9.0, showLayer: false, forceVisible: true),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('salvamont-marker-base1')),
        findsOneWidget,
      );
    });
  });
}
