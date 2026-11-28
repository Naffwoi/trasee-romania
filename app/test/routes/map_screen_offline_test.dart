// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/base/trail_collection_map.dart';
import 'package:hiiko/components/base/hiiko_offline_state.dart';
import 'package:hiiko/components/map/center_on_location_button.dart';
import 'package:hiiko/components/map/location_marker_layer.dart';
import 'package:hiiko/components/map/map_zoom_buttons.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/entities/downloaded_tile_package_entity.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/provider/cookie_jar_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/routes/map_screen.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/map/safe_camera.dart';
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

class _CapturingMapState extends mpi.MapLibreMapState {
  static String? lastInitStyle;

  final fakeStyle = _FakeStyle();
  final controller = FakeMapController();
  final visibleBounds = ml.LngLatBounds(
    longitudeWest: 25.2,
    latitudeSouth: 45.2,
    longitudeEast: 25.8,
    latitudeNorth: 45.7,
  );

  @override
  ml.StyleController? get style => fakeStyle;

  @override
  void initState() {
    super.initState();
    lastInitStyle = widget.options.initStyle;
    controller.shift =
        const Offset(180, 300) -
        FakeMapController.project(const ml.Geographic(lat: 45.445, lon: 25.456));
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CapturingPlatform extends mpi.MapLibrePlatform {
  @override
  mpi.MapLibreMapState createWidgetState() => _CapturingMapState();
}

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _ToggleOnlineStatus extends OnlineStatus {
  _ToggleOnlineStatus(this._initial);
  final bool _initial;
  int refreshCalls = 0;

  @override
  bool build() => _initial;

  @override
  Future<bool> refresh() async {
    refreshCalls++;
    state = true;
    return true;
  }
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
  _StubPositionStream(this._stream);
  final Stream<LocationMarkerPosition?> _stream;

  @override
  Stream<LocationMarkerPosition?> build() => _stream;

  @override
  void acquire() {}

  @override
  void release() {}
}

class _SpyMapTrailSearch extends MapTrailSearch {
  int searchCalls = 0;

  @override
  Future<List<TrailSearchResult>> build({
    String? authorId,
    required String filterId,
  }) async => const [];

  @override
  void searchInBounds(ml.LngLatBounds bounds, {TrailFilter? passedFilter}) {
    searchCalls++;
  }
}

class _SpyMapClusterSearch extends MapClusterSearch {
  int searchCalls = 0;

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
  }) {
    searchCalls++;
  }
}

class _StubRegionListNotifier extends RegionListNotifier {
  _StubRegionListNotifier(this._regions);
  final List<RegionEntity> _regions;

  @override
  List<RegionEntity> build() => _regions;
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  _StubTrailLibrary(this._trails);
  final List<Trail> _trails;

  @override
  List<Trail> build() => _trails;
}

class _MemoryCookieStorage implements Storage {
  final Map<String, String> _values = {};
  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}
  @override
  Future<String?> read(String key) async => _values[key];
  @override
  Future<void> write(String key, String value) async => _values[key] = value;
  @override
  Future<void> delete(String key) async => _values.remove(key);
  @override
  Future<void> deleteAll(List<String> keys) async => _values.clear();
}

class _SwitchableAdapter implements HttpClientAdapter {
  bool shouldFail = true;
  DioExceptionType failType = DioExceptionType.connectionTimeout;
  int healthCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.endsWith('/health')) {
      healthCalls++;
    }
    if (shouldFail) {
      throw DioException(requestOptions: options, type: failType);
    }
    return ResponseBody.fromString('{}', 200);
  }

  @override
  void close({bool force = false}) {}
}

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

const _sampleBaseStyleJson = '''
{
  "version": 8,
  "glyphs": "https://cdn.example.com/fonts/{fontstack}/{range}.pbf",
  "sprite": "https://cdn.example.com/sprites/v4/light",
  "sources": {
    "protomaps": {
      "type": "vector",
      "tiles": ["https://cdn.example.com/tiles/{z}/{x}/{y}.mvt"],
      "maxzoom": 15
    },
    "hillshadeSource": {
      "type": "raster-dem",
      "url": "https://tiles.mapterhorn.com/tilejson.json",
      "maxzoom": 12
    }
  },
  "layers": []
}
''';

const _proxyBaseUrl =
    'http://127.0.0.1:54321/deadbeef00000000deadbeef00000000';

