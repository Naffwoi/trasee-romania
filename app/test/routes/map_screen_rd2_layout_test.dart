// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/map/center_on_location_button.dart';
import 'package:hiiko/components/map/explore_quick_chips.dart';
import 'package:hiiko/components/map/map_marker_gestures.dart';
import 'package:hiiko/components/map/map_ui_controls.dart';
import 'package:hiiko/components/map/map_zoom_buttons.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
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
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/trail/nearby_sort.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

import '../components/map/map_test_harness.dart';

class _CapturingStyle extends ml.StyleController {
  final addedLayers = <ml.StyleLayer>[];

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
    addedLayers.add(layer);
  }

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
  static _FakeMapState? current;

  final fakeStyle = _CapturingStyle();
  final controller = FakeMapController();
  final visibleBounds = ml.LngLatBounds(
    longitudeWest: 25.0,
    latitudeSouth: 45.0,
    longitudeEast: 26.0,
    latitudeNorth: 46.0,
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
  }) async {}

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

class _StubMapTrailSearch extends MapTrailSearch {
  _StubMapTrailSearch([this._trails = const []]);
  final List<TrailSearchResult> _trails;

  @override
  Future<List<TrailSearchResult>> build({
    String? authorId,
    required String filterId,
  }) async => _trails;

  @override
  void searchInBounds(ml.LngLatBounds bounds, {TrailFilter? passedFilter}) {}
}

class _StubMapClusterSearch extends MapClusterSearch {
  _StubMapClusterSearch([this._features = const []]);
  final List<Map<String, dynamic>> _features;

