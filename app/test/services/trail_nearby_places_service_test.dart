import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/trail/trail_nearby_places_provider.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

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

Map<String, dynamic> _overpassFixture() => {
  'elements': [
    // Alpine hut node near ~3 km along track
    {
      'type': 'node',
      'id': 101,
      'lat': 45.5270,
      'lon': 25.5740,
      'tags': {
        'tourism': 'alpine_hut',
        'name': 'Cabana Clăbucet',
        'phone': '+40 268 456 789',
        'opening_hours': 'May-Oct',
      },
    },
    // Duplicate way for same cabin without phone — should be deduplicated
    {
      'type': 'way',
      'id': 102,
      'center': {'lat': 45.52705, 'lon': 25.57405},
      'tags': {
        'tourism': 'alpine_hut',
        'name': 'Cabana Clăbucet',
      },
    },
    // Wilderness hut way near ~5 km along track, open 24/7
    {
      'type': 'way',
      'id': 103,
      'center': {'lat': 45.5450, 'lon': 25.5740},
      'tags': {
        'tourism': 'wilderness_hut',
        'name': 'Refugiul Coștila',
        'opening_hours': '24/7',
      },
    },
    // Closer parking (120 m from trailhead)
    {
      'type': 'way',
      'id': 201,
      'center': {'lat': 45.5011, 'lon': 25.5740},
      'tags': {
        'amenity': 'parking',
        'fee': 'no',
        'capacity': '40',
      },
    },
    // Farther parking (400 m from trailhead)
    {
      'type': 'node',
      'id': 202,
      'lat': 45.5036,
      'lon': 25.5740,
      'tags': {
        'amenity': 'parking',
        'fee': 'yes',
        'capacity': '120',
      },
    },
  ],
};

