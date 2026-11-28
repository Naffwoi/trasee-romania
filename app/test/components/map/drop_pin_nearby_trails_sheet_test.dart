// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart' show Gpx, Trk, Trkseg, Wpt;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/map/drop_pin_nearby_trails_sheet.dart';
import 'package:hiiko/components/route_planner/route_anchor_sheet.dart';
import 'package:hiiko/components/trail/page/trail_stats_row.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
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
import 'package:hiiko/provider/route_anchor_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/routes/map_screen.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart'
    show smartOutdoorPrefsStoreProvider;
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';
import 'package:hiiko/util/trail/trail_time_check.dart';

import 'map_test_harness.dart';

class _MemorySmartOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  _MemorySmartOutdoorPrefsStore([this.stored = const SmartOutdoorPrefs()]);

  SmartOutdoorPrefs stored;

  @override
  Future<SmartOutdoorPrefs> load() async => stored;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    stored = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    final next = transform(stored);
    await save(next);
    return next;
  }
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  _StubTrailLibrary(this._items);

  final List<Trail> _items;

  @override
  List<Trail> build() => _items;
}

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  _StubOnline([this._online = false]);
  final bool _online;

  @override
  bool build() => _online;
}

class _StubTrailSync extends TrailSync {
  @override
  Set<String> build() => const {};
}

class _EmptyRouteAnchors extends RouteAnchors {
  @override
  RouteAnchorsState build() => const RouteAnchorsState(
    anchors: [],
    segments: [],
    autoRoutingEnabled: true,
    travelProfile: 'pedestrian',
    costingOptions: null,
    undoStack: [],
    redoStack: [],
  );
}

class _EmptyCategories extends CategoryNotifier {
  @override
  Future<List<Category>> build() async => const [];
}

class _EmptySubcategories extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

class _StubSettings extends SettingsNotifier {
  @override
  Settings? build() => null;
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
  }) async => const <String, dynamic>{
    'type': 'FeatureCollection',
    'features': <Object>[],
  };

  @override
  void searchInBounds(
    ml.LngLatBounds bounds,
    double zoom, {
    TrailFilter? passedFilter,
  }) {}
}

