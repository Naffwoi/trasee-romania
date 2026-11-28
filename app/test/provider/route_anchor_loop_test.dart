// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/route_planner/planner_poi_overlay.dart';
import 'package:hiiko/components/route_planner/route_alerts_banner.dart';
import 'package:hiiko/components/route_planner/route_anchor_list_tab.dart';
import 'package:hiiko/components/trail/route_weather_strip.dart';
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
import 'package:hiiko/services/planner_poi_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/geo/reverse_geocode.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/route_intelligence_analyzer.dart';
import 'package:hiiko/util/route/route_surface_waytype_analyzer.dart';

import '../components/map/map_test_harness.dart';

const _anchorA = Geographic(lat: 45.4000, lon: 25.4000);
const _anchorB = Geographic(lat: 45.4050, lon: 25.4050);
const _anchorC = Geographic(lat: 45.4100, lon: 25.4100);

// ~10 m north of _anchorA (well within the 15 m closed-loop threshold).
const _anchorNearA = Geographic(lat: 45.40009, lon: 25.4000);

const _locA = ReverseLocationResult(
  label: 'Bușteni Trailhead',
  fullLabel: 'Bușteni Trailhead, Romania',
  country: 'Romania',
);
const _locB = ReverseLocationResult(
  label: 'Valea Cerbului',
  fullLabel: 'Valea Cerbului, Romania',
  country: 'Romania',
);
const _locC = ReverseLocationResult(
  label: 'Cabana Omu',
  fullLabel: 'Cabana Omu, Romania',
  country: 'Romania',
);

Future<void> _flushAsyncWork() async {
  await Future<void>.delayed(const Duration(milliseconds: 50));
}

Map<String, dynamic> _tripData(List<Geographic> pts, {double timeSec = 120}) {
  return {
    'trip': {
      'legs': [
        {'shape': PolylineUtil.encode(pts, precision: 6)},
      ],
      'summary': {'time': timeSec},
    },
  };
}

class _FakeApi extends Api {
  _FakeApi({
    this.onRouteRequest,
    this.onReverseGeocodeRequest,
  });

  final FutureOr<Map<String, dynamic>?> Function(RequestOptions options)?
      onRouteRequest;
  final void Function(RequestOptions options)? onReverseGeocodeRequest;

  @override
  Dio build() {
    final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.path.contains('/geocoding/reverse')) {
            onReverseGeocodeRequest?.call(options);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'features': <dynamic>[]},
              ),
            );
            return;
          }
          if (options.path.contains('/valhalla/height')) {
            final shape = (options.data as Map)['shape'] as List;
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'height': List.filled(shape.length, 1400)},
              ),
            );
            return;
          }
          if (options.path.contains('/valhalla/trace-attributes')) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: const {
                  'edges': <dynamic>[],
                  'matched_points': <dynamic>[],
                },
              ),
            );
            return;
          }
          if (options.path.contains('/valhalla/route')) {
            final payload = await onRouteRequest?.call(options);
            if (payload != null) {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: payload,
                ),
              );
            } else {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                ),
              );
            }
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
    this.travelProfile = 'pedestrian',
  });

  final List<RouteAnchor> _anchors;
  final List<RouteSegment> _segments;
  final bool autoRoutingEnabled;
  final String travelProfile;

  @override
  RouteAnchorsState build() {
    return RouteAnchorsState(
      anchors: _anchors,
      segments: _segments,
      autoRoutingEnabled: autoRoutingEnabled,
      travelProfile: travelProfile,
      costingOptions: null,
      undoStack: const [],
      redoStack: const [],
    );
  }
}

