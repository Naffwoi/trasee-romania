import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/map_layers_sheet.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/theme.dart';

class _FakeLocalSettingsNotifier extends LocalSettingsNotifier {
  _FakeLocalSettingsNotifier([LocalSettingsEntity? initial])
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
  Future<void> setShowSalvamontLayer(bool visible) async {
    _entity.showSalvamontLayer = visible;
    state = _clone();
  }

  @override
  Future<void> setShowAvalancheSlope(bool enabled) async {
    _entity.showAvalancheSlope = enabled;
    state = _clone();
  }

  @override
  Future<void> setShowSolarShadows(bool enabled) async {
    _entity.showSolarShadows = enabled;
    state = _clone();
  }

  @override
  Future<void> toggleMapOverlay(String overlayKey, bool enabled) async {
    final map = decodeMapOverlaysJson(_entity.mapOverlaysJson);
    map[overlayKey] = enabled;
    _entity.mapOverlaysJson = jsonEncode(map);
    state = _clone();
  }
}

void main() {
  final ro = AppLocalizationsRo();

  testWidgets(
    'allows up to 3 active overlays across Detalii/Extra segments, blocks the 4th with mapLayersMaxOverlaysToast(3), and allows enabling another after unchecking one',
    (tester) async {
      final fakeNotifier = _FakeLocalSettingsNotifier();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [localSettingsProvider.overrideWith(() => fakeNotifier)],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: const Scaffold(
              body: MapLayersSheet(showTerrainSafetyLayers: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> openSegment(String key) async {
        final finder = find.byKey(ValueKey(key));
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> tapLayerTitle(String title) async {
        final finder = find.text(title);
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      // 1. Switch to Detalii and enable 3 overlays.
      await openSegment('layers-tab-details');
      await tapLayerTitle(ro.layers_snow);
      await tapLayerTitle(ro.layers_daily_sat);
      await tapLayerTitle(ro.layers_radar);

      var ov = decodeMapOverlaysJson(fakeNotifier.state.mapOverlaysJson);
      expect(ov['snowCover'], isTrue);
      expect(ov['dailySatellite'], isTrue);
      expect(ov['weatherRadar'], isTrue);
      expect(find.text(ro.mapLayersMaxOverlaysToast(3)), findsNothing);

      // 2. Switch to Hartă and attempt to enable a 4th overlay (waymarks) -> blocked + SnackBar.
      await openSegment('layers-tab-map');
      await tapLayerTitle(ro.layers_waymarks_short);

      ov = decodeMapOverlaysJson(fakeNotifier.state.mapOverlaysJson);
      expect(ov['waymarkedHiking'], isNot(isTrue));
      final activeCount = [
        ov['snowCover'] == true,
        ov['dailySatellite'] == true,
        ov['weatherRadar'] == true,
        ov['forestDisturbance'] == true,
        ov['waymarkedHiking'] == true,
        fakeNotifier.state.showAvalancheSlope,
        fakeNotifier.state.showSolarShadows,
      ].where((v) => v).length;
      expect(activeCount, 3);
      expect(find.text(ro.mapLayersMaxOverlaysToast(3)), findsOneWidget);

      // 3. Uncheck snow on Detalii, then enable waymarks on Hartă -> succeeds.
      await openSegment('layers-tab-details');
      await tapLayerTitle(ro.layers_snow);
      ov = decodeMapOverlaysJson(fakeNotifier.state.mapOverlaysJson);
      expect(ov['snowCover'], isFalse);

      await openSegment('layers-tab-map');
      await tapLayerTitle(ro.layers_waymarks_short);
      ov = decodeMapOverlaysJson(fakeNotifier.state.mapOverlaysJson);
      expect(ov['waymarkedHiking'], isTrue);

      // Dismiss floating snackbar before tapping legend at the bottom of Detalii tab.
      ScaffoldMessenger.of(
        tester.element(find.byType(MapLayersSheet)),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      // Quick legend section is present and expandable on Detalii tab.
      await openSegment('layers-tab-details');
      expect(find.text(ro.mapLayersLegendTitle), findsOneWidget);
      await tapLayerTitle(ro.mapLayersLegendTitle);
      expect(
        find.byKey(const ValueKey('map-layers-legend-content')),
        findsOneWidget,
      );
    },
  );
}
