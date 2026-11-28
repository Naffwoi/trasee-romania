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

class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s,
      Future<void>? c) async {
    requests.add(o);
    return ResponseBody.fromString(
      jsonEncode({
        'page': 1,
        'perPage': 30,
        'totalItems': 0,
        'totalPages': 0,
        'items': [],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('trail id is escaped in the summit-log filter', () async {
    final adapter = _Adapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://x.ro/api/v1'))
      ..httpClientAdapter = adapter;
    final c = ProviderContainer(
      overrides: [apiProvider.overrideWith(() => _StubApi(dio))],
    );
    addTearDown(c.dispose);
    const evil = "x' || id!='";
    final sub = c.listen(summitLogListProvider(evil), (_, _) {});
    addTearDown(sub.close);
    await c.read(summitLogListProvider(evil).future);
    expect(
      adapter.requests.single.queryParameters['filter'],
      r"trail='x\' || id!=\''",
    );
  });
}
