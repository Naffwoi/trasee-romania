// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/map/route_anchor_layer.dart';
import 'package:hiiko/components/map/route_segment_layer.dart';
import 'package:hiiko/components/route_planner/off_grid_segment_sheet.dart';
import 'package:hiiko/components/trail/surface_breakdown_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/route_anchor_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/routes/route_planner_screen.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/navigation/voice_cue_planner.dart';
import 'package:hiiko/util/route/route_surface_waytype_analyzer.dart';
import 'package:hiiko/util/route/segment.dart';

import '../map/map_test_harness.dart';

const _ptA = ml.Geographic(lat: 45.4000, lon: 25.4500);
const _ptB = ml.Geographic(lat: 45.4040, lon: 25.4540);
const _ptC = ml.Geographic(lat: 45.4080, lon: 25.4580);
const _snappedB = ml.Geographic(lat: 45.4035, lon: 25.4530);

Future<void> _flushAsyncWork() async {
  await Future<void>.delayed(const Duration(milliseconds: 50));
}

class _OfflineStatus extends OnlineStatus {
  @override
  bool build() => false;
}

class _InMemorySmartOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  _InMemorySmartOutdoorPrefsStore([this.stored = const SmartOutdoorPrefs()]);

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

class _RecordingStyle extends ml.StyleController {
  final addedLayers = <ml.StyleLayer>[];
  final removedLayerIds = <String>[];
  final uploads = <String>[];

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
  Future<void> removeLayer(String id) async {
    removedLayerIds.add(id);
  }

  @override
  Future<void> removeSource(String id) async {}

  @override
  Future<void> updateGeoJsonSource({
    required String id,
    required String data,
  }) async {
    uploads.add(data);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OffGridFakeApi extends Api {
  _OffGridFakeApi({
    this.routeSucceeds = true,
    this.routePoints = const [_ptA, _snappedB],
    this.heightValues = const [1200, 1450],
    this.traceMatchedPoints,
    this.traceEdges = const [],
    this.onRouteRequest,
  });

  bool routeSucceeds;
  List<ml.Geographic> routePoints;
  List<num> heightValues;
  List<Map<String, dynamic>>? traceMatchedPoints;
  List<Map<String, dynamic>> traceEdges;
  void Function(Map<String, dynamic> body)? onRouteRequest;

  int heightCallCount = 0;

  @override
  Dio build() {
    final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          Response ok(Object data) =>
              Response(requestOptions: options, statusCode: 200, data: data);
          if (options.path.contains('/geocoding/reverse')) {
            handler.resolve(ok({'features': <dynamic>[]}));
            return;
          }
          if (options.path.contains('/valhalla/height')) {
            heightCallCount++;
            final shape = (options.data as Map)['shape'] as List;
            handler.resolve(
              ok({
                'height': heightValues.length == shape.length
                    ? heightValues
                    : List<num>.generate(shape.length, (i) => 1200 + i * 50),
              }),
            );
            return;
          }
          if (options.path.contains('/valhalla/trace-attributes')) {
            handler.resolve(
              ok({
                'edges': traceEdges,
                'matched_points': traceMatchedPoints ?? const <dynamic>[],
              }),
            );
            return;
          }
          if (options.path.contains('/valhalla/route')) {
            if (options.data is Map) {
              onRouteRequest?.call(Map<String, dynamic>.from(options.data as Map));
            }
            if (!routeSucceeds) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                ),
              );
              return;
            }
            handler.resolve(
              ok({
                'trip': {
                  'legs': [
                    {
                      'shape': PolylineUtil.encode(routePoints, precision: 6),
                    },
                  ],
                  'summary': {'time': 600},
                },
              }),
            );
            return;
          }
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.unknown,
            ),
          );
        },
      ),
    );
    return dio;
  }
}

class _SeededRouteAnchors extends RouteAnchors {
  _SeededRouteAnchors(
    this._anchors,
    this._segments, {
    this.autoRoutingEnabled = true,
  });

  final List<RouteAnchor> _anchors;
  final List<RouteSegment> _segments;
  final bool autoRoutingEnabled;

