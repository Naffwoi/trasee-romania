import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'TrailHighlightsRepository prunes oldest cache files beyond maxCachedTrails',
    () async {
      final tmp = await Directory.systemTemp.createTemp('hl_cache_bound_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
      dio.httpClientAdapter = _StubAdapter((options) async {
        return ResponseBody.fromString(
          jsonEncode({
            'highlights': [
              {
                'id': 'h-${options.path}',
                'trailId': 't',
                'type': 'viewpoint',
                'title': 'View',
                'lat': 45.5,
                'lon': 25.5,
                'createdAt': '2025-01-01T00:00:00Z',
              },
            ],
            'trailViewCount': 0,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final repo = TrailHighlightsRepository(
        dio: dio,
        directoryProvider: () async => tmp,
        tokenLoader: () async => 'tok',
        maxCachedTrails: 2,
      );

      for (final id in ['trail1', 'trail2', 'trail3', 'trail4']) {
        await repo.fetchHighlights(id);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      final cacheDir = Directory(
        p.join(tmp.path, TrailHighlightsRepository.cacheDirName),
      );
      final jsonFiles = cacheDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList();
      expect(jsonFiles.length, lessThanOrEqualTo(2));
    },
  );

  test(
    'TrailNearbyPlacesService prunes oldest cache files beyond maxCachedTrails',
    () async {
      final tmp = await Directory.systemTemp.createTemp('nearby_cache_bound_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        return ResponseBody.fromString(
          jsonEncode({'elements': []}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final svc = TrailNearbyPlacesService(
        cacheDirProvider: () async => tmp,
        maxCachedTrails: 2,
      );

      for (final id in ['t1', 't2', 't3', 't4']) {
        await svc.fetch(
          api: dio,
          trailId: id,
          startLat: 45.5,
          startLon: 25.5,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      final cacheDir = Directory(p.join(tmp.path, 'trail_nearby_places'));
      final jsonFiles = cacheDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList();
      expect(jsonFiles.length, lessThanOrEqualTo(2));
    },
  );

  test(
    'TrailLiveService.leaveGroup evicts cached group session so subsequent heartbeat does not reuse stale members',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
      dio.httpClientAdapter = _StubAdapter((options) async {
        if (options.path.endsWith('/leave')) {
          return ResponseBody.fromString(
            '{}',
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        if (options.path.endsWith('/ping')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 'ABC123',
              'selfMemberId': 'm1',
              'expiresAt': '2026-12-01T00:00:00Z',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'code': 'ABC123',
            'selfMemberId': 'm1',
            'expiresAt': '2026-12-01T00:00:00Z',
            'members': [
              {
                'memberId': 'm1',
                'displayName': 'Alice',
                'lat': 45.5,
                'lon': 25.5,
                'updatedAt': '2026-01-01T00:00:00Z',
                'isSelf': true,
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = TrailLiveService(
        dio: dio,
        tokenLoader: () async => 'tok',
      );
      final joined = await service.joinGroup(
        code: 'ABC123',
        displayName: 'Alice',
      );
      expect(joined.members, hasLength(1));

      await service.leaveGroup('ABC123');

      final afterLeave = await service.pingGroup(
        code: 'ABC123',
        lat: 45.5,
        lon: 25.5,
        accuracy: 5.0,
      );
      // Because leaveGroup evicted the cached session, a minimal heartbeat
      // response without members does not resurrect the stale member list.
      expect(afterLeave.members, isEmpty);
    },
  );
}
