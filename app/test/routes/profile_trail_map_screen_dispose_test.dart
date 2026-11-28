// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/category_preference.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/subcategory_preference.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/category_preference_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/subcategory_preference_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/profile_trail_bounding_box_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/routes/profile_trail_map_screen.dart';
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
    camera = cameraFor(zoom: 10);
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

class _StubCategoryPreferences extends CategoryPreferenceNotifier {
  @override
  Future<List<CategoryPreference>> build() async => const [];
}

class _StubSubcategoryPreferences extends SubcategoryPreferenceNotifier {
  @override
  Future<List<SubcategoryPreference>> build() async => const [];
}

class _StubLocalSettings extends LocalSettingsNotifier {
  @override
  LocalSettingsEntity build() => LocalSettingsEntity();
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

class _StubProfileNotifier extends ProfileNotifier {
  _StubProfileNotifier(this._actor);
  final Actor _actor;

  @override
  Future<Actor> build(String handle) async => _actor;
}

class _SpyMapTrailSearch extends MapTrailSearch {
  int buildCalls = 0;
  int disposeCalls = 0;

  @override
  Future<List<TrailSearchResult>> build({
    String? authorId,
    required String filterId,
  }) async {
    buildCalls++;
    ref.onDispose(() {
      disposeCalls++;
    });
    return const [];
  }

  @override
  void searchInBounds(ml.LngLatBounds bounds, {TrailFilter? passedFilter}) {}
}

class _SpyMapClusterSearch extends MapClusterSearch {
  int buildCalls = 0;
  int disposeCalls = 0;

  @override
  Future<Map<String, dynamic>> build({
    String? authorId,
    required String filterId,
  }) async {
    buildCalls++;
    ref.onDispose(() {
      disposeCalls++;
    });
    return <String, dynamic>{
      'type': 'FeatureCollection',
      'features': <Object>[],
    };
  }

