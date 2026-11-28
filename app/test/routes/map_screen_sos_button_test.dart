// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/map/center_on_location_button.dart';
import 'package:hiiko/components/map/map_ui_controls.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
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
import 'package:hiiko/routes/sos_send_screen.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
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

class _FakeMapState extends mpi.MapLibreMapState {
  final fakeStyle = _FakeStyle();
  final controller = FakeMapController();

  final ml.LngLatBounds visibleBounds = ml.LngLatBounds(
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
    camera = const ml.MapCamera(
      center: ml.Geographic(lon: 0, lat: 0),
      zoom: 12,
      bearing: 45,
      pitch: 0,
    );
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
  _StubOnline([this._online = true]);
  final bool _online;

  @override
  bool build() => _online;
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

class _StubMySosController extends MySosController {
  _StubMySosController(this._state);
  final MySosState _state;

  @override
  MySosState build() => _state;
}

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

void _ignoreForeignOverflow() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.toString();
    final isOverflow = text.contains('overflowed');
    final isSos = text.contains('SosFloatingButton');
    if (isOverflow && !isSos) return;
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}

bool _isHitOnTarget(WidgetTester tester, Offset point, RenderObject target) {
  final result = HitTestResult();
  tester.binding.hitTestInView(result, point, tester.view.viewId);
  return result.path.any((entry) => identical(entry.target, target));
}

Future<ProviderContainer> _pumpCompactMapScreen(
  WidgetTester tester, {
  Size size = const Size(375, 667),
  double topPadding = 20,
  bool isOnline = true,
  List<dynamic> extraOverrides = const [],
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
      onlineStatusProvider.overrideWith(() => _StubOnline(isOnline)),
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
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ro'),
        home: const Scaffold(
          body: MapScreen(initialCenter: ml.Geographic(lat: 45.9, lon: 25.0)),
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

  group('H4.1 — MapScreen SOS button glove-friendly 56dp target & semantics', () {
    testWidgets(
      'exposes >=56x56 dp hit area and Semantics(label: \'SOS\', button: true)',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          await _pumpCompactMapScreen(tester, size: const Size(375, 667));

          final sosFinder = find.byType(SosFloatingButton);
          expect(sosFinder, findsOneWidget);

          final sosRect = tester.getRect(sosFinder);
          expect(sosRect.width, greaterThanOrEqualTo(56));
          expect(sosRect.height, greaterThanOrEqualTo(56));

          // Probe cardinal points near the 56dp perimeter to prove real hit area.
          final sosRenderObject = tester.renderObject(sosFinder);
          final probes = <Offset>[
            sosRect.center,
            Offset(sosRect.center.dx, sosRect.top + 2),
            Offset(sosRect.center.dx, sosRect.bottom - 2),
            Offset(sosRect.left + 2, sosRect.center.dy),
            Offset(sosRect.right - 2, sosRect.center.dy),
          ];
          for (final probe in probes) {
            expect(
              _isHitOnTarget(tester, probe, sosRenderObject),
              isTrue,
              reason: 'Expected $probe within $sosRect to hit SOS button',
            );
          }

          // Verify explicit Semantics(label: 'SOS', button: true) wrapper exists
          // and compiled semantics node is a single tappable SOS button.
          final semanticsWidgetFinder = find.ancestor(
            of: sosFinder,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  w.properties.label == 'SOS' &&
                  w.properties.button == true,
            ),
          );
          expect(semanticsWidgetFinder, findsOneWidget);
          expect(find.bySemanticsLabel('SOS'), findsOneWidget);

          final node = tester.getSemantics(semanticsWidgetFinder);
          expect(node.label, 'SOS');
          expect(
            node,
            matchesSemantics(
              label: 'SOS',
              isButton: true,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );
          expect(node.rect.width, greaterThanOrEqualTo(56));
          expect(node.rect.height, greaterThanOrEqualTo(56));

          // Tapping near the outer 56dp edge (outside old 44dp bounds) opens SOS.
          await tester.tapAt(Offset(sosRect.left + 3, sosRect.center.dy));
          await tester.pumpAndSettle();
          expect(find.byType(SosSendScreen), findsOneWidget);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'does not overlap any sibling controls on compact 375x667 viewport and hides when sheet covers map',
      (tester) async {
        final container = await _pumpCompactMapScreen(
          tester,
          size: const Size(375, 667),
          extraOverrides: [
            mySosProvider.overrideWith(
              () => _StubMySosController(
                const MySosState(
                  active: SosAlertModel(
                    id: 'sos-active-1',
                    lat: 45.5,
                    lon: 25.4,
                    isMine: true,
                  ),
                ),
              ),
            ),
          ],
        );

        // Enable 3D so the Map3dHint chip mounts near the top right.
        container.read(map3dProvider.notifier).toggle();
        await tester.pump();
        expect(container.read(map3dProvider), isTrue);
        expect(find.byKey(const ValueKey('map-3d-hint-chip')), findsOneWidget);

        final sosRect = tester.getRect(find.byType(SosFloatingButton));
        expect(sosRect.width, greaterThanOrEqualTo(56));
        expect(sosRect.height, greaterThanOrEqualTo(56));
        expect(sosRect.center.dx, greaterThan(375 / 2));

        // Keep fully inside the 375x667 screen bounds.
        expect(sosRect.left, greaterThanOrEqualTo(0));
        expect(sosRect.top, greaterThanOrEqualTo(0));
        expect(sosRect.right, lessThanOrEqualTo(375));
        expect(sosRect.bottom, lessThanOrEqualTo(667));

        // SOS must never overlap the transient 3D hint chip either.
        final hintRect = tester.getRect(
          find.byKey(const ValueKey('map-3d-hint-chip')),
        );
        expect(sosRect.overlaps(hintRect), isFalse);

        // Drain Map3dHint's 4s auto-hide timer so steady-state controls can
        // all be verified pairwise for zero overlap.
        await tester.pump(const Duration(seconds: 5));

        final siblingFinders = <String, Finder>{
          'layers': find.byKey(const ValueKey('map-screen-layers-btn')),
          'my-location': find.byType(CenterOnLocationButton),
          'record': find.byKey(const ValueKey('map-screen-record-btn')),
          'compass': find.byType(HiikoMapCompass),
        };

        final rects = <String, Rect>{'sos': sosRect};
        for (final entry in siblingFinders.entries) {
          expect(
            entry.value,
            findsOneWidget,
            reason: 'Expected ${entry.key} control to be mounted',
          );
          final siblingRect = tester.getRect(entry.value);
          expect(
            sosRect.overlaps(siblingRect),
            isFalse,
            reason:
                'SOS ($sosRect) must not overlap ${entry.key} ($siblingRect)',
          );
          rects[entry.key] = siblingRect;
        }

        final keys = rects.keys.toList();
        for (var i = 0; i < keys.length; i++) {
          for (var j = i + 1; j < keys.length; j++) {
            expect(
              rects[keys[i]]!.overlaps(rects[keys[j]]!),
              isFalse,
              reason:
                  '${keys[i]} (${rects[keys[i]]}) overlapped ${keys[j]} (${rects[keys[j]]})',
            );
          }
        }

        // Expanding to B03 list hides SOS & Record so neither covers list rows.
        await tester.tap(find.byKey(const ValueKey('map-sheet-list-btn')));
        await tester.pumpAndSettle();
        expect(find.byType(SosFloatingButton), findsNothing);
        expect(find.byKey(const ValueKey('map-screen-record-btn')), findsNothing);
      },
    );
  });
}
