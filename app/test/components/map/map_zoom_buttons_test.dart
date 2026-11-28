// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart' show Gpx, Trk, Trkseg, Wpt;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/map/map_zoom_buttons.dart';
import 'package:hiiko/components/trail/page/trail_stats_row.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/routes/trail_detail_map_screen.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/util/map/safe_camera.dart';

import 'map_test_harness.dart';

class _DetailStubStyle extends ml.StyleController {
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
  Future<void> removeLayer(String id) async {}

  @override
  Future<void> removeSource(String id) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DetailStubMapState extends mpi.MapLibreMapState {
  static _DetailStubMapState? current;
  final _DetailStubStyle stubStyle = _DetailStubStyle();
  final FakeMapController controller = FakeMapController();

  @override
  ml.StyleController? get style => stubStyle;

  @override
  void initState() {
    super.initState();
    current = this;
    camera = cameraFor(zoom: 18);
    isInitialized = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onMapCreated?.call(this);
      widget.onStyleLoaded?.call(stubStyle);
    });
  }

  @override
  Widget buildPlatformWidget(BuildContext context) => const SizedBox.expand();

  @override
  ml.MapCamera getCamera() => camera!;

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
  }) async {
    camera = cameraFor(zoom: 12);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DetailStubPlatform extends mpi.MapLibrePlatform {
  @override
  mpi.MapLibreMapState createWidgetState() => _DetailStubMapState();
}

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubTrail extends TrailNotifier {
  _StubTrail(this._trail);
  final Trail _trail;

  @override
  Future<Trail> build(String id) async => _trail;
}

void main() {
  setUp(() {
    safeCameraClock = () => TestWidgetsFlutterBinding.instance.clock.now();
  });

  tearDown(() {
    safeCameraClock = DateTime.now;
    cameraReadyProbe = defaultCameraReadyProbe;
  });

  testWidgets(
    'MapZoomButtons renders + / - pill (44x89), Romanian semantics, and fires callbacks',
    (tester) async {
      var inTaps = 0;
      var outTaps = 0;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: Center(
              child: MapZoomButtons(
                onZoomIn: () => inTaps++,
                onZoomOut: () => outTaps++,
              ),
            ),
          ),
        ),
      );

      expect(find.bySemanticsLabel('Mărește harta'), findsOneWidget);
      expect(find.bySemanticsLabel('Micșorează harta'), findsOneWidget);
      expect(tester.getSize(find.byType(MapZoomButtons)), const Size(44, 89));

      await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
      await tester.pump();
      expect(inTaps, 1);
      expect(outTaps, 0);

      await tester.tap(find.byKey(const ValueKey('map-zoom-out')));
      await tester.pump();
      expect(inTaps, 1);
      expect(outTaps, 1);
    },
  );

  testWidgets(
    'TrailStatsRow at 320 px width shows full text "3 h 24" with no ellipsis',
    (tester) async {
      final trail = Trail.empty().copyWith(
        id: 'stats-1',
        distance: 10200,
        elevationGain: 680,
        duration: 12240, // 3 h 24
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [unitProvider.overrideWithValue('metric')],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: Center(
                child: SizedBox(width: 320, child: TrailStatsRow(trail: trail)),
              ),
            ),
          ),
        ),
      );

      final durationText = find.text('3 h 24');
      expect(durationText, findsOneWidget);
      expect(
        find.ancestor(of: durationText, matching: find.byType(FittedBox)),
        findsOneWidget,
      );
      final renderParagraph = tester.renderObject<RenderParagraph>(
        durationText,
      );
      expect(renderParagraph.didExceedMaxLines, isFalse);
    },
  );

  testWidgets(
    'TrailDetailMapScreen places zoom pill at left:16 top:top+120 and hides when covered by elevation sheet',
    (tester) async {
      mpi.MapLibrePlatform.instance = _DetailStubPlatform();
      final gpx = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.4, lon: 25.4, ele: 1000),
                  Wpt(lat: 45.5, lon: 25.5, ele: 1400),
                ],
              ),
            ],
          ),
        ];
      final trail = Trail.empty().copyWith(
        id: 'detail-1',
        name: 'Jepii Mici',
        lat: 45.45,
        lon: 25.45,
        minLat: 45.4,
        maxLat: 45.5,
        minLon: 25.4,
        maxLon: 25.5,
        syncState: TrailSyncState.synced,
        expand: TrailExpand(gpx: gpx),
      );

      Widget buildApp() => ProviderScope(
        overrides: [
          authProvider.overrideWith(_StubAuth.new),
          trailProvider('detail-1').overrideWith(() => _StubTrail(trail)),
          mapStyleJsonProvider.overrideWith(
            (ref) => '{"version":8,"sources":{},"layers":[]}',
          ),
          tileProxyBaseUrlProvider.overrideWithValue('http://127.0.0.1:43211'),
          themeModeProvider.overrideWithValue(ThemeMode.light),
          showSalvamontLayerProvider.overrideWithValue(false),
          unitProvider.overrideWithValue('metric'),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('ro'),
          home: TrailDetailMapScreen(id: 'detail-1'),
        ),
      );

      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));

      final pill = find.byType(MapZoomButtons);
      expect(pill, findsOneWidget);
      final pillTopLeft = tester.getTopLeft(pill);
      expect(pillTopLeft.dx, 16);
      // AppBar takes 56 px at top of Scaffold, then body Stack starts at y=56,
      // and Positioned(top: 120) places the pill at y = 56 + 120 = 176.
      expect(pillTopLeft.dy, 56 + 120);

      await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
      await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
      await tester.pump();
      expect(_DetailStubMapState.current!.controller.lastAnimatedZoom, 16);

      // Short viewport where the 250 px elevation sheet reaches the pill -> hidden.
      tester.view.physicalSize = const Size(400, 480);
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(MapZoomButtons), findsNothing);
    },
  );

  for (final entry in {
    480.0: false,
    500.0: false,
    540.0: false,
    800.0: true,
  }.entries) {
    testWidgets(
      'TrailDetailMapScreen with elevation profile open: pill ${entry.value ? 'shown' : 'hidden'} at height ${entry.key}',
      (tester) async {
        mpi.MapLibrePlatform.instance = _DetailStubPlatform();
        final gpx = Gpx()
          ..trks = [
            Trk(
              trksegs: [
                Trkseg(
                  trkpts: [
                    Wpt(lat: 45.4, lon: 25.4, ele: 1000),
                    Wpt(lat: 45.5, lon: 25.5, ele: 1400),
                  ],
                ),
              ],
            ),
          ];
        final trail = Trail.empty().copyWith(
          id: 'detail-2',
          name: 'Jepii Mici',
          lat: 45.45,
          lon: 25.45,
          minLat: 45.4,
          maxLat: 45.5,
          minLon: 25.4,
          maxLon: 25.5,
          syncState: TrailSyncState.synced,
          expand: TrailExpand(gpx: gpx),
        );
        tester.view.physicalSize = Size(400, entry.key);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_StubAuth.new),
              trailProvider('detail-2').overrideWith(() => _StubTrail(trail)),
              mapStyleJsonProvider.overrideWith(
                (ref) => '{"version":8,"sources":{},"layers":[]}',
              ),
              tileProxyBaseUrlProvider.overrideWithValue(
                'http://127.0.0.1:43211',
              ),
              themeModeProvider.overrideWithValue(ThemeMode.light),
              showSalvamontLayerProvider.overrideWithValue(false),
              unitProvider.overrideWithValue('metric'),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: TrailDetailMapScreen(id: 'detail-2'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 200));

        if (entry.value) {
          final pill = tester.getRect(find.byType(MapZoomButtons));
          expect(pill.isEmpty, isFalse);
          final nav = tester.getRect(find.byType(ElevatedButton));
          expect(nav.isEmpty, isFalse);
          expect(pill.bottom, lessThanOrEqualTo(nav.top));
        } else {
          expect(find.byType(MapZoomButtons), findsNothing);
        }
      },
    );
  }
}