  @override
  void searchInBounds(
    ml.LngLatBounds bounds,
    double zoom, {
    TrailFilter? passedFilter,
  }) {}
}

Actor _testActor({required String id, required String handle}) {
  final username = handle.startsWith('@') ? handle.substring(1) : handle;
  return Actor(
    id: id,
    collectionId: 'actors',
    collectionName: 'actors',
    created: DateTime(2025, 1, 1),
    updated: DateTime(2025, 1, 1),
    username: username,
    preferredUsername: username,
    iri: 'https://example.com/u/$username',
    inbox: 'https://example.com/u/$username/inbox',
    publicKey: 'pk',
    lastFetched: '2025-01-01T00:00:00Z',
    user: 'user-$id',
  );
}

void main() {
  setUp(() {
    safeCameraClock = () => TestWidgetsFlutterBinding.instance.clock.now();
  });

  tearDown(() {
    safeCameraClock = DateTime.now;
  });

  Future<GoRouter> pumpProfileMapRoute(
    WidgetTester tester, {
    required String handle,
    required String actorId,
    required _SpyMapTrailSearch trailSpy,
    required _SpyMapClusterSearch clusterSpy,
    List<dynamic> extraOverrides = const [],
    Widget? homeTrailing,
  }) async {
    mpi.MapLibrePlatform.instance = _FakePlatform();
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final actor = _testActor(id: actorId, handle: handle);
    final filterId = 'profile_trail_$handle';

    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, _) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => context.push('/profile/$handle/trails/map'),
                  child: const Text('Open Map'),
                ),
                ?homeTrailing,
              ],
            ),
          ),
        ),
        GoRoute(
          path: '/profile/:handle/trails/map',
          builder: (context, state) =>
              ProfileTrailMapScreen(handle: state.pathParameters['handle']!),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_StubAuth.new),
          onlineStatusProvider.overrideWith(_StubOnline.new),
          settingsProvider.overrideWith(_StubSettings.new),
          categoryProvider.overrideWith(_StubCategories.new),
          subcategoryProvider.overrideWith(_StubSubcategories.new),
          categoryPreferenceProvider.overrideWith(
            _StubCategoryPreferences.new,
          ),
          subcategoryPreferenceProvider.overrideWith(
            _StubSubcategoryPreferences.new,
          ),
          localSettingsProvider.overrideWith(_StubLocalSettings.new),
          trailFilterProvider(filterId).overrideWith(_StubTrailFilter.new),
          profileProvider(handle).overrideWith(() => _StubProfileNotifier(actor)),
          profileTrailBoundingBoxProvider(handle).overrideWith(
            (ref) async => const TrailBoundingBox(
              maxLat: 0,
              minLat: 0,
              maxLon: 0,
              minLon: 0,
              hasTrails: false,
            ),
          ),
          mapTrailSearchProvider(
            authorId: actorId,
            filterId: filterId,
          ).overrideWith(() => trailSpy),
          mapClusterSearchProvider(
            authorId: actorId,
            filterId: filterId,
          ).overrideWith(() => clusterSpy),
          mapStyleJsonProvider.overrideWith((ref) => '{}'),
          foregroundPositionStreamProvider.overrideWith(
            _StubPositionStream.new,
          ),
          liveLocationProvider.overrideWith((ref) => const Stream.empty()),
          localeProvider.overrideWithValue(const Locale('en')),
          unitProvider.overrideWithValue('metric'),
          ...extraOverrides,
        ].cast(),
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets(
    'popping ProfileTrailMapScreen does not throw and invalidates both family providers',
    (tester) async {
      final trailSpy = _SpyMapTrailSearch();
      final clusterSpy = _SpyMapClusterSearch();

      final router = await pumpProfileMapRoute(
        tester,
        handle: '@tester',
        actorId: 'actor-42',
        trailSpy: trailSpy,
        clusterSpy: clusterSpy,
      );

      await tester.tap(find.text('Open Map'));
      await tester.pumpAndSettle();

      expect(find.byType(ProfileTrailMapScreen), findsOneWidget);
      expect(trailSpy.buildCalls, 1);
      expect(clusterSpy.buildCalls, 1);
      expect(trailSpy.disposeCalls, 0);
      expect(clusterSpy.disposeCalls, 0);

      router.pop();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ProfileTrailMapScreen), findsNothing);
      expect(trailSpy.disposeCalls, 1);
      expect(clusterSpy.disposeCalls, 1);
    },
  );

  testWidgets(
    'popping ProfileTrailMapScreen while another widget watches the family providers triggers clean refresh without build-phase error',
    (tester) async {
      final trailSpy = _SpyMapTrailSearch();
      final clusterSpy = _SpyMapClusterSearch();
      final otherTrailSpy = _SpyMapTrailSearch();
      final otherClusterSpy = _SpyMapClusterSearch();

      final watcher = Consumer(
        builder: (context, ref, _) {
          ref.watch(
            mapTrailSearchProvider(
              authorId: 'actor-42',
              filterId: 'profile_trail_@tester',
            ),
          );
          ref.watch(
            mapClusterSearchProvider(
              authorId: 'actor-42',
              filterId: 'profile_trail_@tester',
            ),
          );
          ref.watch(
            mapTrailSearchProvider(
              authorId: 'actor-other',
              filterId: 'profile_trail_@other',
            ),
          );
          ref.watch(
            mapClusterSearchProvider(
              authorId: 'actor-other',
              filterId: 'profile_trail_@other',
            ),
          );
          return const SizedBox.shrink();
        },
      );

      final router = await pumpProfileMapRoute(
        tester,
        handle: '@tester',
        actorId: 'actor-42',
        trailSpy: trailSpy,
        clusterSpy: clusterSpy,
        homeTrailing: watcher,
        extraOverrides: [
          mapTrailSearchProvider(
            authorId: 'actor-other',
            filterId: 'profile_trail_@other',
          ).overrideWith(() => otherTrailSpy),
          mapClusterSearchProvider(
            authorId: 'actor-other',
            filterId: 'profile_trail_@other',
          ).overrideWith(() => otherClusterSpy),
        ],
      );

      await tester.tap(find.text('Open Map'));
      await tester.pumpAndSettle();

      expect(trailSpy.buildCalls, 1);
      expect(clusterSpy.buildCalls, 1);
      expect(otherTrailSpy.disposeCalls, 0);
      expect(otherClusterSpy.disposeCalls, 0);

      router.pop();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(trailSpy.disposeCalls, 1);
      expect(clusterSpy.disposeCalls, 1);
      // Still watched by homeTrailing, so both rebuilt cleanly after invalidation.
      expect(trailSpy.buildCalls, 2);
      expect(clusterSpy.buildCalls, 2);
      // Other profile's family instances were untouched.
      expect(otherTrailSpy.disposeCalls, 0);
      expect(otherClusterSpy.disposeCalls, 0);
      expect(otherTrailSpy.buildCalls, 1);
      expect(otherClusterSpy.buildCalls, 1);
    },
  );
}
