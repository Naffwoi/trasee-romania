import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/util/trail/filter.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

Map<String, dynamic> _searchHit(String id, {bool isLoop = false}) => {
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
  'is_loop': isLoop,
};

class _LoopFallbackAdapter implements HttpClientAdapter {
  final List<Map<String, dynamic>> bodies = [];

  ResponseBody _json(Object body, int status) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (path.endsWith('/trail/filter')) {
      return _json({
        'min_distance': 0.0,
        'max_distance': 42000.0,
        'min_elevation_gain': 0.0,
        'max_elevation_gain': 3000.0,
        'min_elevation_loss': 0.0,
        'max_elevation_loss': 2500.0,
        'min_duration': 0.0,
        'max_duration': 86400.0,
      }, 200);
    }
    if (path.endsWith('/search/trails')) {
      final raw = options.data;
      final body = raw is String
          ? jsonDecode(raw) as Map<String, dynamic>
          : Map<String, dynamic>.from(raw as Map);
      bodies.add(body);
      final filters = ((body['options'] as Map)['filter'] as List).join(' ');
      if (filters.contains('is_loop')) {
        return _json({
          'code': 'invalid_search_filter',
          'message': 'Attribute `is_loop` is not filterable.',
        }, 400);
      }
      return _json({
        'hits': [
          _searchHit('loop-hit', isLoop: true),
          _searchHit('linear-hit', isLoop: false),
        ],
        'totalHits': 2,
      }, 200);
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

void main() {
  test(
    'TrailFilter.trainAccessible emits Meilisearch clause and filters local trails',
    () {
      final baseFilter = buildDefaultTrailFilter(kOfflineTrailFilterValues);
      expect(baseFilter.toFilterText().contains('train_accessible'), isFalse);

      final railFilter = baseFilter.copyWith(trainAccessible: true);
      expect(railFilter.toFilterText(), contains('train_accessible = true'));

      final now = DateTime.utc(2026, 11, 18);
      final busteniTrail = Trail(
        id: 't1',
        name: 'Bușteni – Urlătoarea',
        created: now,
        updated: now,
        trainAccessible: true,
        railStationName: 'Bușteni',
        railStationDistanceM: 640,
      );
      final retezatTrail = Trail(
        id: 't2',
        name: 'Cârnic – Lacul Bucura',
        created: now,
        updated: now,
        trainAccessible: false,
      );

      final filtered = applyTrailFilter([
        busteniTrail,
        retezatTrail,
      ], railFilter);
      expect(filtered.map((t) => t.id).toList(), ['t1']);
    },
  );

  test(
    'invalid_search_filter on is_loop retries without it and filters client-side',
    () async {
      final adapter = _LoopFallbackAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(_StubAuth.new),
        ],
      );
      addTearDown(container.dispose);

      final base = await container.read(trailFilterProvider('map').future);
      final provider = mapTrailSearchProvider(authorId: null, filterId: 'map');
      await container.read(provider.future);

      container
          .read(provider.notifier)
          .searchInBounds(
            LngLatBounds(
              longitudeWest: 25.0,
              latitudeSouth: 45.0,
              longitudeEast: 26.0,
              latitudeNorth: 46.0,
            ),
            passedFilter: base.copyWith(isLoop: true),
          );

      await _until(() => adapter.bodies.length >= 2);
      await _until(() => !container.read(provider).isLoading);

      final state = container.read(provider);
      expect(state.hasError, isFalse);
      expect(state.value!.map((t) => t.id), ['loop-hit']);
      expect(adapter.bodies.length, 2);
      final retryFilters =
          ((adapter.bodies[1]['options'] as Map)['filter'] as List).join(' ');
      expect(retryFilters, isNot(contains('is_loop')));
      expect(container.read(mapTrailSearchTotalProvider), 1);
    },
  );
}
