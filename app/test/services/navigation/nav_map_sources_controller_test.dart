import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/trail_layer.dart';
import 'package:hiiko/components/navigation/off_trail_sheet.dart';
import 'package:hiiko/services/navigation/nav_map_sources_controller.dart';
import 'package:hiiko/util/navigation/backtrack_route.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';

OffTrailRerouteResult _buildReroute(List<({double lat, double lon})> coords) {
  return OffTrailRerouteResult(
    mode: OffTrailMode.minClimb,
    points: <OffTrailPoint>[
      for (var i = 0; i < coords.length; i++)
        OffTrailPoint(
          lat: coords[i].lat,
          lon: coords[i].lon,
          ele: 1200.0 + i * 5.0,
          distanceM: i * 25.0,
          gradePct: 4.0,
        ),
    ],
    rejoinPoint: ml.Geographic(
      lat: coords.isEmpty ? 45.0 : coords.last.lat,
      lon: coords.isEmpty ? 25.0 : coords.last.lon,
    ),
    rejoinAlongTrackM: 120.0,
    rejoinEleM: 1210.0,
    distanceM: 50.0,
    estimatedSeconds: 60,
    ascentM: 10.0,
    descentM: 0.0,
    maxSlopeDeg: 8.0,
    avoidedSteepHazard: false,
    initialBearingDeg: 45.0,
    instruction: 'Rejoin trail',
    slopeAdvice: 'Safe slope',
  );
}