void main() {
  group('RouteAnchors - closeLoop()', () {
    test('no-ops below 2 anchors without dirtying undo stack', () async {
      var routeCalls = 0;
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(
            () => _FakeApi(
              onRouteRequest: (_) {
                routeCalls++;
                return null;
              },
            ),
          ),
          routeAnchorsProvider.overrideWith(
            () => _SeededRouteAnchors(
              const [RouteAnchor(id: 'a', lat: 45.4, lon: 25.4)],
              const [],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(routeAnchorsProvider, (_, _) {});

      await container.read(routeAnchorsProvider.notifier).closeLoop();

      final state = container.read(routeAnchorsProvider);
      expect(state.anchors, hasLength(1));
      expect(state.segments, isEmpty);
      expect(state.undoStack, isEmpty);
      expect(routeCalls, 0);
    });

    test(
      'appends closing anchor at first anchor coords, routes C -> A_end, and '
      'reverts cleanly on single undo()',
      () async {
        final routeRequests = <List<dynamic>>[];
        final closingPolyline = [
          _anchorC,
          const Geographic(lat: 45.405, lon: 25.402),
          _anchorA,
        ];
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(
              () => _FakeApi(
                onRouteRequest: (options) {
                  final locs = (options.data as Map)['locations'] as List;
                  routeRequests.add(locs);
                  return _tripData(closingPolyline);
                },
              ),
            ),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(
                    id: 'a',
                    lat: 45.4000,
                    lon: 25.4000,
                    location: _locA,
                  ),
                  RouteAnchor(
                    id: 'b',
                    lat: 45.4050,
                    lon: 25.4050,
                    location: _locB,
                  ),
                  RouteAnchor(
                    id: 'c',
                    lat: 45.4100,
                    lon: 25.4100,
                    location: _locC,
                  ),
                ],
                const [
                  RouteSegment(
                    beforeAnchorId: 'a',
                    afterAnchorId: 'b',
                    polyline: [_anchorA, _anchorB],
                    state: SegmentState.routed,
                  ),
                  RouteSegment(
                    beforeAnchorId: 'b',
                    afterAnchorId: 'c',
                    polyline: [_anchorB, _anchorC],
                    state: SegmentState.routed,
                  ),
                ],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        await notifier.closeLoop();
        await _flushAsyncWork();

        final state = container.read(routeAnchorsProvider);
        expect(state.anchors, hasLength(4));
        expect(state.anchors.last.id, isNot('a'));
        expect(state.anchors.last.lat, _anchorA.lat);
        expect(state.anchors.last.lon, _anchorA.lon);
        expect(state.anchors.last.location, _locA);

        expect(state.orderedSegments, hasLength(3));
        final closingSeg = state.orderedSegments.last;
        expect(closingSeg.beforeAnchorId, 'c');
        expect(closingSeg.afterAnchorId, state.anchors.last.id);
        expect(closingSeg.state, SegmentState.routed);
        expect(closingSeg.polyline.first.lat, closeTo(_anchorC.lat, 1e-5));
        expect(closingSeg.polyline.last.lat, closeTo(_anchorA.lat, 1e-5));
        expect(routeRequests, hasLength(1));

        // Single undo restores original [A, B, C] state.
        expect(state.undoStack, hasLength(1));
        notifier.undo();

        final afterUndo = container.read(routeAnchorsProvider);
        expect(afterUndo.anchors.map((a) => a.id).toList(), ['a', 'b', 'c']);
        expect(afterUndo.segments, hasLength(2));
        expect(afterUndo.undoStack, isEmpty);
      },
    );

    test(
      'creates straight closing segment with inferred typedSpans when '
      'autoRoutingEnabled is false',
      () async {
        var routeCalls = 0;
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(
              () => _FakeApi(
                onRouteRequest: (_) {
                  routeCalls++;
                  return null;
                },
              ),
            ),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                  RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
                ],
                const [
                  RouteSegment(
                    beforeAnchorId: 'a',
                    afterAnchorId: 'b',
                    polyline: [_anchorA, _anchorB],
                    state: SegmentState.straight,
                  ),
                ],
                autoRoutingEnabled: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        await container.read(routeAnchorsProvider.notifier).closeLoop();
        await _flushAsyncWork();

        final state = container.read(routeAnchorsProvider);
        expect(routeCalls, 0);
        expect(state.anchors, hasLength(3));
        expect(state.orderedSegments, hasLength(2));
        final closing = state.orderedSegments.last;
        expect(closing.state, SegmentState.straight);
        expect(closing.typedSpans, isNotNull);
        expect(closing.typedSpans, isNotEmpty);
        expect(closing.elevations, isNotNull);
      },
    );

    test(
      'no-ops safely when first and last anchors are already <= 15 m apart',
      () async {
        var routeCalls = 0;
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(
              () => _FakeApi(
                onRouteRequest: (_) {
                  routeCalls++;
                  return null;
                },
              ),
            ),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                [
                  const RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                  const RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
                  RouteAnchor(
                    id: 'a_end',
                    lat: _anchorNearA.lat,
                    lon: _anchorNearA.lon,
                  ),
                ],
                [
                  const RouteSegment(
                    beforeAnchorId: 'a',
                    afterAnchorId: 'b',
                    polyline: [_anchorA, _anchorB],
                    state: SegmentState.routed,
                  ),
                  RouteSegment(
                    beforeAnchorId: 'b',
                    afterAnchorId: 'a_end',
                    polyline: [_anchorB, _anchorNearA],
                    state: SegmentState.routed,
                  ),
                ],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        await container.read(routeAnchorsProvider.notifier).closeLoop();

        final state = container.read(routeAnchorsProvider);
        expect(state.anchors, hasLength(3));
        expect(state.segments, hasLength(2));
        expect(state.undoStack, isEmpty);
        expect(routeCalls, 0);
      },
    );
  });

  group('RouteAnchors - makeOutAndBack()', () {
    test('no-ops below 2 anchors without pushing undo', () async {
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => _FakeApi()),
          routeAnchorsProvider.overrideWith(
            () => _SeededRouteAnchors(
              const [RouteAnchor(id: 'a', lat: 45.4, lon: 25.4)],
              const [],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(routeAnchorsProvider, (_, _) {});

      await container.read(routeAnchorsProvider.notifier).makeOutAndBack();

      final state = container.read(routeAnchorsProvider);
      expect(state.anchors, hasLength(1));
      expect(state.undoStack, isEmpty);
    });

    test(
      'for pedestrian, builds 2n - 1 anchors [A, B, C, B\', A\'] reusing '
      'reversed polylines, elevations, and typedSpans with zero Valhalla hops '
      'and single-step undo()',
      () async {
        var valhallaRouteCalls = 0;
        const pABMid = Geographic(lat: 45.4025, lon: 25.4025);
        const pBCMid = Geographic(lat: 45.4075, lon: 25.4075);

        const segABSpans = [
          RouteTypedSpan(
            startDistanceM: 0,
            endDistanceM: 300,
            surface: RouteSurfaceKind.asphalt,
            wayType: RouteWayType.road,
            sacGrade: SacHikingGrade.t1,
          ),
          RouteTypedSpan(
            startDistanceM: 300,
            endDistanceM: 800,
            surface: RouteSurfaceKind.singletrack,
            wayType: RouteWayType.hikingPath,
            sacGrade: SacHikingGrade.t2,
          ),
        ];
        const segBCSpans = [
          RouteTypedSpan(
            startDistanceM: 0,
            endDistanceM: 700,
            surface: RouteSurfaceKind.offGrid,
            wayType: RouteWayType.offGrid,
          ),
        ];

        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(
              () => _FakeApi(
                onRouteRequest: (_) {
                  valhallaRouteCalls++;
                  return null;
                },
              ),
            ),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(
                    id: 'a',
                    lat: 45.4000,
                    lon: 25.4000,
                    location: _locA,
                  ),
                  RouteAnchor(
                    id: 'b',
                    lat: 45.4050,
                    lon: 25.4050,
                    location: _locB,
                  ),
                  RouteAnchor(
                    id: 'c',
                    lat: 45.4100,
                    lon: 25.4100,
                    location: _locC,
                  ),
                ],
                const [
                  RouteSegment(
                    beforeAnchorId: 'a',
                    afterAnchorId: 'b',
                    polyline: [_anchorA, pABMid, _anchorB],
                    state: SegmentState.routed,
                    durationSeconds: 600,
                    elevationProfile: [_anchorA, pABMid, _anchorB],
                    elevations: [900.0, 1100.0, 1300.0],
                    typedSpans: segABSpans,
                  ),
                  RouteSegment(
                    beforeAnchorId: 'b',
                    afterAnchorId: 'c',
                    polyline: [_anchorB, pBCMid, _anchorC],
                    state: SegmentState.offGrid,
                    elevationProfile: [_anchorB, pBCMid, _anchorC],
                    elevations: [1300.0, 1600.0, 1900.0],
                    typedSpans: segBCSpans,
                  ),
                ],
                travelProfile: 'pedestrian',
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        await notifier.makeOutAndBack();

        expect(valhallaRouteCalls, 0);

        final state = container.read(routeAnchorsProvider);
        expect(state.anchors, hasLength(5));
        expect(state.anchors.map((a) => a.location).toList(), [
          _locA,
          _locB,
          _locC,
          _locB,
          _locA,
        ]);
        // Mirrored anchors must have distinct unique IDs.
        expect(state.anchors.map((a) => a.id).toSet(), hasLength(5));

        final ordered = state.orderedSegments;
        expect(ordered, hasLength(4));

        // Return leg C -> B' mirrors B -> C (offGrid).
        final segCB = ordered[2];
        expect(segCB.state, SegmentState.offGrid);
        expect(segCB.polyline, [_anchorC, pBCMid, _anchorB]);
        expect(segCB.elevations, [1900.0, 1600.0, 1300.0]);
        expect(segCB.typedSpans, hasLength(1));
        expect(segCB.typedSpans!.single.surface, RouteSurfaceKind.offGrid);

        // Return leg B' -> A' mirrors A -> B (routed) with reversed spans.
        final segBA = ordered[3];
        expect(segBA.state, SegmentState.routed);
        expect(segBA.polyline, [_anchorB, pABMid, _anchorA]);
        expect(segBA.elevations, [1300.0, 1100.0, 900.0]);
        expect(segBA.durationSeconds, 600);
        expect(segBA.typedSpans, hasLength(2));
        expect(segBA.typedSpans![0].surface, RouteSurfaceKind.singletrack);
        expect(segBA.typedSpans![0].startDistanceM, 0);
        expect(segBA.typedSpans![0].endDistanceM, 500);
        expect(segBA.typedSpans![1].surface, RouteSurfaceKind.asphalt);
        expect(segBA.typedSpans![1].startDistanceM, 500);
        expect(segBA.typedSpans![1].endDistanceM, 800);

        // Single undo restores the 3-anchor route.
        expect(state.undoStack, hasLength(1));
        notifier.undo();

        final undone = container.read(routeAnchorsProvider);
        expect(undone.anchors.map((a) => a.id).toList(), ['a', 'b', 'c']);
        expect(undone.segments, hasLength(2));
        expect(undone.undoStack, isEmpty);
      },
    );

    test(
      'for bicycle with autoRoutingEnabled, resolves mirrored segments via '
      'Valhalla to respect one-way roads',
      () async {
        final routeRequests = <List<dynamic>>[];
        const detourCtoB = Geographic(lat: 45.408, lon: 25.401);
        const detourBtoA = Geographic(lat: 45.403, lon: 25.399);

        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(
              () => _FakeApi(
                onRouteRequest: (options) {
                  final data = options.data as Map;
                  expect(data['costing'], 'bicycle');
                  final locs = data['locations'] as List;
                  routeRequests.add(locs);
                  final fromLat = (locs[0] as Map)['lat'] as double;
                  if ((fromLat - _anchorC.lat).abs() < 1e-6) {
                    return _tripData([_anchorC, detourCtoB, _anchorB]);
                  }
                  return _tripData([_anchorB, detourBtoA, _anchorA]);
                },
              ),
            ),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                  RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
                  RouteAnchor(id: 'c', lat: 45.4100, lon: 25.4100),
                ],
                const [
                  RouteSegment(
                    beforeAnchorId: 'a',
                    afterAnchorId: 'b',
                    polyline: [_anchorA, _anchorB],
                    state: SegmentState.routed,
                  ),
                  RouteSegment(
                    beforeAnchorId: 'b',
                    afterAnchorId: 'c',
                    polyline: [_anchorB, _anchorC],
                    state: SegmentState.routed,
                  ),
                ],
                autoRoutingEnabled: true,
                travelProfile: 'bicycle',
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        await notifier.makeOutAndBack();
        await _flushAsyncWork();

        expect(routeRequests, hasLength(2));
        final ordered = container.read(routeAnchorsProvider).orderedSegments;
        expect(ordered, hasLength(4));
        expect(ordered[2].state, SegmentState.routed);
        expect(ordered[2].polyline[1].lon, closeTo(detourCtoB.lon, 1e-5));
        expect(ordered[3].state, SegmentState.routed);
        expect(ordered[3].polyline[1].lon, closeTo(detourBtoA.lon, 1e-5));

        notifier.undo();
        expect(container.read(routeAnchorsProvider).anchors, hasLength(3));
      },
    );

    test('mirrors a 2-anchor route [A, B] into 3 anchors [A, B, A\']', () async {
      var valhallaRouteCalls = 0;
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(
            () => _FakeApi(
              onRouteRequest: (_) {
                valhallaRouteCalls++;
                return null;
              },
            ),
          ),
          routeAnchorsProvider.overrideWith(
            () => _SeededRouteAnchors(
              const [
                RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
              ],
              const [
                RouteSegment(
                  beforeAnchorId: 'a',
                  afterAnchorId: 'b',
                  polyline: [_anchorA, _anchorB],
                  state: SegmentState.routed,
                  elevationProfile: [_anchorA, _anchorB],
                  elevations: [1000.0, 1200.0],
                ),
              ],
              travelProfile: 'pedestrian',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(routeAnchorsProvider, (_, _) {});

      await container.read(routeAnchorsProvider.notifier).makeOutAndBack();

      expect(valhallaRouteCalls, 0);
      final state = container.read(routeAnchorsProvider);
      expect(state.anchors, hasLength(3));
      expect(state.anchors.last.lat, _anchorA.lat);
      expect(state.anchors.last.lon, _anchorA.lon);
      expect(state.orderedSegments, hasLength(2));
      expect(state.orderedSegments.last.elevations, [1200.0, 1000.0]);
    });
  });

  group('RouteAlertsBanner', () {
    Widget wrapWithApp(Widget child) {
      return MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(body: child),
      );
    }

    testWidgets('renders SizedBox.shrink when there are no alerts', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithApp(
          RouteAlertsBanner(
            report: const RouteIntelligenceReport(
              totalDistanceM: 3200,
              elevationGainM: 180,
              elevationLossM: 180,
              maxElevationM: 950,
              estimatedDurationSeconds: 3600,
              steepWarnings: [],
              hasAlpineExposure: false,
            ),
            offGridSegmentCount: 0,
            polylines: const [
              [_anchorA, _anchorB],
            ],
          ),
        ),
      );

      expect(find.byKey(const ValueKey('route-alerts-banner')), findsNothing);
      expect(find.byType(SizedBox), findsOneWidget);
    });

    testWidgets(
      'emits plannerAlertNoWater when stretch >= 6.0 km has no water within '
      '300 m, and suppresses it when midpoint water breaks the gap',
      (tester) async {
        const start = Geographic(lat: 45.4000, lon: 25.4000);
        // ~8.0 km north along same meridian.
        const end = Geographic(lat: 45.4720, lon: 25.4000);
        const midWater = (lat: 45.4360, lon: 25.4000);

        const report = RouteIntelligenceReport(
          totalDistanceM: 8000,
          elevationGainM: 400,
          elevationLossM: 100,
          maxElevationM: 1400,
          estimatedDurationSeconds: 7200,
          steepWarnings: [],
          hasAlpineExposure: false,
        );

        await tester.pumpWidget(
          wrapWithApp(
            const RouteAlertsBanner(
              report: report,
              polylines: [
                [start, end],
              ],
              waterPoints: [],
            ),
          ),
        );

        expect(find.text('Route alerts (1)'), findsOneWidget);
        // Collapsed by default: water alert text is not shown until tapped.
        expect(find.text('No known water source for 8.0 km'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('route-alerts-banner')));
        await tester.pumpAndSettle();

        expect(find.text('No known water source for 8.0 km'), findsOneWidget);

        // Tap again to collapse.
        await tester.tap(find.byKey(const ValueKey('route-alerts-banner')));
        await tester.pumpAndSettle();
        expect(find.text('No known water source for 8.0 km'), findsNothing);

        // Now add a water source at the midpoint (splits into ~3.7 km + ~3.7 km).
        await tester.pumpWidget(
          wrapWithApp(
            const RouteAlertsBanner(
              report: report,
              polylines: [
                [start, end],
              ],
              waterPoints: [midWater],
            ),
          ),
        );

        expect(find.byKey(const ValueKey('route-alerts-banner')), findsNothing);
      },
    );

    testWidgets(
      'aggregates steep grade, alpine ridge exposure, off-grid count, and '
      'water gap, and expands/collapses on tap',
      (tester) async {
        const start = Geographic(lat: 45.4000, lon: 25.4000);
        const end = Geographic(lat: 45.4630, lon: 25.4000); // ~7.0 km

        const report = RouteIntelligenceReport(
          totalDistanceM: 7000,
          elevationGainM: 900,
          elevationLossM: 200,
          maxElevationM: 2150,
          estimatedDurationSeconds: 9000,
          steepWarnings: [
            SteepGradeWarning(
              startDistanceM: 1000,
              endDistanceM: 1800,
              lengthM: 800,
              avgGradePct: 24.4,
            ),
          ],
          hasAlpineExposure: true,
        );

        await tester.pumpWidget(
          wrapWithApp(
            const RouteAlertsBanner(
              report: report,
              offGridSegmentCount: 2,
              polylines: [
                [start, end],
              ],
              waterPoints: [],
            ),
          ),
        );

        expect(find.text('Route alerts (4)'), findsOneWidget);
        expect(find.text('Exposed alpine ridge'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('route-alerts-banner')));
        await tester.pumpAndSettle();

        expect(find.text('Steep grade (24%) over 0.8 km'), findsOneWidget);
        expect(find.text('Exposed alpine ridge'), findsOneWidget);
        expect(find.text('2 off-grid segments'), findsOneWidget);
        expect(find.text('No known water source for 7.0 km'), findsOneWidget);
      },
    );

    test(
      'maxDryStretchMeters treats water <= 300 m perpendicular as covering and '
      '> 300 m as uncovered across multi-segment routes',
      () {
        const p0 = Geographic(lat: 45.4000, lon: 25.4000);
        const p1 = Geographic(lat: 45.4360, lon: 25.4000); // ~4.0 km
        const p2 = Geographic(lat: 45.4720, lon: 25.4000); // ~8.0 km total
        // ~200 m east of p1 (within 300 m radius).
        const nearWater = (lat: 45.4360, lon: 25.4025);
        // ~450 m east of p1 (outside 300 m radius).
        const farWater = (lat: 45.4360, lon: 25.4058);

        final coveredDryM = RouteAlertsBanner.maxDryStretchMeters(
          const [
            [p0, p1],
            [p1, p2],
          ],
          const [nearWater],
        );
        expect(coveredDryM, lessThan(4500.0));

        final uncoveredDryM = RouteAlertsBanner.maxDryStretchMeters(
          const [
            [p0, p1],
            [p1, p2],
          ],
          const [farWater],
        );
        expect(uncoveredDryM, greaterThan(7500.0));
      },
    );

    testWidgets('renders Romanian strings cleanly for alerts', (tester) async {
      const start = Geographic(lat: 45.4000, lon: 25.4000);
      const end = Geographic(lat: 45.4630, lon: 25.4000);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: const Scaffold(
            body: RouteAlertsBanner(
              report: RouteIntelligenceReport(
                totalDistanceM: 7000,
                elevationGainM: 400,
                elevationLossM: 100,
                maxElevationM: 1500,
                estimatedDurationSeconds: 7000,
                steepWarnings: [],
                hasAlpineExposure: false,
              ),
              offGridSegmentCount: 1,
              polylines: [
                [start, end],
              ],
              waterPoints: [],
            ),
          ),
        ),
      );

      expect(find.text('Atenționări pe traseu (2)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('route-alerts-banner')));
      await tester.pumpAndSettle();
      expect(find.text('1 segment off-grid'), findsOneWidget);
      expect(
        find.text('Fără sursă de apă cunoscută pe 7,0 km'),
        findsOneWidget,
      );
    });
  });

  group('RouteAnchorListTab loop action chips', () {
    testWidgets(
      'disables close loop and out & back below 2 anchors, disables close loop '
      'when already <= 15 m, and enables both on open >= 2 anchor routes',
      (tester) async {
        final singleAnchorContainer = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => _FakeApi()),
            unitProvider.overrideWithValue('metric'),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [RouteAnchor(id: 'a', lat: 45.4, lon: 25.4)],
                const [],
              ),
            ),
          ],
        );
        addTearDown(singleAnchorContainer.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: singleAnchorContainer,
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: Scaffold(body: RouteAnchorListTab()),
            ),
          ),
        );
        await tester.pump();

        var closeChip = tester.widget<ActionChip>(
          find.byKey(const ValueKey('planner-close-loop-chip')),
        );
        var outBackChip = tester.widget<ActionChip>(
          find.byKey(const ValueKey('planner-out-and-back-chip')),
        );
        expect(closeChip.onPressed, isNull);
        expect(outBackChip.onPressed, isNull);

        // Now test already-closed loop (<= 15 m): close loop disabled, out & back enabled.
        final closedLoopContainer = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => _FakeApi()),
            unitProvider.overrideWithValue('metric'),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                [
                  const RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                  const RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
                  RouteAnchor(
                    id: 'c',
                    lat: _anchorNearA.lat,
                    lon: _anchorNearA.lon,
                  ),
                ],
                [
                  const RouteSegment(
                    beforeAnchorId: 'a',
                    afterAnchorId: 'b',
                    polyline: [_anchorA, _anchorB],
                    state: SegmentState.routed,
                  ),
                  RouteSegment(
                    beforeAnchorId: 'b',
                    afterAnchorId: 'c',
                    polyline: [_anchorB, _anchorNearA],
                    state: SegmentState.routed,
                  ),
                ],
              ),
            ),
          ],
        );
        addTearDown(closedLoopContainer.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: closedLoopContainer,
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: Scaffold(body: RouteAnchorListTab()),
            ),
          ),
        );
        await tester.pump();

        closeChip = tester.widget<ActionChip>(
          find.byKey(const ValueKey('planner-close-loop-chip')),
        );
        outBackChip = tester.widget<ActionChip>(
          find.byKey(const ValueKey('planner-out-and-back-chip')),
        );
        expect(closeChip.onPressed, isNull);
        expect(outBackChip.onPressed, isNotNull);

        // Open route (>= 2 anchors, > 15 m): both chips enabled and tapping Close loop closes it.
        final openContainer = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => _FakeApi()),
            unitProvider.overrideWithValue('metric'),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                  RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
                ],
                const [
                  RouteSegment(
                    beforeAnchorId: 'a',
                    afterAnchorId: 'b',
                    polyline: [_anchorA, _anchorB],
                    state: SegmentState.routed,
                  ),
                ],
                autoRoutingEnabled: false,
              ),
            ),
          ],
        );
        addTearDown(openContainer.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: openContainer,
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: Scaffold(body: RouteAnchorListTab()),
            ),
          ),
        );
        await tester.pump();

        closeChip = tester.widget<ActionChip>(
          find.byKey(const ValueKey('planner-close-loop-chip')),
        );
        outBackChip = tester.widget<ActionChip>(
          find.byKey(const ValueKey('planner-out-and-back-chip')),
        );
        expect(closeChip.onPressed, isNotNull);
        expect(outBackChip.onPressed, isNotNull);

        await tester.tap(find.byKey(const ValueKey('planner-close-loop-chip')));
        await tester.pumpAndSettle();
        expect(openContainer.read(routeAnchorsProvider).anchors, hasLength(3));

        await tester.tap(
          find.byKey(const ValueKey('planner-out-and-back-chip')),
        );
        await tester.pumpAndSettle();
        expect(openContainer.read(routeAnchorsProvider).anchors, hasLength(5));
      },
    );
  });

  group('RouteAnchors - insertAnchorAtIndex()', () {
    test('inserts at index 0 on empty route with single undo', () async {
      var routeCalls = 0;
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(
            () => _FakeApi(
              onRouteRequest: (_) {
                routeCalls++;
                return null;
              },
            ),
          ),
          routeAnchorsProvider.overrideWith(
            () => _SeededRouteAnchors(const [], const []),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(routeAnchorsProvider, (_, _) {});

      final notifier = container.read(routeAnchorsProvider.notifier);
      await notifier.insertAnchorAtIndex(0, _anchorA, presetLocation: _locA);

      final state = container.read(routeAnchorsProvider);
      expect(state.anchors, hasLength(1));
      expect(state.anchors.single.location, _locA);
      expect(state.segments, isEmpty);
      expect(state.undoStack, hasLength(1));
      expect(routeCalls, 0);

      notifier.undo();
      expect(container.read(routeAnchorsProvider).anchors, isEmpty);
    });

    test(
      'inserts in middle of 4-anchor route, re-routes ONLY the <=2 adjacent '
      'segments, preserves A->B and C->D verbatim, and restores on single undo()',
      () async {
        const anchorD = Geographic(lat: 45.4150, lon: 25.4150);
        const poiPt = Geographic(lat: 45.4070, lon: 25.4090);
        const poiLoc = ReverseLocationResult(
          label: 'Izvorul Cerbului',
          fullLabel: 'Izvorul Cerbului',
          country: '',
        );

        const segAB = RouteSegment(
          beforeAnchorId: 'a',
          afterAnchorId: 'b',
          polyline: [_anchorA, _anchorB],
          state: SegmentState.routed,
          durationSeconds: 310,
          elevationProfile: [_anchorA, _anchorB],
          elevations: [950.0, 1150.0],
        );
        const segBC = RouteSegment(
          beforeAnchorId: 'b',
          afterAnchorId: 'c',
          polyline: [_anchorB, _anchorC],
          state: SegmentState.routed,
          durationSeconds: 420,
        );
        const segCD = RouteSegment(
          beforeAnchorId: 'c',
          afterAnchorId: 'd',
          polyline: [_anchorC, anchorD],
          state: SegmentState.routed,
          durationSeconds: 510,
          elevationProfile: [_anchorC, anchorD],
          elevations: [1400.0, 1650.0],
        );

        final routeRequests = <List<dynamic>>[];
        var reverseGeoCalls = 0;

        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(
              () => _FakeApi(
                onReverseGeocodeRequest: (_) => reverseGeoCalls++,
                onRouteRequest: (options) {
                  final locs = (options.data as Map)['locations'] as List;
                  routeRequests.add(locs);
                  final fromLat = (locs[0] as Map)['lat'] as double;
                  if ((fromLat - _anchorB.lat).abs() < 1e-6) {
                    return _tripData([_anchorB, poiPt]);
                  }
                  return _tripData([poiPt, _anchorC]);
                },
              ),
            ),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                [
                  const RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                  const RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
                  const RouteAnchor(id: 'c', lat: 45.4100, lon: 25.4100),
                  RouteAnchor(id: 'd', lat: anchorD.lat, lon: anchorD.lon),
                ],
                const [segAB, segBC, segCD],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        await notifier.insertAnchorAtIndex(
          2,
          poiPt,
          presetLocation: poiLoc,
        );
        await _flushAsyncWork();

        expect(routeRequests, hasLength(2));
        expect(reverseGeoCalls, 0);

        final state = container.read(routeAnchorsProvider);
        expect(state.anchors.map((a) => a.id).toList(), [
          'a',
          'b',
          anything,
          'c',
          'd',
        ]);
        expect(state.anchors[2].lat, poiPt.lat);
        expect(state.anchors[2].lon, poiPt.lon);
        expect(state.anchors[2].location, poiLoc);

        final ordered = state.orderedSegments;
        expect(ordered, hasLength(4));
        expect(ordered[0], same(segAB));
        expect(ordered[3], same(segCD));
        expect(ordered[1].beforeAnchorId, 'b');
        expect(ordered[1].afterAnchorId, state.anchors[2].id);
        expect(ordered[1].state, SegmentState.routed);
        expect(ordered[2].beforeAnchorId, state.anchors[2].id);
        expect(ordered[2].afterAnchorId, 'c');
        expect(ordered[2].state, SegmentState.routed);

        // Single undo restores the 4-anchor route & original B->C segment.
        expect(state.undoStack, hasLength(1));
        notifier.undo();
        final undone = container.read(routeAnchorsProvider);
        expect(undone.anchors.map((a) => a.id).toList(), ['a', 'b', 'c', 'd']);
        expect(undone.segments, [segAB, segBC, segCD]);
      },
    );

    test(
      'inserts at start (index 0) routing only 1 segment P -> A and preserving '
      'existing segments',
      () async {
        const startPoi = Geographic(lat: 45.3950, lon: 25.3950);
        const segAB = RouteSegment(
          beforeAnchorId: 'a',
          afterAnchorId: 'b',
          polyline: [_anchorA, _anchorB],
          state: SegmentState.routed,
        );
        const segBC = RouteSegment(
          beforeAnchorId: 'b',
          afterAnchorId: 'c',
          polyline: [_anchorB, _anchorC],
          state: SegmentState.routed,
        );

        final routeRequests = <List<dynamic>>[];
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(
              () => _FakeApi(
                onRouteRequest: (options) {
                  routeRequests.add((options.data as Map)['locations'] as List);
                  return _tripData([startPoi, _anchorA]);
                },
              ),
            ),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                  RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
                  RouteAnchor(id: 'c', lat: 45.4100, lon: 25.4100),
                ],
                const [segAB, segBC],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        await notifier.insertAnchorAtIndex(0, startPoi);
        await _flushAsyncWork();

        expect(routeRequests, hasLength(1));
        final state = container.read(routeAnchorsProvider);
        expect(state.anchors, hasLength(4));
        expect(state.anchors.first.point, startPoi);
        final ordered = state.orderedSegments;
        expect(ordered, hasLength(3));
        expect(ordered[0].beforeAnchorId, state.anchors.first.id);
        expect(ordered[0].afterAnchorId, 'a');
        expect(ordered[0].state, SegmentState.routed);
        expect(ordered[1], same(segAB));
        expect(ordered[2], same(segBC));

        notifier.undo();
        expect(
          container.read(routeAnchorsProvider).anchors.map((a) => a.id).toList(),
          ['a', 'b', 'c'],
        );
      },
    );

    test(
      'inserts at end (index == anchors.length) routing only 1 segment C -> P '
      'and preserving existing segments',
      () async {
        const endPoi = Geographic(lat: 45.4200, lon: 25.4200);
        const segAB = RouteSegment(
          beforeAnchorId: 'a',
          afterAnchorId: 'b',
          polyline: [_anchorA, _anchorB],
          state: SegmentState.routed,
        );
        const segBC = RouteSegment(
          beforeAnchorId: 'b',
          afterAnchorId: 'c',
          polyline: [_anchorB, _anchorC],
          state: SegmentState.routed,
        );

        final routeRequests = <List<dynamic>>[];
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(
              () => _FakeApi(
                onRouteRequest: (options) {
                  routeRequests.add((options.data as Map)['locations'] as List);
                  return _tripData([_anchorC, endPoi]);
                },
              ),
            ),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                  RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
                  RouteAnchor(id: 'c', lat: 45.4100, lon: 25.4100),
                ],
                const [segAB, segBC],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(routeAnchorsProvider, (_, _) {});

        final notifier = container.read(routeAnchorsProvider.notifier);
        await notifier.insertAnchorAtIndex(3, endPoi);
        await _flushAsyncWork();

        expect(routeRequests, hasLength(1));
        final state = container.read(routeAnchorsProvider);
        expect(state.anchors, hasLength(4));
        expect(state.anchors.last.point, endPoi);
        final ordered = state.orderedSegments;
        expect(ordered, hasLength(3));
        expect(ordered[0], same(segAB));
        expect(ordered[1], same(segBC));
        expect(ordered[2].beforeAnchorId, 'c');
        expect(ordered[2].afterAnchorId, state.anchors.last.id);
        expect(ordered[2].state, SegmentState.routed);

        notifier.undo();
        expect(
          container.read(routeAnchorsProvider).anchors.map((a) => a.id).toList(),
          ['a', 'b', 'c'],
        );
      },
    );

    test(
      'falls back to straight + _resolveElevation + _applyInferredTypedSpans '
      'with zero Valhalla route calls when auto-routing is off or offline',
      () async {
        const midPoi = Geographic(lat: 45.4070, lon: 25.4070);
        const segAB = RouteSegment(
          beforeAnchorId: 'a',
          afterAnchorId: 'b',
          polyline: [_anchorA, _anchorB],
          state: SegmentState.routed,
        );
        const segBC = RouteSegment(
          beforeAnchorId: 'b',
          afterAnchorId: 'c',
          polyline: [_anchorB, _anchorC],
          state: SegmentState.routed,
        );

        // 1) autoRoutingEnabled == false (online -> populates elevations & typedSpans).
        var routeCalls = 0;
        final autoOffContainer = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(
              () => _FakeApi(
                onRouteRequest: (_) {
                  routeCalls++;
                  return null;
                },
              ),
            ),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                  RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
                  RouteAnchor(id: 'c', lat: 45.4100, lon: 25.4100),
                ],
                const [segAB, segBC],
                autoRoutingEnabled: false,
              ),
            ),
          ],
        );
        addTearDown(autoOffContainer.dispose);
        autoOffContainer.listen(routeAnchorsProvider, (_, _) {});

        await autoOffContainer
            .read(routeAnchorsProvider.notifier)
            .insertAnchorAtIndex(1, midPoi);
        await _flushAsyncWork();

        expect(routeCalls, 0);
        final offOrdered =
            autoOffContainer.read(routeAnchorsProvider).orderedSegments;
        expect(offOrdered, hasLength(3));
        expect(offOrdered[0].state, SegmentState.straight);
        expect(offOrdered[0].elevations, isNotNull);
        expect(offOrdered[0].typedSpans, isNotEmpty);
        expect(offOrdered[1].state, SegmentState.straight);
        expect(offOrdered[1].elevations, isNotNull);
        expect(offOrdered[1].typedSpans, isNotEmpty);
        expect(offOrdered[2], same(segBC));

        // 2) Offline (onlineStatusProvider == false) with autoRoutingEnabled == true.
        var offlineRouteCalls = 0;
        final offlineContainer = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(_OfflineOnlineStatus.new),
            apiProvider.overrideWith(
              () => _FakeApi(
                onRouteRequest: (_) {
                  offlineRouteCalls++;
                  return null;
                },
              ),
            ),
            routeAnchorsProvider.overrideWith(
              () => _SeededRouteAnchors(
                const [
                  RouteAnchor(id: 'a', lat: 45.4000, lon: 25.4000),
                  RouteAnchor(id: 'b', lat: 45.4050, lon: 25.4050),
                  RouteAnchor(id: 'c', lat: 45.4100, lon: 25.4100),
                ],
                const [segAB, segBC],
                autoRoutingEnabled: true,
              ),
            ),
          ],
        );
        addTearDown(offlineContainer.dispose);
        offlineContainer.listen(routeAnchorsProvider, (_, _) {});

        await offlineContainer
            .read(routeAnchorsProvider.notifier)
            .insertAnchorAtIndex(1, midPoi);
        await _flushAsyncWork();

        expect(offlineRouteCalls, 0);
        final offlineOrdered =
            offlineContainer.read(routeAnchorsProvider).orderedSegments;
        expect(offlineOrdered[0].state, SegmentState.straight);
        expect(offlineOrdered[0].typedSpans, isNotEmpty);
        expect(offlineOrdered[1].state, SegmentState.straight);
        expect(offlineOrdered[1].typedSpans, isNotEmpty);
        expect(offlineOrdered[2], same(segBC));
      },
    );
  });

  group('RoutePlannerScreen POI & Weather wiring (J2-2 Batch B + J2-4 Batch C)', () {
    testWidgets(
      'queries POIs at zoom >= 11.5, filters GeoJSON layer, opens mini card on tap, '
      'includes POI at optimal detour with toast, feeds waterPoints to RouteAlertsBanner, '
      'and opens RouteWeatherStrip modal from _RouteIntelligenceBar',
      (tester) async {
        mpi.MapLibrePlatform.instance = _LoopFakePlatform();
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        const startPt = Geographic(lat: 45.4000, lon: 25.4000);
        // ~8.0 km north so a dry-stretch water alert triggers until water POI loads.
        const endPt = Geographic(lat: 45.4720, lon: 25.4000);
        const midWaterPoi = PlannerPoiItem(
          id: 'water-1',
          name: 'Izvorul Rece',
          category: PlannerPoiCategory.water,
          lat: 45.4360,
          lon: 25.4000,
          elevationM: 1450,
        );
        const hutPoi = PlannerPoiItem(
          id: 'hut-1',
          name: 'Cabana Babele',
          category: PlannerPoiCategory.hutRefuge,
          lat: 45.4360,
          lon: 25.4030,
          elevationM: 2206,
          openNow: true,
        );

        final fakePoiService = _FakePlannerPoiService(
          items: const [midWaterPoi, hutPoi],
        );

        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(
              () => _FakeApi(
                onRouteRequest: (options) {
                  final locs = (options.data as Map)['locations'] as List;
                  final a = locs[0] as Map;
                  final b = locs[1] as Map;
                  return _tripData([
                    Geographic(
                      lat: a['lat'] as double,
                      lon: a['lon'] as double,
                    ),
                    Geographic(
                      lat: b['lat'] as double,
                      lon: b['lon'] as double,
                    ),
                  ], timeSec: 3600);
                },
              ),
            ),
            mapStyleJsonProvider.overrideWith((ref) => '{}'),
            unitProvider.overrideWithValue('metric'),
            liveLocationProvider.overrideWith((ref) => const Stream.empty()),
            plannerPoiServiceProvider.overrideWithValue(fakePoiService),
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
                initialCenter: Geographic(lat: 45.436, lon: 25.400),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final map = _LoopFakeMapState.current!;
        final en = lookupAppLocalizations(const Locale('en'));

        // Filter bar mounts immediately without crashing.
        expect(find.byType(PlannerPoiFilterBar), findsOneWidget);

        // Build an 8.0 km route while zoomed out (zoom 10 < 11.5): no POI query yet.
        map.emitCamera(
          const MapCamera(
            center: Geographic(lat: 45.436, lon: 25.400),
            zoom: 10.0,
            bearing: 0,
            pitch: 0,
          ),
        );
        map.click(startPt);
        await tester.pump();
        map.click(endPt);
        await tester.pump();
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        expect(fakePoiService.queryCalls, 0);
        expect(find.text('Route alerts (1)'), findsOneWidget);

        // Zoom in >= 11.5 and settle debounce (500 ms) -> queries POIs, adds
        // GeoJsonSource + CircleStyleLayer('planner-pois'), and clears dry alert.
        map.emitCamera(
          const MapCamera(
            center: Geographic(lat: 45.436, lon: 25.400),
            zoom: 13.0,
            bearing: 0,
            pitch: 0,
          ),
        );
        map.emitIdle();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        expect(fakePoiService.queryCalls, greaterThanOrEqualTo(1));
        expect(
          map.fakeStyle.addedLayers.any(
            (l) => l is CircleStyleLayer && l.id == 'planner-pois',
          ),
          isTrue,
        );
        final allGeoJson =
            jsonDecode(map.fakeStyle.geoJsonBySource['planner-pois']!) as Map;
        expect((allGeoJson['features'] as List), hasLength(2));
        // Discovered water POI at midpoint broke the 8 km dry stretch!
        expect(find.byKey(const ValueKey('route-alerts-banner')), findsNothing);

        // Filter to Water only -> GeoJSON source updates to 1 feature, and
        // switching back to All restores 2 features.
        await tester.tap(find.byKey(const ValueKey('planner-poi-chip-water')));
        await tester.pumpAndSettle();
        final waterOnlyGeoJson =
            jsonDecode(map.fakeStyle.geoJsonBySource['planner-pois']!) as Map;
        expect((waterOnlyGeoJson['features'] as List), hasLength(1));

        await tester.tap(find.byKey(const ValueKey('planner-poi-chip-all')));
        await tester.pumpAndSettle();

        // Tap hut POI marker -> opens PlannerPoiMiniCard.
        map.nextPoiHits = [
          RenderedFeature(
            id: 1,
            properties: {'id': hutPoi.id},
          ),
        ];
        map.click(Geographic(lat: hutPoi.lat, lon: hutPoi.lon));
        await tester.pumpAndSettle();

        expect(find.byType(PlannerPoiMiniCard), findsOneWidget);
        expect(find.text('Cabana Babele'), findsOneWidget);

        // Tap "Include on route" -> optimal detour inserts at index 1, sets
        // presetLocation label, and shows localized toast.
        map.nextPoiHits = const [];
        await tester.tap(
          find.byKey(const ValueKey('planner-poi-include-button')),
        );
        await tester.pump();
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        final anchorsAfterInclude =
            container.read(routeAnchorsProvider).anchors;
        expect(anchorsAfterInclude, hasLength(3));
        expect(anchorsAfterInclude[1].lat, closeTo(hutPoi.lat, 1e-6));
        expect(anchorsAfterInclude[1].lon, closeTo(hutPoi.lon, 1e-6));
        expect(anchorsAfterInclude[1].location?.label, 'Cabana Babele');
        expect(
          container.read(toastProvider).map((t) => t.text),
          contains(en.plannerPoiAddedToast('Cabana Babele')),
        );
        expect(find.byType(PlannerPoiMiniCard), findsNothing);

        // Tap weather button inside _RouteIntelligenceBar -> opens modal sheet
        // hosting RouteWeatherStrip.
        expect(
          find.byKey(const ValueKey('planner-weather-button')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('planner-weather-button')));
        await tester.pump();
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        expect(find.byType(RouteWeatherStrip), findsOneWidget);
        expect(
          find.byKey(const ValueKey('route-weather-strip')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('route-weather-card-start')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('route-weather-card-finish')),
          findsOneWidget,
        );

        // Drain the 4s toast auto-dismiss timer cleanly before teardown.
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });
}

class _OfflineOnlineStatus extends OnlineStatus {
  @override
  bool build() => false;
}

class _InMemorySmartOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  @override
  Future<SmartOutdoorPrefs> load() async => const SmartOutdoorPrefs();

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {}

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async => transform(const SmartOutdoorPrefs());
}