  @override
  Future<Map<String, dynamic>> build({
    String? authorId,
    required String filterId,
  }) async => <String, dynamic>{
    'type': 'FeatureCollection',
    'features': _features,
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

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

bool _isHitOnTarget(WidgetTester tester, Offset point, RenderObject target) {
  final result = HitTestResult();
  tester.binding.hitTestInView(result, point, tester.view.viewId);
  return result.path.any((entry) => identical(entry.target, target));
}

Future<(ProviderContainer, List<String>)> _pumpMapHome(
  WidgetTester tester, {
  Size size = const Size(375, 667),
  double topPadding = 20,
  double bottomPadding = 84,
  double textScale = 1.0,
  TargetPlatform platform = TargetPlatform.android,
  List<TrailSearchResult> trails = const [],
  List<Map<String, dynamic>> clusterFeatures = const [],
  List<dynamic> extraOverrides = const [],
}) async {
  mpi.MapLibrePlatform.instance = _FakePlatform();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = FakeViewPadding(top: topPadding, bottom: bottomPadding);
  tester.view.viewPadding = FakeViewPadding(
    top: topPadding,
    bottom: bottomPadding,
  );
  addTearDown(tester.view.reset);

  final navigatedRoutes = <String>[];
  final router = GoRouter(
    initialLocation: '/map',
    routes: [
      GoRoute(
        path: '/map',
        builder: (_, _) => const Scaffold(
          body: MapScreen(initialCenter: ml.Geographic(lat: 45.45, lon: 25.45)),
        ),
      ),
      GoRoute(
        path: '/record',
        builder: (_, _) {
          navigatedRoutes.add('/record');
          return const Scaffold(body: Text('Record'));
        },
      ),
      GoRoute(
        path: '/profile',
        builder: (_, _) {
          navigatedRoutes.add('/profile');
          return const Scaffold(body: Text('Profile'));
        },
      ),
      GoRoute(
        path: '/search',
        builder: (_, _) {
          navigatedRoutes.add('/search');
          return const Scaffold(body: Text('Search'));
        },
      ),
      GoRoute(
        path: '/trail/filter',
        builder: (_, _) {
          navigatedRoutes.add('/trail/filter');
          return const Scaffold(body: Text('Filter'));
        },
      ),
    ],
  );
  addTearDown(router.dispose);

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
      ).overrideWith(() => _StubMapTrailSearch(trails)),
      mapClusterSearchProvider(
        authorId: null,
        filterId: 'map',
      ).overrideWith(() => _StubMapClusterSearch(clusterFeatures)),
      mapStyleJsonProvider.overrideWith((ref) => '{}'),
      foregroundPositionStreamProvider.overrideWith(_StubPositionStream.new),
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
      child: MaterialApp.router(
        theme: AppTheme.lightTheme.copyWith(platform: platform),
        routerConfig: router,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ro'),
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container, navigatedRoutes);
}

void main() {
  setUp(() {
    safeCameraClock = () => TestWidgetsFlutterBinding.instance.clock.now();
  });

  tearDown(() {
    safeCameraClock = DateTime.now;
    cameraReadyProbe = defaultCameraReadyProbe;
  });

  group('VF2-1 — Map Home layout, glass rule, zero overlap, hit-testing', () {
    testWidgets(
      '375x667 with capsule padding: zero overlap across search, layers, chips, Record pill, MyLocation, SOS, sheet, and capsule; removes zoom box, scale bar, and profile button',
      (tester) async {
        const capsuleHeight = 84.0;
        final (container, navigated) = await _pumpMapHome(
          tester,
          size: const Size(375, 667),
          topPadding: 20,
          bottomPadding: capsuleHeight,
          platform: TargetPlatform.android,
        );

        expect(tester.takeException(), isNull);
        // Android MapLibre glass rule: zero BackdropFilter over the map.
        expect(find.byType(BackdropFilter), findsNothing);

        // Removed chrome from VF2-1 canvas: profile, zoom box, scale bar.
        expect(find.byKey(const ValueKey('map-top-profile-btn')), findsNothing);
        expect(find.byType(MapZoomButtons), findsNothing);
        expect(find.byType(HiikoMapScalebar), findsNothing);

        // Top search pill, circular Straturi button, chips directly below.
        final searchFinder = find.byKey(const ValueKey('map-top-search-pill'));
        final layersFinder = find.byKey(const ValueKey('map-screen-layers-btn'));
        final chipsFinder = find.byType(ExploreQuickChips);
        final firstChipFinder = find.byKey(
          const ValueKey('explore-chip-near-me'),
        );

        expect(searchFinder, findsOneWidget);
        expect(layersFinder, findsOneWidget);
        expect(chipsFinder, findsOneWidget);
        expect(firstChipFinder, findsOneWidget);

        // Bottom controls: dark Record pill (left), locate + SOS (right).
        final locFinder = find.byType(CenterOnLocationButton);
        final recordFinder = find.byKey(const ValueKey('map-screen-record-btn'));
        final sosFinder = find.byType(SosFloatingButton);

        expect(locFinder, findsOneWidget);
        expect(recordFinder, findsOneWidget);
        expect(sosFinder, findsOneWidget);

        for (final f in [layersFinder, recordFinder]) {
          final r = tester.getRect(f);
          expect(r.width, greaterThanOrEqualTo(48));
          expect(r.height, greaterThanOrEqualTo(48));
        }

        // Bottom sheet peeking above capsule with "N trasee în zonă" + "Listă".
        expect(find.text('0 trasee în zonă'), findsOneWidget);
        expect(find.byKey(const ValueKey('map-sheet-list-btn')), findsOneWidget);
        final sheetListFinder = find.descendant(
          of: find.byKey(const ValueKey('trail_sheet')),
          matching: find.byType(ListView),
        );

        final searchRect = tester.getRect(searchFinder);
        final layersRect = tester.getRect(layersFinder);
        final chipsRect = tester.getRect(chipsFinder);
        final locRect = tester.getRect(locFinder);
        final recordRect = tester.getRect(recordFinder);
        final sosRect = tester.getRect(sosFinder);
        final sheetRect = tester.getRect(sheetListFinder);
        const capsuleRect = Rect.fromLTWH(
          0,
          667 - capsuleHeight,
          375,
          capsuleHeight,
        );

        // Chips directly below search pill.
        expect(chipsRect.top, greaterThanOrEqualTo(searchRect.bottom));
        // Sheet top peeks above the floating dark capsule.
        expect(sheetRect.top, lessThan(capsuleRect.top));
        // Record pill bottom-left above sheet; SOS bottom-right above sheet.
        expect(recordRect.left, lessThan(40));
        expect(recordRect.bottom, lessThanOrEqualTo(sheetRect.top));
        expect(sosRect.center.dx, greaterThan(375 / 2));
        expect(sosRect.bottom, lessThanOrEqualTo(sheetRect.top));
        expect(locRect.bottom, lessThanOrEqualTo(sosRect.top));

        // Pairwise zero overlap across all regions.
        final regions = <String, Rect>{
          'search': searchRect,
          'layers': layersRect,
          'chips': chipsRect,
          'my-location': locRect,
          'record': recordRect,
          'sos': sosRect,
          'sheet-peek-visible': Rect.fromLTRB(
            sheetRect.left,
            sheetRect.top,
            sheetRect.right,
            capsuleRect.top,
          ),
          'capsule': capsuleRect,
        };
        final names = regions.keys.toList();
        for (var i = 0; i < names.length; i++) {
          for (var j = i + 1; j < names.length; j++) {
            expect(
              regions[names[i]]!.overlaps(regions[names[j]]!),
              isFalse,
              reason:
                  '${names[i]} (${regions[names[i]]}) overlapped ${names[j]} (${regions[names[j]]})',
            );
          }
        }

        // Hit-test Record button, first quick chip, Layers button, and SOS button.
        expect(
          _isHitOnTarget(
            tester,
            recordRect.center,
            tester.renderObject(recordFinder),
          ),
          isTrue,
        );
        expect(
          _isHitOnTarget(
            tester,
            tester.getRect(firstChipFinder).center,
            tester.renderObject(firstChipFinder),
          ),
          isTrue,
        );
        expect(
          _isHitOnTarget(tester, sosRect.center, tester.renderObject(sosFinder)),
          isTrue,
        );

        // Tap first chip -> toggles exploreNearMeProvider.
        expect(container.read(exploreNearMeProvider), isTrue);
        await tester.tap(firstChipFinder);
        await tester.pump();
        expect(container.read(exploreNearMeProvider), isFalse);

        // Tap Record -> pushes /record.
        await tester.tap(recordFinder);
        await tester.pumpAndSettle();
        expect(navigated, contains('/record'));
      },
    );

    testWidgets('no RenderFlex overflow at Size(320, 568) with textScale 1.3', (
      tester,
    ) async {
      await _pumpMapHome(
        tester,
        size: const Size(320, 568),
        topPadding: 0,
        bottomPadding: 0,
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('RD2-5 — Selected trail polyline (#1F5A4E) & multi-trail pager', () {
    testWidgets(
      'selected trail draws white casing + #1F5A4E line and overlapping markers open "1 din 2" pager',
      (tester) async {
        final t1 = Trail.empty().copyWith(
          id: 'overlap-1',
          name: 'Valea Cerbului',
          distance: 12400,
          elevationGain: 1420,
          duration: 22200,
          difficulty: TrailDifficulty.difficult,
          ratingAvg: 4.8,
          lat: 0.0,
          lon: 0.0,
          syncState: TrailSyncState.synced,
        );
        final t2 = Trail.empty().copyWith(
          id: 'overlap-2',
          name: 'Cabana Babele',
          distance: 8100,
          elevationGain: 950,
          duration: 14400,
          difficulty: TrailDifficulty.moderate,
          ratingAvg: 4.6,
          lat: 0.0001,
          lon: 0.0001,
          syncState: TrailSyncState.synced,
        );
        const pts1 = [
          ml.Geographic(lat: 45.41, lon: 25.53),
          ml.Geographic(lat: 45.44, lon: 25.46),
        ];
        const pts2 = [
          ml.Geographic(lat: 45.41, lon: 25.53),
          ml.Geographic(lat: 45.40, lon: 25.47),
        ];

        await _pumpMapHome(
          tester,
          size: const Size(375, 667),
          bottomPadding: 84,
          clusterFeatures: [
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [0.0, 0.0],
              },
              'properties': {
                'id': 'overlap-1',
                'point_count': 1,
                'category_icon': '',
                'subcategory_id': '',
              },
            },
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [0.0001, 0.0001],
              },
              'properties': {
                'id': 'overlap-2',
                'point_count': 1,
                'category_icon': '',
                'subcategory_id': '',
              },
            },
          ],
          extraOverrides: [
            trailProvider('overlap-1').overrideWith(() => _StubTrailNotifier(t1)),
            trailProvider('overlap-2').overrideWith(() => _StubTrailNotifier(t2)),
            trailPolylineProvider('overlap-1').overrideWith((_) async => pts1),
            trailPolylineProvider('overlap-2').overrideWith((_) async => pts2),
          ],
        );

        final sheetList = find.descendant(
          of: find.byKey(const ValueKey('trail_sheet')),
          matching: find.byType(ListView),
        );
        await tester.drag(sheetList, const Offset(0, 500));
        await tester.pumpAndSettle();

        final markers = find.byType(MapMarkerGestures);
        expect(markers, findsNWidgets(2));
        tester.widget<MapMarkerGestures>(markers.first).onTap!();
        await tester.pumpAndSettle();

        // Drawn with white casing + HiikoTokens.forest (#1f5a4e) route line.
        final style = _FakeMapState.current!.fakeStyle;
        final casingLayer = style.addedLayers
            .whereType<ml.LineStyleLayer>()
            .lastWhere((l) => l.id == 'explore-trail-casing');
        final routeLayer = style.addedLayers
            .whereType<ml.LineStyleLayer>()
            .lastWhere((l) => l.id == 'explore-trail-route');
        expect(casingLayer.paint['line-color'], '#ffffff');
        expect(routeLayer.paint['line-color'], '#1f5a4e');

        // Card shows "1 din 2" pager and next switches to trail 2.
        expect(find.text('Valea Cerbului'), findsOneWidget);
        expect(find.text('1 din 2'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('selected-trail-pager-next')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Cabana Babele'), findsOneWidget);
        expect(find.text('2 din 2'), findsOneWidget);
      },
    );
  });
}
