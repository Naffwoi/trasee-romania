// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/map/explore_quick_chips.dart';
import 'package:hiiko/components/map/map_marker_gestures.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/category_preference.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/subcategory_preference.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/category_preference_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/subcategory_preference_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_polyline_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/routes/map_screen.dart';
import 'package:hiiko/routes/trail_filter_screen.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/trail/nearby_sort.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

import 'map_test_harness.dart';

class _StubTrailFilter extends TrailFilterNotifier {
  @override
  Future<TrailFilter> build(String filterId) async {
    defaultFilter = buildDefaultTrailFilter(kOfflineTrailFilterValues);
    return defaultFilter;
  }
}

class _StubApi extends Api {
  @override
  Dio build() => Dio(BaseOptions(baseUrl: 'https://example.test'));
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

class _StubCatPrefs extends CategoryPreferenceNotifier {
  @override
  Future<List<CategoryPreference>> build() async => const [];
}

class _StubSubPrefs extends SubcategoryPreferenceNotifier {
  @override
  Future<List<SubcategoryPreference>> build() async => const [];
}

class _StubPositionStream extends ForegroundPositionStream {
  @override
  Stream<LocationMarkerPosition?> build() => const Stream.empty();
  @override
  void acquire() {}
  @override
  void release() {}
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
  _StubMapClusterSearch({this.features = const []});
  final List<Map<String, dynamic>> features;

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
  }) {}
}

class _StubTrailNotifier extends TrailNotifier {
  _StubTrailNotifier(this._trail);
  final Trail _trail;
  @override
  Future<Trail> build(String id) async => _trail;
}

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
  Future<void> updateGeoJsonSource({
    required String id,
    required String data,
  }) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMapState extends mpi.MapLibreMapState {
  final fakeStyle = _FakeStyle();
  final controller = FakeMapController();
  double? lastAnimatedPitch;

  @override
  ml.StyleController? get style => fakeStyle;

  @override
  void initState() {
    super.initState();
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

  @override
  ml.MapCamera getCamera() => camera!;

  @override
  ml.LngLatBounds getVisibleRegion() => ml.LngLatBounds(
    longitudeWest: 25.0,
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
  List<ml.RenderedFeature> featuresAtPoint(
    Offset point, {
    List<String>? layerIds,
  }) => const [];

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
  }) async {
    lastAnimatedPitch = pitch;
  }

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

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: 'Salvamont 0725 826 668',
  services: {},
  points: [],
);

