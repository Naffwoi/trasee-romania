// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/map/map_marker_gestures.dart';
import 'package:hiiko/components/map/map_ui_controls.dart';
import 'package:hiiko/components/map/map_zoom_buttons.dart';
import 'package:hiiko/components/map/satellite_zoom_hint.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_camera_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_polyline_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/routes/map_screen.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

import '../components/map/map_test_harness.dart';

class _FakeStyle extends ml.StyleController {
  final addedLayers = <String>[];
  final removedLayers = <String>[];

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
  }) async {
    addedLayers.add(layer.id);
  }

  @override
  Future<void> addImageFromIconData({
    required String id,
    required IconData iconData,
    int size = 200,
    Color color = const Color(0xFF000000),
  }) async {}

  @override
  Future<void> removeLayer(String id) async {
    removedLayers.add(id);
  }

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
  static _FakeMapState? current;

  static List<ml.RenderedFeature> clusterHits = const [];

  final fakeStyle = _FakeStyle();
  final controller = FakeMapController();

  ml.LngLatBounds visibleBounds = ml.LngLatBounds(
    longitudeWest: -1.0,
    latitudeSouth: -1.0,
    longitudeEast: 1.0,
    latitudeNorth: 1.0,
  );

  @override
  ml.StyleController? get style => fakeStyle;

  @override
  void initState() {
    super.initState();
    current = this;
    camera = cameraFor(zoom: 12);
    isInitialized = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onMapCreated?.call(this);
      widget.onStyleLoaded?.call(fakeStyle);
    });
  }

  @override
  Widget buildPlatformWidget(BuildContext context) => const SizedBox.expand();

  void emitCameraIdle(ml.MapCamera cam, ml.LngLatBounds bounds) {
    setState(() {
      camera = cam;
      visibleBounds = bounds;
    });
    widget.onEvent?.call(const ml.MapEventCameraIdle());
  }

  @override
  ml.MapCamera getCamera() => camera!;

  @override
  ml.LngLatBounds getVisibleRegion() => visibleBounds;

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
  List<ml.RenderedFeature> featuresAtPoint(
    Offset point, {
    List<String>? layerIds,
  }) => clusterHits;

  @override
  Future<void> animateCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    Duration nativeDuration = const Duration(seconds: 2),
    double webSpeed = 1.2,
    Duration? webMaxDuration,
    EdgeInsets padding = EdgeInsets.zero,
  }) => controller.animateCamera(
    center: center,
    zoom: zoom,
    bearing: bearing,
    pitch: pitch,
    nativeDuration: nativeDuration,
    webSpeed: webSpeed,
    webMaxDuration: webMaxDuration,
    padding: padding,
  );

  @override
  Future<void> fitBounds({
    required ml.LngLatBounds bounds,
    double? bearing,
    double? pitch,
    Duration nativeDuration = const Duration(seconds: 2),
    double webSpeed = 1.2,
    Duration? webMaxDuration,
    Offset offset = Offset.zero,
    double webMaxZoom = double.maxFinite,
    bool webLinear = false,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {}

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

class _StubPositionStream extends ForegroundPositionStream {
  @override
  Stream<LocationMarkerPosition?> build() => const Stream.empty();

  @override
  void acquire() {}

  @override
  void release() {}
}

class _SpyMapTrailSearch extends MapTrailSearch {
  int searchCalls = 0;
  ml.LngLatBounds? lastBounds;
  ({double lat, double lon})? lastNearestTo;

  @override
  void setNearestTo(({double lat, double lon})? nearestTo) {
    lastNearestTo = nearestTo;
    super.setNearestTo(nearestTo);
  }

  @override
  Future<List<TrailSearchResult>> build({
    String? authorId,
    required String filterId,
  }) async => const [];

  @override
  void searchInBounds(ml.LngLatBounds bounds, {TrailFilter? passedFilter}) {
    searchCalls++;
    lastBounds = bounds;
  }
}

class _SpyMapClusterSearch extends MapClusterSearch {
  _SpyMapClusterSearch({this.features = const []});

  final List<Map<String, dynamic>> features;
  int searchCalls = 0;

  @override
  Future<Map<String, dynamic>> build({
    String? authorId,
    required String filterId,
  }) async => <String, dynamic>{
    'type': 'FeatureCollection',
    'features': features,
  };

  @override
  void searchInBounds(
    ml.LngLatBounds bounds,
    double zoom, {
    TrailFilter? passedFilter,
  }) {
    searchCalls++;
  }
}

class _SpyTrailNotifier extends TrailNotifier {
  _SpyTrailNotifier(this._trail);
  final Trail _trail;
  int loads = 0;

  @override
  Future<Trail> build(String id) async {
    loads++;
    return _trail;
  }
}

class _SavedCamera extends MapCamera {
  _SavedCamera(this._state);
  final MapCameraState _state;

  @override
  MapCameraState? build() => _state;
}

class _StubLocalSettings extends LocalSettingsNotifier {
  _StubLocalSettings(this._entity);
  final LocalSettingsEntity _entity;

  @override
  LocalSettingsEntity build() => _entity;
}

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

/// True when every corner-ish probe of [finder] lands on that widget.
bool _fullyHittable(WidgetTester tester, Finder finder) {
  final r = tester.getRect(finder);
  final probes = [
    r.center,
    r.topCenter + const Offset(0, 2),
    r.bottomCenter - const Offset(0, 2),
  ];
  final target = tester.renderObject(finder);
  for (final p in probes) {
    final result = HitTestResult();
    tester.binding.hitTestInView(result, p, tester.view.viewId);
    if (!result.path.any((e) => identical(e.target, target))) return false;
  }
  return true;
}

void _ignoreForeignOverflow() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.toString().contains('overflowed')) return;
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}

