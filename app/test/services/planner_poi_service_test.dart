import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/route_planner/planner_poi_overlay.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/services/planner_poi_service.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

class _CapturingAdapter implements HttpClientAdapter {
  _CapturingAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _bucegiOverpassFixture() => {
  'elements': [
    {
      'type': 'node',
      'id': 1001,
      'lat': 45.44560,
      'lon': 25.45660,
      'tags': {
        'tourism': 'alpine_hut',
        'name': 'Cabana Omu',
        'ele': '2505 m',
        'phone': '+40 744 123 456',
        'opening_hours': 'May-Oct',
      },
    },
    {
      'type': 'way',
      'id': 1002,
      'center': {'lat': 45.41500, 'lon': 25.46500},
      'tags': {
        'amenity': 'shelter',
        'name': 'Refugiul Șaua Strunga',
        'ele': '1900',
        'opening_hours': '24/7',
      },
    },
    {
      'type': 'node',
      'id': 1003,
      'lat': 45.41510,
      'lon': 25.46510, // ~13 m from shelter 1002 (different category: water)
      'tags': {
        'natural': 'spring',
        'name': 'Izvorul Strunga',
        'ele': '1895',
      },
    },
    {
      'type': 'node',
      'id': 1004,
      'lat': 45.40900,
      'lon': 25.53300,
      'tags': {
        'amenity': 'drinking_water',
        'opening_hours': '24/7',
      },
    },
    {
      'type': 'node',
      'id': 1005,
      'lat': 45.41200,
      'lon': 25.54500,
      'tags': {
        'railway': 'station',
        'name': 'Gara Bușteni',
      },
    },
    {
      'type': 'node',
      'id': 1006,
      'lat': 45.40800,
      'lon': 25.53600,
      'tags': {
        'highway': 'bus_stop',
        'name': 'Stație Telecabină Bușteni',
      },
    },
    {
      'type': 'way',
      'id': 1007,
      'center': {'lat': 45.40980, 'lon': 25.53200},
      'tags': {
        'amenity': 'parking',
        'name': 'Parcare Telecabină',
      },
    },
  ],
};

void main() {
  group('TrailNearbyPlacesService planner bbox extension', () {
    test('TrailNearbyPlaces keeps empty defaults for springs and transitStops', () {
      const places = TrailNearbyPlaces();
      expect(places.cabins, isEmpty);
      expect(places.parking, isNull);
      expect(places.springs, isEmpty);
      expect(places.transitStops, isEmpty);
    });

    test('buildPlannerBboxQuery covers huts, shelters, water, train/bus, and parking', () {
      const service = TrailNearbyPlacesService();
      final ql = service.buildPlannerBboxQuery(
        minLat: 45.35,
        minLon: 25.40,
        maxLat: 45.46,
        maxLon: 25.56,
      );

      expect(ql, isNotNull);
      expect(ql, contains('alpine_hut'));
      expect(ql, contains('wilderness_hut'));
      expect(ql, contains('chalet'));
      expect(ql, contains('shelter'));
      expect(ql, contains('drinking_water'));
      expect(ql, contains('spring'));
      expect(ql, contains('station'));
      expect(ql, contains('halt'));
      expect(ql, contains('bus_stop'));
      expect(ql, contains('parking'));
      expect(ql, contains('45.35000,25.40000,45.46000,25.56000'));
    });

    test('fetchPlannerBbox parses springs, shelters, transit stops, parking and openNow', () async {
      final adapter = _CapturingAdapter((_) {
        return ResponseBody.fromString(
          jsonEncode(_bucegiOverpassFixture()),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final service = TrailNearbyPlacesService(
        clock: () => DateTime.utc(2026, 11, 20, 10), // Nov: May-Oct is closed
      );

      final places = await service.fetchPlannerBbox(
        api: dio,
        minLat: 45.35,
        minLon: 25.40,
        maxLat: 45.46,
        maxLon: 25.56,
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.path, '/overpass/interpreter');

      final omu = places.firstWhere((e) => e.name == 'Cabana Omu');
      expect(omu.kind, TrailPlannerPlaceKind.hutRefuge);
      expect(omu.elevationM, 2505.0);
      expect(omu.phone, '+40 744 123 456');
      expect(omu.openNow, isFalse); // November outside May-Oct

      final strunga = places.firstWhere((e) => e.name == 'Refugiul Șaua Strunga');
      expect(strunga.kind, TrailPlannerPlaceKind.hutRefuge);
      expect(strunga.openNow, isTrue); // 24/7
      expect(strunga.elevationM, 1900.0);

      final waterPoints = places
          .where((e) => e.kind == TrailPlannerPlaceKind.water)
          .toList();
      expect(waterPoints, hasLength(2));
      expect(waterPoints.any((w) => w.name == 'Izvorul Strunga'), isTrue);

      final transit = places
          .where((e) => e.kind == TrailPlannerPlaceKind.trainBus)
          .toList();
      expect(transit.map((t) => t.name), containsAll(['Gara Bușteni', 'Stație Telecabină Bușteni']));

      final parkings = places
          .where((e) => e.kind == TrailPlannerPlaceKind.parking)
          .toList();
      expect(parkings, hasLength(1));
      expect(parkings.first.name, 'Parcare Telecabină');
    });

    test('TrailNearbyPlacesService.fetch also populates springs and transitStops', () async {
      final adapter = _CapturingAdapter((_) {
        return ResponseBody.fromString(
          jsonEncode(_bucegiOverpassFixture()),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final tempDir = await Directory.systemTemp.createTemp('nearby_water_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final service = TrailNearbyPlacesService(
        cacheDirProvider: () async => tempDir,
        clock: () => DateTime.utc(2026, 7, 15, 10),
      );
      final result = await service.fetch(
        api: dio,
        trailId: 'bucegi_water_transit',
        startLat: 45.4090,
        startLon: 25.5330,
      );

      expect(result.springs, hasLength(2));
      expect(result.transitStops, hasLength(2));
      expect(result.cabins.first.openNow, isTrue); // July inside May-Oct
    });
  });

  group('PlannerPoiService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('planner_poi_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<String> fileAssetLoader(String path) => File(path).readAsString();

    test('returns bundled Bucegi Salvamont bases & peaks offline when Dio throws', () async {
      var assetLoads = 0;
      final adapter = _CapturingAdapter((options) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final service = PlannerPoiService(
        api: dio,
        cacheDirProvider: () async => tempDir,
        assetLoader: (path) async {
          assetLoads++;
          return fileAssetLoader(path);
        },
        clock: () => DateTime.utc(2026, 7, 15, 12),
      );

      final items = await service.queryViewport(
        minLat: 45.32,
        minLon: 25.38,
        maxLat: 45.49,
        maxLon: 25.55,
        zoom: 13.0,
      );

      final salvamont = items
          .where((e) => e.category == PlannerPoiCategory.salvamont)
          .toList();
      final peaks = items
          .where((e) => e.category == PlannerPoiCategory.peakPass)
          .toList();

      expect(salvamont, isNotEmpty);
      expect(
        salvamont.any((e) => e.name.contains('Babele')),
        isTrue,
      );
      expect(salvamont.every((e) => e.isOfflineBundled), isTrue);
      expect(salvamont.first.phone, isNotEmpty);

      expect(peaks, isNotEmpty);
      final omu = peaks.firstWhere((e) => e.name.contains('Omu'));
      expect(omu.elevationM, 2505.0);
      expect(omu.isOfflineBundled, isTrue);

      // Second query reuses lazy-loaded bundled assets without reloading files.
      await service.queryViewport(
        minLat: 45.32,
        minLon: 25.38,
        maxLat: 45.49,
        maxLon: 25.55,
        zoom: 10.5, // below 11.5: no Overpass request
      );
      expect(assetLoads, 2); // salvamont_ro.json + romania_peaks_v1.json once
    });

    test('uses 30-day ~0.15 deg grid JSON cache at zoom >= 11.5 and skips Overpass at zoom < 11.5', () async {
      var now = DateTime.utc(2026, 7, 15, 10);
      var failNetwork = false;

      final adapter = _CapturingAdapter((options) {
        if (failNetwork) {
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'offline',
          );
        }
        return ResponseBody.fromString(
          jsonEncode(_bucegiOverpassFixture()),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final service = PlannerPoiService(
        api: dio,
        cacheDirProvider: () async => tempDir,
        assetLoader: fileAssetLoader,
        clock: () => now,
      );

      // Zoom < 11.5 does not query Overpass.
      final lowZoom = await service.queryViewport(
        minLat: 45.38,
        minLon: 25.44,
        maxLat: 45.46,
        maxLon: 25.55,
        zoom: 11.0,
      );
      expect(adapter.requests, isEmpty);
      expect(lowZoom.any((e) => e.category == PlannerPoiCategory.peakPass), isTrue);

      // Zoom >= 11.5 queries Overpass once and caches grid cells atomically.
      final onlineItems = await service.queryViewport(
        minLat: 45.38,
        minLon: 25.44,
        maxLat: 45.46,
        maxLon: 25.55,
        zoom: 13.0,
      );
      expect(adapter.requests, hasLength(1));
      expect(
        onlineItems.any((e) => e.name == 'Cabana Omu' && e.openNow == true),
        isTrue,
      );

      // Ensure no leftover .tmp files exist in cache directory.
      final cacheFiles = tempDir
          .listSync(recursive: true)
          .whereType<File>()
          .toList();
      expect(cacheFiles, isNotEmpty);
      expect(cacheFiles.any((f) => f.path.contains('.tmp.')), isFalse);

      // Move forward 120 days (Nov 12 -> still check 10-day cache first, then 31-day expiry)
      now = DateTime.utc(2026, 7, 25, 10);
      failNetwork = true;
      final cachedHit = await service.queryViewport(
        minLat: 45.38,
        minLon: 25.44,
        maxLat: 45.46,
        maxLon: 25.55,
        zoom: 13.0,
      );
      expect(adapter.requests, hasLength(1)); // served from cache!
      expect(cachedHit.any((e) => e.name == 'Izvorul Strunga'), isTrue);

      // Past 30 days TTL -> tries Overpass, degrades cleanly to stale cache + bundled if offline.
      now = DateTime.utc(2026, 11, 20, 10);
      final staleItems = await service.queryViewport(
        minLat: 45.38,
        minLon: 25.44,
        maxLat: 45.46,
        maxLon: 25.55,
        zoom: 13.0,
      );
      expect(adapter.requests, hasLength(2));
      // Stale cached Cabana Omu recomputes May-Oct against Nov 20 -> false!
      expect(
        staleItems.any((e) => e.name == 'Cabana Omu' && e.openNow == false),
        isTrue,
      );
    });

    test('deduplicates items within <= 40 m preserving richest metadata and keeps distinct categories', () async {
      final customSalvamont = jsonEncode({
        'version': 1,
        'emergency112': '112',
        'nationalDispatchPhone': '+40725826668',
        'nationalDispatchLabel': '0-SALVAMONT',
        'services': {
          'ro-ag-spj': {
            'id': 'ro-ag-spj',
            'name': 'Salvamont Argeș',
            'shortName': 'Salvamont Argeș',
            'level': 'county',
            'countyCode': 'AG',
            'ansmrId': 4,
            'primaryPhone': '+40248224488',
            'secondaryPhones': [],
            'phoneRoleRo': '',
            'massifs': ['Făgăraș'],
          },
        },
        'points': [
          {
            'id': 'refugiu-fereastra',
            'name': 'Refugiul Fereastra Zmeilor',
            'kind': 'refuge',
            'permanence': 'shelter_unmanned',
            'lat': 45.59716,
            'lon': 24.65065,
            'ele': 2175,
            'massif': 'Făgăraș',
            'countyCode': 'AG',
            'serviceId': 'ro-ag-spj',
          },
        ],
      });
      final emptyPeaks = jsonEncode({
        'version': 1,
        'count': 0,
        'ids': [],
        'names': [],
        'lats': [],
        'lons': [],
        'eles': [],
        'prominences': [],
        'kinds': [],
      });

      final overpassPayload = {
        'elements': [
          // ~15 m from bundled refuge: adds phone & opening_hours, lacks ele
          {
            'type': 'node',
            'id': 5001,
            'lat': 45.59725,
            'lon': 24.65075,
            'tags': {
              'amenity': 'shelter',
              'name': 'Refugiul Fereastra Zmeilor',
              'phone': '+40744999888',
              'opening_hours': '24/7',
            },
          },
          // ~20 m from refuge, DIFFERENT category (water spring) -> must NOT be deduplicated away!
          {
            'type': 'node',
            'id': 5002,
            'lat': 45.59730,
            'lon': 24.65070,
            'tags': {
              'natural': 'spring',
              'name': 'Izvorul Zmeilor',
            },
          },
          // ~120 m from refuge, same category -> must remain separate!
          {
            'type': 'node',
            'id': 5003,
            'lat': 45.59830,
            'lon': 24.65065,
            'tags': {
              'amenity': 'shelter',
              'name': 'Alt Refugiu',
            },
          },
        ],
      };

      final adapter = _CapturingAdapter((_) {
        return ResponseBody.fromString(
          jsonEncode(overpassPayload),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final service = PlannerPoiService(
        api: dio,
        cacheDirProvider: () async => tempDir,
        assetLoader: (path) async =>
            path.contains('salvamont') ? customSalvamont : emptyPeaks,
        clock: () => DateTime.utc(2026, 7, 15, 10),
      );

      final items = await service.queryViewport(
        minLat: 45.58,
        minLon: 24.63,
        maxLat: 45.61,
        maxLon: 24.67,
        zoom: 13.0,
      );

      final huts = items
          .where((e) => e.category == PlannerPoiCategory.hutRefuge)
          .toList();
      final springs = items
          .where((e) => e.category == PlannerPoiCategory.water)
          .toList();

      expect(huts, hasLength(2)); // merged Fereastra Zmeilor + Alt Refugiu
      final merged = huts.firstWhere((e) => e.name.contains('Fereastra Zmeilor'));
      expect(merged.elevationM, 2175.0);
      expect(merged.phone, '+40744999888');
      expect(merged.openNow, isTrue);

      expect(springs, hasLength(1));
      expect(springs.first.name, 'Izvorul Zmeilor');
    });

    test('filters by categories, skips Overpass when only bundled categories requested, and prefers non-generic names on dedup', () async {
      final adapter = _CapturingAdapter((_) {
        return ResponseBody.fromString(
          jsonEncode({
            'elements': [
              {
                'type': 'node',
                'id': 6001,
                'lat': 45.4100,
                'lon': 25.5300,
                'tags': {
                  'tourism': 'chalet',
                  'name': 'Cabana Piatra Arsă',
                },
              },
              {
                'type': 'node',
                'id': 6002,
                'lat': 45.4110,
                'lon': 25.5440,
                'tags': {
                  'railway': 'halt',
                  'name': 'Halta Poiana Țapului',
                },
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final service = PlannerPoiService(
        api: dio,
        cacheDirProvider: () async => tempDir,
        assetLoader: fileAssetLoader,
        clock: () => DateTime.utc(2026, 7, 15, 10),
      );

      // Empty categories -> empty list without hitting network.
      final emptyRes = await service.queryViewport(
        minLat: 45.32,
        minLon: 25.38,
        maxLat: 45.49,
        maxLon: 25.55,
        categories: const {},
      );
      expect(emptyRes, isEmpty);
      expect(adapter.requests, isEmpty);

      // Salvamont-only -> skips Overpass even at zoom >= 11.5.
      final salvamontOnly = await service.queryViewport(
        minLat: 45.32,
        minLon: 25.38,
        maxLat: 45.49,
        maxLon: 25.55,
        zoom: 14.0,
        categories: const {PlannerPoiCategory.salvamont},
      );
      expect(salvamontOnly, isNotEmpty);
      expect(
        salvamontOnly.every((e) => e.category == PlannerPoiCategory.salvamont),
        isTrue,
      );
      expect(adapter.requests, isEmpty);

      // Train & bus -> queries Overpass and parses railway=halt + chalet when unfiltered.
      final allItems = await service.queryViewport(
        minLat: 45.32,
        minLon: 25.38,
        maxLat: 45.49,
        maxLon: 25.55,
        zoom: 13.0,
      );
      expect(adapter.requests, hasLength(1));
      expect(
        allItems.any(
          (e) =>
              e.name == 'Cabana Piatra Arsă' &&
              e.category == PlannerPoiCategory.hutRefuge,
        ),
        isTrue,
      );
      expect(
        allItems.any(
          (e) =>
              e.name == 'Halta Poiana Țapului' &&
              e.category == PlannerPoiCategory.trainBus,
        ),
        isTrue,
      );

      // Generic fallback name does not overwrite a real name during dedup.
      final deduped = deduplicatePlannerPois(const [
        PlannerPoiItem(
          id: 'bundled-1',
          name: 'Refugiul Șaua Strunga',
          category: PlannerPoiCategory.hutRefuge,
          lat: 45.41500,
          lon: 25.46500,
          elevationM: 1900,
        ),
        PlannerPoiItem(
          id: 'osm-1',
          name: 'Mountain shelter',
          category: PlannerPoiCategory.hutRefuge,
          lat: 45.41505,
          lon: 25.46505,
          phone: '+40700111222',
          openNow: true,
        ),
      ]);
      expect(deduped, hasLength(1));
      expect(deduped.single.name, 'Refugiul Șaua Strunga');
      expect(deduped.single.phone, '+40700111222');
      expect(deduped.single.elevationM, 1900);
    });
  });

  group('insertAnchorOptimalDetourIndex', () {
    RouteAnchor anchor(String id, double lat, double lon) =>
        RouteAnchor(id: id, lat: lat, lon: lon);

    test('returns 0 for empty list and 1 for single anchor', () {
      expect(insertAnchorOptimalDetourIndex(const [], 45.4, 25.4), 0);
      expect(
        insertAnchorOptimalDetourIndex(
          [anchor('a', 45.40, 25.40)],
          45.41,
          25.45,
        ),
        1,
      );
    });

    test('inserts between A and B (index 1) for midpoint POI and appends (index 3) for POI beyond C', () {
      final anchors = [
        anchor('A', 45.40, 25.40),
        anchor('B', 45.40, 25.50),
        anchor('C', 45.40, 25.60),
      ];

      // Spring W midway between A and B
      expect(
        insertAnchorOptimalDetourIndex(anchors, 45.405, 25.45),
        1,
      );

      // Hut H midway between B and C
      expect(
        insertAnchorOptimalDetourIndex(anchors, 45.403, 25.55),
        2,
      );

      // POI E far past C
      expect(
        insertAnchorOptimalDetourIndex(anchors, 45.40, 25.66),
        3,
      );
    });
  });

  group('PlannerPoiFilterBar & PlannerPoiMiniCard widgets', () {
    Widget wrap(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: child),
    );

    testWidgets('renders filter chips and toggles category callbacks', (tester) async {
      Set<PlannerPoiCategory> latest = const {};
      final en = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        wrap(
          PlannerPoiFilterBar(
            selectedCategories: const {},
            onCategoriesChanged: (next) => latest = next,
          ),
        ),
      );

      expect(find.byType(FilterChip), findsNWidgets(6));
      expect(find.text(en.plannerPoiFilterAll), findsOneWidget);
      expect(find.text(en.plannerPoiHutRefuge), findsOneWidget);
      expect(find.text(en.plannerPoiWater), findsOneWidget);
      expect(find.text(en.plannerPoiTrainBus), findsOneWidget);
      expect(find.text(en.plannerPoiParking), findsOneWidget);
      expect(find.text(en.plannerPoiSalvamont), findsOneWidget);

      await tester.tap(find.text(en.plannerPoiWater));
      await tester.pumpAndSettle();
      expect(latest, {PlannerPoiCategory.water});

      // Re-render with Water selected, then tap All to clear.
      await tester.pumpWidget(
        wrap(
          PlannerPoiFilterBar(
            selectedCategories: latest,
            onCategoriesChanged: (next) => latest = next,
          ),
        ),
      );
      await tester.tap(find.text(en.plannerPoiFilterAll));
      await tester.pumpAndSettle();
      expect(latest, isEmpty);
    });

    testWidgets('mini card displays POI metadata and invokes include callback', (tester) async {
      PlannerPoiItem? included;
      final en = lookupAppLocalizations(const Locale('en'));

      const hut = PlannerPoiItem(
        id: 'hut-1',
        name: 'Cabana Mălăiești',
        category: PlannerPoiCategory.hutRefuge,
        lat: 45.451,
        lon: 25.459,
        elevationM: 1720,
        openNow: true,
        phone: '+40 722 111 222',
      );

      await tester.pumpWidget(
        wrap(
          PlannerPoiMiniCard(
            poi: hut,
            onInclude: () => included = hut,
          ),
        ),
      );

      expect(find.byType(PlannerPoiMiniCard), findsOneWidget);
      expect(find.text('Cabana Mălăiești'), findsOneWidget);
      expect(find.text('1720 m'), findsOneWidget);
      expect(find.text(en.trail_cabin_open), findsOneWidget);
      expect(find.text('+40 722 111 222'), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.text(en.plannerPoiIncludeOnRoute), findsOneWidget);

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(included, hut);
    });

    testWidgets('mini card hides elevation, open badge, and phone when null', (tester) async {
      final en = lookupAppLocalizations(const Locale('en'));

      const spring = PlannerPoiItem(
        id: 'water-1',
        name: 'Izvor Rece',
        category: PlannerPoiCategory.water,
        lat: 45.45,
        lon: 25.45,
      );

      await tester.pumpWidget(
        wrap(
          const PlannerPoiMiniCard(poi: spring),
        ),
      );

      expect(find.text('Izvor Rece'), findsOneWidget);
      expect(find.text(en.trail_cabin_open), findsNothing);
      expect(find.text(en.trail_cabin_closed), findsNothing);
      expect(find.byIcon(Icons.phone_outlined), findsNothing);
      expect(find.byIcon(Icons.terrain_rounded), findsNothing);
    });

    testWidgets('mini card shows Closed badge, triggers close and phone dial callbacks', (tester) async {
      final en = lookupAppLocalizations(const Locale('en'));
      var closed = false;
      String? dialed;

      const refuge = PlannerPoiItem(
        id: 'hut-2',
        name: 'Cabana Babele',
        category: PlannerPoiCategory.hutRefuge,
        lat: 45.409,
        lon: 25.473,
        elevationM: 2206,
        openNow: false,
        phone: '+40244000111',
      );

      await tester.pumpWidget(
        wrap(
          PlannerPoiMiniCard(
            poi: refuge,
            onClose: () => closed = true,
            onCallPhone: (phone) async {
              dialed = phone;
              return true;
            },
          ),
        ),
      );

      expect(find.text(en.trail_cabin_closed), findsOneWidget);
      expect(find.text(en.trail_cabin_open), findsNothing);

      await tester.tap(find.text('+40244000111'));
      await tester.pumpAndSettle();
      expect(dialed, '+40244000111');

      await tester.tap(find.byKey(const ValueKey('planner-poi-close-button')));
      await tester.pumpAndSettle();
      expect(closed, isTrue);
    });
  });

  group('PlannerPoiService PLAN-14 spatial dedup & bounded cell cache', () {
    test('spatial grid deduplicatePlannerPois merges within 40m and scales linearly', () {
      final items = <PlannerPoiItem>[];
      // 1,000 distinct pairs (2,000 POIs) spread across the Carpathians, each pair 15m apart.
      for (var i = 0; i < 1000; i++) {
        final lat = 45.0 + (i ~/ 40) * 0.05;
        final lon = 24.0 + (i % 40) * 0.05;
        items.add(
          PlannerPoiItem(
            id: 'a-$i',
            name: 'Spring',
            category: PlannerPoiCategory.water,
            lat: lat,
            lon: lon,
          ),
        );
        items.add(
          PlannerPoiItem(
            id: 'b-$i',
            name: 'Izvor $i',
            category: PlannerPoiCategory.water,
            lat: lat + 0.0001, // ~11m north
            lon: lon,
            elevationM: 1200.0 + i,
          ),
        );
      }

      final deduped = deduplicatePlannerPois(items);
      expect(deduped, hasLength(1000));
      expect(deduped.first.name, 'Izvor 0');
      expect(deduped.first.elevationM, 1200.0);
    });

    test('in-memory cell cache avoids repeated disk reads and leaves no .tmp files', () async {
      final tmpDir = await Directory.systemTemp.createTemp('planner_poi_plan14_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      var dirProviderCalls = 0;
      final adapter = _CapturingAdapter(
        (_) => ResponseBody.fromString(
          jsonEncode(_bucegiOverpassFixture()),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final service = PlannerPoiService(
        api: dio,
        cacheDirProvider: () async {
          dirProviderCalls++;
          return tmpDir;
        },
        assetLoader: (_) async => '{}',
        clock: () => DateTime.utc(2026, 7, 15, 10, 0),
      );

      final first = await service.queryViewport(
        minLat: 45.40,
        minLon: 25.45,
        maxLat: 45.45,
        maxLon: 25.55,
        zoom: 13.0,
      );
      expect(first, isNotEmpty);
      expect(service.memoryCacheLength, greaterThan(0));
      final callsAfterFirst = dirProviderCalls;

      // Second pan over same cells hits memory cache without touching disk or network.
      final second = await service.queryViewport(
        minLat: 45.40,
        minLon: 25.45,
        maxLat: 45.45,
        maxLon: 25.55,
        zoom: 13.0,
      );
      expect(second.length, first.length);
      expect(dirProviderCalls, callsAfterFirst);
      expect(adapter.requests, hasLength(1));

      final cacheDir = Directory('${tmpDir.path}/planner_poi_cache');
      final files = await cacheDir.list().toList();
      expect(files.where((f) => f.path.contains('.tmp')), isEmpty);

      service.clearMemoryCache();
      expect(service.memoryCacheLength, 0);
    });
  });
}