void main() {
  testWidgets(
    'ExploreQuickChips toggles near-me, trainAccessible, difficulty [0], and durationMax',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          trailFilterProvider('map').overrideWith(_StubTrailFilter.new),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailFilterProvider('map').future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ro'),
            home: Scaffold(body: ExploreQuickChips()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Lângă mine (starts active with HiikoTokens.forest fill + white text)
      expect(find.text('Lângă mine'), findsOneWidget);
      final nearMeChip = find.byKey(const ValueKey('explore-chip-near-me'));
      expect(nearMeChip, findsOneWidget);
      expect(container.read(exploreNearMeProvider), isTrue);
      await tester.tap(find.text('Lângă mine'));
      await tester.pump();
      expect(container.read(exploreNearMeProvider), isFalse);

      // Cu trenul
      expect(find.text('Cu trenul'), findsOneWidget);
      expect(
        container.read(trailFilterProvider('map')).value!.trainAccessible,
        isFalse,
      );
      await tester.tap(find.text('Cu trenul'));
      await tester.pump();
      expect(
        container.read(trailFilterProvider('map')).value!.trainAccessible,
        isTrue,
      );
      await tester.tap(find.text('Cu trenul'));
      await tester.pump();
      expect(
        container.read(trailFilterProvider('map')).value!.trainAccessible,
        isFalse,
      );

      // Circuit
      expect(find.byKey(const ValueKey('explore-chip-loop')), findsOneWidget);
      expect(find.text('Circuit'), findsOneWidget);
      expect(
        container.read(trailFilterProvider('map')).value!.isLoop,
        isFalse,
      );
      await tester.tap(find.byKey(const ValueKey('explore-chip-loop')));
      await tester.pump();
      expect(
        container.read(trailFilterProvider('map')).value!.isLoop,
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('explore-chip-loop')));
      await tester.pump();
      expect(
        container.read(trailFilterProvider('map')).value!.isLoop,
        isFalse,
      );

      // Ușor
      expect(find.text('Ușor'), findsOneWidget);
      expect(container.read(trailFilterProvider('map')).value!.difficulty, [
        0,
        1,
        2,
      ]);
      await tester.tap(find.text('Ușor'));
      await tester.pump();
      expect(container.read(trailFilterProvider('map')).value!.difficulty, [0]);
      await tester.tap(find.text('Ușor'));
      await tester.pump();
      expect(container.read(trailFilterProvider('map')).value!.difficulty, [
        0,
        1,
        2,
      ]);

      // Sub 4 ore
      expect(find.text('Sub 4 ore'), findsOneWidget);
      expect(
        container.read(trailFilterProvider('map')).value!.durationMax,
        isNull,
      );
      await tester.tap(find.text('Sub 4 ore'));
      await tester.pump();
      expect(
        container.read(trailFilterProvider('map')).value!.durationMax,
        14400,
      );
      await tester.tap(find.text('Sub 4 ore'));
      await tester.pump();
      expect(
        container.read(trailFilterProvider('map')).value!.durationMax,
        isNull,
      );
    },
  );

  testWidgets(
    'MapScreen Explore Home: top search/filter, active group pill, 3D toggle, and SOS stays fixed on card selection',
    (tester) async {
      mpi.MapLibrePlatform.instance = _FakePlatform();
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(_StubApi.new),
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
          ).overrideWith(
            () => _StubMapClusterSearch(
              features: [
                {
                  'type': 'Feature',
                  'geometry': {
                    'type': 'Point',
                    'coordinates': [0.0, 0.0],
                  },
                  'properties': {
                    'id': 'trail-card-1',
                    'point_count': 1,
                    'category_icon': '',
                    'subcategory_id': '',
                  },
                },
              ],
            ),
          ),
          mapStyleJsonProvider.overrideWith((ref) => '{}'),
          foregroundPositionStreamProvider.overrideWith(
            _StubPositionStream.new,
          ),
          liveLocationProvider.overrideWith((ref) => const Stream.empty()),
          localeProvider.overrideWithValue(const Locale('ro')),
          unitProvider.overrideWithValue('metric'),
          showSalvamontLayerProvider.overrideWithValue(false),
          trailLiveServiceProvider.overrideWithValue(null),
          salvamontDatasetProvider.overrideWith((ref) async => _emptySalvamont),
          trailProvider('trail-card-1').overrideWith(
            () => _StubTrailNotifier(
              Trail.empty().copyWith(
                id: 'trail-card-1',
                name: 'Caraiman',
                distance: 6500,
                elevationGain: 450,
                duration: 7200,
                lat: 0.0,
                lon: 0.0,
                syncState: TrailSyncState.synced,
              ),
            ),
          ),
          trailPolylineProvider(
            'trail-card-1',
          ).overrideWith((ref) async => null),
        ],
      );
      addTearDown(container.dispose);

      container.read(mapTrailSearchTotalProvider.notifier).set(14);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ro'),
            home: Scaffold(
              body: MapScreen(initialCenter: ml.Geographic(lat: 0.0, lon: 0.0)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Top bar: search hint + Straturi button; no top-right profile or Grup button.
      expect(find.text('Unde mergi azi?'), findsOneWidget);
      expect(find.byKey(const ValueKey('map-screen-layers-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('map-top-profile-btn')), findsNothing);
      expect(find.byKey(const ValueKey('map-top-group-btn')), findsNothing);
      expect(find.text('14 trasee în zonă'), findsOneWidget);
      expect(find.byKey(const ValueKey('map-sheet-list-btn')), findsOneWidget);

      // Active group pill appears only when group session is active.
      expect(find.byKey(const ValueKey('map-active-group-pill')), findsNothing);
      container.read(globalGroupSessionProvider.notifier).syncExternalSession(
            const GroupSessionModel(
              code: 'BUCEGI',
              selfMemberId: 'm1',
              members: [],
            ),
          );
      await tester.pump();
      expect(find.text('Grupul tău · BUCEGI'), findsOneWidget);

      // Toggling 3D via map3dProvider shows Map3dHint.
      expect(container.read(map3dProvider), isFalse);
      container.read(map3dProvider.notifier).toggle();
      await tester.pump();
      expect(container.read(map3dProvider), isTrue);
      expect(find.byKey(const ValueKey('map-3d-hint-chip')), findsOneWidget);
      // Let Map3dHint's 4s auto-hide timer complete cleanly.
      await tester.pump(const Duration(seconds: 5));

      // SOS stays bottom-right above selected card when selecting a trail marker.
      final sosBefore = tester.getRect(find.byType(SosFloatingButton));
      expect(sosBefore.center.dx, greaterThan(400));
      final sheetList = find.descendant(
        of: find.byKey(const ValueKey('trail_sheet')),
        matching: find.byType(ListView),
      );
      await tester.drag(sheetList, const Offset(0, 500));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(MapMarkerGestures));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('selected-trail-map-card')),
        findsOneWidget,
      );
      final sosAfter = tester.getRect(find.byType(SosFloatingButton));
      final cardRect = tester.getRect(
        find.byKey(const ValueKey('selected-trail-map-card')),
      );
      expect(sosAfter.bottom, lessThanOrEqualTo(cardRect.top));
    },
  );

  testWidgets('TrailFilterScreen shows Sort row at top pushing /trail/sort', (
    tester,
  ) async {
    String? pushedRoute;
    final router = GoRouter(
      initialLocation: '/trail/filter',
      routes: [
        GoRoute(
          path: '/trail/filter',
          builder: (_, _) => const TrailFilterScreen(),
        ),
        GoRoute(
          path: '/trail/sort',
          builder: (_, _) {
            pushedRoute = '/trail/sort';
            return const Scaffold(body: Text('Sort Screen'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          trailFilterProvider('map').overrideWith(_StubTrailFilter.new),
          categoryProvider.overrideWith(_StubCategories.new),
          subcategoryProvider.overrideWith(_StubSubcategories.new),
          categoryPreferenceProvider.overrideWith(_StubCatPrefs.new),
          subcategoryPreferenceProvider.overrideWith(_StubSubPrefs.new),
          unitProvider.overrideWithValue('metric'),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sortRow = find.byKey(const ValueKey('trail-filter-sort-row'));
    expect(sortRow, findsOneWidget);
    await tester.tap(sortRow);
    await tester.pumpAndSettle();
    expect(pushedRoute, '/trail/sort');
  });
}
