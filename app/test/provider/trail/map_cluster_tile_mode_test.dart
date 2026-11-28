import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/category_preference.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/subcategory_preference.dart';
import 'package:hiiko/models/tag.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/category_preference_provider.dart';
import 'package:hiiko/provider/subcategory_preference_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/util/map/tile_math.dart';

Map<String, dynamic> _leafFeature(String id, {double lng = 25.0, double lat = 45.5}) => {
  'type': 'Feature',
  'geometry': {
    'type': 'Point',
    'coordinates': [lng, lat],
  },
  'properties': {
    'id': id,
    'cluster': false,
    'is_large': false,
    'point_count': 1,
    'point_count_abbreviated': '1',
    'bounding_box_diagonal': 100.0,
    'category_icon': 'person-hiking',
    'subcategory_id': '',
  },
};

Map<String, dynamic> _clusterFeature(
  int clusterId,
  int count, {
  double lng = 25.1,
  double lat = 45.6,
}) => {
  'type': 'Feature',
  'id': clusterId,
  'geometry': {
    'type': 'Point',
    'coordinates': [lng, lat],
  },
  'properties': {
    'cluster': true,
    'cluster_id': clusterId,
    'point_count': count,
    'point_count_abbreviated': '$count',
    'bbox_w': lng - 0.1,
    'bbox_s': lat - 0.1,
    'bbox_e': lng + 0.1,
    'bbox_n': lat + 0.1,
  },
};

class _CapturedRequest {
  _CapturedRequest(this.method, this.path, this.headers, this.data);
  final String method;
  final String path;
  final Map<String, dynamic> headers;
  final dynamic data;
}

typedef _TileResponder =
    ResponseBody Function(String path, Map<String, dynamic> headers);

class _TileTestAdapter implements HttpClientAdapter {
  _TileTestAdapter({this.onTile, this.onClusterPost});

  final List<_CapturedRequest> requests = [];
  _TileResponder? onTile;
  ResponseBody Function(dynamic data)? onClusterPost;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    requests.add(
      _CapturedRequest(
        options.method,
        path,
        Map<String, dynamic>.from(options.headers),
        options.data,
      ),
    );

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

