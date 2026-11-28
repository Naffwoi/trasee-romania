import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';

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

void main() {
  group('trailLeaderboardProvider', () {
    test('fetches /live/trail/{id}/leaderboard with period & limit=20', () async {
      final adapter = _CapturingAdapter((options) {
        return ResponseBody.fromString(
          jsonEncode({
            'trail': 'trail1234567890',
            'period': options.queryParameters['period'],
            'total_ascents': 12,
            'summit': {'lat': 45.4435, 'lon': 25.4562, 'ele': 2505},
            'rows': [
              {
                'rank': 1,
                'actor': {
                  'id': 'actor1',
                  'username': 'Ana',
                  'preferred_username': 'ana',
                },
                'summit_log': 'log1',
                'date': '2026-11-18T10:00:00Z',
                'ascent_seconds': 4800,
              },
            ],
            'me': {
              'rank': 1,
              'total': 12,
              'best_seconds': 4800,
              'last_seconds': 4800,
              'previous_seconds': 5100,
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [apiProvider.overrideWith(() => _StubApi(dio))],
      );
      addTearDown(container.dispose);

      final board = await container.read(
        trailLeaderboardProvider('trail1234567890', LeaderboardPeriod.friends)
            .future,
      );

      expect(adapter.requests, hasLength(1));
      expect(
        adapter.requests.first.path,
        '/live/trail/trail1234567890/leaderboard',
      );
      expect(adapter.requests.first.queryParameters, {
        'period': 'friends',
        'limit': 20,
      });
      expect(board.trailId, 'trail1234567890');
      expect(board.period, LeaderboardPeriod.friends);
      expect(board.totalAscents, 12);
      expect(board.rows, hasLength(1));
      expect(board.rows.first.ascentSeconds, 4800);
      expect(board.me?.previousSeconds, 5100);
    });

    test('propagates error on non-200 response', () async {
      final adapter = _CapturingAdapter((_) {
        return ResponseBody.fromString(
          jsonEncode({'error': 'not_found'}),
          404,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [apiProvider.overrideWith(() => _StubApi(dio))],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(
          trailLeaderboardProvider('private_trail', LeaderboardPeriod.month)
              .future,
        ),
        throwsA(isA<DioException>()),
      );
    });
  });
}