  @override
  RouteAnchorsState build() {
    return RouteAnchorsState(
      anchors: _anchors,
      segments: _segments,
      autoRoutingEnabled: autoRoutingEnabled,
      travelProfile: 'pedestrian',
      costingOptions: null,
      undoStack: const [],
      redoStack: const [],
    );
  }
}

class _ScreenFakeMapState extends mpi.MapLibreMapState {
  static _ScreenFakeMapState? current;

  final fakeStyle = _RecordingStyle();
  final controller = FakeMapController();
  List<ml.RenderedFeature> nextHitFeatures = const [];

  @override
  ml.StyleController? get style => fakeStyle;

  @override
  void initState() {
    super.initState();
    current = this;
    camera = cameraFor();
    isInitialized = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onMapCreated?.call(this);
      widget.onStyleLoaded?.call(fakeStyle);
    });
  }

  @override
  Widget buildPlatformWidget(BuildContext context) => const SizedBox.expand();

  void click(ml.Geographic p) => widget.onEvent?.call(
    ml.MapEventClick(point: p, screenPoint: FakeMapController.project(p)),
  );

  @override
  ml.MapCamera getCamera() => camera!;

  @override
  Offset toScreenLocation(ml.Geographic g) => controller.toScreenLocation(g);

  @override
  ml.Geographic toLngLat(Offset o) => controller.toLngLat(o);

  @override
  List<Offset> toScreenLocations(List<ml.Geographic> l) =>
      controller.toScreenLocations(l);

  @override
  List<ml.RenderedFeature> featuresAtPoint(
    Offset point, {
    List<String>? layerIds,
  }) => nextHitFeatures;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ScreenFakePlatform extends mpi.MapLibrePlatform {
  @override
  mpi.MapLibreMapState createWidgetState() => _ScreenFakeMapState();
}