    if (path.contains('/trails/clusters/')) {
      if (onTile != null) {
        return onTile!(path, options.headers);
      }
      return ResponseBody.fromString(
        jsonEncode({'type': 'FeatureCollection', 'features': const []}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (path.endsWith('/search/trails/cluster')) {
      if (onClusterPost != null) {
        return onClusterPost!(options.data);
      }
      return ResponseBody.fromString(
        jsonEncode({'type': 'FeatureCollection', 'features': const []}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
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
  _StubAuth(this._user);
  final UserEntity? _user;
  @override
  Future<UserEntity?> build() async => _user;
}

class _StubCatPrefs extends CategoryPreferenceNotifier {
  _StubCatPrefs(this._prefs);
  final List<CategoryPreference> _prefs;
  @override
  Future<List<CategoryPreference>> build() async => _prefs;
}

class _StubSubPrefs extends SubcategoryPreferenceNotifier {
  _StubSubPrefs(this._prefs);
  final List<SubcategoryPreference> _prefs;
  @override
  Future<List<SubcategoryPreference>> build() async => _prefs;
}

UserEntity _signedInUser(String actorId) => UserEntity(
  id: 'user_1',
  collectionId: '_pb_users_auth_',
  collectionName: 'users',
  actorId: actorId,
  username: 'hiker',
  preferredUsername: 'hiker',
  email: 'hiker@example.test',
  iri: 'https://example.test/users/hiker',
  serverUrl: 'https://example.test',
  created: DateTime(2026, 1, 1),
  updated: DateTime(2026, 1, 1),
);

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

final _smallBounds = LngLatBounds(
  longitudeWest: 25.001,
  latitudeSouth: 45.501,
  longitudeEast: 25.002,
  latitudeNorth: 45.502,
);

final _multiTileBounds = LngLatBounds(
  longitudeWest: 24.8,
  latitudeSouth: 45.3,
  longitudeEast: 25.2,
  latitudeNorth: 45.7,
);

void main() {
  group('P11 D10 — MapClusterSearch tile mode', () {
    test(
      'eligible anonymous view fetches GET /trails/clusters/z/x/y with ZERO POSTs and dedupes features',
      () async {
        final expectedTiles = tilesForBounds(_multiTileBounds, 11.0);
        expect(expectedTiles.length, greaterThan(1));

        final adapter = _TileTestAdapter(
          onTile: (path, _) {
            // Return overlapping features across tiles to verify dedupe.
            return ResponseBody.fromString(
              jsonEncode({
                'type': 'FeatureCollection',
                'features': [
                  _leafFeature('trail-shared'),
                  _clusterFeature(77, 3),
                  if (path.endsWith('/${expectedTiles.first.cacheKey}'))
                    _leafFeature('trail-tile-0'),
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
                'etag': ['W/"etag-$path"'],
              },
            );
          },
        );
        final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
          ..httpClientAdapter = adapter;

        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => _StubApi(dio)),
            authProvider.overrideWith(() => _StubAuth(null)),
          ],
        );
        addTearDown(container.dispose);

        await container.read(trailFilterProvider('map').future);
        await container.read(
          mapClusterSearchProvider(authorId: null, filterId: 'map').future,
        );

        container
            .read(
              mapClusterSearchProvider(authorId: null, filterId: 'map').notifier,
            )
            .searchInBounds(_multiTileBounds, 11.0);

        await _until(
          () =>
              (container
                          .read(
                            mapClusterSearchProvider(
                              authorId: null,
                              filterId: 'map',
                            ),
                          )
                          .value?['features']
                      as List?)
                  ?.isNotEmpty ??
              false,
        );

        final tileGets = adapter.requests
            .where((r) => r.method == 'GET' && r.path.contains('/trails/clusters/'))
            .toList();
        final clusterPosts = adapter.requests
            .where((r) => r.method == 'POST' && r.path.endsWith('/search/trails/cluster'))
            .toList();

        expect(clusterPosts, isEmpty);
        expect(
          tileGets.map((r) => r.path).toSet(),
          expectedTiles.map((t) => '/api/v1/trails/clusters/${t.cacheKey}').toSet(),
        );

        final features =
            container
                    .read(
                      mapClusterSearchProvider(authorId: null, filterId: 'map'),
                    )
                    .value!['features']
                as List;
        // trail-shared (1) + cluster 77 (1) + trail-tile-0 (1) = 3 deduped features
        expect(features, hasLength(3));
      },
    );

    test('filter set or non-null authorId uses POST only and ZERO tile GETs', () async {
      final adapter = _TileTestAdapter(
        onClusterPost: (_) => ResponseBody.fromString(
          jsonEncode({
            'type': 'FeatureCollection',
            'features': [_leafFeature('filtered-trail')],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(() => _StubAuth(null)),
        ],
      );
      addTearDown(container.dispose);

      final defaultFilter = await container.read(trailFilterProvider('map').future);
      await container.read(
        mapClusterSearchProvider(authorId: null, filterId: 'map').future,
      );

      final nonDefaultFilters = <TrailFilter>[
        defaultFilter.copyWith(q: 'fagaras'),
        defaultFilter.copyWith(difficulty: [0]),
        defaultFilter.copyWith(tags: [const Tag(id: 't1', name: 'ridge')]),
        defaultFilter.copyWith(
          category: [const Category(id: 'c1', name: 'Hiking')],
        ),
        defaultFilter.copyWith(
          subcategory: [
            const Subcategory(id: 's1', category: 'c1', name: 'Peak'),
          ],
        ),
        defaultFilter.copyWith(distanceMin: 5000),
        defaultFilter.copyWith(distanceMax: 10000),
        defaultFilter.copyWith(elevationGainMin: 200),
        defaultFilter.copyWith(elevationLossMax: 1000),
        defaultFilter.copyWith(startDate: DateTime(2025, 1, 1)),
        defaultFilter.copyWith(endDate: DateTime(2026, 1, 1)),
        defaultFilter.copyWith(completed: true),
        defaultFilter.copyWith(liked: true),
        defaultFilter.copyWith(public: false),
        defaultFilter.copyWith(shared: false),
        defaultFilter.copyWith(private: false),
        defaultFilter.copyWith(trainAccessible: true),
        defaultFilter.copyWith(isLoop: true),
        defaultFilter.copyWith(durationMax: 14400),
        defaultFilter.copyWith(offlineOnly: true),
        defaultFilter.copyWith(
          author: const ActorSearchResult(id: 'other_actor'),
        ),
      ];

      for (final f in nonDefaultFilters) {
        adapter.requests.clear();
        container
            .read(
              mapClusterSearchProvider(authorId: null, filterId: 'map').notifier,
            )
            .searchInBounds(_smallBounds, 12.0, passedFilter: f);

        await _until(
          () => adapter.requests.any(
            (r) => r.method == 'POST' && r.path.endsWith('/search/trails/cluster'),
          ),
        );

        expect(
          adapter.requests.where((r) => r.path.contains('/trails/clusters/')),
          isEmpty,
          reason: 'Expected POST-only for filter $f',
        );
      }

      // Also verify authorId != null always uses POST only.
      adapter.requests.clear();
      await container.read(
        mapClusterSearchProvider(authorId: 'actor_9', filterId: 'profile').future,
      );
      container
          .read(
            mapClusterSearchProvider(
              authorId: 'actor_9',
              filterId: 'profile',
            ).notifier,
          )
          .searchInBounds(_smallBounds, 12.0, passedFilter: defaultFilter);

      await _until(
        () => adapter.requests.any(
          (r) => r.method == 'POST' && r.path.endsWith('/search/trails/cluster'),
        ),
      );
      expect(
        adapter.requests.where((r) => r.path.contains('/trails/clusters/')),
        isEmpty,
      );
    });

    test('hidden category or subcategory preference uses POST only', () async {
      final adapter = _TileTestAdapter(
        onClusterPost: (_) => ResponseBody.fromString(
          jsonEncode({
            'type': 'FeatureCollection',
            'features': [_leafFeature('pref-filtered')],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(() => _StubAuth(_signedInUser('actor_1'))),
          categoryPreferenceProvider.overrideWith(
            () => _StubCatPrefs([
              const CategoryPreference(
                id: 'cp1',
                user: 'u1',
                category: 'c1',
                visible: false,
              ),
            ]),
          ),
          subcategoryPreferenceProvider.overrideWith(
            () => _StubSubPrefs(const []),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailFilterProvider('map').future);
      await container.read(
        mapClusterSearchProvider(authorId: null, filterId: 'map').future,
      );

      container
          .read(
            mapClusterSearchProvider(authorId: null, filterId: 'map').notifier,
          )
          .searchInBounds(_smallBounds, 12.0);

      await _until(
        () => adapter.requests.any(
          (r) => r.method == 'POST' && r.path.endsWith('/search/trails/cluster'),
        ),
      );

      expect(
        adapter.requests.where((r) => r.path.contains('/trails/clusters/')),
        isEmpty,
      );
    });

    test('304 response sends If-None-Match and reuses cached features; LRU caps at 200 tiles', () async {
      var sawIfNoneMatch = false;
      final adapter = _TileTestAdapter(
        onTile: (path, headers) {
          final inm = headers['If-None-Match'] ?? headers['if-none-match'];
          if (inm == 'W/"tile-v1"') {
            sawIfNoneMatch = true;
            return ResponseBody.fromString(
              '',
              304,
              headers: {
                'etag': ['W/"tile-v1"'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'type': 'FeatureCollection',
              'features': [_leafFeature('cached-trail')],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
              'etag': ['W/"tile-v1"'],
            },
          );
        },
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(() => _StubAuth(null)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailFilterProvider('map').future);
      await container.read(
        mapClusterSearchProvider(authorId: null, filterId: 'map').future,
      );
      final notifier = container.read(
        mapClusterSearchProvider(authorId: null, filterId: 'map').notifier,
      );

      // 1. First request primes cache with ETag W/"tile-v1".
      notifier.searchInBounds(_smallBounds, 14.0);
      await _until(
        () => adapter.requests.any((r) => r.path.contains('/trails/clusters/')),
      );
      await _until(
        () => !container
            .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
            .isLoading,
      );

      // 2. Second request for same bounds sends If-None-Match and gets 304.
      adapter.requests.clear();
      notifier.searchInBounds(_smallBounds, 14.0);
      await _until(
        () => adapter.requests.any((r) => r.path.contains('/trails/clusters/')),
      );
      await _until(
        () => !container
            .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
            .isLoading,
      );

      expect(sawIfNoneMatch, isTrue);
      final state = container.read(
        mapClusterSearchProvider(authorId: null, filterId: 'map'),
      );
      expect(state.hasError, isFalse);
      final features = state.value!['features'] as List;
      expect(
        ((features.single as Map)['properties'] as Map)['id'],
        'cached-trail',
      );

      // 3. Fill LRU past 200 distinct tiles and ensure oldest tile (_smallBounds)
      // is evicted.
      final seenTilePaths = <String>{};
      for (int batch = 0; seenTilePaths.length <= 205; batch++) {
        final west = -20.0 + batch * 0.25;
        final b = LngLatBounds(
          longitudeWest: west,
          latitudeSouth: 45.0,
          longitudeEast: west + 0.075,
          latitudeNorth: 45.055,
        );
        final batchTiles = tilesForBounds(b, 14.0);
        seenTilePaths.addAll(batchTiles.map((t) => t.cacheKey));
        final beforeCount = adapter.requests.length;
        notifier.searchInBounds(b, 14.0);
        await _until(
          () =>
              adapter.requests.length >= beforeCount + batchTiles.length &&
              !container
                  .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
                  .isLoading,
        );
      }
      expect(seenTilePaths.length, greaterThan(200));

      // Now request _smallBounds again: its ETag must have been evicted (> 200).
      adapter.requests.clear();
      notifier.searchInBounds(_smallBounds, 14.0);
      await _until(
        () => adapter.requests.any((r) => r.path.contains('/trails/clusters/')),
      );
      final refetched = adapter.requests.firstWhere(
        (r) => r.path.contains('/trails/clusters/'),
      );
      expect(refetched.headers['If-None-Match'], isNull);
    });

    test(
      'signed-in eligible fetches tiles AND private overlay POST and merges without cluster_id collision',
      () async {
        final adapter = _TileTestAdapter(
          onTile: (_, _) => ResponseBody.fromString(
            jsonEncode({
              'type': 'FeatureCollection',
              'features': [
                _leafFeature('public-trail'),
                _clusterFeature(1, 5, lng: 25.0, lat: 45.5),
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
              'etag': ['W/"pub"'],
            },
          ),
          onClusterPost: (_) => ResponseBody.fromString(
            jsonEncode({
              'type': 'FeatureCollection',
              'features': [
                _leafFeature('private-trail', lng: 25.0015, lat: 45.5015),
                // Same numeric cluster_id 1 as the public tile cluster!
                _clusterFeature(1, 2, lng: 25.0018, lat: 45.5018),
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          ),
        );
        final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
          ..httpClientAdapter = adapter;

        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => _StubApi(dio)),
            authProvider.overrideWith(() => _StubAuth(_signedInUser('actor_42'))),
            categoryPreferenceProvider.overrideWith(
              () => _StubCatPrefs(const []),
            ),
            subcategoryPreferenceProvider.overrideWith(
              () => _StubSubPrefs(const []),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(trailFilterProvider('map').future);
        await container.read(
          mapClusterSearchProvider(authorId: null, filterId: 'map').future,
        );

        container
            .read(
              mapClusterSearchProvider(authorId: null, filterId: 'map').notifier,
            )
            .searchInBounds(_smallBounds, 13.0);

        await _until(
          () =>
              adapter.requests.any((r) => r.path.contains('/trails/clusters/')) &&
              adapter.requests.any(
                (r) => r.method == 'POST' && r.path.endsWith('/search/trails/cluster'),
              ) &&
              !container
                  .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
                  .isLoading,
        );

        final overlayPost = adapter.requests.singleWhere(
          (r) => r.method == 'POST' && r.path.endsWith('/search/trails/cluster'),
        );
        expect(
          (overlayPost.data as Map)['filterText'],
          'public = false AND (author = "actor_42" OR shares = "actor_42")',
        );

        final features =
            container
                    .read(
                      mapClusterSearchProvider(authorId: null, filterId: 'map'),
                    )
                    .value!['features']
                as List;
        final leafIds = features
            .map((f) => (f as Map)['properties'] as Map)
            .where((p) => p['cluster'] != true)
            .map((p) => p['id'])
            .toSet();
        final clusterCount = features
            .map((f) => (f as Map)['properties'] as Map)
            .where((p) => p['cluster'] == true)
            .length;
        expect(leafIds, {'public-trail', 'private-trail'});
        expect(clusterCount, 2);
      },
    );

    ResponseBody tileOk(List<Map<String, dynamic>> features, {String? etag}) =>
        ResponseBody.fromString(
          jsonEncode({'type': 'FeatureCollection', 'features': features}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
            if (etag != null) 'etag': [etag],
          },
        );

    ProviderContainer makeContainer(
      _TileTestAdapter adapter, {
      UserEntity? user,
    }) {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => _StubApi(dio)),
          authProvider.overrideWith(() => _StubAuth(user)),
          categoryPreferenceProvider.overrideWith(() => _StubCatPrefs(const [])),
          subcategoryPreferenceProvider.overrideWith(
            () => _StubSubPrefs(const []),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<AsyncValue<Map<String, dynamic>>> runSearch(
      ProviderContainer container,
      _TileTestAdapter adapter,
      LngLatBounds bounds,
      double zoom,
    ) async {
      await container.read(trailFilterProvider('map').future);
      await container.read(
        mapClusterSearchProvider(authorId: null, filterId: 'map').future,
      );
      container
          .read(mapClusterSearchProvider(authorId: null, filterId: 'map').notifier)
          .searchInBounds(bounds, zoom);
      await _until(
        () => adapter.requests.any((r) => r.path.contains('/trails/clusters/')),
      );
      await _until(
        () => !container
            .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
            .isLoading,
      );
      return container.read(
        mapClusterSearchProvider(authorId: null, filterId: 'map'),
      );
    }

    test('private overlay failure keeps the public clusters on the map', () async {
      final adapter = _TileTestAdapter(
        onTile: (_, _) => tileOk([_leafFeature('public-trail')], etag: 'W/"p"'),
        onClusterPost: (_) => ResponseBody.fromString('{}', 401),
      );
      final container = makeContainer(adapter, user: _signedInUser('actor_42'));

      final state = await runSearch(container, adapter, _smallBounds, 13.0);

      expect(state.hasError, isFalse);
      final features = state.value!['features'] as List;
      expect(
        features.map((f) => ((f as Map)['properties'] as Map)['id']),
        ['public-trail'],
      );
      expect(
        adapter.requests.any(
          (r) => r.method == 'POST' && r.path.endsWith('/search/trails/cluster'),
        ),
        isTrue,
      );
    });

    test('a single failed tile renders the tiles that succeeded', () async {
      final tiles = tilesForBounds(_multiTileBounds, 11.0);
      expect(tiles.length, greaterThan(1));
      final failing = tiles.first;
      final adapter = _TileTestAdapter(
        onTile: (path, _) {
          if (path.endsWith('/${failing.cacheKey}')) {
            return ResponseBody.fromString('{}', 500);
          }
          return tileOk([
            _leafFeature('trail-for-$path', lng: 25.0),
          ], etag: 'W/"t$path"');
        },
      );
      final container = makeContainer(adapter);

      final state = await runSearch(container, adapter, _multiTileBounds, 11.0);

      expect(state.hasError, isFalse);
      final features = state.value!['features'] as List;
      expect(features, hasLength(tiles.length - 1));
    });

    test('every tile failing and no overlay surfaces the error', () async {
      final adapter = _TileTestAdapter(
        onTile: (_, _) => ResponseBody.fromString('{}', 500),
      );
      final container = makeContainer(adapter);

      final state = await runSearch(container, adapter, _smallBounds, 13.0);

      expect(state.hasError, isTrue);
    });

    ResponseBody postOk(List<Map<String, dynamic>> features) =>
        ResponseBody.fromString(
          jsonEncode({'type': 'FeatureCollection', 'features': features}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );

    int tileGets(_TileTestAdapter a) =>
        a.requests.where((r) => r.path.contains('/trails/clusters/')).length;
    int posts(_TileTestAdapter a) => a.requests
        .where((r) => r.method == 'POST' && r.path.endsWith('/search/trails/cluster'))
        .length;

    test('all tiles 404 falls back to legacy POST and later searches skip tiles', () async {
      final adapter = _TileTestAdapter(
        onTile: (_, _) => ResponseBody.fromString('{}', 404),
        onClusterPost: (_) => postOk([_leafFeature('legacy-trail')]),
      );
      final container = makeContainer(adapter);

      final state = await runSearch(container, adapter, _multiTileBounds, 11.0);
      await _until(() => posts(adapter) > 0);
      await _until(
        () => !container
            .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
            .isLoading,
      );
      final after = container.read(
        mapClusterSearchProvider(authorId: null, filterId: 'map'),
      );
      expect(state, isNotNull);
      expect(after.hasError, isFalse);
      expect(
        ((after.value!['features'] as List).single as Map)['properties']['id'],
        'legacy-trail',
      );
      expect(posts(adapter), 1);

      final tileGetsBefore = tileGets(adapter);
      container
          .read(mapClusterSearchProvider(authorId: null, filterId: 'map').notifier)
          .searchInBounds(_smallBounds, 13.0);
      await _until(() => posts(adapter) >= 2);
      await _until(
        () => !container
            .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
            .isLoading,
      );
      expect(tileGets(adapter), tileGetsBefore);
      expect(posts(adapter), 2);
    });

    test('5xx on one tile does not disable tile mode', () async {
      final tiles = tilesForBounds(_multiTileBounds, 11.0);
      final failing = tiles.first;
      final adapter = _TileTestAdapter(
        onTile: (path, _) {
          if (path.endsWith('/${failing.cacheKey}')) {
            return ResponseBody.fromString('{}', 503);
          }
          return tileOk([_leafFeature('t$path')], etag: 'W/"x$path"');
        },
        onClusterPost: (_) => postOk([_leafFeature('legacy-trail')]),
      );
      final container = makeContainer(adapter);

      await runSearch(container, adapter, _multiTileBounds, 11.0);
      final first = tileGets(adapter);
      container
          .read(mapClusterSearchProvider(authorId: null, filterId: 'map').notifier)
          .searchInBounds(_multiTileBounds, 11.0);
      await _until(() => tileGets(adapter) > first);
      await _until(
        () => !container
            .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
            .isLoading,
      );
      expect(tileGets(adapter), greaterThan(first));
      expect(posts(adapter), 0);
    });

    test('304 without a cached body refetches once without If-None-Match', () async {
      var calls = 0;
      final inmHeaders = <Object?>[];
      final adapter = _TileTestAdapter(
        onTile: (_, headers) {
          calls++;
          inmHeaders.add(headers['If-None-Match'] ?? headers['if-none-match']);
          if (calls == 1) return ResponseBody.fromString('', 304);
          return tileOk([_leafFeature('refetched')], etag: 'W/"r1"');
        },
      );
      final container = makeContainer(adapter);

      final state = await runSearch(container, adapter, _smallBounds, 14.0);

      expect(state.hasError, isFalse);
      final features = state.value!['features'] as List;
      expect(
        ((features.single as Map)['properties'] as Map)['id'],
        'refetched',
      );
      expect(calls, 2);
      expect(inmHeaders, [null, null]);
    });

    test(
      'when POST answers invalid_search_filter and filter has isLoop, retries once without is_loop and returns empty cluster set',
      () async {
        final filterTexts = <String>[];
        final adapter = _TileTestAdapter(
          onClusterPost: (data) {
            final map = data is String
                ? jsonDecode(data) as Map<String, dynamic>
                : Map<String, dynamic>.from(data as Map);
            final ft = (map['filterText'] as String?) ?? '';
            filterTexts.add(ft);
            if (ft.contains('is_loop')) {
              return ResponseBody.fromString(
                jsonEncode({
                  'code': 'invalid_search_filter',
                  'message': 'Attribute `is_loop` is not filterable.',
                }),
                400,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            return postOk([_leafFeature('non-loop-trail')]);
          },
        );
        final container = makeContainer(adapter);
        final defaultFilter = await container.read(
          trailFilterProvider('map').future,
        );
        await container.read(
          mapClusterSearchProvider(authorId: null, filterId: 'map').future,
        );

        container
            .read(
              mapClusterSearchProvider(authorId: null, filterId: 'map').notifier,
            )
            .searchInBounds(
              _smallBounds,
              12.0,
              passedFilter: defaultFilter.copyWith(isLoop: true),
            );

        await _until(() => filterTexts.length >= 2);
        await _until(
          () => !container
              .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
              .isLoading,
        );

        final after = container.read(
          mapClusterSearchProvider(authorId: null, filterId: 'map'),
        );
        expect(after.hasError, isFalse);
        expect(filterTexts, hasLength(2));
        expect(filterTexts[0], contains('is_loop'));
        expect(filterTexts[1], isNot(contains('is_loop')));
        expect(after.value!['features'], isEmpty);
      },
    );
  });
}