void main() {
  group('parseOpeningHoursOpenNow', () {
    test('handles 24/7, simple month ranges, wrap-around ranges, and complex rules', () {
      final july = DateTime.utc(2026, 7, 15, 12);
      final nov = DateTime.utc(2026, 11, 20, 12);
      final jan = DateTime.utc(2026, 1, 10, 12);

      expect(parseOpeningHoursOpenNow('24/7', nov), isTrue);
      expect(parseOpeningHoursOpenNow('  24/7  ', july), isTrue);

      expect(parseOpeningHoursOpenNow('May-Oct', july), isTrue);
      expect(parseOpeningHoursOpenNow('May-Oct', nov), isFalse);
      expect(parseOpeningHoursOpenNow('May - Oct 24/7', july), isTrue);
      expect(parseOpeningHoursOpenNow('May-Oct 24/7', nov), isFalse);

      // Wrap-around winter range
      expect(parseOpeningHoursOpenNow('Nov-Apr', nov), isTrue);
      expect(parseOpeningHoursOpenNow('Nov-Apr', jan), isTrue);
      expect(parseOpeningHoursOpenNow('Nov-Apr', july), isFalse);

      // Single month
      expect(parseOpeningHoursOpenNow('Jul', july), isTrue);
      expect(parseOpeningHoursOpenNow('Jul', nov), isFalse);

      // Complex / unknown / missing -> conservatively null
      expect(parseOpeningHoursOpenNow(null, july), isNull);
      expect(parseOpeningHoursOpenNow('', july), isNull);
      expect(parseOpeningHoursOpenNow('Mo-Fr 08:00-18:00', july), isNull);
      expect(
        parseOpeningHoursOpenNow('May-Oct 08:00-20:00; Nov-Apr off', july),
        isNull,
      );
      expect(parseOpeningHoursOpenNow('May 15-Oct 15', july), isNull);
      expect(parseOpeningHoursOpenNow('by appointment', july), isNull);
    });
  });

  group('TrailNearbyPlacesService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('nearby_places_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    const track = <(double, double)>[
      (45.5000, 25.5740),
      (45.5270, 25.5740), // ~3.0 km north -> ~45 min at 4 km/h
      (45.5450, 25.5740), // ~5.0 km north -> ~75 min at 4 km/h
    ];

    test('parses Overpass fixture, computes ETA minutes, deduplicates huts, picks closest parking', () async {
      final adapter = _CapturingAdapter((options) {
        return ResponseBody.fromString(
          jsonEncode(_overpassFixture()),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final service = TrailNearbyPlacesService(
        cacheDirProvider: () async => tempDir,
        clock: () => DateTime.utc(2026, 11, 20, 10, 0),
      );

      final result = await service.fetch(
        api: dio,
        trailId: 'trail_predeal_1',
        startLat: 45.5000,
        startLon: 25.5740,
        track: track,
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.path, '/overpass/interpreter');
      final ql = adapter.requests.first.queryParameters['data'] as String;
      expect(ql, contains('alpine_hut'));
      expect(ql, contains('wilderness_hut'));
      expect(ql, contains('around:300'));
      expect(ql, contains('amenity'));
      expect(ql, contains('parking'));
      expect(ql, contains('around:500'));

      expect(result.cabins, hasLength(2));
      expect(result.cabins[0].name, 'Cabana Clăbucet');
      expect(result.cabins[0].phone, '+40 268 456 789');
      // Nov 20 is outside May-Oct -> false
      expect(result.cabins[0].openNow, isFalse);
      expect(result.cabins[0].hoursFromStartMinutes, inInclusiveRange(35, 55));

      expect(result.cabins[1].name, 'Refugiul Coștila');
      expect(result.cabins[1].openNow, isTrue);
      expect(
        result.cabins[1].hoursFromStartMinutes,
        greaterThan(result.cabins[0].hoursFromStartMinutes),
      );

      expect(result.parking, isNotNull);
      expect(result.parking!.fee, 'no');
      expect(result.parking!.capacity, 40);
      expect(result.parking!.distanceM, inInclusiveRange(80.0, 160.0));
    });

    test('serves offline cache hit within 30-day TTL and refetches after expiry', () async {
      var now = DateTime.utc(2026, 7, 10, 10, 0);
      var failNetwork = false;

      final adapter = _CapturingAdapter((options) {
        if (failNetwork) {
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'offline',
          );
        }
        return ResponseBody.fromString(
          jsonEncode(_overpassFixture()),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final service = TrailNearbyPlacesService(
        cacheDirProvider: () async => tempDir,
        clock: () => now,
      );

      // First call hits Overpass and writes atomic cache.
      final first = await service.fetch(
        api: dio,
        trailId: 'trail_cache_1',
        startLat: 45.5000,
        startLon: 25.5740,
        track: track,
      );
      expect(adapter.requests, hasLength(1));
      expect(first.cabins.first.openNow, isTrue); // July in May-Oct

      // Second call 10 days later while offline -> cache hit, 0 new requests.
      now = now.add(const Duration(days: 10));
      failNetwork = true;
      final cached = await service.fetch(
        api: dio,
        trailId: 'trail_cache_1',
        startLat: 45.5000,
        startLon: 25.5740,
        track: track,
      );
      expect(adapter.requests, hasLength(1));
      expect(cached.cabins, hasLength(2));
      expect(cached.parking?.capacity, 40);

      // 35 days later (past 30-day TTL) while still offline -> attempts network and falls back to stale cache.
      now = now.add(const Duration(days: 25));
      final staleFallback = await service.fetch(
        api: dio,
        trailId: 'trail_cache_1',
        startLat: 45.5000,
        startLon: 25.5740,
        track: track,
      );
      expect(adapter.requests, hasLength(2));
      expect(staleFallback.cabins, hasLength(2));

      // Back online after TTL -> refreshes cleanly.
      failNetwork = false;
      final refreshed = await service.fetch(
        api: dio,
        trailId: 'trail_cache_1',
        startLat: 45.5000,
        startLon: 25.5740,
        track: track,
      );
      expect(adapter.requests, hasLength(3));
      expect(refreshed.cabins, hasLength(2));
    });

    test('trailNearbyPlacesProvider wires apiProvider and TrailNearbyPlacesService', () async {
      final adapter = _CapturingAdapter((_) {
        return ResponseBody.fromString(
          jsonEncode(_overpassFixture()),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => _StubApi(dio)),
          trailNearbyPlacesServiceProvider.overrideWithValue(
            TrailNearbyPlacesService(
              cacheDirProvider: () async => tempDir,
              clock: () => DateTime.utc(2026, 7, 15, 10, 0),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final places = await container.read(
        trailNearbyPlacesProvider(
          const TrailNearbyPlacesRequest(
            trailId: 'trail_provider_1',
            startLat: 45.5000,
            startLon: 25.5740,
            track: track,
          ),
        ).future,
      );

      expect(places.cabins, hasLength(2));
      expect(places.parking?.capacity, 40);
    });
  });
}
