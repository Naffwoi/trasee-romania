import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/list_api.dart';

class _CapturedRequest {
  _CapturedRequest({
    required this.method,
    required this.path,
    required this.queryParameters,
    required this.data,
  });

  final String method;
  final String path;
  final Map<String, dynamic> queryParameters;
  final Object? data;
}

class _FakeListAdapter implements HttpClientAdapter {
  final List<_CapturedRequest> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(
      _CapturedRequest(
        method: options.method,
        path: options.path,
        queryParameters: Map<String, dynamic>.from(options.queryParameters),
        data: options.data,
      ),
    );

    if (options.method == 'DELETE') {
      return ResponseBody.fromString(
        jsonEncode({'success': true}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.method == 'GET' && options.path == '/list') {
      return ResponseBody.fromString(
        jsonEncode({
          'page': 1,
          'perPage': 200,
          'totalItems': 1,
          'totalPages': 1,
          'items': [
            {
              'id': 'list00000000001',
              'collectionId': 'lists',
              'name': 'Weekend Bucegi',
              'public': false,
              'author': 'actor0000000001',
              'trails': ['trail0000000001'],
            },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    return ResponseBody.fromString(
      jsonEncode({
        'id': 'list00000000001',
        'collectionId': 'lists',
        'name': 'Weekend Bucegi',
        'public': false,
        'author': 'actor0000000001',
        'trails': ['trail0000000001'],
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
  late _FakeListAdapter adapter;
  late Dio dio;
  late ListApi api;

  setUp(() {
    adapter = _FakeListAdapter();
    dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
      ..httpClientAdapter = adapter;
    api = ListApi(dio);
  });

  test(
    'create sends PUT /list/form with name, public:false, trails:[id], author:<actor>',
    () async {
      final created = await api.create(
        name: 'Weekend Bucegi',
        public: false,
        trails: const ['trail0000000001'],
        author: 'actor0000000001',
      );

      expect(created.id, 'list00000000001');
      expect(adapter.requests, hasLength(1));
      final req = adapter.requests.single;
      expect(req.method, 'PUT');
      expect(req.path, '/list/form');
      expect(req.data, isA<FormData>());

      final fields = (req.data as FormData).fields;
      expect(
        fields.where((e) => e.key == 'name').map((e) => e.value).toList(),
        ['Weekend Bucegi'],
      );
      expect(
        fields.where((e) => e.key == 'public').map((e) => e.value).toList(),
        ['false'],
      );
      expect(
        fields.where((e) => e.key == 'trails').map((e) => e.value).toList(),
        ['trail0000000001'],
      );
      expect(
        fields.where((e) => e.key == 'author').map((e) => e.value).toList(),
        ['actor0000000001'],
      );
    },
  );

  test('rename sends POST /list/{id} with {name}', () async {
    await api.rename('list00000000001', name: 'Făgăraș 2026');

    expect(adapter.requests, hasLength(1));
    final req = adapter.requests.single;
    expect(req.method, 'POST');
    expect(req.path, '/list/list00000000001');
    expect(req.data, {'name': 'Făgăraș 2026'});
  });

  test('setPublic sends POST /list/{id} with {public}', () async {
    await api.setPublic('list00000000001', public: true);

    expect(adapter.requests, hasLength(1));
    final req = adapter.requests.single;
    expect(req.method, 'POST');
    expect(req.path, '/list/list00000000001');
    expect(req.data, {'public': true});
  });

  test('addTrail sends POST /list/{id} with {"trails+": id}', () async {
    await api.addTrail('list00000000001', 'trail0000000002');

    expect(adapter.requests, hasLength(1));
    final req = adapter.requests.single;
    expect(req.method, 'POST');
    expect(req.path, '/list/list00000000001');
    expect(req.data, {'trails+': 'trail0000000002'});
  });

  test('removeTrail sends POST /list/{id} with {"trails-": id}', () async {
    await api.removeTrail('list00000000001', 'trail0000000002');

    expect(adapter.requests, hasLength(1));
    final req = adapter.requests.single;
    expect(req.method, 'POST');
    expect(req.path, '/list/list00000000001');
    expect(req.data, {'trails-': 'trail0000000002'});
  });

  test('delete sends DELETE /list/{id}', () async {
    await api.delete('list00000000001');

    expect(adapter.requests, hasLength(1));
    final req = adapter.requests.single;
    expect(req.method, 'DELETE');
    expect(req.path, '/list/list00000000001');
  });

  test('fetchOwned sends GET /list filtered by author', () async {
    final lists = await api.fetchOwned(authorActorId: 'actor0000000001');

    expect(lists, hasLength(1));
    expect(lists.single.trails, ['trail0000000001']);
    final req = adapter.requests.single;
    expect(req.method, 'GET');
    expect(req.path, '/list');
    expect(req.queryParameters['filter'], 'author="actor0000000001"');
  });
}
