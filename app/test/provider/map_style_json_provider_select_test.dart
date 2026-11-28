import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/models/map_style_sources.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/map_style_sources_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';

class _FakeLocalSettingsNotifier extends LocalSettingsNotifier {
  _FakeLocalSettingsNotifier(this._initial);

  final LocalSettingsEntity _initial;

  @override
  LocalSettingsEntity build() => _initial;

  void emit(LocalSettingsEntity next) {
    state = next;
  }
}

class _FakeSettingsNotifier extends SettingsNotifier {
  _FakeSettingsNotifier(this._initial);

  final Settings? _initial;

  @override
  Settings? build() => _initial;

  void emit(Settings? next) {
    state = next;
  }
}

class _FakeMapStyleSourcesNotifier extends MapStyleSourcesNotifier {
  @override
  Future<MapStyleSources> build() async => const MapStyleSources(
    tileUrl: 'https://tiles.example.test/{z}/{x}/{y}.pbf',
    glyphUrl: 'https://glyphs.example.test/{fontstack}/{range}.pbf',
    spriteUrl: 'https://sprites.example.test/v4',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mapStyleJsonProvider select scoping (P3)', () {
    test(
      'toggling unrelated fields (showSalvamontLayer, unit, etc.) does not rebuild mapStyleJsonProvider',
      () async {
        final fakeLocal = _FakeLocalSettingsNotifier(
          LocalSettingsEntity(
            themeMode: 'light',
            showSalvamontLayer: true,
            mapBaseStyle: 'default',
            mapOverlaysJson:
                '{"snowCover":false,"dailySatellite":false,"weatherRadar":false,"forestDisturbance":false,"waymarkedHiking":false,"satelliteDate":"default"}',
          ),
        );
        final fakeSettings = _FakeSettingsNotifier(
          const Settings(unit: 'metric'),
        );

        final container = ProviderContainer(
          overrides: [
            localSettingsProvider.overrideWith(() => fakeLocal),
            settingsProvider.overrideWith(() => fakeSettings),
            mapStyleSourcesProvider.overrideWith(
              _FakeMapStyleSourcesNotifier.new,
            ),
          ],
        );
        addTearDown(container.dispose);

        final initialStyle = await container.read(mapStyleJsonProvider.future);
        expect(initialStyle, contains('https://tiles.example.test/'));

        var notifications = 0;
        final sub = container.listen<AsyncValue<String>>(
          mapStyleJsonProvider,
          (_, _) => notifications++,
        );
        addTearDown(sub.close);

        // Toggle showSalvamontLayer on localSettingsProvider -> must NOT rebuild.
        fakeLocal.emit(
          LocalSettingsEntity(
            themeMode: 'light',
            showSalvamontLayer: false,
            mapBaseStyle: 'default',
            mapOverlaysJson:
                '{"snowCover":false,"dailySatellite":false,"weatherRadar":false,"forestDisturbance":false,"waymarkedHiking":false,"satelliteDate":"default"}',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(container.read(showSalvamontLayerProvider), isFalse);
        expect(notifications, 0);

        // Toggle other unrelated LocalSettingsEntity flags -> must NOT rebuild.
        fakeLocal.emit(
          LocalSettingsEntity(
            themeMode: 'light',
            showSalvamontLayer: false,
            expeditionBatteryMode: true,
            showAvalancheSlope: true,
            showSolarShadows: true,
            mapBaseStyle: 'default',
            mapOverlaysJson:
                '{"snowCover":false,"dailySatellite":false,"weatherRadar":false,"forestDisturbance":false,"waymarkedHiking":false,"satelliteDate":"default"}',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(container.read(expeditionBatteryModeProvider), isTrue);
        expect(container.read(showAvalancheSlopeProvider), isTrue);
        expect(container.read(showSolarShadowsProvider), isTrue);
        expect(notifications, 0);

        // Change unit on settingsProvider -> must NOT rebuild.
        expect(container.read(unitProvider), 'metric');
        fakeSettings.emit(const Settings(unit: 'imperial'));
        await Future<void>.delayed(Duration.zero);
        expect(container.read(unitProvider), 'imperial');
        expect(notifications, 0);
        expect(container.read(mapStyleJsonProvider).value, initialStyle);
      },
    );

    test(
      'changing mapBaseStyle or mapOverlaysJson triggers a rebuild of mapStyleJsonProvider',
      () async {
        final fakeLocal = _FakeLocalSettingsNotifier(
          LocalSettingsEntity(
            themeMode: 'light',
            showSalvamontLayer: true,
            mapBaseStyle: 'default',
            mapOverlaysJson:
                '{"snowCover":false,"dailySatellite":false,"weatherRadar":false,"forestDisturbance":false,"waymarkedHiking":false,"satelliteDate":"default"}',
          ),
        );

        final container = ProviderContainer(
          overrides: [
            localSettingsProvider.overrideWith(() => fakeLocal),
            mapStyleSourcesProvider.overrideWith(
              _FakeMapStyleSourcesNotifier.new,
            ),
          ],
        );
        addTearDown(container.dispose);

        final initialStyle = await container.read(mapStyleJsonProvider.future);

        var notifications = 0;
        final sub = container.listen<AsyncValue<String>>(
          mapStyleJsonProvider,
          (_, _) => notifications++,
        );
        addTearDown(sub.close);

        // Changing mapBaseStyle triggers rebuild.
        fakeLocal.emit(
          LocalSettingsEntity(
            themeMode: 'light',
            showSalvamontLayer: true,
            mapBaseStyle: 'satellite',
            mapOverlaysJson:
                '{"snowCover":false,"dailySatellite":false,"weatherRadar":false,"forestDisturbance":false,"waymarkedHiking":false,"satelliteDate":"default"}',
          ),
        );
        final afterBaseStyle = await container.read(
          mapStyleJsonProvider.future,
        );
        expect(notifications, greaterThan(0));
        expect(afterBaseStyle, isNot(initialStyle));

        // Changing mapOverlaysJson triggers another rebuild.
        final beforeOverlayCount = notifications;
        fakeLocal.emit(
          LocalSettingsEntity(
            themeMode: 'light',
            showSalvamontLayer: true,
            mapBaseStyle: 'default',
            mapOverlaysJson: jsonEncode(<String, dynamic>{
              'waymarkedHiking': true,
              'satelliteDate': 'default',
            }),
          ),
        );
        final afterOverlay = await container.read(mapStyleJsonProvider.future);
        expect(notifications, greaterThan(beforeOverlayCount));
        expect(afterOverlay, isNot(initialStyle));
        expect(afterOverlay, isNot(afterBaseStyle));
      },
    );
  });
}
