import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/util/trail/nearby_sort.dart';

Map<String, dynamic> _hit(String id, {double? geoDistance}) => {
  'id': id,
  'author': 'actor_1',
  'author_name': 'tester',
  'author_avatar': '',
  'name': id,
  'location': 'Bucegi',
  'distance': 1000.0,
  'elevation_gain': 100.0,
  'elevation_loss': 100.0,
  'duration': 3600.0,
  'difficulty': 0,
  'completed': false,
  'date': 0,
  'created': 0,
  'public': true,
  'thumbnail': '',
  'like_count': 0,
  'gpx': '',
  '_geo': {'lat': 45.4, 'lng': 25.5},
  if (geoDistance != null) '_geoDistance': geoDistance,
};

typedef _TrailHandler = ResponseBody Function(Map<String, dynamic> body, int callIndex);

class _FakeSearchAdapter implements HttpClientAdapter {
  _FakeSearchAdapter(this.onTrailSearch);

  final _TrailHandler onTrailSearch;
  final List<Map<String, dynamic>> capturedBodies = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (path.endsWith('/trail/filter')) {
      return ResponseBody.fromString(
        jsonEncode({
          'min_distance': 0.0,
          'max_distance': 42000.0,
          'min_elevation_gain': 0.0,
          'max_elevation_gain': 3000.0,
          'min_elevation_loss': 0.0,
          'max_elevation_loss': 2500.0,
          'min_duration': 0.0,
          'max_duration': 86400.0,
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/search/trails')) {
      final raw = options.data;
      final body = raw is String
          ? jsonDecode(raw) as Map<String, dynamic>
          : Map<String, dynamic>.from(raw as Map);
      capturedBodies.add(body);
      return onTrailSearch(body, capturedBodies.length - 1);
    }
    return ResponseBody.fromString('{}', 404);
  }

  @override
  void close({bool force = false}) {}
}

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;
  @override
  Dio build() => _dio;
}

class _StubAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

final _bounds = LngLatBounds(
  longitudeWest: 25.0,
  latitudeSouth: 45.0,
  longitudeEast: 26.0,
  latitudeNorth: 46.0,
);

void main() {
  group('nearby_sort helpers', () {
    test('nearestSortClause formats _geoPoint(lat,lon):asc', () {
      expect(nearestSortClause(45.4, 25.5), '_geoPoint(45.4,25.5):asc');
    });

    test('formatFromYou formats km with RO decimal comma and m below 1 km', () {
      expect(formatFromYou(3240), '3,2 km');
      expect(formatFromYou(640), '640 m');
      expect(formatFromYou(3240, locale: 'en'), '3.2 km');
    });
  });

  group('MapTrailSearch nearest sort + total + fallback', () {
    test('sends _geoPoint sort when near-me is on with GPS fix, and filter.sort when off', () async {
      final adapter = _FakeSearchAdapter((body, idx) {
        return ResponseBody.fromString(
          jsonEncode({
            'hits': [_hit('t-$idx', geoDistance: 1200)],
            if (idx == 0) 'totalHits': 37 else 'estimatedTotalHits': 19,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(_StubAuth.new),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailFilterProvider('map').future);
      await container.read(
        mapTrailSearchProvider(authorId: null, filterId: 'map').future,
      );

      expect(container.read(exploreNearMeProvider), isTrue);

      final notifier = container.read(
        mapTrailSearchProvider(authorId: null, filterId: 'map').notifier,
      );
      notifier.setNearestTo((lat: 45.4, lon: 25.5));
      notifier.searchInBounds(_bounds);

      await _until(() => adapter.capturedBodies.length == 1);
      await _until(
        () =>
            !container
                .read(mapTrailSearchProvider(authorId: null, filterId: 'map'))
                .isLoading,
      );

      final firstOpts =
          adapter.capturedBodies[0]['options'] as Map<String, dynamic>;
      expect(firstOpts['sort'], ['_geoPoint(45.4,25.5):asc']);
      expect(container.read(mapTrailSearchTotalProvider), 37);

      // Toggle near-me off -> automatically re-searches with filter.sort and reads estimatedTotalHits.
      container.read(exploreNearMeProvider.notifier).set(false);

      await _until(() => adapter.capturedBodies.length == 2);
      await _until(
        () =>
            !container
                .read(mapTrailSearchProvider(authorId: null, filterId: 'map'))
                .isLoading,
      );

      final secondOpts =
          adapter.capturedBodies[1]['options'] as Map<String, dynamic>;
      expect(secondOpts['sort'], ['created:desc']);
      expect(container.read(mapTrailSearchTotalProvider), 19);
    });

    test('falls back to filter.sort without throwing on 400 invalid_search_sort', () async {
      final adapter = _FakeSearchAdapter((body, idx) {
        final opts = body['options'] as Map<String, dynamic>;
        final sort = (opts['sort'] as List).cast<String>();
        if (sort.first.startsWith('_geoPoint')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 'invalid_search_sort',
              'message': 'Attribute `_geo` is not sortable.',
            }),
            400,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'hits': [_hit('fallback-ok')],
            'totalHits': 1,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(_StubAuth.new),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailFilterProvider('map').future);
      await container.read(
        mapTrailSearchProvider(authorId: null, filterId: 'map').future,
      );

      final notifier = container.read(
        mapTrailSearchProvider(authorId: null, filterId: 'map').notifier,
      );
      notifier.setNearestTo((lat: 45.4, lon: 25.5));
      notifier.searchInBounds(_bounds);

      await _until(() => adapter.capturedBodies.length == 2);
      await _until(
        () =>
            (container
                    .read(mapTrailSearchProvider(authorId: null, filterId: 'map'))
                    .value
                    ?.isNotEmpty ??
                false),
      );

      final state = container.read(
        mapTrailSearchProvider(authorId: null, filterId: 'map'),
      );
      expect(state.hasError, isFalse);
      expect(state.value!.single.id, 'fallback-ok');
      expect(
        (adapter.capturedBodies[1]['options'] as Map)['sort'],
        ['created:desc'],
      );
    });

    test('falls back to filter.sort without throwing on an old-server 500 MeilisearchApiError', () async {
      final adapter = _FakeSearchAdapter((body, idx) {
        final opts = body['options'] as Map<String, dynamic>;
        final sort = (opts['sort'] as List).cast<String>();
        if (sort.first.startsWith('_geoPoint')) {
          return ResponseBody.fromString(
            jsonEncode({
              'name': 'MeilisearchApiError',
              'cause': {
                'message':
                    'Index `trails`: Attribute `_geo` is not sortable.',
              },
            }),
            500,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'hits': [_hit('fallback-ok')],
            'totalHits': 1,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(_StubAuth.new),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailFilterProvider('map').future);
      await container.read(
        mapTrailSearchProvider(authorId: null, filterId: 'map').future,
      );

      final notifier = container.read(
        mapTrailSearchProvider(authorId: null, filterId: 'map').notifier,
      );
      notifier.setNearestTo((lat: 45.4, lon: 25.5));
      notifier.searchInBounds(_bounds);

      await _until(() => adapter.capturedBodies.length == 2);
      await _until(
        () =>
            (container
                    .read(mapTrailSearchProvider(authorId: null, filterId: 'map'))
                    .value
                    ?.isNotEmpty ??
                false),
      );

      final state = container.read(
        mapTrailSearchProvider(authorId: null, filterId: 'map'),
      );
      expect(state.hasError, isFalse);
      expect(state.value!.single.id, 'fallback-ok');
      expect(
        (adapter.capturedBodies[1]['options'] as Map)['sort'],
        ['created:desc'],
      );
    });
  });
}