class _FakePlannerPoiService extends PlannerPoiService {
  _FakePlannerPoiService({required this.items});

  final List<PlannerPoiItem> items;
  int queryCalls = 0;

  @override
  Future<List<PlannerPoiItem>> queryViewport({
    required double minLat,
    required double minLon,
    required double maxLat,
    required double maxLon,
    double zoom = 13.0,
    Set<PlannerPoiCategory>? categories,
    Dio? api,
  }) async {
    queryCalls++;
    return items
        .where(
          (item) =>
              item.lat >= minLat &&
              item.lat <= maxLat &&
              item.lon >= minLon &&
              item.lon <= maxLon &&
              (categories == null || categories.contains(item.category)),
        )
        .toList(growable: false);
  }
}

class _LoopFakeStyle extends StyleController {
  final addedLayers = <StyleLayer>[];
  final geoJsonBySource = <String, String>{};

  @override
  Future<void> addSource(Source source) async {
    if (source is GeoJsonSource) {
      geoJsonBySource[source.id] = source.data;
    }
  }

  @override
  Future<void> addLayer(
    StyleLayer layer, {
    String? belowLayerId,
    String? aboveLayerId,
    int? atIndex,
  }) async {
    addedLayers.add(layer);
  }

  @override
  Future<void> updateGeoJsonSource({
    required String id,
    required String data,
  }) async {
    geoJsonBySource[id] = data;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LoopFakeMapState extends mpi.MapLibreMapState {
  static _LoopFakeMapState? current;

  final fakeStyle = _LoopFakeStyle();
  final controller = FakeMapController();
  List<RenderedFeature> nextPoiHits = const [];

  @override
  StyleController? get style => fakeStyle;

  @override
  void initState() {
    super.initState();
    current = this;
    camera = cameraFor(zoom: 10);
    isInitialized = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onMapCreated?.call(this);
      widget.onStyleLoaded?.call(fakeStyle);
    });
  }

