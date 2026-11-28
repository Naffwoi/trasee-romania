import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/trail_live_service.dart';

class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({'ok': true, 'code': 'FG23RS', 'memberCount': 1}),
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
  test(
    'pingGroup always sends offTrail and stationary, including false',
    () async {
      final adapter = _Adapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final svc = TrailLiveService(dio: dio, tokenLoader: () async => 'a' * 64);
      await svc.pingGroup(code: 'FG23RS', lat: 45.6, lon: 24.7, accuracy: 5);
      final body = adapter.requests.single.data as Map;
      expect(body['offTrail'], false);
      expect(body['stationary'], false);
    },
  );
}
