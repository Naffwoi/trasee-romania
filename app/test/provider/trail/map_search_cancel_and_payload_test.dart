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
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';

Map<String, dynamic> _hitWithoutDescription(String id) => {
  'id': id,
  'author': 'actor_1',
  'author_name': 'tester',
  'author_avatar': '',
  'name': id,
  // Intentionally omits `description` (dropped by B2 when `map=1` is passed).
  'location': '',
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
  '_geo': {'lat': 47.0, 'lng': 11.0},
};

Map<String, dynamic> _clusterFeature(String id) => {
  'type': 'Feature',
  'geometry': {
    'type': 'Point',
    'coordinates': [11.0, 47.0],
  },
  'properties': {'id': id, 'point_count': 1},
};

class _ControllableRequest {
  _ControllableRequest(this.options, this.cancelFuture) {
    cancelFuture?.then((_) {
      wasCancelled = true;
    });
  }

  final RequestOptions options;
  final Future<void>? cancelFuture;
  final Completer<ResponseBody> completer = Completer<ResponseBody>();
  bool wasCancelled = false;
}

class _ControllableAdapter implements HttpClientAdapter {
  final List<_ControllableRequest> trailRequests = [];
  final List<_ControllableRequest> clusterRequests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final path = options.uri.path;
    if (path.endsWith('/trail/filter')) {
      return Future.value(
        ResponseBody.fromString(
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
        ),
      );
    }

    final req = _ControllableRequest(options, cancelFuture);
    if (path.endsWith('/search/trails/cluster') ||
        path.contains('/trails/clusters/')) {
      clusterRequests.add(req);
      return req.completer.future;
    }
    if (path.endsWith('/search/trails')) {
      trailRequests.add(req);
      return req.completer.future;
    }
    return Future.value(ResponseBody.fromString('{}', 404));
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
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

final _boundsA = LngLatBounds(
  longitudeWest: 10.0,
  latitudeSouth: 46.0,
  longitudeEast: 12.0,
  latitudeNorth: 48.0,
);

final _boundsB = LngLatBounds(
  longitudeWest: 24.0,
  latitudeSouth: 45.0,
  longitudeEast: 26.0,
  latitudeNorth: 46.0,
);

void main() {
  group('P12 — MapTrailSearch cancel + map=1', () {
    test(
      'sends map=1 query param and tolerates omitted description in hits',
      () async {
        final adapter = _ControllableAdapter();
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

        container
            .read(
              mapTrailSearchProvider(authorId: null, filterId: 'map').notifier,
            )
            .searchInBounds(_boundsA);

        await _until(() => adapter.trailRequests.isNotEmpty);
        final req = adapter.trailRequests.single;
        expect(req.options.queryParameters['map'], '1');

        req.completer.complete(
          ResponseBody.fromString(
            jsonEncode({
              'hits': [_hitWithoutDescription('trail-trimmed-1')],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          ),
        );

        await _until(
          () =>
              container
                  .read(mapTrailSearchProvider(authorId: null, filterId: 'map'))
                  .value
                  ?.isNotEmpty ??
              false,
        );

        final state = container.read(
          mapTrailSearchProvider(authorId: null, filterId: 'map'),
        );
        expect(state.hasError, isFalse);
        expect(state.value!.single.id, 'trail-trimmed-1');
        expect(state.value!.single.description, '');
      },
    );

    test('cancels in-flight trail search cleanly when superseded and ignores stale response', () async {
      final adapter = _ControllableAdapter();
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

      // Fire request 1 and wait until it is in flight.
      notifier.searchInBounds(_boundsA);
      await _until(() => adapter.trailRequests.length == 1);
      final req1 = adapter.trailRequests[0];

      // Fire request 2 while request 1 is still pending.
      notifier.searchInBounds(_boundsB);
      await _until(() => adapter.trailRequests.length == 2);
      final req2 = adapter.trailRequests[1];

      // Request 1 must have been cancelled via CancelToken.
      expect(req1.wasCancelled, isTrue);

      // Complete request 2 first (fresh response).
      req2.completer.complete(
        ResponseBody.fromString(
          jsonEncode({
            'hits': [_hitWithoutDescription('fresh-trail')],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      await _until(
        () =>
            container
                .read(mapTrailSearchProvider(authorId: null, filterId: 'map'))
                .value
                ?.any((t) => t.id == 'fresh-trail') ??
            false,
      );

      // Even if req1 resolves late (stale), it must NOT overwrite fresh state
      // or surface a cancel error.
      req1.completer.complete(
        ResponseBody.fromString(
          jsonEncode({
            'hits': [_hitWithoutDescription('stale-trail')],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final state = container.read(
        mapTrailSearchProvider(authorId: null, filterId: 'map'),
      );
      expect(state.hasError, isFalse);
      expect(state.value!.map((t) => t.id).toList(), ['fresh-trail']);
    });
  });

  group('P12 — MapClusterSearch cancel', () {
    test('cancels in-flight cluster search cleanly when superseded and ignores stale response', () async {
      final adapter = _ControllableAdapter();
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
        mapClusterSearchProvider(authorId: null, filterId: 'map').future,
      );

      final notifier = container.read(
        mapClusterSearchProvider(authorId: null, filterId: 'map').notifier,
      );

      // Use bounds small enough at zoom 13 to resolve to 1 tile per search,
      // and also exercise the POST fallback when filtered.
      final smallA = LngLatBounds(
        longitudeWest: 11.001,
        latitudeSouth: 47.001,
        longitudeEast: 11.002,
        latitudeNorth: 47.002,
      );
      final smallB = LngLatBounds(
        longitudeWest: 25.001,
        latitudeSouth: 45.501,
        longitudeEast: 25.002,
        latitudeNorth: 45.502,
      );

      notifier.searchInBounds(smallA, 13);
      await _until(() => adapter.clusterRequests.length == 1);
      final req1 = adapter.clusterRequests[0];

      notifier.searchInBounds(smallB, 13);
      await _until(() => adapter.clusterRequests.length == 2);
      final req2 = adapter.clusterRequests[1];

      expect(req1.wasCancelled, isTrue);

      req2.completer.complete(
        ResponseBody.fromString(
          jsonEncode({
            'type': 'FeatureCollection',
            'features': [_clusterFeature('fresh-cluster')],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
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

      // Late stale resolution must not clobber fresh state or error.
      req1.completer.complete(
        ResponseBody.fromString(
          jsonEncode({
            'type': 'FeatureCollection',
            'features': [_clusterFeature('stale-cluster')],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final state = container.read(
        mapClusterSearchProvider(authorId: null, filterId: 'map'),
      );
      expect(state.hasError, isFalse);
      final features = state.value!['features'] as List;
      expect(
        ((features.single as Map)['properties'] as Map)['id'],
        'fresh-cluster',
      );
    });
  });
}