class _MapFakeStyle extends ml.StyleController {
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

class _MapFakeState extends mpi.MapLibreMapState {
  static _MapFakeState? current;
  final fakeStyle = _MapFakeStyle();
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
    camera = const ml.MapCamera(
      center: ml.Geographic(lon: 25.53, lat: 45.41),
      zoom: 12,
      bearing: 0,
      pitch: 0,
    );
    isInitialized = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onMapCreated?.call(this);
      widget.onStyleLoaded?.call(fakeStyle);
    });
  }

  void emitClick(ml.Geographic point) {
    widget.onEvent?.call(
      ml.MapEventClick(point: point, screenPoint: const Offset(400, 450)),
    );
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MapFakePlatform extends mpi.MapLibrePlatform {
  @override
  mpi.MapLibreMapState createWidgetState() => _MapFakeState();
}

// Reference pin near Bușteni: 45.4100, 25.5300.
// 1 deg latitude ≈ 111.19 km:
// - 1.8 km north: +0.01619 deg -> 45.42619
// - 4.2 km north: +0.03777 deg -> 45.44777
// - 9.5 km north: +0.08544 deg -> 45.49544
const _pin = ml.Geographic(lat: 45.4100, lon: 25.5300);

Trail _makeTrail({
  required String id,
  required String name,
  required double lat,
  required double lon,
  double distance = 8200,
  double elevationGain = 540,
  double duration = 7200, // 2 h at moderate pace
  bool trainAccessible = false,
  double railStationDistanceM = 0,
  TrailDifficulty? difficulty = TrailDifficulty.moderate,
  Gpx? gpx,
  Category? category,
}) {
  final now = DateTime.utc(2026, 11, 20);
  return Trail(
    id: id,
    name: name,
    lat: lat,
    lon: lon,
    distance: distance,
    elevationGain: elevationGain,
    elevationLoss: elevationGain,
    duration: duration,
    difficulty: difficulty,
    trainAccessible: trainAccessible,
    railStationDistanceM: railStationDistanceM,
    created: now,
    updated: now,
    syncState: TrailSyncState.synced,
    expand: TrailExpand(gpx: gpx, category: category),
  );
}

Gpx _bucegiGpx() {
  final gpx = Gpx();
  gpx.trks = [
    Trk(
      trksegs: [
        Trkseg(
          trkpts: [
            Wpt(lat: 45.4100, lon: 25.5300, ele: 900),
            Wpt(lat: 45.4250, lon: 25.5150, ele: 1750),
            Wpt(lat: 45.4330, lon: 25.5050, ele: 2505),
          ],
        ),
      ],
    ),
  ];
  return gpx;
}

Widget _wrapSheet({
  required Widget child,
  required List<Trail> libraryTrails,
  _MemorySmartOutdoorPrefsStore? prefsStore,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      trailLibraryProvider.overrideWith(() => _StubTrailLibrary(libraryTrails)),
      unitProvider.overrideWithValue('metric'),
      smartOutdoorPrefsStoreProvider.overrideWithValue(
        prefsStore ?? _MemorySmartOutdoorPrefsStore(),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('DropPinNearbyTrailsSheet (J4-4)', () {
    testWidgets(
      'filters within 5 km sorted ascending by trailhead distance, and expands to 15 km when 0 trails in 5 km',
      (tester) async {
        final trailNear = _makeTrail(
          id: 't-18',
          name: 'Cascada Urlătoarea',
          lat: 45.42619,
          lon: 25.5300,
          duration: 7200,
        );
        final trailMid = _makeTrail(
          id: 't-42',
          name: 'Cabana Caraiman',
          lat: 45.44777,
          lon: 25.5300,
          duration: 10800,
        );
        final trailFar = _makeTrail(
          id: 't-95',
          name: 'Vârful Omu Nord',
          lat: 45.49544,
          lon: 25.5300,
          duration: 14400,
        );

        await tester.pumpWidget(
          _wrapSheet(
            libraryTrails: [trailFar, trailMid, trailNear],
            child: const DropPinNearbyTrailsSheet(pin: _pin),
          ),
        );
        await tester.pumpAndSettle();

        // Only the 2 trails inside 5 km are displayed, ordered ascending.
        expect(find.text('Cascada Urlătoarea'), findsOneWidget);
        expect(find.text('Cabana Caraiman'), findsOneWidget);
        expect(find.text('Vârful Omu Nord'), findsNothing);

        final nearY = tester.getTopLeft(find.text('Cascada Urlătoarea')).dy;
        final midY = tester.getTopLeft(find.text('Cabana Caraiman')).dy;
        expect(nearY, lessThan(midY));

        // Now mount with only the 9.5 km trail -> 0 in 5 km -> empty state with 15 km button.
        final en = lookupAppLocalizations(const Locale('en'));
        await tester.pumpWidget(
          _wrapSheet(
            libraryTrails: [trailFar],
            child: const DropPinNearbyTrailsSheet(pin: _pin),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(en.mapDropPinEmpty), findsOneWidget);
        expect(
          find.byKey(const ValueKey('drop-pin-expand-15km-btn')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('drop-pin-expand-15km-btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Vârful Omu Nord'), findsOneWidget);
        expect(find.text(en.mapDropPinEmpty), findsNothing);
      },
    );

    testWidgets(
      'displays mapDropPinTrainBadge for trainAccessible or railStationDistanceM <= 3 km and scales duration by fitnessPaceProvider',
      (tester) async {
        final store = _MemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(fitnessPaceLevel: FitnessPaceLevel.relaxed),
        );
        final trailTrain = _makeTrail(
          id: 't-train',
          name: 'Valea Cerbului',
          lat: 45.42619,
          lon: 25.5300,
          duration: 10000, // * 1.28 = 12800 s = 3 h 33 min
          elevationGain: 920,
          trainAccessible: true,
        );
        final trailStationNear = _makeTrail(
          id: 't-station',
          name: 'Poiana Țapului',
          lat: 45.4300,
          lon: 25.5300,
          duration: 5000, // * 1.28 = 6400 s = 1 h 47 min
          elevationGain: 310,
          trainAccessible: false,
          railStationDistanceM: 2400,
        );

        final en = lookupAppLocalizations(const Locale('en'));
        await tester.pumpWidget(
          _wrapSheet(
            prefsStore: store,
            libraryTrails: [trailTrain, trailStationNear],
            child: const DropPinNearbyTrailsSheet(pin: _pin),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(en.mapDropPinTrainBadge), findsNWidgets(2));
        expect(find.textContaining('3 h 33'), findsOneWidget);
        expect(find.textContaining('↑ 920 m'), findsOneWidget);
        expect(find.textContaining('1 h 47'), findsOneWidget);
      },
    );

    testWidgets('tapping a trail calls onTrailTap with that trail', (
      tester,
    ) async {
      final trail = _makeTrail(
        id: 't-tap',
        name: 'Jepii Mici',
        lat: 45.4200,
        lon: 25.5300,
      );
      Trail? tapped;

      await tester.pumpWidget(
        _wrapSheet(
          libraryTrails: [trail],
          child: DropPinNearbyTrailsSheet(
            pin: _pin,
            onTrailTap: (t) => tapped = t,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Jepii Mici'));
      await tester.pumpAndSettle();

      expect(tapped?.id, 't-tap');
    });
  });

  group('Dual-Difficulty Pill & Quick Pace Switcher (J4-4)', () {
    testWidgets(
      'TrailStatsRow & TrailPanel show DualRouteDifficulty badge and live pace switcher updating TrailStatsRow and TrailTimeCard',
      (tester) async {
        final store = _MemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(fitnessPaceLevel: FitnessPaceLevel.moderate),
        );
        final gpx = _bucegiGpx();
        final trail = _makeTrail(
          id: 'trail-dual',
          name: 'Bușteni – Omu',
          lat: 45.4100,
          lon: 25.5300,
          distance: 12000,
          elevationGain: 1600, // E = 12 + 16 = 28 -> F3; ele 2505, grade > 22% -> T4
          duration: 14400, // 4 h at moderate
          difficulty: TrailDifficulty.difficult,
          gpx: gpx,
        );

        final en = lookupAppLocalizations(const Locale('en'));
        final scroll = ScrollController();
        addTearDown(scroll.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
              authProvider.overrideWith(_StubAuth.new),
              unitProvider.overrideWithValue('metric'),
              onlineStatusProvider.overrideWith(_StubOnline.new),
              trailSyncProvider.overrideWith(_StubTrailSync.new),
              trailLiveServiceProvider.overrideWithValue(null),
              salvamontDatasetProvider.overrideWith(
                (ref) async => const SalvamontDataset(
                  version: 1,
                  emergency112: '112',
                  nationalDispatchPhone: '+40725826668',
                  nationalDispatchLabel: 'Salvamont',
                  services: {},
                  points: [],
                ),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: Scaffold(
                body: TrailPanel(
                  trail: trail,
                  scrollController: scroll,
                  embedNativeMap: false,
                  clock: () => DateTime(2026, 9, 25, 9, 0),
                  timeCheckFn: ({
                    required gpx,
                    required now,
                    displayDurationSec,
                  }) {
                    final dur = Duration(
                      seconds: (displayDurationSec ?? 14400).round(),
                    );
                    return TrailTimeCheck(
                      arriveTop: now.add(
                        Duration(seconds: (dur.inSeconds * 0.6).round()),
                      ),
                      finishAt: now.add(dur),
                      sunset: DateTime(2026, 9, 25, 18, 30),
                      latestStart: DateTime(2026, 9, 25, 14, 0),
                      status: TrailTimeStatus.ok,
                      topLat: 45.4458,
                      topLon: 25.4563,
                      topEle: 2505,
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Dual difficulty badge shown in TrailPanel technical details: F3 · T4.
        expect(find.text(en.plannerDifficultyDualBadge('F3', 'T4')), findsOneWidget);
        expect(find.text('4 h'), findsOneWidget);

        // Tap time cell to open pace switcher and switch to Relaxed (1.28x -> 5 h 07).
        await tester.tap(
          find.byKey(const ValueKey('trail-stats-time-cell')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('trail-pace-option-relaxed')),
        );
        await tester.pumpAndSettle();

        expect(find.text('5 h 07'), findsOneWidget);
        expect(store.stored.fitnessPaceLevel, FitnessPaceLevel.relaxed);
        // TrailTimeCard also reflects updated arrival (0.6 * 14400 * 1.28 = 11059s ≈ 3h04m -> 12:04).
        expect(find.textContaining('12:04'), findsOneWidget);

        // Standalone cycling TrailStatsRow renders S-grade dual badge.
        final bikeTrail = _makeTrail(
          id: 'bike-1',
          name: 'Postăvaru MTB',
          lat: 45.55,
          lon: 25.55,
          distance: 18000,
          elevationGain: 400, // E = 22 -> F2
          duration: 7200,
          difficulty: TrailDifficulty.moderate,
          category: const Category(
            id: 'cat-bike',
            name: 'Mountain Bike',
            settings: {'valhalla_profile': 'bicycle'},
          ),
        );
        await tester.pumpWidget(
          _wrapSheet(
            prefsStore: store,
            libraryTrails: const [],
            child: TrailStatsRow(trail: bikeTrail),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(en.plannerDifficultyDualBadge('F2', 'S2')),
          findsOneWidget,
        );
      },
    );

    testWidgets('RouteAnchorSheet renders only localized tab labels', (
      tester,
    ) async {
      final ro = lookupAppLocalizations(const Locale('ro'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            routeAnchorsProvider.overrideWith(_EmptyRouteAnchors.new),
            categoryProvider.overrideWith(_EmptyCategories.new),
            subcategoryProvider.overrideWith(_EmptySubcategories.new),
            unitProvider.overrideWithValue('metric'),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: const Scaffold(body: Stack(children: [RouteAnchorSheet()])),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(ro.plannerTabAnchors), findsOneWidget);
      expect(find.text(ro.plannerTabElevation), findsOneWidget);
      expect(find.text(ro.plannerTabSettings), findsOneWidget);
      expect(find.text('Route Anchors'), findsNothing);
      expect(find.text('Elevation'), findsNothing);
      expect(find.text('Settings'), findsNothing);
    });
  });

  group('MapScreen drop-pin integration (J4-4)', () {
    setUp(() {
      safeCameraClock = () => TestWidgetsFlutterBinding.instance.clock.now();
    });

    tearDown(() {
      safeCameraClock = DateTime.now;
      cameraReadyProbe = defaultCameraReadyProbe;
    });

    testWidgets(
      'MapScreen selected location panel renders FilledButton.tonalIcon beside plan_route_from_here and opens DropPinNearbyTrailsSheet',
      (tester) async {
        mpi.MapLibrePlatform.instance = _MapFakePlatform();
        tester.view.physicalSize = const Size(800, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final nearbyTrail = _makeTrail(
          id: 'pin-trail-1',
          name: 'Piatra Arsă Circuit',
          lat: 45.4200,
          lon: 25.5300,
          trainAccessible: true,
        );
        final en = lookupAppLocalizations(const Locale('en'));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_StubAuth.new),
              onlineStatusProvider.overrideWith(() => _StubOnline(true)),
              settingsProvider.overrideWith(_StubSettings.new),
              categoryProvider.overrideWith(_EmptyCategories.new),
              subcategoryProvider.overrideWith(_EmptySubcategories.new),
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
                _StubPositionStream.new,
              ),
              liveLocationProvider.overrideWith((ref) => const Stream.empty()),
              localeProvider.overrideWithValue(const Locale('en')),
              unitProvider.overrideWithValue('metric'),
              showSalvamontLayerProvider.overrideWithValue(false),
              trailLiveServiceProvider.overrideWithValue(null),
              salvamontDatasetProvider.overrideWith(
                (ref) async => const SalvamontDataset(
                  version: 1,
                  emergency112: '112',
                  nationalDispatchPhone: '+40725826668',
                  nationalDispatchLabel: 'Salvamont',
                  services: {},
                  points: [],
                ),
              ),
              trailLibraryProvider.overrideWith(
                () => _StubTrailLibrary([nearbyTrail]),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: const Scaffold(body: MapScreen(initialCenter: _pin)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        _MapFakeState.current!.emitClick(_pin);
        await tester.pumpAndSettle();

        expect(find.text(en.plan_route_from_here), findsOneWidget);
        expect(find.text(en.mapDropPinTrailsNearbyAction), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('drop-pin-trails-nearby-btn')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DropPinNearbyTrailsSheet), findsOneWidget);
        expect(find.text('Piatra Arsă Circuit'), findsOneWidget);
        expect(find.text(en.mapDropPinTrainBadge), findsOneWidget);
      },
    );
  });
}
