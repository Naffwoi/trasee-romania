// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/routes/map_screen.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

import '../components/map/map_test_harness.dart';

class _FakeStyle extends ml.StyleController {
  @override
  List<String> getAttributionsSync() => const [];

  @override
  Future<void> addSource(ml.Source source) async {}

  @override
  Future<void> addLayer(
    ml.StyleLayer layer, {
    String? belowLayerId,
    String? aboveLayerId,
    int? atIndex,
  }) async {}

  @override
  Future<void> addImageFromIconData({
    required String id,
    required IconData iconData,
    int size = 200,
    Color color = const Color(0xFF000000),
  }) async {}

  @override
  Future<void> removeLayer(String id) async {}

  @override
  Future<void> removeSource(String id) async {}

  @override
  Future<void> updateGeoJsonSource({
    required String id,
    required String data,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMapState extends mpi.MapLibreMapState {
  final _fakeStyle = _FakeStyle();
  final _controller = FakeMapController();
  final _visibleBounds = ml.LngLatBounds(
    longitudeWest: 20.0,
    latitudeSouth: 44.0,
    longitudeEast: 26.0,
    latitudeNorth: 47.0,
  );

  @override
  ml.StyleController? get style => _fakeStyle;

  @override
  void initState() {
    super.initState();
    camera = cameraFor(zoom: 12);
    isInitialized = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onMapCreated?.call(this);
      widget.onStyleLoaded?.call(_fakeStyle);
    });
  }

  @override
  Widget buildPlatformWidget(BuildContext context) => const SizedBox.expand();

  @override
  ml.MapCamera getCamera() => camera!;

  @override
  ml.LngLatBounds getVisibleRegion() => _visibleBounds;

  @override
  Offset toScreenLocation(ml.Geographic lngLat) =>
      _controller.toScreenLocation(lngLat);

  @override
  ml.Geographic toLngLat(Offset screenLocation) =>
      _controller.toLngLat(screenLocation);

  @override
  List<Offset> toScreenLocations(List<ml.Geographic> lngLats) =>
      _controller.toScreenLocations(lngLats);

  @override
  double getMetersPerPixelAtLatitude(double latitude) => 10.0;

  @override
  List<ml.RenderedFeature> featuresAtPoint(
    Offset point, {
    List<String>? layerIds,
  }) => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlatform extends mpi.MapLibrePlatform {
  @override
  mpi.MapLibreMapState createWidgetState() => _FakeMapState();
}

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubSettings extends SettingsNotifier {
  @override
  Settings? build() => null;
}

class _StubCategories extends CategoryNotifier {
  @override
  Future<List<Category>> build() async => const [];
}

class _StubSubcategories extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

class _StubTrailFilter extends TrailFilterNotifier {
  @override
  Future<TrailFilter> build(String filterId) async =>
      buildDefaultTrailFilter(kOfflineTrailFilterValues);
}

class _StubMapTrailSearch extends MapTrailSearch {
  @override
  Future<List<TrailSearchResult>> build({
    String? authorId,
    required String filterId,
  }) async => const [];

  @override
  void searchInBounds(ml.LngLatBounds bounds, {TrailFilter? passedFilter}) {}
}

class _StubMapClusterSearch extends MapClusterSearch {
  @override
  Future<Map<String, dynamic>> build({
    String? authorId,
    required String filterId,
  }) async => const {'type': 'FeatureCollection', 'features': <dynamic>[]};

  @override
  void searchInBounds(
    ml.LngLatBounds bounds,
    double zoom, {
    TrailFilter? passedFilter,
  }) {}
}

class _CountingPositionStream extends ForegroundPositionStream {
  _CountingPositionStream(this._controller);

  final StreamController<LocationMarkerPosition?> _controller;
  int acquireCount = 0;
  int releaseCount = 0;

  @override
  Stream<LocationMarkerPosition?> build() => _controller.stream;

  @override
  void acquire() {
    acquireCount++;
  }

  @override
  void release() {
    releaseCount++;
  }
}

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

void main() {
  testWidgets(
    'disposing MapScreen while GPS seed is active releases notifier without ref-after-dispose',
    (tester) async {
      mpi.MapLibrePlatform.instance = _FakePlatform();
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.toString().contains('overflowed')) return;
        originalOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalOnError);

      final gpsController = StreamController<LocationMarkerPosition?>.broadcast();
      addTearDown(gpsController.close);
      final spyPositionStream = _CountingPositionStream(gpsController);

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(_StubAuth.new),
          onlineStatusProvider.overrideWith(_StubOnline.new),
          settingsProvider.overrideWith(_StubSettings.new),
          categoryProvider.overrideWith(_StubCategories.new),
          subcategoryProvider.overrideWith(_StubSubcategories.new),
          trailFilterProvider('map').overrideWith(_StubTrailFilter.new),
          mapTrailSearchProvider(
            authorId: null,
            filterId: 'map',
          ).overrideWith(_StubMapTrailSearch.new),
          mapClusterSearchProvider(
            authorId: null,
            filterId: 'map',
          ).overrideWith(_StubMapClusterSearch.new),
          mapStyleJsonProvider.overrideWith((ref) => '{}'),
          foregroundPositionStreamProvider.overrideWith(
            () => spyPositionStream,
          ),
          liveLocationProvider.overrideWith((ref) => const Stream.empty()),
          localeProvider.overrideWithValue(const Locale('ro')),
          unitProvider.overrideWithValue('metric'),
          showSalvamontLayerProvider.overrideWithValue(false),
          trailLiveServiceProvider.overrideWithValue(null),
          salvamontDatasetProvider.overrideWith((ref) async => _emptySalvamont),
        ],
      );
      addTearDown(container.dispose);

      Widget buildApp(Widget body) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(body: body),
        ),
      );

      await tester.pumpWidget(buildApp(const MapScreen()));
      await tester.pumpAndSettle();

      expect(spyPositionStream.acquireCount, 1);
      expect(spyPositionStream.releaseCount, 0);
      expect(gpsController.hasListener, isTrue);

      // Unmount MapScreen while the seed subscription is still pending.
      await tester.pumpWidget(buildApp(const SizedBox.shrink()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(spyPositionStream.releaseCount, 1);
      expect(gpsController.hasListener, isFalse);
    },
  );
}
