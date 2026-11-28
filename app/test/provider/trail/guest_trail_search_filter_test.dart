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
import 'package:hiiko/provider/trail/trail_search_provider.dart';

class _CapturingSearchAdapter implements HttpClientAdapter {
  final List<({String path, dynamic data})> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    requests.add((path: path, data: options.data));

    if (path.endsWith('/trail/filter')) {
      return ResponseBody.fromString(
        jsonEncode({
          'min_distance': 0.0,
          'max_distance': 42000.0,
          'min_elevation_gain': 0.0,
          'max_elevation_gain': 3000.0,
          'min_elevation_loss': 0.0,
          'max_elevation_loss': 2500.0,
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (path.endsWith('/search/trails/cluster')) {
      return ResponseBody.fromString(
        jsonEncode({'type': 'FeatureCollection', 'features': <Object>[]}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (path.endsWith('/search/trails')) {
      return ResponseBody.fromString(
        jsonEncode({'hits': <Object>[], 'totalPages': 1}),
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

class _GuestAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

final _bounds = LngLatBounds(
  longitudeWest: 24.0,
  latitudeSouth: 45.0,
  longitudeEast: 26.0,
  latitudeNorth: 46.0,
);

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  test('MapTrailSearch sends filter without author= or shares= when authProvider is null', () async {
    final adapter = _CapturingSearchAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro'))
      ..httpClientAdapter = adapter;
    final container = ProviderContainer(
      overrides: [
        apiProvider.overrideWith(() => _StubApi(dio)),
        authProvider.overrideWith(_GuestAuth.new),
      ],
    );
    addTearDown(container.dispose);

    await container.read(trailFilterProvider('map').future);
    await container.read(
      mapTrailSearchProvider(authorId: null, filterId: 'map').future,
    );
    container
        .read(mapTrailSearchProvider(authorId: null, filterId: 'map').notifier)
        .searchInBounds(_bounds);

    await _until(
      () =>
          adapter.requests.any((r) => r.path.endsWith('/search/trails')) &&
          !container
              .read(mapTrailSearchProvider(authorId: null, filterId: 'map'))
              .isLoading,
    );

    final req = adapter.requests.lastWhere(
      (r) => r.path.endsWith('/search/trails'),
    );
    final filters =
        ((req.data as Map)['options'] as Map)['filter'] as List<dynamic>;
    final joined = filters.join(' && ');
    expect(joined, isNot(contains('author =')));
    expect(joined, isNot(contains('shares =')));
  });

  test('MapClusterSearch sends filterText without author= or shares= when authProvider is null', () async {
    final adapter = _CapturingSearchAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro'))
      ..httpClientAdapter = adapter;
    final container = ProviderContainer(
      overrides: [
        apiProvider.overrideWith(() => _StubApi(dio)),
        authProvider.overrideWith(_GuestAuth.new),
      ],
    );
    addTearDown(container.dispose);

    final defaultFilter = await container.read(trailFilterProvider('map').future);
    await container.read(
      mapClusterSearchProvider(authorId: null, filterId: 'map').future,
    );
    container
        .read(
          mapClusterSearchProvider(authorId: null, filterId: 'map').notifier,
        )
        .searchInBounds(
          _bounds,
          10,
          passedFilter: defaultFilter.copyWith(trainAccessible: true),
        );

    await _until(
      () =>
          adapter.requests.any(
            (r) => r.path.endsWith('/search/trails/cluster'),
          ) &&
          !container
              .read(mapClusterSearchProvider(authorId: null, filterId: 'map'))
              .isLoading,
    );

    final req = adapter.requests.lastWhere(
      (r) => r.path.endsWith('/search/trails/cluster'),
    );
    final filterText = (req.data as Map)['filterText'] as String;
    expect(filterText, isNot(contains('author =')));
    expect(filterText, isNot(contains('shares =')));
  });

  test('TrailSearchNotifier sends filter without author= or shares= when authProvider is null', () async {
    final adapter = _CapturingSearchAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro'))
      ..httpClientAdapter = adapter;
    final container = ProviderContainer(
      overrides: [
        apiProvider.overrideWith(() => _StubApi(dio)),
        authProvider.overrideWith(_GuestAuth.new),
      ],
    );
    addTearDown(container.dispose);

    await container.read(trailSearchProvider.future);

    final req = adapter.requests.lastWhere(
      (r) => r.path.endsWith('/search/trails'),
    );
    final filterText =
        ((req.data as Map)['options'] as Map)['filter'] as String;
    expect(filterText, isNot(contains('author =')));
    expect(filterText, isNot(contains('shares =')));
  });
}
