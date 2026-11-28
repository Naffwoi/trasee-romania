import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/trail/trail_save_provider.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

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

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

const _trailJson = {
  'id': 'trail1234567890',
  'name': 'Updated',
  'created': '2026-11-19T10:00:00.000Z',
  'updated': '2026-11-19T12:00:00.000Z',
};

Map<String, dynamic> _waypointJson(String id) => {
  'id': id,
  'lat': 45.0,
  'lon': 25.0,
  'created': '2026-11-19T10:00:00.000Z',
  'updated': '2026-11-19T10:00:00.000Z',
};

Trail _trail({List<Waypoint> waypoints = const []}) => Trail(
  id: 'trail1234567890',
  name: 'Bucegi',
  author: 'actor1234567890',
  created: DateTime.utc(2026, 11, 19, 10),
  updated: DateTime.utc(2026, 11, 19, 11, 15, 30, 123),
  expand: TrailExpand(waypointsViaTrail: waypoints),
);

Waypoint _newWaypoint() => Waypoint(
  id: '',
  localKey: 'local-wp-1',
  lat: 45.0,
  lon: 25.0,
  name: 'Peak',
  created: DateTime.utc(2026, 11, 19),
  updated: DateTime.utc(2026, 11, 19),
);

ProviderContainer _container(_Adapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
    ..httpClientAdapter = adapter;
  final container = ProviderContainer(
    overrides: [apiProvider.overrideWithValue(dio)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('online edit: new waypoints are idempotent (bug 6)', () {
    test('PUT /waypoint carries a minted PocketBase id', () async {
      final adapter = _Adapter((o) {
        if (o.path == '/waypoint') {
          return _json(_waypointJson((o.data as Map)['id'] as String));
        }
        return _json(_trailJson);
      });
      final container = _container(adapter);
      final old = _trail();
      final result = await container
          .read(trailSaveProvider.notifier)
          .updateTrail(
            old,
            _trail(waypoints: [_newWaypoint()]),
            authorId: old.author,
            newPhotos: const [],
            removedPhotoFilenames: const [],
          );

      final put = adapter.requests.where((r) => r.path == '/waypoint').single;
      final id = (put.data as Map)['id'] as String;
      expect(id, matches(RegExp(r'^[a-z0-9]{15}$')));
      expect(result.hadWaypointFailures, isFalse);
    });

    test('already_exists counts as created, no failure flagged', () async {
      final adapter = _Adapter((o) {
        if (o.path == '/waypoint') {
          return _json({
            'code': 'already_exists',
            'message': 'exists',
            'details': {'id': (o.data as Map)['id']},
          }, 409);
        }
        return _json(_trailJson);
      });
      final container = _container(adapter);
      final old = _trail();
      final result = await container
          .read(trailSaveProvider.notifier)
          .updateTrail(
            old,
            _trail(waypoints: [_newWaypoint()]),
            authorId: old.author,
            newPhotos: const [],
            removedPhotoFilenames: const [],
          );
      expect(result.hadWaypointFailures, isFalse);
      expect(result.trail.expand!.waypointsViaTrail, hasLength(1));
    });

    test('id_taken re-mints once and retries', () async {
      var calls = 0;
      final adapter = _Adapter((o) {
        if (o.path == '/waypoint') {
          calls++;
          if (calls == 1) {
            return _json({'code': 'id_taken', 'message': 'taken'}, 409);
          }
          return _json(_waypointJson((o.data as Map)['id'] as String));
        }
        return _json(_trailJson);
      });
      final container = _container(adapter);
      final old = _trail();
      final result = await container
          .read(trailSaveProvider.notifier)
          .updateTrail(
            old,
            _trail(waypoints: [_newWaypoint()]),
            authorId: old.author,
            newPhotos: const [],
            removedPhotoFilenames: const [],
          );
      final ids = adapter.requests
          .where((r) => r.path == '/waypoint')
          .map((r) => (r.data as Map)['id'])
          .toList();
      expect(ids, hasLength(2));
      expect(ids[0], isNot(ids[1]));
      expect(result.hadWaypointFailures, isFalse);
    });
  });

  group('online edit conflict (bug 4)', () {
    test('trailEditConflictFromError extracts server record and updated', () async {
      final adapter = _Adapter(
        (o) => _json({
          'code': 'conflict',
          'message': 'changed',
          'details': {
            'server': {
              'id': 'trail1234567890',
              'name': 'Server',
              'updated': '2026-11-19 12:30:45.678Z',
            },
          },
        }, 409),
      );
      final container = _container(adapter);
      final old = _trail();
      Object? caught;
      try {
        await container
            .read(trailSaveProvider.notifier)
            .updateTrail(
              old,
              old.copyWith(name: 'Mine'),
              authorId: old.author,
              newPhotos: const [],
              removedPhotoFilenames: const [],
            );
      } catch (e) {
        caught = e;
      }
      final conflict = trailEditConflictFromError(caught!);
      expect(conflict, isNotNull);
      expect(conflict!.serverRecord['name'], 'Server');
      expect(conflict.serverUpdated, DateTime.utc(2026, 11, 19, 12, 30, 45, 678));
      expect(trailEditConflictFromError(Exception('x')), isNull);
    });

    test('resending with the server updated carries the fresh precondition', () async {
      final adapter = _Adapter((o) => _json(_trailJson));
      final container = _container(adapter);
      final old = _trail();
      final serverUpdated = DateTime.utc(2026, 11, 19, 12, 30, 45, 678);
      await container
          .read(trailSaveProvider.notifier)
          .updateTrail(
            old.copyWith(updated: serverUpdated),
            old.copyWith(name: 'Mine'),
            authorId: old.author,
            newPhotos: const [],
            removedPhotoFilenames: const [],
          );
      expect(
        adapter.requests.single.headers['X-Expected-Updated'],
        '2026-11-19T12:30:45.678Z',
      );
    });
  });
}
