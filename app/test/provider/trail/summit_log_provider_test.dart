import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';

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
  group('summitLogListProvider', () {
    test(
      'fetches /summit-log with filter, expand=author, sort=-date and supports refresh()',
      () async {
        final adapter = _CapturingAdapter((options, callIndex) {
          final items = [
            {
              'id': 'log1',
              'date': '2026-11-19T10:00:00.000Z',
              'collectionId': 'summit_logs',
              'collectionName': 'summit_logs',
              'text': callIndex == 0 ? 'Initial ascent' : 'Refreshed ascent',
              'author': 'a1',
              'trail': 't1',
              'ascent_seconds': 5100,
              'ascent_verified': true,
              'created': '2026-11-19T12:00:00.000Z',
              'updated': '2026-11-19T12:00:00.000Z',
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

        final sub = container.listen(summitLogListProvider('t1'), (_, _) {});
        addTearDown(sub.close);

        final first = await container.read(summitLogListProvider('t1').future);
        expect(adapter.requests, hasLength(1));
        expect(adapter.requests.first.path, '/summit-log');
        expect(adapter.requests.first.queryParameters, {
          'filter': "trail='t1'",
          'expand': 'author',
          'sort': '-date',
        });
        expect(first.single.text, 'Initial ascent');
        expect(first.single.ascentSeconds, 5100);
        expect(first.single.ascentVerified, isTrue);

        await container.read(summitLogListProvider('t1').notifier).refresh();
        final second = await container.read(summitLogListProvider('t1').future);
        expect(adapter.requests, hasLength(2));
        expect(second.single.text, 'Refreshed ascent');
      },
    );

    test(
      'wraps errors with clean "Failed to fetch summit logs:" message',
      () async {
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
          container.read(summitLogListProvider('t1').future),
          throwsA(
            isA<Exception>().having(
              (e) => e.toString(),
              'message',
              contains('Failed to fetch summit logs:'),
            ),
          ),
        );
      },
    );
  });
}