RegionEntity _downloadedBucegiRegion() {
  final region = RegionEntity(
    path: 'europe.romania.bucegi',
    id: 'bucegi-1',
    name: 'Bucegi',
    minLon: 25.2,
    minLat: 45.2,
    maxLon: 25.8,
    maxLat: 45.7,
    version: '2026-11',
    vectorUrl: '/api/v1/regions/europe.romania.bucegi/download',
    vectorSize: 30 * 1024 * 1024,
    catalogStatus: CatalogStatus.ready,
  );
  region.vectorPackage.target = DownloadedTilePackageEntity(
    status: PackageStatus.downloaded,
    localFilePath: '/tmp/bucegi.pmtiles',
    sizeBytesOnDisk: 30 * 1024 * 1024,
  );
  return region;
}

void main() {
  setUp(() {
    safeCameraClock = () => TestWidgetsFlutterBinding.instance.clock.now();
    _CapturingMapState.lastInitStyle = null;
  });

  tearDown(() {
    safeCameraClock = DateTime.now;
    cameraReadyProbe = defaultCameraReadyProbe;
  });

  group('S0-6 — TrailCollectionMap serves tiles through TileProxyServer', () {
    testWidgets(
      'rewrites vector, DEM, glyphs, and sprite URLs through tileProxyBaseUrlProvider',
      (tester) async {
        mpi.MapLibrePlatform.instance = _CapturingPlatform();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              mapStyleJsonProvider.overrideWith((_) => _sampleBaseStyleJson),
              tileProxyBaseUrlProvider.overrideWithValue(_proxyBaseUrl),
              themeModeProvider.overrideWithValue(ThemeMode.light),
            ],
            child: const MaterialApp(
              home: Scaffold(body: TrailCollectionMap()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(_CapturingMapState.lastInitStyle, isNotNull);
        final decoded =
            jsonDecode(_CapturingMapState.lastInitStyle!)
                as Map<String, dynamic>;
        final sources = decoded['sources'] as Map<String, dynamic>;
        final vector = sources['protomaps'] as Map<String, dynamic>;
        final dem = sources['hillshadeSource'] as Map<String, dynamic>;

        expect(vector['tiles'], ['$_proxyBaseUrl/vector/{z}/{x}/{y}.pbf']);
        expect(dem['tiles'], ['$_proxyBaseUrl/dem/{z}/{x}/{y}.png']);
        expect(
          decoded['glyphs'],
          '$_proxyBaseUrl/glyphs/{fontstack}/{range}.pbf',
        );
        expect(decoded['sprite'], '$_proxyBaseUrl/sprite/light');
      },
    );
  });

  group('S0-6 — MapScreen offline keeps map, position, controls, and shows banner', () {
    testWidgets(
      'with downloaded massif and offline status, keeps TrailCollectionMap + LocationPuck + Zoom + MyLocation + SOS and shows compact banner (not HiikoOfflineState)',
      (tester) async {
        mpi.MapLibrePlatform.instance = _CapturingPlatform();
        tester.view.physicalSize = const Size(375, 667);
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = const FakeViewPadding(top: 20);
        tester.view.viewPadding = const FakeViewPadding(top: 20);
        addTearDown(tester.view.reset);

        final posController =
            StreamController<LocationMarkerPosition?>.broadcast();
        addTearDown(posController.close);
        final onlineNotifier = _ToggleOnlineStatus(false);
        final trailSearchSpy = _SpyMapTrailSearch();
        final clusterSearchSpy = _SpyMapClusterSearch();

        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(() => onlineNotifier),
            settingsProvider.overrideWith(_StubSettings.new),
            categoryProvider.overrideWith(_StubCategories.new),
            subcategoryProvider.overrideWith(_StubSubcategories.new),
            trailFilterProvider('map').overrideWith(_StubTrailFilter.new),
            mapTrailSearchProvider(
              authorId: null,
              filterId: 'map',
            ).overrideWith(() => trailSearchSpy),
            mapClusterSearchProvider(
              authorId: null,
              filterId: 'map',
            ).overrideWith(() => clusterSearchSpy),
            mapStyleJsonProvider.overrideWith((_) => _sampleBaseStyleJson),
            tileProxyBaseUrlProvider.overrideWithValue(_proxyBaseUrl),
            themeModeProvider.overrideWithValue(ThemeMode.light),
            regionListNotifierProvider.overrideWith(
              () => _StubRegionListNotifier([_downloadedBucegiRegion()]),
            ),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary([
                Trail.empty().copyWith(
                  id: 'bucegi-1',
                  name: 'Babele - Vârful Omu',
                  location: 'Bucegi',
                  distance: 11200,
                  elevationGain: 650,
                  duration: 210,
                  lat: 45.445,
                  lon: 25.456,
                ),
              ]),
            ),
            foregroundPositionStreamProvider.overrideWith(
              () => _StubPositionStream(posController.stream),
            ),
            liveLocationProvider.overrideWith((_) => posController.stream),
            liveCompassProvider.overrideWith((_) => const Stream.empty()),
            localeProvider.overrideWithValue(const Locale('ro')),
            unitProvider.overrideWithValue('metric'),
            showSalvamontLayerProvider.overrideWithValue(false),
            trailLiveServiceProvider.overrideWithValue(null),
            salvamontDatasetProvider.overrideWith((_) async => _emptySalvamont),
          ],
        );
        addTearDown(container.dispose);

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
                body: MapScreen(
                  initialCenter: ml.Geographic(lat: 45.44, lon: 25.45),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        posController.add(
          const LocationMarkerPosition(
            latitude: 45.445,
            longitude: 25.456,
            accuracy: 6.0,
          ),
        );
        await tester.pump();
        await tester.pump();

        // Map must NOT be replaced by full-screen HiikoOfflineState.
        expect(find.byType(HiikoOfflineState), findsNothing);
        expect(find.byType(TrailCollectionMap), findsOneWidget);
        expect(find.byType(LocationMarkerLayer), findsOneWidget);
        expect(find.byType(LocationPuck), findsOneWidget);
        expect(find.byType(MapZoomButtons), findsNothing);
        expect(find.byType(CenterOnLocationButton), findsOneWidget);
        expect(find.byKey(const ValueKey('map-offline-banner')), findsOneWidget);
        expect(find.byType(SosFloatingButton), findsOneWidget);

        // Offline banner must not overlap SOS button.
        final bannerRect = tester.getRect(
          find.byKey(const ValueKey('map-offline-banner')),
        );
        final sosRect = tester.getRect(find.byType(SosFloatingButton));
        expect(bannerRect.overlaps(sosRect), isFalse);

        // Downloaded local trail is shown in the sheet offline.
        expect(find.text('Babele - Vârful Omu'), findsOneWidget);

        // When connectivity returns (onlineStatusProvider flips false -> true),
        // the offline banner disappears and live map search re-runs.
        final beforeClusterCalls = clusterSearchSpy.searchCalls;
        onlineNotifier.markOnline();
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('map-offline-banner')), findsNothing);
        expect(clusterSearchSpy.searchCalls, greaterThan(beforeClusterCalls));
      },
    );
  });

  group('S0-6 — OnlineStatus re-probes automatically when connectivity returns', () {
    test(
      'after a timed-out backend request marks offline, returning network interface triggers re-probe and restores online status',
      () async {
        final adapter = _SwitchableAdapter();
        var interfaceUp = false;

        final container = ProviderContainer(
          overrides: [
            cookieJarProvider.overrideWithValue(
              PersistCookieJar(storage: _MemoryCookieStorage()),
            ),
            networkInterfaceUpProvider.overrideWithValue(
              () async => interfaceUp,
            ),
            onlineReprobeIntervalProvider.overrideWithValue(
              const Duration(milliseconds: 25),
            ),
          ],
        );
        addTearDown(container.dispose);

        container.read(apiProvider).httpClientAdapter = adapter;

        // One timed-out backend request flips onlineStatusProvider offline.
        await expectLater(
          container.read(apiProvider).get('/trail'),
          throwsA(isA<DioException>()),
        );
        expect(container.read(onlineStatusProvider), isFalse);

        // While OS network interface is down, no /health probes are wasted.
        await Future<void>.delayed(const Duration(milliseconds: 70));
        expect(adapter.healthCalls, 0);
        expect(container.read(onlineStatusProvider), isFalse);

        // Connectivity returns -> automatic re-probe flips online back to true.
        adapter.shouldFail = false;
        interfaceUp = true;
        await Future<void>.delayed(const Duration(milliseconds: 90));

        expect(adapter.healthCalls, greaterThanOrEqualTo(1));
        expect(container.read(onlineStatusProvider), isTrue);
      },
    );
  });
}
