import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/navigation/offline_group_upgrade.dart';
import 'package:hiiko/services/trail_live_service.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter({this.createStatus = 200, this.createBody});

  final int createStatus;
  final Map<String, Object?>? createBody;
  final List<String> calls = [];

  Map<String, Object?> _session(String code) => {
    'code': code,
    'selfMemberId': 'abc123abc123',
    'members': const <Object?>[],
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add('${options.method} ${options.path}');
    Map<String, Object?> body;
    var status = 200;
    if (options.path == '/live/groups') {
      status = createStatus;
      body = createBody ?? _session('ABCD2345');
    } else {
      body = _session('ABCD2345');
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

TrailLiveService _service(_Adapter a) => TrailLiveService(
  dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
    ..httpClientAdapter = a,
  tokenLoader: () async => 'a' * 64,
);

void main() {
  test('creates the group with the offline code when it is free', () async {
    final a = _Adapter();
    final session = await upgradeOfflineGroup(
      _service(a),
      code: 'ABCD2345',
      displayName: 'Ana',
    );
    expect(session.code, 'ABCD2345');
    expect(a.calls, ['POST /live/groups']);
  });

  test(
    '409 code_taken (member 2..N) joins the existing group instead',
    () async {
      final a = _Adapter(
        createStatus: 409,
        createBody: {'error': 'code_taken'},
      );
      final session = await upgradeOfflineGroup(
        _service(a),
        code: 'ABCD2345',
        displayName: 'Bob',
      );
      expect(session.code, 'ABCD2345');
      expect(a.calls, ['POST /live/groups', 'POST /live/groups/ABCD2345/join']);
    },
  );

  test('other errors are not swallowed', () async {
    final a = _Adapter(createStatus: 500, createBody: {'error': 'boom'});
    await expectLater(
      upgradeOfflineGroup(_service(a), code: 'ABCD2345', displayName: 'Ana'),
      throwsA(isA<DioException>()),
    );
    expect(a.calls, ['POST /live/groups']);
  });

  test('409 with another error is not treated as code_taken', () async {
    final a = _Adapter(
      createStatus: 409,
      createBody: {'error': 'rate_limited'},
    );
    await expectLater(
      upgradeOfflineGroup(_service(a), code: 'ABCD2345', displayName: 'Ana'),
      throwsA(isA<DioException>()),
    );
    expect(a.calls, ['POST /live/groups']);
  });
}