  @override
  Widget buildPlatformWidget(BuildContext context) => const SizedBox.expand();

  void emitCamera(MapCamera cam) {
    setState(() => camera = cam);
    widget.onEvent?.call(MapEventMoveCamera(camera: cam));
  }

  void emitIdle() {
    widget.onEvent?.call(const MapEventCameraIdle());
  }

  void click(Geographic p) => widget.onEvent?.call(
    MapEventClick(point: p, screenPoint: FakeMapController.project(p)),
  );

  @override
  MapCamera getCamera() => camera!;

  @override
  LngLatBounds getVisibleRegion() {
    final c = camera!.center;
    return LngLatBounds(
      latitudeSouth: c.lat - 0.1,
      latitudeNorth: c.lat + 0.1,
      longitudeWest: c.lon - 0.1,
      longitudeEast: c.lon + 0.1,
    );
  }

  @override
  Offset toScreenLocation(Geographic g) => controller.toScreenLocation(g);

  @override
  Geographic toLngLat(Offset o) => controller.toLngLat(o);

  @override
  List<Offset> toScreenLocations(List<Geographic> l) =>
      controller.toScreenLocations(l);

  @override
  List<RenderedFeature> featuresAtPoint(
    Offset point, {
    List<String>? layerIds,
  }) {
    if (layerIds != null && layerIds.contains('planner-pois')) {
      return nextPoiHits;
    }
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LoopFakePlatform extends mpi.MapLibrePlatform {
  @override
  mpi.MapLibreMapState createWidgetState() => _LoopFakeMapState();
}
