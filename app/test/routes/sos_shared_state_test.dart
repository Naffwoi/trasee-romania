// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/map/map_ui_controls.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/components/trail/page/trail_sticky_cta_bar.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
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
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/components/navigation/my_sos_overlay.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/routes/map_screen.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/sos_ble_broadcaster.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/routes/trail_detail_screen.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

import '../components/map/map_test_harness.dart';

class _RotatedFakeStyle extends ml.StyleController {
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

class _RotatedFakeMapState extends mpi.MapLibreMapState {
  _RotatedFakeMapState(this.initialBearing);
  final double initialBearing;

  final fakeStyle = _RotatedFakeStyle();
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
    camera = ml.MapCamera(
      center: const ml.Geographic(lon: 0, lat: 0),
      zoom: 12,
      bearing: initialBearing,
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

class _RotatedFakePlatform extends mpi.MapLibrePlatform {
  _RotatedFakePlatform(this.bearing);
  final double bearing;

  @override
  mpi.MapLibreMapState createWidgetState() => _RotatedFakeMapState(bearing);
}

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  _StubOnline(this._value);
  final bool _value;
  @override
  bool build() => _value;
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
  }) async => const {'type': 'FeatureCollection', 'features': <Object>[]};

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

class _StubTrailLibrary extends TrailLibraryNotifier {
  @override
  List<Trail> build() => const [];
}

class _StubDownloadingIds extends DownloadingTrailIds {
  @override
  Set<String> build() => const {};
}

class _StubTrailSync extends TrailSync {
  @override
  Set<String> build() => const {};
}

class _StubPositionStream extends ForegroundPositionStream {
  @override
  Stream<LocationMarkerPosition?> build() => const Stream.empty();

  @override
  void acquire() {}