void main() {
  group('NavMapSourcesController GeoJSON builders', () {
    test('Wave F E5: breadcrumbGeoJson skips non-finite crumbs', () {
      final json = NavMapSourcesController.breadcrumbGeoJson(<Wpt>[
        Wpt(lat: 45.4457, lon: 25.4563),
        Wpt(lat: double.nan, lon: 25.4570),
        Wpt(lat: 45.4460, lon: double.infinity),
        Wpt(lat: 45.4470, lon: 25.4580),
      ]);
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      final coords =
          (decoded['geometry'] as Map<String, dynamic>)['coordinates'] as List;
      expect(coords, hasLength(2));
      expect(
        NavMapSourcesController.breadcrumbGeoJson(<Wpt>[
          Wpt(lat: 45.4457, lon: 25.4563),
          Wpt(lat: double.nan, lon: double.nan),
        ]),
        '{"type":"FeatureCollection","features":[]}',
      );
    });

    test(
      'breadcrumbGeoJson returns empty FeatureCollection for 0 or 1 points and exact LineString Feature for >=2 points',
      () {
        const emptyFeatureCollection =
            '{"type":"FeatureCollection","features":[]}';

        expect(
          NavMapSourcesController.breadcrumbGeoJson(const <Wpt>[]),
          emptyFeatureCollection,
        );
        expect(
          NavMapSourcesController.breadcrumbGeoJson(<Wpt>[
            Wpt(lat: 45.4457, lon: 25.4563),
          ]),
          emptyFeatureCollection,
        );

        final twoPts = NavMapSourcesController.breadcrumbGeoJson(<Wpt>[
          Wpt(lat: 45.4457, lon: 25.4563),
          Wpt(lat: 45.45, lon: 25.46),
          Wpt(lat: 45.46, lon: 25.47),
        ]);
        expect(
          twoPts,
          '{"type":"Feature","properties":{},"geometry":{"type":"LineString","coordinates":[[25.4563,45.4457],[25.46,45.45],[25.47,45.46]]}}',
        );
        final decoded = jsonDecode(twoPts) as Map<String, dynamic>;
        expect(decoded['type'], 'Feature');
        expect(decoded['properties'], isEmpty);
        expect((decoded['geometry'] as Map<String, dynamic>)['type'], 'LineString');
      },
    );

    test(
      'offTrailGeoJson returns empty FeatureCollection for null or <2 points and exact LineString Feature for >=2 points',
      () {
        const emptyFeatureCollection =
            '{"type":"FeatureCollection","features":[]}';

        expect(
          NavMapSourcesController.offTrailGeoJson(null),
          emptyFeatureCollection,
        );
        expect(
          NavMapSourcesController.offTrailGeoJson(
            _buildReroute(const [(lat: 45.1, lon: 25.1)]),
          ),
          emptyFeatureCollection,
        );

        final rerouteJson = NavMapSourcesController.offTrailGeoJson(
          _buildReroute(const [
            (lat: 45.1, lon: 25.1),
            (lat: 45.2, lon: 25.2),
          ]),
        );
        expect(
          rerouteJson,
          '{"type":"Feature","properties":{},"geometry":{"type":"LineString","coordinates":[[25.1,45.1],[25.2,45.2]]}}',
        );
      },
    );
  });

  group('NavMapSourcesController source updates and style swap', () {
    test(
      'pushBreadcrumbSources rolls frozen source at 250 points with 1 overlap point in tail',
      () {
        final updates = <({String id, String data})>[];
        final ctrl = NavMapSourcesController(
          mapController: () => null,
          isUiVisible: () => true,
          proxyBaseUrl: () => 'http://127.0.0.1:8080',
          isDarkMode: () => false,
          currentBaseStyleJson: () => null,
          currentTrail: () => null,
          updateGeoJsonOverride: (id, data) async {
            updates.add((id: id, data: data));
          },
        );

        // 3 points (< 250): only breadcrumb-tail updates.
        final shortPts = <Wpt>[
          for (var i = 0; i < 3; i++) Wpt(lat: 45.0 + i * 0.001, lon: 25.0),
        ];
        ctrl.pushBreadcrumbSources(shortPts);
        expect(updates, hasLength(1));
        expect(updates.single.id, 'breadcrumb-tail');
        expect(ctrl.frozenCount, 0);

        // 250 points: rolls frozen `breadcrumb` to 250 and pushes 1-point tail
        // (empty FeatureCollection until the 251st point arrives).
        updates.clear();
        final rollPts = <Wpt>[
          for (var i = 0; i < 250; i++) Wpt(lat: 45.0 + i * 0.0001, lon: 25.0),
        ];
        ctrl.pushBreadcrumbSources(rollPts);
        expect(ctrl.frozenCount, 250);
        expect(updates.map((u) => u.id).toList(), [
          'breadcrumb',
          'breadcrumb-tail',
        ]);

        // 251st point: tail has overlap point [249] + new point [250] => 2 coords.
        updates.clear();
        final nextPts = <Wpt>[
          ...rollPts,
          Wpt(lat: 45.025, lon: 25.0),
        ];
        ctrl.pushBreadcrumbSources(nextPts);
        expect(updates, hasLength(1));
        expect(updates.single.id, 'breadcrumb-tail');
        final tailDecoded =
            jsonDecode(updates.single.data) as Map<String, dynamic>;
        final coords =
            ((tailDecoded['geometry'] as Map<String, dynamic>)['coordinates']
                as List<dynamic>);
        expect(coords, hasLength(2));
      },
    );

    test(
      'pushOffTrailSource and pushRescueSource skip updates when UI is backgrounded',
      () {
        var visible = false;
        final updates = <({String id, String data})>[];
        final ctrl = NavMapSourcesController(
          mapController: () => null,
          isUiVisible: () => visible,
          proxyBaseUrl: () => 'http://127.0.0.1:8080',
          isDarkMode: () => false,
          currentBaseStyleJson: () => null,
          currentTrail: () => null,
          updateGeoJsonOverride: (id, data) async {
            updates.add((id: id, data: data));
          },
        );

        final route = _buildReroute(const [
          (lat: 45.1, lon: 25.1),
          (lat: 45.2, lon: 25.2),
        ]);
        ctrl.pushOffTrailSource(route);
        ctrl.pushRescueSource(route);
        expect(updates, isEmpty);

        visible = true;
        ctrl.pushOffTrailSource(route);
        ctrl.pushRescueSource(route);
        expect(updates.map((u) => u.id).toList(), [
          'off-trail-reroute',
          'sos-rescue-route',
        ]);
      },
    );

    test(
      'pushOffTrailCandidates emits all 3 candidate lines while sheet is open and only the chosen one after',
      () {
        final updates = <({String id, String data})>[];
        final ctrl = NavMapSourcesController(
          mapController: () => null,
          isUiVisible: () => true,
          proxyBaseUrl: () => 'http://127.0.0.1:8080',
          isDarkMode: () => false,
          currentBaseStyleJson: () => null,
          currentTrail: () => null,
          updateGeoJsonOverride: (id, data) async {
            updates.add((id: id, data: data));
          },
        );

        const bt = BacktrackRoute(
          points: <ml.Geographic>[
            ml.Geographic(lat: 45.2, lon: 25.2),
            ml.Geographic(lat: 45.1, lon: 25.1),
          ],
          offTrailPoints: <OffTrailPoint>[],
          rejoinPoint: ml.Geographic(lat: 45.1, lon: 25.1),
          distanceM: 120,
          estimatedSeconds: 150,
          ascentM: 10,
          descentM: 0,
          maxSlopeDeg: 8,
          initialBearingDeg: 225,
        );
        final shortRoute = _buildReroute(const [
          (lat: 45.2, lon: 25.2),
          (lat: 45.15, lon: 25.1),
        ]);
        final flatRoute = _buildReroute(const [
          (lat: 45.2, lon: 25.2),
          (lat: 45.18, lon: 25.1),
        ]);

        // Sheet open -> 3 features (green, orange, blue), selected last.
        ctrl.pushOffTrailCandidates(
          sheetOpen: true,
          selectedChoice: OffTrailReturnChoice.backtrack,
          backtrack: bt,
          shortest: shortRoute,
          minClimb: flatRoute,
        );
        expect(updates, hasLength(1));
        final openJson =
            jsonDecode(updates.single.data) as Map<String, dynamic>;
        final openFeatures = openJson['features'] as List<dynamic>;
        expect(openFeatures, hasLength(3));
        expect(
          ((openFeatures.last as Map<String, dynamic>)['properties']
              as Map<String, dynamic>)['option'],
          'backtrack',
        );

        // Sheet closed after choosing minClimb -> 1 feature ('minClimb').
        updates.clear();
        ctrl.pushOffTrailCandidates(
          sheetOpen: false,
          selectedChoice: OffTrailReturnChoice.minClimb,
          backtrack: bt,
          shortest: shortRoute,
          minClimb: flatRoute,
        );
        final closedJson =
            jsonDecode(updates.single.data) as Map<String, dynamic>;
        final closedFeatures = closedJson['features'] as List<dynamic>;
        expect(closedFeatures, hasLength(1));
        expect(
          ((closedFeatures.single as Map<String, dynamic>)['properties']
              as Map<String, dynamic>)['option'],
          'minClimb',
        );
      },
    );

    test('uses prominent navigation line widths above standard trail layer', () {
      expect(NavMapSourcesController.navCasingWidth, greaterThan(kTrailCasingWidth));
      expect(NavMapSourcesController.navRouteWidth, greaterThan(kTrailRouteWidth));
      final ctrl = NavMapSourcesController(
        mapController: () => null,
        isUiVisible: () => true,
        proxyBaseUrl: () => 'http://127.0.0.1:8080',
        isDarkMode: () => false,
        currentBaseStyleJson: () => null,
        currentTrail: () => null,
        fallbackRoutePoints: () => const [
          ml.Geographic(lat: 45.4116, lon: 25.5376),
          ml.Geographic(lat: 45.4150, lon: 25.5310),
        ],
      );
      expect(ctrl.loadedStyle, isNull);
    });
  });
}
