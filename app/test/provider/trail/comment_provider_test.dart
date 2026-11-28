import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/util/trail/trail_conditions_tally.dart';

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

class _CapturingAdapter implements HttpClientAdapter {
  _CapturingAdapter(this.handler);

  final ResponseBody Function(RequestOptions options, int callIndex) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final index = requests.length;
    requests.add(options);
    return handler(options, index);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('commentProvider', () {
    test('fetches comments with expand=author & sort=-created and supports refresh()', () async {
      final adapter = _CapturingAdapter((options, callIndex) {
        final items = [
          {
            'id': 'c1',
            'text': callIndex == 0 ? 'First fetch' : 'Refreshed fetch',
            'author': 'a1',
            'trail': 't1',
            'created': '2026-11-19T10:00:00.000Z',
            'updated': '2026-11-19T10:00:00.000Z',
            'rating': 5,
            'conditions': ['marcaj_bun'],
          },
        ];
        return ResponseBody.fromString(
          jsonEncode({
            'page': 1,
            'perPage': 30,
            'totalItems': 1,
            'totalPages': 1,
            'items': items,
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

      // Keep provider alive across refresh().
      final sub = container.listen(commentProvider('t1'), (_, _) {});
      addTearDown(sub.close);

      final first = await container.read(commentProvider('t1').future);
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.path, '/trail/t1/comment');
      expect(adapter.requests.first.queryParameters, {
        'expand': 'author',
        'sort': '-created',
      });
      expect(first.single.text, 'First fetch');
      expect(first.single.rating, 5);
      expect(first.single.conditions, ['marcaj_bun']);

      await container.read(commentProvider('t1').notifier).refresh();
      final second = await container.read(commentProvider('t1').future);
      expect(adapter.requests, hasLength(2));
      expect(second.single.text, 'Refreshed fetch');
    });

    test('wraps errors with clean "Failed to fetch comments:" message', () async {
      final adapter = _CapturingAdapter((_, _) {
        return ResponseBody.fromString('error', 500);
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [apiProvider.overrideWith(() => _StubApi(dio))],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(commentProvider('t1').future),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Failed to fetch comments:'),
          ),
        ),
      );
    });

    test(
      'S0-13: automatically pages through all recent comments within conditions window so server tally is never truncated at 30',
      () async {
        final now = DateTime.utc(2026, 11, 26, 10);
        final adapter = _CapturingAdapter((options, _) {
          final page =
              int.tryParse(options.queryParameters['page']?.toString() ?? '') ??
              1;
          final items = page == 1
              ? List.generate(
                  30,
                  (i) => {
                    'id': 'p1-$i',
                    'text': 'Recent $i',
                    'author': 'author-1-$i',
                    'trail': 't1',
                    'created': now
                        .subtract(Duration(hours: i + 1))
                        .toIso8601String(),
                    'updated': now
                        .subtract(Duration(hours: i + 1))
                        .toIso8601String(),
                    'conditions': ['noroi'],
                  },
                )
              : [
                  for (var i = 0; i < 6; i++)
                    {
                      'id': 'p2-recent-$i',
                      'text': 'Recent page2 $i',
                      'author': 'author-2-$i',
                      'trail': 't1',
                      'created': now
                          .subtract(Duration(hours: 31 + i))
                          .toIso8601String(),
                      'updated': now
                          .subtract(Duration(hours: 31 + i))
                          .toIso8601String(),
                      'conditions': ['noroi'],
                    },
                  {
                    'id': 'p2-old',
                    'text': 'Last year review',
                    'author': 'author-old',
                    'trail': 't1',
                    'created': '2025-08-01T10:00:00.000Z',
                    'updated': '2025-08-01T10:00:00.000Z',
                    'conditions': ['gheata'],
                  },
                ];
          return ResponseBody.fromString(
            jsonEncode({
              'page': page,
              'perPage': 30,
              'totalItems': 50,
              'totalPages': 3,
              'items': items,
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });

        final dio = Dio(
          BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'),
        )..httpClientAdapter = adapter;
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => _StubApi(dio)),
            commentClockProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(commentProvider('t1'), (_, _) {});
        addTearDown(sub.close);

        final loaded = await container.read(commentProvider('t1').future);
        // Fetched page 1 (all within 72h) and page 2 (crossed older-than-window cutoff), stopping before page 3.
        expect(adapter.requests, hasLength(2));
        expect(loaded, hasLength(37));

        final tally = tallyConditions(loaded, const [], now);
        expect(tally.hikers, 36);
        expect(tally.chips.first.$2, 36);

        // Page 3 is still available via loadMore().
        final notifier = container.read(commentProvider('t1').notifier);
        expect(notifier.hasMore, isTrue);
      },
    );

    test(
      'S0-13: loadMore() appends subsequent pages and updates hasMore until last page',
      () async {
        final now = DateTime.utc(2026, 11, 26, 10);
        final adapter = _CapturingAdapter((options, _) {
          final page =
              int.tryParse(options.queryParameters['page']?.toString() ?? '') ??
              1;
          final items = page == 1
              ? List.generate(
                  30,
                  (i) => {
                    'id': 'c-$i',
                    'text': 'Review $i',
                    'author': 'a-$i',
                    'trail': 't1',
                    // Older than 14 days so initial build stops at page 1.
                    'created': now
                        .subtract(Duration(days: 20 + i))
                        .toIso8601String(),
                    'updated': now
                        .subtract(Duration(days: 20 + i))
                        .toIso8601String(),
                  },
                )
              : List.generate(
                  5,
                  (i) => {
                    'id': 'c-${30 + i}',
                    'text': 'Review ${30 + i}',
                    'author': 'a-${30 + i}',
                    'trail': 't1',
                    'created': now
                        .subtract(Duration(days: 60 + i))
                        .toIso8601String(),
                    'updated': now
                        .subtract(Duration(days: 60 + i))
                        .toIso8601String(),
                  },
                );
          return ResponseBody.fromString(
            jsonEncode({
              'page': page,
              'perPage': 30,
              'totalItems': 35,
              'totalPages': 2,
              'items': items,
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });

        final dio = Dio(
          BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'),
        )..httpClientAdapter = adapter;
        final container = ProviderContainer(
          overrides: [
            apiProvider.overrideWith(() => _StubApi(dio)),
            commentClockProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(commentProvider('t1'), (_, _) {});
        addTearDown(sub.close);

        final page1 = await container.read(commentProvider('t1').future);
        expect(page1, hasLength(30));
        final notifier = container.read(commentProvider('t1').notifier);
        expect(notifier.hasMore, isTrue);

        await notifier.loadMore();
        final all = await container.read(commentProvider('t1').future);
        expect(all, hasLength(35));
        expect(all.last.id, 'c-34');
        expect(notifier.hasMore, isFalse);
      },
    );
  });
}
