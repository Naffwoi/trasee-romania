import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';

// Wave F E4: the mock (skeleton), local-only and empty trail ids never reach
// the server (`GET /trail/mock-trail-id/comment` 404 storm, T8).

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

class _CountingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString('{}', 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _CountingAdapter adapter;
  late ProviderContainer container;

  setUp(() {
    adapter = _CountingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
      ..httpClientAdapter = adapter;
    container = ProviderContainer(
      overrides: [apiProvider.overrideWith(() => _StubApi(dio))],
    );
  });

  tearDown(() => container.dispose());

  for (final id in <String>[kMockTrailId, 'local-abc123', '', '  ']) {
    test('commentProvider("$id") returns [] without a request', () async {
      final comments = await container.read(commentProvider(id).future);
      expect(comments, isEmpty);
      expect(adapter.requests, isEmpty);
    });

    test(
      'trailLeaderboardProvider("$id") returns an empty board without a request',
      () async {
        final board = await container.read(
          trailLeaderboardProvider(id, LeaderboardPeriod.month).future,
        );
        expect(board.trailId, id);
        expect(board.totalAscents, 0);
        expect(board.rows, isEmpty);
        expect(adapter.requests, isEmpty);
      },
    );
  }

  test('TrailPanel treats the mock trail as a skeleton', () {
    final src = File(
      'lib/components/trail/trail_panel.dart',
    ).readAsStringSync();
    expect(
      src.contains(
        'final isSkeleton =\n'
        '        (Skeletonizer.maybeOf(context)?.enabled ?? false) ||\n'
        '        trail.id == kMockTrailId;',
      ),
      isTrue,
    );
  });
}
