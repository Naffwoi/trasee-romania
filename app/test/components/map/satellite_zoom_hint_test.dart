import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/satellite_zoom_hint.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/provider/local_settings_provider.dart';

import 'map_test_harness.dart';

class _InMemoryLocalSettings extends LocalSettingsNotifier {
  _InMemoryLocalSettings(this._entity);

  final LocalSettingsEntity _entity;

  @override
  LocalSettingsEntity build() => _entity;
}

Widget _buildHint({
  required Map<String, dynamic> overlays,
  ml.MapCamera? camera,
  required VoidCallback onZoomOut,
}) {
  final hint = SatelliteZoomHint(onZoomOut: onZoomOut);
  final body = camera != null
      ? MapHost(
          controller: FakeMapController(),
          camera: camera,
          child: hint,
        )
      : hint;
  return ProviderScope(
    overrides: [
      localSettingsProvider.overrideWith(
        () => _InMemoryLocalSettings(
          LocalSettingsEntity(mapOverlaysJson: jsonEncode(overlays)),
        ),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
      home: Scaffold(body: body),
    ),
  );
}

void main() {
  final ro = AppLocalizationsRo();

  group('SatelliteZoomHint', () {
    testWidgets(
      'shows hint when snowCover is on and zoom > 10, and action invokes onZoomOut',
      (tester) async {
        var zoomedOut = false;
        await tester.pumpWidget(
          _buildHint(
            overlays: const {'snowCover': true},
            camera: cameraFor(zoom: 12),
            onZoomOut: () => zoomedOut = true,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(ro.layers_zoom_hint), findsOneWidget);
        expect(find.text(ro.layers_zoom_hint_action), findsOneWidget);

        await tester.tap(find.text(ro.layers_zoom_hint_action));
        await tester.pump();
        expect(zoomedOut, isTrue);
      },
    );

    testWidgets('shows hint when dailySatellite is on and zoom > 10', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildHint(
          overlays: const {'dailySatellite': true},
          camera: cameraFor(zoom: 12),
          onZoomOut: () {},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(ro.layers_zoom_hint), findsOneWidget);
    });

    testWidgets('hides hint when zoom <= 10', (tester) async {
      await tester.pumpWidget(
        _buildHint(
          overlays: const {'snowCover': true},
          camera: cameraFor(zoom: 9),
          onZoomOut: () {},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(ro.layers_zoom_hint), findsNothing);

      await tester.pumpWidget(
        _buildHint(
          overlays: const {'snowCover': true},
          camera: cameraFor(zoom: 10),
          onZoomOut: () {},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(ro.layers_zoom_hint), findsNothing);
    });

    testWidgets('hides hint when neither snowCover nor dailySatellite is on', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildHint(
          overlays: const {'waymarkedHiking': true},
          camera: cameraFor(zoom: 12),
          onZoomOut: () {},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(ro.layers_zoom_hint), findsNothing);
    });

    testWidgets('hides hint when no MapCamera is present', (tester) async {
      await tester.pumpWidget(
        _buildHint(
          overlays: const {'snowCover': true},
          camera: null,
          onZoomOut: () {},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(ro.layers_zoom_hint), findsNothing);
    });
  });
}
