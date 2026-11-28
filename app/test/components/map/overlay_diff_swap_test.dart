// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/base/trail_collection_map.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/util/map/raster_layer_composer.dart';

import 'map_test_harness.dart';

class _SpyStyle extends ml.StyleController {
  final List<ml.Source> addedSources = <ml.Source>[];
  final List<({String id, String? belowLayerId})> addedLayers =
      <({String id, String? belowLayerId})>[];
  final List<String> removedLayers = <String>[];
  final List<String> removedSources = <String>[];

  @override
  List<String> getAttributionsSync() => const <String>[];

  @override
  Future<void> addSource(ml.Source source) async {
    addedSources.add(source);
  }

  @override
  Future<void> addLayer(
    ml.StyleLayer layer, {
    String? belowLayerId,
    String? aboveLayerId,
    int? atIndex,
  }) async {
    addedLayers.add((id: layer.id, belowLayerId: belowLayerId));
  }

  @override
  Future<void> removeLayer(String id) async {
    removedLayers.add(id);
  }

  @override
  Future<void> removeSource(String id) async {
    removedSources.add(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyMapState extends mpi.MapLibreMapState {
  static _SpyMapState? current;

  final _SpyStyle spyStyle = _SpyStyle();
  final FakeMapController controller = FakeMapController();
  int setStyleCalls = 0;
  String? lastSetStyle;

  @override
  ml.StyleController? get style => spyStyle;

  @override
  void initState() {
    super.initState();
    current = this;
    camera = cameraFor(zoom: 7);
    isInitialized = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onMapCreated?.call(this);
      widget.onStyleLoaded?.call(spyStyle);
    });
  }

  @override
  Widget buildPlatformWidget(BuildContext context) => const SizedBox.expand();

  @override
  void setStyle(String style) {
    setStyleCalls++;
    lastSetStyle = style;
  }

  @override
  ml.MapCamera getCamera() => camera!;

  @override
  ml.LngLatBounds getVisibleRegion() => ml.LngLatBounds(
    longitudeWest: 24.0,
    latitudeSouth: 45.0,
    longitudeEast: 26.0,
    latitudeNorth: 46.0,
  );

  @override
  Offset toScreenLocation(ml.Geographic lngLat) =>
      controller.toScreenLocation(lngLat);

  @override
  ml.Geographic toLngLat(Offset screenLocation) =>
      controller.toLngLat(screenLocation);

  @override
  List<Offset> toScreenLocations(List<ml.Geographic> lngLats) =>
      controller.toScreenLocations(lngLats);

  @override
  double getMetersPerPixelAtLatitude(double latitude) => 10.0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyPlatform extends mpi.MapLibrePlatform {
  @override
  mpi.MapLibreMapState createWidgetState() => _SpyMapState();
}

class _StyleOverrideNotifier extends Notifier<String> {
  _StyleOverrideNotifier(this._initial);
  final String _initial;

  @override
  String build() => _initial;

  void setJson(String json) => state = json;
}

Map<String, dynamic> _baseStyleMap() => <String, dynamic>{
  'version': 8,
  'sources': <String, dynamic>{
    'protomaps': <String, dynamic>{
      'type': 'vector',
      'tiles': <String>['https://example.com/{z}/{x}/{y}.pbf'],
    },
  },
  'layers': <Map<String, dynamic>>[
    <String, dynamic>{'id': 'bg', 'type': 'background'},
    <String, dynamic>{
      'id': 'labels',
      'type': 'symbol',
      'source': 'protomaps',
    },
  ],
};

void main() {
  testWidgets(
    'TrailCollectionMap applies overlay toggle via diff without calling setStyle',
    (tester) async {
      mpi.MapLibrePlatform.instance = _SpyPlatform();

      final baseJson = jsonEncode(_baseStyleMap());
      final withSnowJson = jsonEncode(
        composeSatelliteAndRasterOverlays(
          _baseStyleMap(),
          baseMode: 'default',
          activeOverlays: const <String>{'snowCover'},
          satelliteDate: '2026-11-19',
        ),
      );
      final satelliteBaseJson = jsonEncode(
        composeSatelliteAndRasterOverlays(
          _baseStyleMap(),
          baseMode: 'esri_satellite',
          activeOverlays: const <String>{},
          satelliteDate: '2026-11-19',
        ),
      );

      final testStyleProvider = NotifierProvider<_StyleOverrideNotifier, String>(
        () => _StyleOverrideNotifier(baseJson),
      );

      final container = ProviderContainer(
        overrides: [
          mapStyleJsonProvider.overrideWith(
            (ref) => ref.watch(testStyleProvider),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: TrailCollectionMap()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final spy = _SpyMapState.current!;
      expect(spy.setStyleCalls, 0);

      // Expand attribution pill before toggling so we also verify cache invalidation.
      await tester.tap(find.byIcon(Icons.info));
      await tester.pump();
      expect(
        find.textContaining('NASA EOSDIS GIBS', findRichText: true),
        findsNothing,
      );

      // Toggle snowCover overlay on -> diff path, no setStyle reload.
      container.read(testStyleProvider.notifier).setJson(withSnowJson);
      await tester.pumpAndSettle();

      expect(spy.setStyleCalls, 0);
      expect(spy.spyStyle.addedSources.map((s) => s.id), ['gibsSnowCover']);
      expect(spy.spyStyle.addedLayers, [
        (id: 'gibsSnowCover', belowLayerId: 'labels'),
      ]);
      expect(
        find.textContaining('NASA EOSDIS GIBS'),
        findsOneWidget,
      );

      // Toggle dailySatellite on while snowCover stays -> placed under gibsSnowCover.
      final withSnowAndTrueColorJson = jsonEncode(
        composeSatelliteAndRasterOverlays(
          _baseStyleMap(),
          baseMode: 'default',
          activeOverlays: const <String>{'snowCover', 'dailySatellite'},
          satelliteDate: '2026-11-19',
        ),
      );
      container
          .read(testStyleProvider.notifier)
          .setJson(withSnowAndTrueColorJson);
      await tester.pumpAndSettle();

      expect(spy.setStyleCalls, 0);
      expect(spy.spyStyle.addedLayers.last, (
        id: 'gibsTrueColor',
        belowLayerId: 'gibsSnowCover',
      ));

      // Switch base map -> falls back to full setStyle reload.
      container.read(testStyleProvider.notifier).setJson(satelliteBaseJson);
      await tester.pumpAndSettle();

      expect(spy.setStyleCalls, 1);
      expect(spy.lastSetStyle, satelliteBaseJson);
    },
  );
}