class _StreamPositionProvider extends ForegroundPositionStream {
  _StreamPositionProvider(this._stream);
  final Stream<LocationMarkerPosition?> _stream;

  @override
  Stream<LocationMarkerPosition?> build() => _stream;

  @override
  void acquire() {}

  @override
  void release() {}
}

class _CustomTrailFilter extends TrailFilterNotifier {
  _CustomTrailFilter(this._custom);
  final TrailFilter Function(TrailFilter defaultFilter) _custom;

  @override
  Future<TrailFilter> build(String filterId) async =>
      _custom(buildDefaultTrailFilter(kOfflineTrailFilterValues));
}

Future<ProviderContainer> _pumpMapScreen(
  WidgetTester tester, {
  required _SpyMapTrailSearch trailSearchSpy,
  required _SpyMapClusterSearch clusterSearchSpy,
  List<dynamic> extraOverrides = const [],
  Size size = const Size(800, 900),
  double topPadding = 0,
  bool passInitialCenter = true,
  ForegroundPositionStream Function()? positionStreamOverride,
  TrailFilterNotifier Function()? trailFilterOverride,
}) async {
  mpi.MapLibrePlatform.instance = _FakePlatform();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = FakeViewPadding(top: topPadding);
  tester.view.viewPadding = FakeViewPadding(top: topPadding);
  addTearDown(tester.view.reset);
  _ignoreForeignOverflow();

  final container = ProviderContainer(
    overrides: [
      authProvider.overrideWith(_StubAuth.new),
      onlineStatusProvider.overrideWith(_StubOnline.new),
      settingsProvider.overrideWith(_StubSettings.new),
      categoryProvider.overrideWith(_StubCategories.new),
      subcategoryProvider.overrideWith(_StubSubcategories.new),
      trailFilterProvider('map')
          .overrideWith(trailFilterOverride ?? _StubTrailFilter.new),
      mapTrailSearchProvider(
        authorId: null,
        filterId: 'map',
      ).overrideWith(() => trailSearchSpy),
      mapClusterSearchProvider(
        authorId: null,
        filterId: 'map',
      ).overrideWith(() => clusterSearchSpy),
      mapStyleJsonProvider.overrideWith((ref) => '{}'),
      foregroundPositionStreamProvider.overrideWith(
        positionStreamOverride ?? _StubPositionStream.new,
      ),
      liveLocationProvider.overrideWith((ref) => const Stream.empty()),
      localeProvider.overrideWithValue(const Locale('ro')),
      unitProvider.overrideWithValue('metric'),
      showSalvamontLayerProvider.overrideWithValue(false),
      trailLiveServiceProvider.overrideWithValue(null),
      salvamontDatasetProvider.overrideWith((ref) async => _emptySalvamont),
      ...extraOverrides,
    ].cast(),
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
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
        home: Scaffold(
          body: passInitialCenter
              ? const MapScreen(
                  initialCenter: ml.Geographic(lat: 0.0, lon: 0.0),
                )
              : const MapScreen(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUp(() {
    safeCameraClock = () => TestWidgetsFlutterBinding.instance.clock.now();
  });

  tearDown(() {
    safeCameraClock = DateTime.now;
    cameraReadyProbe = defaultCameraReadyProbe;
  });

  group('P11 — MapScreen sheet-gated list search + marker fallback', () {
    testWidgets(
      'camera move with sheet at peek fires 0 list requests; opening sheet triggers 1 list request',
      (tester) async {
        final trailSearchSpy = _SpyMapTrailSearch();
        final clusterSearchSpy = _SpyMapClusterSearch();

        await _pumpMapScreen(
          tester,
          trailSearchSpy: trailSearchSpy,
          clusterSearchSpy: clusterSearchSpy,
        );

        final sheetList = find.descendant(
          of: find.byKey(const ValueKey('trail_sheet')),
          matching: find.byType(ListView),
        );

        // Collapse sheet from initial medium size down to peek.
        await tester.drag(sheetList, const Offset(0, 500));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(sheetList).dy, greaterThan(700));

        trailSearchSpy.searchCalls = 0;
        clusterSearchSpy.searchCalls = 0;

        // Camera move while sheet is at peek -> cluster search runs, list search does NOT.
        _FakeMapState.current!.emitCameraIdle(
          const ml.MapCamera(
            center: ml.Geographic(lat: 1.0, lon: 1.0),
            zoom: 13.0,
            bearing: 0,
            pitch: 0,
          ),
          ml.LngLatBounds(
            longitudeWest: 0.5,
            latitudeSouth: 0.5,
            longitudeEast: 1.5,
            latitudeNorth: 1.5,
          ),
        );
        await tester.pump();

        expect(clusterSearchSpy.searchCalls, 1);
        expect(trailSearchSpy.searchCalls, 0);

        // Open sheet from peek -> triggers 1 list search for the visible region.
        await tester.drag(sheetList, const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(sheetList).dy, lessThan(600));

        expect(trailSearchSpy.searchCalls, 1);
      },
    );

    testWidgets(
      'tapping unclustered marker while sheet is at peek loads trail by id via trailProvider',
      (tester) async {
        final trailSearchSpy = _SpyMapTrailSearch();
        final clusterSearchSpy = _SpyMapClusterSearch(
          features: [
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [0.0, 0.0],
              },
              'properties': {
                'id': 'trail-peek-1',
                'point_count': 1,
                'category_icon': '',
                'subcategory_id': '',
              },
            },
          ],
        );
        final trailSpy = _SpyTrailNotifier(
          Trail.empty().copyWith(
            id: 'trail-peek-1',
            name: 'Creasta Peek',
            distance: 5400,
            elevationGain: 320,
            duration: 5400,
            lat: 0.0,
            lon: 0.0,
            syncState: TrailSyncState.synced,
          ),
        );

        await _pumpMapScreen(
          tester,
          trailSearchSpy: trailSearchSpy,
          clusterSearchSpy: clusterSearchSpy,
          extraOverrides: [
            trailProvider('trail-peek-1').overrideWith(() => trailSpy),
            trailPolylineProvider('trail-peek-1')
                .overrideWith((ref) async => null),
          ],
        );

        // Collapse sheet to peek so list search has no results for this area.
        final sheetList = find.descendant(
          of: find.byKey(const ValueKey('trail_sheet')),
          matching: find.byType(ListView),
        );
        await tester.drag(sheetList, const Offset(0, 500));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(sheetList).dy, greaterThan(700));

        final marker = find.byType(MapMarkerGestures);
        expect(marker, findsOneWidget);

        await tester.tap(marker);
        await tester.pumpAndSettle();

        expect(trailSpy.loads, 1);
        expect(
          find.byKey(const ValueKey('selected-trail-map-card')),
          findsOneWidget,
        );
        expect(find.text('Creasta Peek'), findsOneWidget);
      },
    );
  });

  group('D1 — SOS stays reachable on a small phone', () {
    const small = Size(375, 667);

    testWidgets('SOS is hit-testable with the sheet at medium', (tester) async {
      await _pumpMapScreen(
        tester,
        trailSearchSpy: _SpyMapTrailSearch(),
        clusterSearchSpy: _SpyMapClusterSearch(),
        size: small,
        topPadding: 20,
      );
      expect(_fullyHittable(tester, find.byType(SosFloatingButton)), isTrue);
    });

    testWidgets('SOS is hit-testable with a trail card selected', (
      tester,
    ) async {
      final trailSpy = _SpyTrailNotifier(
        Trail.empty().copyWith(
          id: 'trail-sos-1',
          name: 'Creasta SOS',
          distance: 5400,
          elevationGain: 320,
          duration: 5400,
          lat: 0.0,
          lon: 0.0,
          syncState: TrailSyncState.synced,
        ),
      );
      await _pumpMapScreen(
        tester,
        trailSearchSpy: _SpyMapTrailSearch(),
        clusterSearchSpy: _SpyMapClusterSearch(
          features: [
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [0.0, 0.0],
              },
              'properties': {
                'id': 'trail-sos-1',
                'point_count': 1,
                'category_icon': '',
                'subcategory_id': '',
              },
            },
          ],
        ),
        extraOverrides: [
          trailProvider('trail-sos-1').overrideWith(() => trailSpy),
          trailPolylineProvider('trail-sos-1')
              .overrideWith((ref) async => null),
        ],
        size: small,
        topPadding: 20,
      );
      final sheetList = find.descendant(
        of: find.byKey(const ValueKey('trail_sheet')),
        matching: find.byType(ListView),
      );
      await tester.drag(sheetList, const Offset(0, 500));
      await tester.pumpAndSettle();
      tester.widget<MapMarkerGestures>(find.byType(MapMarkerGestures)).onTap!();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('selected-trail-map-card')),
        findsOneWidget,
      );
      expect(_fullyHittable(tester, find.byType(SosFloatingButton)), isTrue);
      final sos = tester.getRect(find.byType(SosFloatingButton));
      final card = tester.getRect(
        find.byKey(const ValueKey('selected-trail-map-card')),
      );
      expect(sos.overlaps(card), isFalse);
    });
  });

  group('D1 — nearest target and cluster taps', () {
    testWidgets('without GPS the nearest target falls back to the map centre', (
      tester,
    ) async {
      final spy = _SpyMapTrailSearch();
      await _pumpMapScreen(
        tester,
        trailSearchSpy: spy,
        clusterSearchSpy: _SpyMapClusterSearch(),
      );
      _FakeMapState.current!.emitCameraIdle(
        const ml.MapCamera(
          center: ml.Geographic(lat: 1.0, lon: 1.0),
          zoom: 13.0,
          bearing: 0,
          pitch: 0,
        ),
        ml.LngLatBounds(
          longitudeWest: 0.5,
          latitudeSouth: 0.5,
          longitudeEast: 1.5,
          latitudeNorth: 1.5,
        ),
      );
      await tester.pump();
      expect(spy.searchCalls, greaterThan(0));
      expect(spy.lastNearestTo, isNotNull);
      expect(spy.lastNearestTo!.lat, 1.0);
      expect(spy.lastNearestTo!.lon, 1.0);
    });

    testWidgets('tapping a small cluster clears a selected trail card', (
      tester,
    ) async {
      final trailSpy = _SpyTrailNotifier(
        Trail.empty().copyWith(
          id: 'trail-cl-1',
          name: 'Creasta Cluster',
          distance: 5400,
          elevationGain: 320,
          duration: 5400,
          lat: 0.0,
          lon: 0.0,
          syncState: TrailSyncState.synced,
        ),
      );
      await _pumpMapScreen(
        tester,
        trailSearchSpy: _SpyMapTrailSearch(),
        clusterSearchSpy: _SpyMapClusterSearch(
          features: [
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [0.0, 0.0],
              },
              'properties': {
                'id': 'trail-cl-1',
                'point_count': 1,
                'category_icon': '',
                'subcategory_id': '',
              },
            },
          ],
        ),
        extraOverrides: [
          trailProvider('trail-cl-1').overrideWith(() => trailSpy),
          trailPolylineProvider('trail-cl-1').overrideWith((ref) async => null),
        ],
        size: const Size(375, 667),
        topPadding: 20,
      );
      final sheetList = find.descendant(
        of: find.byKey(const ValueKey('trail_sheet')),
        matching: find.byType(ListView),
      );
      await tester.drag(sheetList, const Offset(0, 500));
      await tester.pumpAndSettle();
      tester.widget<MapMarkerGestures>(find.byType(MapMarkerGestures)).onTap!();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('selected-trail-map-card')),
        findsOneWidget,
      );

      _FakeMapState.clusterHits = const [
        ml.RenderedFeature(id: 1, properties: {'point_count': 5}),
      ];
      addTearDown(() => _FakeMapState.clusterHits = const []);
      _FakeMapState.current!.widget.onEvent?.call(
        const ml.MapEventClick(
          point: ml.Geographic(lat: 0, lon: 0),
          screenPoint: Offset(10, 10),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('selected-trail-map-card')),
        findsNothing,
      );
    });
  });

  group('Wave E — Explore double-tap x2, Romania bounds, selected TrailLayer', () {
    testWidgets(
      'MapEventDoubleClick steps camera zoom by 2 levels with Romania bounds',
      (tester) async {
        await _pumpMapScreen(
          tester,
          trailSearchSpy: _SpyMapTrailSearch(),
          clusterSearchSpy: _SpyMapClusterSearch(),
        );

        final fakeMap = _FakeMapState.current!;
        expect(fakeMap.widget.options.minZoom, 5);
        expect(fakeMap.widget.options.maxBounds, isNotNull);

        fakeMap.controller.lastAnimatedZoom = null;
        await tester.pump(kSafeCameraSettle);
        fakeMap.widget.onEvent?.call(
          const ml.MapEventDoubleClick(
            point: ml.Geographic(lat: 45.5, lon: 25.5),
            screenPoint: Offset(200, 200),
          ),
        );
        await tester.pump(kSafeCameraSettle);
        expect(fakeMap.controller.lastAnimatedZoom, 14);
      },
    );

    testWidgets(
      'selecting a trail draws native explore-trail layers and endpoint markers',
      (tester) async {
        final trailSpy = _SpyTrailNotifier(
          Trail.empty().copyWith(
            id: 'trail-line-1',
            name: 'Creasta Line',
            distance: 5400,
            elevationGain: 320,
            duration: 5400,
            lat: 0.0,
            lon: 0.0,
            syncState: TrailSyncState.synced,
          ),
        );
        const pts = [
          ml.Geographic(lat: 45.585, lon: 24.6407),
          ml.Geographic(lat: 45.6006, lon: 24.6521),
        ];

        await _pumpMapScreen(
          tester,
          trailSearchSpy: _SpyMapTrailSearch(),
          clusterSearchSpy: _SpyMapClusterSearch(
            features: [
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'Point',
                  'coordinates': [0.0, 0.0],
                },
                'properties': {
                  'id': 'trail-line-1',
                  'point_count': 1,
                  'category_icon': '',
                  'subcategory_id': '',
                },
              },
            ],
          ),
          extraOverrides: [
            trailProvider('trail-line-1').overrideWith(() => trailSpy),
            trailPolylineProvider('trail-line-1')
                .overrideWith((ref) async => pts),
          ],
        );

        final sheetList = find.descendant(
          of: find.byKey(const ValueKey('trail_sheet')),
          matching: find.byType(ListView),
        );
        await tester.drag(sheetList, const Offset(0, 500));
        await tester.pumpAndSettle();

        tester
            .widget<MapMarkerGestures>(find.byType(MapMarkerGestures))
            .onTap!();
        await tester.pumpAndSettle();

        final style = _FakeMapState.current!.fakeStyle;
        expect(
          style.addedLayers,
          containsAll([
            'explore-trail-casing',
            'explore-trail-route',
            'explore-trail-arrows',
          ]),
        );
        expect(
          find.byKey(const ValueKey('explore-trail-start')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('explore-trail-end')), findsOneWidget);
      },
    );
  });

  group('VF2-1 — Listă expansion, filter swap, and hint spacing', () {
    testWidgets(
      'tapping Listă expands sheet to B03 list, hides SOS & Record, swaps Layers->Filter, and shows Hartă pill',
      (tester) async {
        await _pumpMapScreen(
          tester,
          trailSearchSpy: _SpyMapTrailSearch(),
          clusterSearchSpy: _SpyMapClusterSearch(),
        );

        expect(find.byType(MapZoomButtons), findsNothing);
        expect(find.byType(HiikoMapScalebar), findsNothing);
        expect(find.byKey(const ValueKey('map-screen-layers-btn')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-screen-record-btn')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('map-sheet-list-btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('map-top-filter-btn')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('map-return-to-map-btn')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('map-screen-record-btn')), findsNothing);
      },
    );

    testWidgets('satellite zoom hint mounts cleanly without MapZoomButtons or scalebar', (
      tester,
    ) async {
      await _pumpMapScreen(
        tester,
        trailSearchSpy: _SpyMapTrailSearch(),
        clusterSearchSpy: _SpyMapClusterSearch(),
        extraOverrides: [
          localSettingsProvider.overrideWith(
            () => _StubLocalSettings(
              LocalSettingsEntity(mapOverlaysJson: '{"snowCover":true}'),
            ),
          ),
        ],
      );

      expect(find.byType(HiikoMapScalebar), findsNothing);
      expect(find.byType(MapZoomButtons), findsNothing);
      expect(find.byType(SatelliteZoomHint), findsOneWidget);
      expect(tester.getRect(find.byType(SatelliteZoomHint)).isEmpty, isFalse);
    });
  });

  group('Task A4 — Romania GPS bounds gate and isLoop active filter count', () {
    testWidgets(
      'GPS seed fix outside Romania (52.52, 13.40) does not move camera and keeps country view',
      (tester) async {
        final gpsCtrl = StreamController<LocationMarkerPosition?>.broadcast();
        addTearDown(gpsCtrl.close);

        await _pumpMapScreen(
          tester,
          trailSearchSpy: _SpyMapTrailSearch(),
          clusterSearchSpy: _SpyMapClusterSearch(),
          passInitialCenter: false,
          positionStreamOverride: () => _StreamPositionProvider(gpsCtrl.stream),
        );

        final fakeMap = _FakeMapState.current!;
        expect(
          fakeMap.widget.options.initCenter,
          const ml.Geographic(lat: 45.9, lon: 25.0),
        );
        expect(fakeMap.widget.options.initZoom, 6.5);

        gpsCtrl.add(
          const LocationMarkerPosition(
            latitude: 52.52,
            longitude: 13.40,
            accuracy: 10,
          ),
        );
        await tester.pump();

        expect(fakeMap.controller.lastAnimatedZoom, isNull);
        expect(
          fakeMap.widget.options.initCenter,
          const ml.Geographic(lat: 45.9, lon: 25.0),
        );
        expect(fakeMap.widget.options.initZoom, 6.5);
      },
    );

    for (final entry in {
      TargetPlatform.iOS: true,
      TargetPlatform.android: false,
    }.entries) {
      testWidgets(
        'saved Explore camera at 47.5 N, 19.1 E is ${entry.value ? 'kept' : 'discarded'} on ${entry.key.name}',
        (tester) async {
          debugDefaultTargetPlatformOverride = entry.key;
          try {
            await _pumpMapScreen(
              tester,
              trailSearchSpy: _SpyMapTrailSearch(),
              clusterSearchSpy: _SpyMapClusterSearch(),
              passInitialCenter: false,
              extraOverrides: [
                mapCameraProvider.overrideWith(
                  () => _SavedCamera(
                    const MapCameraState(
                      center: ml.Geographic(lat: 47.5, lon: 19.1),
                      zoom: 9,
                    ),
                  ),
                ),
              ],
            );

            // The map is created fresh in this test, so its init options are
            // the camera MapScreen chose on its first build.
            final options = _FakeMapState.current!.widget.options;
            if (entry.value) {
              expect(
                options.initCenter,
                const ml.Geographic(lat: 47.5, lon: 19.1),
              );
              expect(options.initZoom, 9);
            } else {
              expect(
                options.initCenter,
                const ml.Geographic(lat: 45.9, lon: 25.0),
              );
              expect(options.initZoom, 6.5);
            }
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        },
      );
    }

    testWidgets(
      'GPS seed fix inside Romania (45.44, 25.45) animates camera to zoom 13',
      (tester) async {
        final gpsCtrl = StreamController<LocationMarkerPosition?>.broadcast();
        addTearDown(gpsCtrl.close);

        await _pumpMapScreen(
          tester,
          trailSearchSpy: _SpyMapTrailSearch(),
          clusterSearchSpy: _SpyMapClusterSearch(),
          passInitialCenter: false,
          positionStreamOverride: () => _StreamPositionProvider(gpsCtrl.stream),
        );

        final fakeMap = _FakeMapState.current!;
        gpsCtrl.add(
          const LocationMarkerPosition(
            latitude: 45.44,
            longitude: 25.45,
            accuracy: 10,
          ),
        );
        await tester.pump(kSafeCameraSettle);

        expect(fakeMap.controller.lastAnimatedZoom, 13.0);
      },
    );

    testWidgets('_countActiveFilters counts isLoop in filter badge', (
      tester,
    ) async {
      await _pumpMapScreen(
        tester,
        trailSearchSpy: _SpyMapTrailSearch(),
        clusterSearchSpy: _SpyMapClusterSearch(),
        trailFilterOverride: () =>
            _CustomTrailFilter((def) => def.copyWith(isLoop: true)),
      );

      await tester.tap(find.byKey(const ValueKey('map-sheet-list-btn')));
      await tester.pumpAndSettle();

      final filterStack = find
          .ancestor(
            of: find.byKey(const ValueKey('map-top-filter-btn')),
            matching: find.byType(Stack),
          )
          .first;
      expect(
        find.descendant(of: filterStack, matching: find.text('1')),
        findsOneWidget,
      );
    });
  });
}
