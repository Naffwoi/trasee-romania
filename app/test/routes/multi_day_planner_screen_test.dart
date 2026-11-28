import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/routes/multi_day_planner_screen.dart';
import 'package:hiiko/services/planner_poi_service.dart';
import 'package:hiiko/services/tile_proxy_server.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/multi_day_plan_store.dart';

const double _earthRadiusM = 6371000.0;

({double lat, double lon}) _offsetMeters(
  double lat,
  double lon,
  double northM,
  double eastM,
) {
  final dLat = (northM / _earthRadiusM) * (180.0 / math.pi);
  final dLon =
      (eastM / (_earthRadiusM * math.cos(lat * math.pi / 180.0))) *
      (180.0 / math.pi);
  return (lat: lat + dLat, lon: lon + dLon);
}

RouteSegment _buildNorthboundSegment({
  int stepCount = 40,
  double stepMeters = 500.0,
  double startLat = 45.4000,
  double startLon = 25.5000,
  double Function(int index)? eleAtIndex,
}) {
  final polyline = <Geographic>[];
  final elevations = <double>[];
  for (var i = 0; i <= stepCount; i++) {
    final pos = _offsetMeters(startLat, startLon, i * stepMeters, 0.0);
    polyline.add(Geographic(lat: pos.lat, lon: pos.lon));
    elevations.add(eleAtIndex != null ? eleAtIndex(i) : 1000.0 + i * 25.0);
  }
  return RouteSegment(
    beforeAnchorId: 'a1',
    afterAnchorId: 'a2',
    polyline: polyline,
    state: SegmentState.routed,
    elevationProfile: polyline,
    elevations: elevations,
  );
}

class _FakePlannerPoiService extends PlannerPoiService {
  _FakePlannerPoiService(this.items);

  final List<PlannerPoiItem> items;
  int queryCount = 0;
  ({double minLat, double minLon, double maxLat, double maxLon})? lastBbox;
  Set<PlannerPoiCategory>? lastCategories;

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
    queryCount += 1;
    lastBbox = (
      minLat: minLat,
      minLon: minLon,
      maxLat: maxLat,
      maxLon: maxLon,
    );
    lastCategories = categories;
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

class _FakeTileProxyServer extends Fake implements TileProxyServer {
  _FakeTileProxyServer(this.terrainDemGrid);