void main() {
  group('OffGridSegmentSheet widget (J1-3)', () {
    for (final locale in const [Locale('ro'), Locale('en')]) {
      testWidgets(
        'renders localized title, body, all 3 buttons (>=48dp) and returns exact choice in ${locale.languageCode}',
        (tester) async {
          final l10n = lookupAppLocalizations(locale);
          final choices = <(String label, OffGridResolutionChoice expected)>[
            (
              l10n.plannerOffGridRouteNearest,
              OffGridResolutionChoice.routeToNearest,
            ),
            (
              l10n.plannerOffGridContinueDirect,
              OffGridResolutionChoice.continueOffGrid,
            ),
            (
              l10n.plannerOffGridMoveAnchor,
              OffGridResolutionChoice.moveAnchor,
            ),
          ];

          for (final entry in choices) {
            OffGridResolutionChoice? result;
            await tester.pumpWidget(
              MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: locale,
                theme: ThemeData.light().copyWith(
                  extensions: const [OutdoorTokens.light()],
                ),
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) => ElevatedButton(
                      onPressed: () async {
                        result = await showOffGridSegmentSheet(ctx);
                      },
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            );

            await tester.tap(find.text('Open'));
            await tester.pumpAndSettle();

            expect(find.text(l10n.plannerOffGridTitle), findsOneWidget);
            expect(find.text(l10n.plannerOffGridBody), findsOneWidget);
            expect(find.text(l10n.plannerOffGridRouteNearest), findsOneWidget);
            expect(find.text(l10n.plannerOffGridContinueDirect), findsOneWidget);
            expect(find.text(l10n.plannerOffGridMoveAnchor), findsOneWidget);

            for (final btnKey in const [
              ValueKey('offgrid-choice-route-nearest'),
              ValueKey('offgrid-choice-continue-direct'),
              ValueKey('offgrid-choice-move-anchor'),
            ]) {
              final size = tester.getSize(find.byKey(btnKey));
              expect(size.height, greaterThanOrEqualTo(48.0));
            }

            await tester.tap(find.text(entry.$1));
            await tester.pumpAndSettle();
            expect(result, entry.$2);
          }
        },
      );
    }
  });

  group('segment.dart & RouteSegmentLayer offGrid support (J1-3)', () {
    test(
      'buildSegmentsGeoJson serializes state offGrid and segmentsRenderIdentically detects blocked -> offGrid',
      () {
        final blocked = RouteSegment(
          beforeAnchorId: 'a1',
          afterAnchorId: 'a2',
          polyline: const [_ptA, _ptB],
          state: SegmentState.blocked,
        );
        final offGrid = blocked.copyWith(state: SegmentState.offGrid);

        final decoded =
            jsonDecode(buildSegmentsGeoJson([offGrid])) as Map<String, Object?>;
        final feature =
            (decoded['features'] as List<Object?>).single as Map<String, Object?>;
        final props = feature['properties'] as Map<String, Object?>;

        expect(props['state'], 'offGrid');
        expect(segmentsRenderIdentically([blocked], [offGrid]), isFalse);
        expect(segmentsRenderIdentically([offGrid], [offGrid]), isTrue);

        final (first, second) = splitSegmentAt(
          offGrid,
          'mid',
          const ml.Geographic(lat: 45.402, lon: 25.452),
        );
        expect(first.state, SegmentState.offGrid);
        expect(second.state, SegmentState.offGrid);
      },
    );

    test(
      'RouteSegmentLayer adds route-segments-offgrid amber dashed LineStyleLayer and cleans up on remove',
      () async {
        final style = _RecordingStyle();
        final layer = RouteSegmentLayer();

        await layer.update(style, [
          const RouteSegment(
            beforeAnchorId: 'a1',
            afterAnchorId: 'a2',
            polyline: [_ptA, _ptB],
            state: SegmentState.offGrid,
          ),
        ]);

        final offGridLayers = style.addedLayers
            .whereType<ml.LineStyleLayer>()
            .where((l) => l.id == 'route-segments-offgrid')
            .toList();
        expect(offGridLayers, hasLength(1));

        final offGridLayer = offGridLayers.single;
        expect(offGridLayer.filter, const [
          '==',
          ['get', 'state'],
          'offGrid',
        ]);
        expect(offGridLayer.paint['line-color'], '#D97706');
        expect(offGridLayer.paint['line-width'], 3.5);
        expect(offGridLayer.paint['line-dasharray'], [2.0, 2.0]);

        await layer.remove(style);
        expect(style.removedLayerIds, contains('route-segments-offgrid'));
      },
    );
  });

  group('RouteAnchors off-grid resolution & constraint re-resolve (J1-3)', () {
    test(
      'acceptOffGridSegment sets SegmentState.offGrid, infers offGrid typedSpans, triggers _resolveElevation, and preserves undo()',
      () async {
        final api = _OffGridFakeApi(heightValues: const [1250, 1480]);
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => api),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a1', lat: 45.4000, lon: 25.4500),
                  RouteAnchor(id: 'a2', lat: 45.4040, lon: 25.4540),
                ],
                const [
                  RouteSegment(
                    beforeAnchorId: 'a1',
                    afterAnchorId: 'a2',
                    polyline: [_ptA, _ptC, _ptB],
                    state: SegmentState.blocked,
                  ),
                ],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        final accepted = notifier.acceptOffGridSegment('a1', 'a2');
        expect(accepted, isTrue);

        var seg = container.read(routeAnchorsProvider).segments.single;
        expect(seg.state, SegmentState.offGrid);
        expect(seg.polyline, const [_ptA, _ptB]);
        expect(seg.typedSpans, isNotNull);
        expect(seg.typedSpans!.single.surface, RouteSurfaceKind.offGrid);
        expect(seg.typedSpans!.single.wayType, RouteWayType.offGrid);

        await _flushAsyncWork();
        expect(api.heightCallCount, 1);

        seg = container.read(routeAnchorsProvider).segments.single;
        expect(seg.state, SegmentState.offGrid);
        expect(seg.elevations, const [1250.0, 1480.0]);
        expect(seg.elevationProfile, hasLength(2));
        expect(seg.typedSpans!.single.surface, RouteSurfaceKind.offGrid);

        notifier.undo();
        final undone = container.read(routeAnchorsProvider).segments.single;
        expect(undone.state, SegmentState.blocked);
        expect(undone.polyline, const [_ptA, _ptC, _ptB]);
      },
    );

    test(
      'routeSegmentToNearestTrail snaps via trace-attributes matched_points, preserves undo, and re-routes to routed',
      () async {
        final api = _OffGridFakeApi(
          routeSucceeds: true,
          routePoints: const [_ptA, _snappedB],
          traceMatchedPoints: [
            {'lat': _ptA.lat, 'lon': _ptA.lon, 'type': 'matched'},
            {'lat': _snappedB.lat, 'lon': _snappedB.lon, 'type': 'matched'},
          ],
        );
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => api),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a1', lat: 45.4000, lon: 25.4500),
                  RouteAnchor(id: 'a2', lat: 45.4040, lon: 25.4540),
                ],
                const [
                  RouteSegment(
                    beforeAnchorId: 'a1',
                    afterAnchorId: 'a2',
                    polyline: [_ptA, _ptB],
                    state: SegmentState.blocked,
                  ),
                ],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        final ok = await notifier.routeSegmentToNearestTrail('a1', 'a2');
        await _flushAsyncWork();

        expect(ok, isTrue);
        final state = container.read(routeAnchorsProvider);
        expect(state.anchors[1].lat, closeTo(_snappedB.lat, 1e-6));
        expect(state.anchors[1].lon, closeTo(_snappedB.lon, 1e-6));
        expect(state.segments.single.state, SegmentState.routed);
        expect(state.undoStack, hasLength(1));

        notifier.undo();
        final undone = container.read(routeAnchorsProvider);
        expect(undone.anchors[1].point, _ptB);
        expect(undone.segments.single.state, SegmentState.blocked);
      },
    );

    test(
      'routeSegmentToNearestTrail returns false offline when no other routed trail exists',
      () async {
        final container = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(_OfflineStatus.new),
            apiProvider.overrideWith(() => _OffGridFakeApi(routeSucceeds: false)),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a1', lat: 45.4000, lon: 25.4500),
                  RouteAnchor(id: 'a2', lat: 45.4040, lon: 25.4540),
                ],
                const [
                  RouteSegment(
                    beforeAnchorId: 'a1',
                    afterAnchorId: 'a2',
                    polyline: [_ptA, _ptB],
                    state: SegmentState.blocked,
                  ),
                ],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        final ok = await notifier.routeSegmentToNearestTrail('a1', 'a2');
        expect(ok, isFalse);
      },
    );

    test(
      'routeSegmentToNearestTrail offline fallback snaps to nearest point on existing routed polyline when autoRouting is off',
      () async {
        const routedMid = ml.Geographic(lat: 45.4020, lon: 25.4520);
        final container = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(_OfflineStatus.new),
            apiProvider.overrideWith(() => _OffGridFakeApi(routeSucceeds: false)),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a1', lat: 45.4000, lon: 25.4500),
                  RouteAnchor(id: 'a2', lat: 45.4040, lon: 25.4540),
                  RouteAnchor(id: 'a3', lat: 45.4021, lon: 25.4521),
                ],
                const [
                  RouteSegment(
                    beforeAnchorId: 'a1',
                    afterAnchorId: 'a2',
                    polyline: [_ptA, routedMid, _ptB],
                    state: SegmentState.routed,
                  ),
                  RouteSegment(
                    beforeAnchorId: 'a2',
                    afterAnchorId: 'a3',
                    polyline: [_ptB, ml.Geographic(lat: 45.4021, lon: 25.4521)],
                    state: SegmentState.blocked,
                  ),
                ],
                autoRoutingEnabled: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        final ok = await notifier.routeSegmentToNearestTrail('a2', 'a3');

        expect(ok, isTrue);
        final state = container.read(routeAnchorsProvider);
        expect(state.anchors[2].point, routedMid);
        expect(state.segments[1].state, SegmentState.straight);
      },
    );

    test(
      'updateRoutingConstraints updates costingOptions and re-resolves routed segments while preserving offGrid segments',
      () async {
        final capturedBodies = <Map<String, dynamic>>[];
        final api = _OffGridFakeApi(
          routeSucceeds: true,
          routePoints: const [_ptA, _ptB],
          onRouteRequest: capturedBodies.add,
        );
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => api),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a1', lat: 45.4000, lon: 25.4500),
                  RouteAnchor(id: 'a2', lat: 45.4040, lon: 25.4540),
                  RouteAnchor(id: 'a3', lat: 45.4080, lon: 25.4580),
                ],
                const [
                  RouteSegment(
                    beforeAnchorId: 'a1',
                    afterAnchorId: 'a2',
                    polyline: [_ptA, _ptB],
                    state: SegmentState.routed,
                  ),
                  RouteSegment(
                    beforeAnchorId: 'a2',
                    afterAnchorId: 'a3',
                    polyline: [_ptB, _ptC],
                    state: SegmentState.offGrid,
                  ),
                ],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        await notifier.updateRoutingConstraints(
          maxSacGrade: SacHikingGrade.t3,
          avoidSteepHills: true,
        );
        await _flushAsyncWork();

        final state = container.read(routeAnchorsProvider);
        expect(state.costingOptions?['max_hiking_difficulty'], 3);
        expect(state.costingOptions?['use_hills'], 0.15);
        // Only the non-offGrid segment was re-dispatched to Valhalla.
        expect(capturedBodies, hasLength(1));
        expect(
          capturedBodies.single['costing_options'],
          containsPair('pedestrian', containsPair('max_hiking_difficulty', 3)),
        );
        expect(state.segments[1].state, SegmentState.offGrid);
      },
    );
  });

  group('VoiceCuePlanner offGridApproach & offGridEntered (J1-3)', () {
    const enabledPrefs = SmartOutdoorPrefs(
      voiceCoachEnabled: true,
      voiceMinIntervalSeconds: 20,
    );

    test(
      'emits offGridApproach at <=120m before startM and offGridEntered inside range without duplicates',
      () {
        final planner = VoiceCuePlanner(localeCode: 'ro');
        const ranges = [(startM: 500.0, endM: 750.0)];
        var now = DateTime.utc(2026, 11, 24, 10, 0, 0);

        // 125m before start -> silent
        expect(
          planner.plan(
            alongTrackM: 375.0,
            response: null,
            prefs: enabledPrefs,
            offGridRanges: ranges,
            now: now,
          ),
          isEmpty,
        );

        // 115m before start (<= 120m) -> offGridApproach
        now = now.add(const Duration(seconds: 5));
        final approach = planner.plan(
          alongTrackM: 385.0,
          response: null,
          prefs: enabledPrefs,
          offGridRanges: ranges,
          now: now,
        );
        expect(approach, hasLength(1));
        expect(approach.single.kind, VoiceCueKind.offGridApproach);
        expect(approach.single.spokenText.toLowerCase(), contains('off-grid'));

        // Still approaching -> no duplicate
        now = now.add(const Duration(seconds: 25));
        expect(
          planner.plan(
            alongTrackM: 450.0,
            response: null,
            prefs: enabledPrefs,
            offGridRanges: ranges,
            now: now,
          ),
          isEmpty,
        );

        // Entered range [500, 750] even within cooldown -> offGridEntered
        now = now.add(const Duration(seconds: 5));
        final entered = planner.plan(
          alongTrackM: 505.0,
          response: null,
          prefs: enabledPrefs,
          offGridRanges: ranges,
          now: now,
        );
        expect(entered, hasLength(1));
        expect(entered.single.kind, VoiceCueKind.offGridEntered);
        expect(entered.single.spokenText.toLowerCase(), contains('off-grid'));

        // Still inside -> no duplicate
        now = now.add(const Duration(seconds: 30));
        expect(
          planner.plan(
            alongTrackM: 600.0,
            response: null,
            prefs: enabledPrefs,
            offGridRanges: ranges,
            now: now,
          ),
          isEmpty,
        );
      },
    );

    test('supports English phrasing and respects voiceCoachEnabled=false', () {
      final planner = VoiceCuePlanner(localeCode: 'en');
      const ranges = [(startM: 200.0, endM: 400.0)];

      expect(
        planner.plan(
          alongTrackM: 120.0,
          response: null,
          prefs: const SmartOutdoorPrefs(voiceCoachEnabled: false),
          offGridRanges: ranges,
        ),
        isEmpty,
      );

      final approach = planner.plan(
        alongTrackM: 120.0,
        response: null,
        prefs: enabledPrefs,
        offGridRanges: ranges,
      );
      expect(approach.single.kind, VoiceCueKind.offGridApproach);
      expect(approach.single.spokenText.toLowerCase(), contains('off-grid'));

      final entered = planner.plan(
        alongTrackM: 210.0,
        response: null,
        prefs: enabledPrefs,
        offGridRanges: ranges,
      );
      expect(entered.single.kind, VoiceCueKind.offGridEntered);
      expect(entered.single.spokenText.toLowerCase(), contains('off-grid'));
    });
  });

  group('RoutePlannerScreen integration (J1-3)', () {
    testWidgets(
      'tapping blocked segment opens OffGridSegmentSheet, Continue off-grid transitions to offGrid, and intelligence bar shows fitness pace & surface/waytype bars',
      (tester) async {
        mpi.MapLibrePlatform.instance = _ScreenFakePlatform();
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final store = _InMemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(fitnessPaceLevel: FitnessPaceLevel.relaxed),
        );
        final api = _OffGridFakeApi(
          routeSucceeds: true,
          routePoints: const [_ptA, _ptB],
          heightValues: const [1200, 1450],
          traceEdges: const [
            {
              'surface': 'dirt',
              'use': 'hiking',
              'sac_scale': 'demanding_mountain_hiking',
              'length': 1.5,
            },
          ],
        );

        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => api),
            mapStyleJsonProvider.overrideWith((ref) => '{}'),
            unitProvider.overrideWithValue('metric'),
            liveLocationProvider.overrideWith((ref) => const Stream.empty()),
            smartOutdoorPrefsStoreProvider.overrideWithValue(store),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              theme: ThemeData.light().copyWith(
                extensions: const [OutdoorTokens.light()],
              ),
              home: const RoutePlannerScreen(
                travelProfile: 'pedestrian',
                initialCenter: ml.Geographic(lat: 45.4, lon: 25.45),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final map = _ScreenFakeMapState.current!;
        final en = lookupAppLocalizations(const Locale('en'));

        // First two anchors route cleanly so we verify SurfaceBreakdownBar / WaytypeBreakdownBar & DualDifficulty.
        map.click(_ptA);
        await tester.pump();
        map.click(_ptB);
        await tester.pump();
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('route-intelligence-bar')), findsOneWidget);
        expect(find.byType(SurfaceBreakdownBar), findsOneWidget);
        expect(find.byType(WaytypeBreakdownBar), findsOneWidget);
        // Relaxed pace (1.28x on 600s = 768s -> 13 min) reflected in summary bar.
        expect(find.textContaining('13 min'), findsOneWidget);
        expect(
          find.text(en.plannerDifficultyDualBadge('F1', 'T3')),
          findsOneWidget,
        );

        // Next tap fails routing -> segment becomes blocked -> OffGridSegmentSheet opens.
        api.routeSucceeds = false;
        map.click(_ptC);
        await tester.pump();
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        expect(find.byType(OffGridSegmentSheet), findsOneWidget);
        expect(find.text(en.plannerOffGridTitle), findsOneWidget);

        // Choose Continue off-grid.
        await tester.tap(find.text(en.plannerOffGridContinueDirect));
        await tester.pump();
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        final segments = container.read(routeAnchorsProvider).segments;
        expect(segments, hasLength(2));
        expect(segments[1].state, SegmentState.offGrid);
        expect(map.fakeStyle.uploads.last, contains('"state":"offGrid"'));
      },
    );

    testWidgets(
      'tapping blocked line on map opens OffGridSegmentSheet and handles Retry, Move waypoint, and Route to nearest trail',
      (tester) async {
        mpi.MapLibrePlatform.instance = _ScreenFakePlatform();
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final api = _OffGridFakeApi(
          routeSucceeds: false,
          routePoints: const [_ptA, _snappedB],
          traceMatchedPoints: [
            {'lat': _ptA.lat, 'lon': _ptA.lon, 'type': 'matched'},
            {'lat': _snappedB.lat, 'lon': _snappedB.lon, 'type': 'matched'},
          ],
        );
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => api),
            mapStyleJsonProvider.overrideWith((ref) => '{}'),
            unitProvider.overrideWithValue('metric'),
            liveLocationProvider.overrideWith((ref) => const Stream.empty()),
            smartOutdoorPrefsStoreProvider.overrideWithValue(
              _InMemorySmartOutdoorPrefsStore(),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              theme: ThemeData.light().copyWith(
                extensions: const [OutdoorTokens.light()],
              ),
              home: const RoutePlannerScreen(
                travelProfile: 'pedestrian',
                initialCenter: ml.Geographic(lat: 45.4, lon: 25.45),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final map = _ScreenFakeMapState.current!;
        final en = lookupAppLocalizations(const Locale('en'));

        // First segment fails routing -> OffGridSegmentSheet opens automatically.
        map.click(_ptA);
        await tester.pump();
        map.click(_ptB);
        await tester.pump();
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        expect(find.byType(OffGridSegmentSheet), findsOneWidget);

        // Dismiss sheet without choosing, then tap the blocked line on the map.
        Navigator.of(tester.element(find.byType(OffGridSegmentSheet))).pop();
        await tester.pumpAndSettle();
        expect(find.byType(OffGridSegmentSheet), findsNothing);

        final seg = container.read(routeAnchorsProvider).segments.single;
        expect(seg.state, SegmentState.blocked);

        map.nextHitFeatures = [
          ml.RenderedFeature(
            id: 1,
            properties: {
              'beforeAnchorId': seg.beforeAnchorId,
              'afterAnchorId': seg.afterAnchorId,
              'state': 'blocked',
            },
          ),
        ];
        map.click(_ptA);
        await tester.pumpAndSettle();
        expect(find.byType(OffGridSegmentSheet), findsOneWidget);

        // 1) Tap Move waypoint -> selects afterAnchor and shows localized move hint.
        await tester.tap(find.text(en.plannerOffGridMoveAnchor));
        await tester.pumpAndSettle();
        final anchorLayer = tester.widget<RouteAnchorLayer>(
          find.byType(RouteAnchorLayer),
        );
        expect(anchorLayer.selectedAnchorId, seg.afterAnchorId);
        expect(
          container.read(toastProvider).map((t) => t.text),
          contains(en.plannerOffGridMoveAnchor),
        );

        // 2) Tap blocked line again and choose Retry segment -> localized retry toast.
        map.click(_ptA);
        await tester.pumpAndSettle();
        expect(find.byType(OffGridSegmentSheet), findsOneWidget);
        await tester.tap(find.text(en.plannerOffGridRetry));
        await tester.pump();
        expect(
          container.read(toastProvider).map((t) => t.text),
          contains(en.plannerOffGridRetryingToast),
        );
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        // Retry still failed -> sheet reopened; now make routing succeed and choose Route to nearest trail.
        api.routeSucceeds = true;
        expect(find.byType(OffGridSegmentSheet), findsOneWidget);
        await tester.tap(find.text(en.plannerOffGridRouteNearest));
        await tester.pump();
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        final resolvedState = container.read(routeAnchorsProvider);
        expect(resolvedState.segments.single.state, SegmentState.routed);
        expect(resolvedState.anchors[1].point.lat, closeTo(_snappedB.lat, 1e-6));

        // Let the 4s toast auto-dismiss timers drain cleanly before test teardown.
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });
}