  @override
  void release() {}
}

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

class _FakeBle extends SosBleBroadcaster {
  @override
  Future<bool> publish(BleSosAlertPacket packet) async => false;
  @override
  Future<void> publishResolved(BleSosResolvedPacket packet) async {}
  @override
  Future<void> release() async {}
  @override
  Future<void> dispose() async {}
}

const _mySos = SosAlertModel(
  id: 'local-0123456789abcdef',
  clientSosId: '0123456789abcdef',
  lat: 45.5,
  lon: 25.2,
  isMine: true,
  viaBluetooth: true,
);

const _l10nDelegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

List _commonOverrides(SosOutboxAndRelayStore outbox) => [
  authProvider.overrideWith(_StubAuth.new),
  onlineStatusProvider.overrideWith(() => _StubOnline(true)),
  localeProvider.overrideWithValue(const Locale('ro')),
  unitProvider.overrideWithValue('metric'),
  trailLiveServiceProvider.overrideWithValue(null),
  salvamontDatasetProvider.overrideWith((ref) async => _emptySalvamont),
  sosOutboxProvider.overrideWithValue(outbox),
  sosBleBroadcasterProvider.overrideWithValue(_FakeBle()),
];

SosOutboxAndRelayStore _outbox() {
  final dir = Directory.systemTemp.createTempSync('sos_widget_outbox');
  addTearDown(() => dir.deleteSync(recursive: true));
  return SosOutboxAndRelayStore(customFile: File('${dir.path}/o.json'));
}

Future<void> _pumpMap(
  WidgetTester tester,
  Size size,
  SosOutboxAndRelayStore outbox, {
  double? bearing,
}) async {
  if (bearing != null) {
    final prevPlatform = mpi.MapLibrePlatform.instance;
    mpi.MapLibrePlatform.instance = _RotatedFakePlatform(bearing);
    addTearDown(() => mpi.MapLibrePlatform.instance = prevPlatform);
  }
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _ignoreForeignOverflow();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ..._commonOverrides(outbox),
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
        if (bearing != null) ...[
          mapStyleJsonProvider.overrideWith((ref) => '{}'),
          foregroundPositionStreamProvider.overrideWith(
            _StubPositionStream.new,
          ),
          liveLocationProvider.overrideWith((ref) => const Stream.empty()),
          showSalvamontLayerProvider.overrideWithValue(false),
        ],
      ].cast(),
      child: const MaterialApp(
        localizationsDelegates: _l10nDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('ro'),
        home: Scaffold(
          body: MapScreen(initialCenter: ml.Geographic(lat: 45.9, lon: 25.0)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpTrail(
  WidgetTester tester,
  Size size,
  SosOutboxAndRelayStore outbox,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final trail = Trail.empty().copyWith(
    id: 'trail-sos-1',
    name: 'Creasta Pietrei Craiului',
    expand: null,
    photos: const [],
    localPhotos: const [],
    description: 'O descriere destul de lunga pentru traseu, care trebuie sa ramana vizibila.',
    category: null,
    syncState: TrailSyncState.synced,
    lat: 45.52,
    lon: 25.21,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ..._commonOverrides(outbox),
        trailProvider('trail-sos-1')
            .overrideWith(() => _StubTrailNotifier(trail)),
        ownLiveCaptureProvider('trail-sos-1').overrideWithValue(false),
        ownLiveCaptureProvider(null).overrideWithValue(false),
        trailLibraryProvider.overrideWith(_StubTrailLibrary.new),
        downloadingTrailIdsProvider.overrideWith(_StubDownloadingIds.new),
        trailSyncProvider.overrideWith(_StubTrailSync.new),
      ].cast(),
      child: const MaterialApp(
        localizationsDelegates: _l10nDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('ro'),
        home: TrailDetailScreen(id: 'trail-sos-1'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The map's own top search row overflows with the test font (Ahem) on narrow
/// screens; that is outside the SOS widgets under test, which must not
/// overflow.
void _ignoreForeignOverflow() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.toString();
    final isOverflow = text.contains('overflowed');
    final mine =
        text.contains('MySosOverlay') ||
        text.contains('SosSendFailedCard') ||
        text.contains('MyActiveSosBanner') ||
        text.contains('SosFloatingButton');
    if (isOverflow && !mine) return;
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}

ProviderContainer _container(WidgetTester tester, Type screen) =>
    ProviderScope.containerOf(tester.element(find.byType(screen)));

void main() {
  group('S2 - SOS button style and placement', () {
    for (final size in const [Size(375, 667), Size(430, 932)]) {
      testWidgets('map: red SOS sits above the sheet, with the locate column '
          '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        await _pumpMap(tester, size, _outbox(), bearing: 45);
        final sos = find.byType(SosFloatingButton);
        expect(sos, findsOneWidget);
        final rect = tester.getRect(sos);
        expect(rect.width, 56);
        expect(rect.height, 56);
        // Red "SOS" label, not a pale icon.
        expect(
          find.descendant(of: sos, matching: find.text('SOS')),
          findsOneWidget,
        );
        final button = tester.widget<FilledButton>(
          find.descendant(of: sos, matching: find.byType(FilledButton)),
        );
        expect(
          button.style!.backgroundColor!.resolve(const {}),
          const Color(0xFFC8261B),
        );
        // Painted above the sheet: hit-testable at medium sheet even on 375x667,
        // and strictly above the sheet list once collapsed to peek.
        final sosTarget = tester.renderObject(sos);
        for (final probe in [
          rect.center,
          Offset(rect.center.dx, rect.bottom - 2),
        ]) {
          final hit = HitTestResult();
          tester.binding.hitTestInView(hit, probe, tester.view.viewId);
          expect(hit.path.any((e) => identical(e.target, sosTarget)), isTrue);
        }
        // Zero overlap with the visible rotated compass above SOS (RD2-3 moved
        // SOS to bottom-left above the sheet).
        final compassPaint = find.descendant(
          of: find.byType(HiikoMapCompass),
          matching: find.byType(CustomPaint),
        );
        expect(compassPaint, findsOneWidget);
        final compassRect = tester.getRect(find.byType(HiikoMapCompass));
        expect(compassRect.size, const Size(44, 44));
        expect(rect.overlaps(compassRect), isFalse);
        expect(rect.top, greaterThanOrEqualTo(compassRect.bottom + 8));

        final list = find.descendant(
          of: find.byKey(const ValueKey('trail_sheet')),
          matching: find.byType(ListView),
        );
        if (list.evaluate().isNotEmpty) {
          await tester.drag(list.first, const Offset(0, 500));
          await tester.pumpAndSettle();
          expect(
            rect.bottom,
            lessThanOrEqualTo(tester.getRect(list.first).top),
          );
        }
        // Bottom-right above the sheet (VF2-1 B0).
        expect(rect.right, greaterThan(size.width - 40));
      });

      testWidgets('trail page: red 48x48 SOS sits on left of '
          'TrailStickyCtaBar and is hit-testable ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        await _pumpTrail(tester, size, _outbox());
        expect(find.byType(TrailPanel), findsOneWidget);
        final sos = find.byType(SosFloatingButton);
        expect(sos, findsOneWidget);
        final rect = tester.getRect(sos);
        expect(rect.width, 48);
        expect(rect.height, 48);
        expect(
          find.descendant(of: sos, matching: find.text('SOS')),
          findsOneWidget,
        );
        final button = tester.widget<FilledButton>(
          find.descendant(of: sos, matching: find.byType(FilledButton)),
        );
        expect(
          button.style!.backgroundColor!.resolve(const {}),
          const Color(0xFFC8261B),
        );

        final stickyBar = find.byType(TrailStickyCtaBar);
        expect(stickyBar, findsOneWidget);
        expect(find.descendant(of: stickyBar, matching: sos), findsOneWidget);
        final stickyRect = tester.getRect(stickyBar);
        final navRect = tester.getRect(
          find.byKey(const ValueKey('trail-detail-navigate-btn')),
        );
        final downloadRect = tester.getRect(
          find.byKey(const ValueKey('trail-detail-download-btn')),
        );

        // SOS sits inside TrailStickyCtaBar on the left, inside viewport bounds,
        // with zero overlap on sticky CTA buttons.
        expect(rect.top, greaterThanOrEqualTo(stickyRect.top));
        expect(rect.bottom, lessThanOrEqualTo(stickyRect.bottom));
        expect(rect.right, lessThanOrEqualTo(downloadRect.left));
        expect(rect.overlaps(navRect), isFalse);
        expect(rect.overlaps(downloadRect), isFalse);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(size.width));

        // Hit-testable at center and lower perimeter on compact & tall screens.
        final sosTarget = tester.renderObject(sos);
        for (final probe in [
          rect.center,
          Offset(rect.center.dx, rect.bottom - 2),
        ]) {
          final hit = HitTestResult();
          tester.binding.hitTestInView(hit, probe, tester.view.viewId);
          expect(hit.path.any((e) => identical(e.target, sosTarget)), isTrue);
        }
      });
    }
  });

  group('S1 - shared SOS state on map and trail page', () {
    testWidgets('map shows the banner for an active SOS and cancel works', (
      tester,
    ) async {
      final outbox = _outbox();
      await _pumpMap(tester, const Size(390, 844), outbox);
      final container = _container(tester, MapScreen);
      expect(find.byKey(const ValueKey('my-active-sos-banner')), findsNothing);

      container.read(mySosProvider.notifier).debugSetActive(_mySos);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('my-active-sos-banner')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('sos-resolve-mine-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('my-active-sos-banner')), findsNothing);
      expect(container.read(mySosProvider).active, isNull);
    });

    testWidgets('map shows a persistent failure message with call buttons', (
      tester,
    ) async {
      await _pumpMap(tester, const Size(390, 844), _outbox());
      final container = _container(tester, MapScreen);
      container.read(mySosProvider.notifier).reportFailure();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('sos-send-failed-card')),
        findsOneWidget,
      );
      expect(find.text('Sună 112'), findsOneWidget);
      expect(find.text('Salvamont 0725 826 668'), findsOneWidget);
      // Persistent: stays across frames until dismissed.
      await tester.pump(const Duration(seconds: 30));
      expect(
        find.byKey(const ValueKey('sos-send-failed-card')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('sos-send-failed-dismiss')));
      await tester.pump();
      expect(find.byKey(const ValueKey('sos-send-failed-card')), findsNothing);
    });

    testWidgets('trail page shows banner and failure from the same provider', (
      tester,
    ) async {
      await _pumpTrail(tester, const Size(390, 844), _outbox());
      final container = _container(tester, TrailDetailScreen);
      final c = container.read(mySosProvider.notifier);
      c.debugSetActive(_mySos);
      c.reportFailure();
      await tester.pump();
      // After a failed send the failed card stands alone: it already carries
      // the coordinates and both phone numbers.
      expect(find.byKey(const ValueKey('my-active-sos-banner')), findsNothing);
      expect(
        find.byKey(const ValueKey('sos-send-failed-card')),
        findsOneWidget,
      );
      c.dismissFailure();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('my-active-sos-banner')),
        findsOneWidget,
      );
    });

    testWidgets('failure card dials 112 and Salvamont', (tester) async {
      final dialed = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: _l10nDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: SosSendFailedCard(
              onDial: (n) async {
                dialed.add(n);
                return true;
              },
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('sos-failed-call-112-btn')));
      await tester.tap(
        find.byKey(const ValueKey('sos-failed-call-salvamont-btn')),
      );
      expect(dialed, ['112', '+40725826668']);
    });
  });
}
