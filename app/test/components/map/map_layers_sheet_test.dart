import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/map_layers_sheet.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_en.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/theme/theme.dart';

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
  Future<void> setMapBaseStyle(String styleKey) async {
    _entity.mapBaseStyle = styleKey;
    state = _clone();
  }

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

  @override
  Future<void> setSatellitePassDate(String dateOrDefault) async {
    final map = decodeMapOverlaysJson(_entity.mapOverlaysJson);
    map['satelliteDate'] = dateOrDefault;
    _entity.mapOverlaysJson = jsonEncode(map);
    state = _clone();
  }
}

Widget _localizedApp({
  Locale locale = const Locale('ro'),
  LocalSettingsEntity? initialSettings,
  _InMemoryLocalSettings? notifier,
  double textScale = 1.0,
  required Widget child,
}) {
  return ProviderScope(
    overrides: [
      localSettingsProvider.overrideWith(
        () => notifier ?? _InMemoryLocalSettings(initialSettings),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, inner) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
          child: inner!,
        );
      },
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  final ro = AppLocalizationsRo();
  final en = AppLocalizationsEn();

  group('MapLayersSheet (VF2-1 B04 segmented Hartă · Detalii)', () {
    testWidgets(
      'starts on Hartă tab with 3 base tiles (Topo, Satelit, Teren 3D) and "Pe hartă" toggles; Detalii holds secondary styles and extra layers',
      (tester) async {
        final notifier = _InMemoryLocalSettings();
        final container = ProviderContainer(
          overrides: [localSettingsProvider.overrideWith(() => notifier)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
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

        expect(find.byKey(const ValueKey('layers-tab-map')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('layers-tab-details')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('layers-tab-extra')), findsNothing);

        expect(find.text(ro.layers_tab_map), findsOneWidget);
        expect(find.text(ro.layers_tab_details), findsOneWidget);
        expect(find.text(ro.layers_section_on_map), findsOneWidget);

        // Close button has tooltip and >= 48x48 tap target.
        final closeBtn = find.byTooltip(ro.close);
        expect(closeBtn, findsOneWidget);
        final closeRect = tester.getRect(closeBtn);
        expect(closeRect.width, greaterThanOrEqualTo(48));
        expect(closeRect.height, greaterThanOrEqualTo(48));

        // 3 base tiles on Hartă tab: Topo, Satelit, Teren 3D.
        expect(find.byKey(const ValueKey('layers-base-default')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('layers-base-esri_satellite')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('layers-base-terrain-3d')),
          findsOneWidget,
        );
        expect(find.text('Topo'), findsOneWidget);
        expect(find.text(ro.layers_base_satellite), findsOneWidget);
        expect(find.text(ro.layers_base_terrain), findsOneWidget);

        // "Pe hartă" switches on Hartă tab.
        expect(find.text(ro.layers_waymarks_short), findsOneWidget);
        expect(find.text(ro.layers_salvamont), findsOneWidget);
        expect(find.text(ro.layers_field_photos), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('layers-base-esri_satellite')),
        );
        await tester.pumpAndSettle();
        expect(notifier.state.mapBaseStyle, 'esri_satellite');

        // Tapping Teren toggles map3dProvider.
        expect(container.read(map3dProvider), isFalse);
        await tester.tap(
          find.byKey(const ValueKey('layers-base-terrain-3d')),
        );
        await tester.pumpAndSettle();
        expect(container.read(map3dProvider), isTrue);

        // Switching to Detalii exposes secondary base maps (OpenTopoMap, Sentinel).
        await tester.tap(find.byKey(const ValueKey('layers-tab-details')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('layers-base-opentopomap')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('layers-base-opentopomap')),
        );
        await tester.pumpAndSettle();
        expect(notifier.state.mapBaseStyle, 'opentopomap');
      },
    );

    testWidgets(
      'hides slope and solar-shadow by default and shows them when showTerrainSafetyLayers is true',
      (tester) async {
        await tester.pumpWidget(
          _localizedApp(child: const MapLayersSheet()),
        );
        await tester.pumpAndSettle();

        expect(find.text(ro.layers_salvamont), findsOneWidget);
        expect(find.text(ro.layers_waymarks_short), findsOneWidget);
        expect(find.text(ro.layers_slope), findsNothing);

        await tester.tap(find.byKey(const ValueKey('layers-tab-details')));
        await tester.pumpAndSettle();
        expect(find.text(ro.layers_slope), findsNothing);
        expect(find.text(ro.layers_sun_shadow), findsNothing);

        await tester.pumpWidget(
          _localizedApp(
            child: const MapLayersSheet(showTerrainSafetyLayers: true),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(ro.layers_slope), findsOneWidget);
        expect(find.text('Pante peste 30°'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('layers-tab-details')));
        await tester.pumpAndSettle();
        expect(find.text(ro.layers_slope), findsOneWidget);
        expect(find.text(ro.layers_sun_shadow), findsOneWidget);
      },
    );

    testWidgets(
      'showMapLayersSheet forwards showTerrainSafetyLayers parameter',
      (tester) async {
        await tester.pumpWidget(
          _localizedApp(
            child: Builder(
              builder: (ctx) => Column(
                children: [
                  TextButton(
                    onPressed: () => showMapLayersSheet(ctx),
                    child: const Text('open-map'),
                  ),
                  TextButton(
                    onPressed: () => showMapLayersSheet(
                      ctx,
                      showTerrainSafetyLayers: true,
                    ),
                    child: const Text('open-nav'),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.tap(find.text('open-map'));
        await tester.pumpAndSettle();
        expect(find.text(ro.layers_slope), findsNothing);

        Navigator.of(tester.element(find.byType(MapLayersSheet))).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('open-nav'));
        await tester.pumpAndSettle();
        expect(find.text(ro.layers_slope), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('layers-tab-details')));
        await tester.pumpAndSettle();
        expect(find.text(ro.layers_sun_shadow), findsOneWidget);
      },
    );

    testWidgets(
      'Detalii tab exposes radar, snow, daily satellite + date picker, forest disturbance, and trailView; NO GSM or ridge wind layers anywhere',
      (tester) async {
        final nowUtc = DateTime.now().toUtc();
        final yesterday = nowUtc
            .subtract(const Duration(days: 1))
            .toIso8601String()
            .substring(0, 10);
        final dayBeforeYesterday = nowUtc
            .subtract(const Duration(days: 2))
            .toIso8601String()
            .substring(0, 10);
        final eightDaysAgo = nowUtc
            .subtract(const Duration(days: 8))
            .toIso8601String()
            .substring(0, 10);

        final notifier = _InMemoryLocalSettings(
          LocalSettingsEntity(
            mapOverlaysJson: jsonEncode({
              'snowCover': true,
              'satelliteDate': 'default',
            }),
          ),
        );

        await tester.pumpWidget(
          _localizedApp(
            locale: const Locale('ro'),
            notifier: notifier,
            child: const MapLayersSheet(showTerrainSafetyLayers: true),
          ),
        );
        await tester.pumpAndSettle();

        for (final tabKey in const [
          'layers-tab-map',
          'layers-tab-details',
        ]) {
          await tester.tap(find.byKey(ValueKey(tabKey)));
          await tester.pumpAndSettle();
          expect(find.textContaining('Semnal GSM'), findsNothing);
          expect(find.textContaining('Vânt pe creste'), findsNothing);
        }

        // Now on Detalii tab: verify satellite/weather layers + date dropdown.
        expect(find.text(ro.layers_radar), findsOneWidget);
        expect(find.text(ro.layers_snow), findsOneWidget);
        expect(find.text('Poză din satelit'), findsOneWidget);
        expect(find.text(ro.layers_forest_loss), findsOneWidget);
        expect(find.text(ro.trailViewTitle), findsOneWidget);
        expect(find.text('Ieri'), findsOneWidget);

        final dropdown = tester.widget<DropdownButton<String>>(
          find.byType(DropdownButton<String>),
        );
        expect(dropdown.value, 'default');
        final values = dropdown.items!.map((item) => item.value).toList();
        expect(values.length, 8);
        expect(values[0], 'default');
        expect(values[1], dayBeforeYesterday);
        expect(values[7], eightDaysAgo);
        expect(values, isNot(contains(yesterday)));

        // Toggle Trail View on.
        await tester.ensureVisible(find.text(ro.trailViewTitle));
        await tester.tap(find.text(ro.trailViewTitle));
        await tester.pumpAndSettle();
        final ov = decodeMapOverlaysJson(notifier.state.mapOverlaysJson);
        expect(ov['trailView'], isTrue);
      },
    );

    testWidgets('renders localized ARB strings in RO and EN across tabs', (
      tester,
    ) async {
      await tester.pumpWidget(
        _localizedApp(
          locale: const Locale('ro'),
          child: const MapLayersSheet(showTerrainSafetyLayers: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(ro.layers_title), findsOneWidget);
      expect(find.text(ro.layers_section_on_map), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('layers-tab-details')));
      await tester.pumpAndSettle();
      expect(find.text(ro.layers_base_topo), findsOneWidget);
      expect(find.text(ro.layers_snow), findsOneWidget);

      await tester.pumpWidget(
        _localizedApp(
          locale: const Locale('en'),
          child: const MapLayersSheet(showTerrainSafetyLayers: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(en.layers_title), findsOneWidget);
      expect(find.text(en.layers_tab_map), findsOneWidget);
      expect(find.text(en.layers_tab_details), findsOneWidget);
      expect(find.text(en.layers_snow), findsOneWidget);
      expect(find.text(ro.layers_snow), findsNothing);
    });

    testWidgets(
      'Details tab legend renders localized ARB strings in RO and EN',
      (tester) async {
        await tester.pumpWidget(
          _localizedApp(
            locale: const Locale('ro'),
            child: const MapLayersSheet(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('layers-tab-details')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('map-layers-legend-tile')),
        );
        await tester.tap(find.byKey(const ValueKey('map-layers-legend-tile')));
        await tester.pumpAndSettle();

        expect(find.text(ro.layers_legend_stripe), findsOneWidget);
        expect(find.text(ro.layers_legend_triangle), findsOneWidget);
        expect(find.text(ro.layers_legend_cross), findsOneWidget);
        expect(find.text(ro.layers_legend_dot), findsOneWidget);
        expect(find.text(ro.layers_legend_contours), findsOneWidget);
        expect(find.text(ro.layers_legend_water), findsOneWidget);

        await tester.pumpWidget(
          _localizedApp(
            locale: const Locale('en'),
            child: const MapLayersSheet(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(en.layers_legend_stripe), findsOneWidget);
        expect(find.text(en.layers_legend_triangle), findsOneWidget);
        expect(find.text(en.layers_legend_cross), findsOneWidget);
        expect(find.text(en.layers_legend_dot), findsOneWidget);
        expect(find.text(en.layers_legend_contours), findsOneWidget);
        expect(find.text(en.layers_legend_water), findsOneWidget);
        expect(find.text(ro.layers_legend_stripe), findsNothing);
      },
    );

    testWidgets(
      'no RenderFlex overflow at 320x568 textScale 1.3 and 375x667 across all tabs',
      (tester) async {
        for (final (size, scale) in const [
          (Size(320, 568), 1.3),
          (Size(375, 667), 1.0),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            _localizedApp(
              textScale: scale,
              initialSettings: LocalSettingsEntity(
                mapOverlaysJson: jsonEncode({'snowCover': true}),
              ),
              child: const MapLayersSheet(showTerrainSafetyLayers: true),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          for (final tabKey in const [
            'layers-tab-details',
            'layers-tab-map',
          ]) {
            await tester.tap(find.byKey(ValueKey(tabKey)));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });
}