  @override
  DemTileGrid? terrainDemGrid;
}

Widget _buildApp({
  Key? scopeKey,
  required MultiDayPlanStore store,
  required Widget home,
  PlannerPoiService? poiService,
  TileProxyServer? tileProxyServer,
}) {
  return ProviderScope(
    key: scopeKey,
    overrides: [
      unitProvider.overrideWithValue('metric'),
      multiDayPlanStoreProvider.overrideWithValue(store),
      if (poiService != null)
        plannerPoiServiceProvider.overrideWithValue(poiService),
      tileProxyServerProvider.overrideWithValue(tileProxyServer),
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
      theme: ThemeData.light(
        useMaterial3: true,
      ).copyWith(extensions: const [OutdoorTokens.light()]),
      home: home,
    ),
  );
}

void main() {
  group('MultiDayPlannerScreen POI & DEM wiring (M1-12 / PLAN-03)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('multi_day_wiring_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'queries PlannerPoiService when seed POIs are empty and snaps stage to nearby hut (~500 m)',
      (tester) async {
        final store = MultiDayPlanStore(directory: () async => tempDir);
        // 20 km northbound route with +1000 m D+ -> 2 stages, midpoint at step 20 (10 km).
        final segment = _buildNorthboundSegment(
          stepCount: 40,
          stepMeters: 500.0,
          eleAtIndex: (i) => 1000.0 + i * 25.0,
        );
        final midpoint = segment.polyline[20];
        // Place a hut ~500 m east of the Day 1 midpoint.
        final hutPos = _offsetMeters(midpoint.lat, midpoint.lon, 0.0, 500.0);
        final waterPos = _offsetMeters(midpoint.lat, midpoint.lon, 0.0, 200.0);

        final fakePoiService = _FakePlannerPoiService([
          PlannerPoiItem(
            id: 'osm:hut-500m',
            name: 'Cabana Padina Test',
            category: PlannerPoiCategory.hutRefuge,
            lat: hutPos.lat,
            lon: hutPos.lon,
            elevationM: 1525.0,
            openNow: true,
          ),
          PlannerPoiItem(
            id: 'osm:water-200m',
            name: 'Izvor Padina',
            category: PlannerPoiCategory.water,
            lat: waterPos.lat,
            lon: waterPos.lon,
            elevationM: 1500.0,
          ),
        ]);

        await tester.pumpWidget(
          _buildApp(
            store: store,
            poiService: fakePoiService,
            home: MultiDayPlannerScreen(
              seed: MultiDayItinerarySeed(
                title: 'Bucegi Traverse',
                segments: [segment],
                fitnessPace: FitnessPaceLevel.moderate,
                departureDate: DateTime.utc(2026, 7, 20, 8, 0),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(fakePoiService.queryCount, greaterThanOrEqualTo(1));
        expect(
          fakePoiService.lastCategories,
          const {PlannerPoiCategory.hutRefuge, PlannerPoiCategory.water},
        );
        expect(find.text('Cabana Padina Test'), findsWidgets);
      },
    );

    testWidgets(
      'works offline using bundled Salvamont refuge catalog when API is null',
      (tester) async {
        final store = MultiDayPlanStore(directory: () async => tempDir);
        final segment = _buildNorthboundSegment(
          stepCount: 40,
          stepMeters: 500.0,
          eleAtIndex: (i) => 1000.0 + i * 25.0,
        );
        final midpoint = segment.polyline[20];
        final refugePos = _offsetMeters(midpoint.lat, midpoint.lon, 0.0, 450.0);

        final salvamontJson = jsonEncode({
          'version': 1,
          'emergency112': '112',
          'nationalDispatchPhone': '0725826668',
          'nationalDispatchLabel': 'Dispecerat National Salvamont',
          'services': <String, dynamic>{},
          'points': [
            {
              'id': 'ref-offline-1',
              'name': 'Refugiul Batrana Offline',
              'kind': 'refuge',
              'permanence': 'shelter_unmanned',
              'lat': refugePos.lat,
              'lon': refugePos.lon,
              'ele': 2180,
              'massif': 'Bucegi',
              'countyCode': 'DB',
              'serviceId': 'sv_db',
            },
          ],
        });

        final offlinePoiService = PlannerPoiService(
          api: null,
          cacheDirProvider: () async => tempDir,
          assetLoader: (assetPath) async {
            if (assetPath.contains('salvamont')) return salvamontJson;
            return '{"count":0,"ids":[],"names":[],"lats":[],"lons":[],"eles":[]}';
          },
        );

        await tester.pumpWidget(
          _buildApp(
            store: store,
            poiService: offlinePoiService,
            home: MultiDayPlannerScreen(
              seed: MultiDayItinerarySeed(
                title: 'Offline Bucegi',
                segments: [segment],
                fitnessPace: FitnessPaceLevel.moderate,
                departureDate: DateTime.utc(2026, 7, 20, 8, 0),
              ),
            ),
          ),
        );
        // PlannerPoiService checks disk cache via dart:io File.exists(), which
        // completes outside FakeAsync; flush microtasks + real async I/O.
        for (var i = 0; i < 20; i++) {
          if (find.text('Refugiul Batrana Offline').evaluate().isNotEmpty) {
            break;
          }
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await tester.pumpAndSettle();

        expect(find.text('Refugiul Batrana Offline'), findsWidgets);
      },
    );

    testWidgets(
      'passes tileProxyServerProvider terrainDemGrid into RidgeSunsetCalculator',
      (tester) async {
        final store = MultiDayPlanStore(directory: () async => tempDir);
        // 20 km flat route at 1000 m -> 2 days of ~10 km (~2h13m each).
        // Starting at 14:30 UTC on Dec 15 finishes ~16:43 UTC? Wait:
        // Dec 15 at 45.4N, 25.5E has astro sunset ~14:36 UTC.
        // Starting at 11:00 UTC finishes ~13:13 UTC:
        // - Without DEM (flat horizon), 13:13 UTC is safely before ~14:36 UTC astro sunset.
        // - With a tall western ridge (5500 m wall west of lon 25.495), ridge sunset
        //   occurs well before 13:13 UTC, triggering the sunset warning!
        final segment = _buildNorthboundSegment(
          stepCount: 40,
          stepMeters: 500.0,
          eleAtIndex: (_) => 1000.0,
        );
        final emptyPoiService = _FakePlannerPoiService(const []);

        // 1. Without DEM grid -> no sunset warning at 13:13 UTC finish.
        await tester.pumpWidget(
          _buildApp(
            scopeKey: const ValueKey('no-dem'),
            store: store,
            poiService: emptyPoiService,
            home: MultiDayPlannerScreen(
              seed: MultiDayItinerarySeed(
                title: 'Valley Traverse',
                segments: [segment],
                fitnessPace: FitnessPaceLevel.moderate,
                departureDate: DateTime.utc(2026, 12, 15, 11, 0),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Risk of darkness after ridge sunset'),
          findsNothing,
        );

        // 2. With terrainDemGrid presenting a steep western ridge -> sunset warning appears.
        final ridgeDem = DemTileGrid(
          customSampler: (lat, lon) => lon < 25.495 ? 5500.0 : 1000.0,
        );
        final fakeProxy = _FakeTileProxyServer(ridgeDem);

        await tester.pumpWidget(
          _buildApp(
            scopeKey: const ValueKey('with-dem'),
            store: store,
            poiService: emptyPoiService,
            tileProxyServer: fakeProxy,
            home: MultiDayPlannerScreen(
              seed: MultiDayItinerarySeed(
                title: 'Valley Traverse',
                segments: [segment],
                fitnessPace: FitnessPaceLevel.moderate,
                departureDate: DateTime.utc(2026, 12, 15, 11, 0),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Risk of darkness after ridge sunset'),
          findsWidgets,
        );
      },
    );

    test('plannerPoiToStageAnchor converts hutRefuge and water and ignores others', () {
      final openHut = plannerPoiToStageAnchor(
        const PlannerPoiItem(
          id: 'h1',
          name: 'Cabana Omu',
          category: PlannerPoiCategory.hutRefuge,
          lat: 45.445,
          lon: 25.456,
          elevationM: 2505,
          openNow: true,
        ),
      );
      expect(openHut, isNotNull);
      expect(openHut!.isOpenHut, isTrue);
      expect(openHut.isShelter, isFalse);
      expect(openHut.isAccommodation, isTrue);
      expect(openHut.isWater, isFalse);

      final shelter = plannerPoiToStageAnchor(
        const PlannerPoiItem(
          id: 'h2',
          name: 'Refugiul Costila',
          category: PlannerPoiCategory.hutRefuge,
          lat: 45.44,
          lon: 25.46,
          openNow: null,
        ),
      );
      expect(shelter, isNotNull);
      expect(shelter!.isOpenHut, isFalse);
      expect(shelter.isShelter, isTrue);
      expect(shelter.isAccommodation, isTrue);

      final water = plannerPoiToStageAnchor(
        const PlannerPoiItem(
          id: 'w1',
          name: 'Izvor',
          category: PlannerPoiCategory.water,
          lat: 45.44,
          lon: 25.46,
        ),
      );
      expect(water, isNotNull);
      expect(water!.isWater, isTrue);
      expect(water.isAccommodation, isFalse);

      final peak = plannerPoiToStageAnchor(
        const PlannerPoiItem(
          id: 'p1',
          name: 'Vf. Omu',
          category: PlannerPoiCategory.peakPass,
          lat: 45.445,
          lon: 25.456,
        ),
      );
      expect(peak, isNull);
    });
  });
}
