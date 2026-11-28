import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestStream != null) await requestStream.drain<void>();
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeOnline extends OnlineStatus {
  @override
  bool build() => false;
}

class _FakeAuth extends Auth {
  _FakeAuth(this._user);
  final UserEntity? _user;
  @override
  Future<UserEntity?> build() async => _user;
}

UserEntity _user() => UserEntity(
  id: 'user12345678901',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'act123456789012',
  username: 'ana',
  preferredUsername: 'ana',
  email: 'ana@test.ro',
  iri: 'https://test.ro/users/ana',
  serverUrl: 'https://test.ro',
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

DioException _status(int code) {
  final req = RequestOptions(path: '/x');
  return DioException(
    requestOptions: req,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: req, statusCode: code, data: {}),
  );
}

ResponseBody _ok() => ResponseBody.fromString(
  '{"id":"ok1234567890123"}',
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

void main() {
  late Directory tempDir;
  final now = DateTime.utc(2026, 11, 20, 10);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('live_outbox_fixes_');
  });
  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  ProviderContainer make(
    _Adapter adapter, {
    UserEntity? user,
    List<String>? retired,
  }) {
    final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
      ..httpClientAdapter = adapter;
    final store = LiveOutboxStore(
      customFile: File('${tempDir.path}/outbox.json'),
      customFilesDir: Directory('${tempDir.path}/files'),
      now: () => now,
    );
    return ProviderContainer(
      overrides: [
        liveOutboxClockProvider.overrideWithValue(() => now),
        liveOutboxStoreProvider.overrideWithValue(store),
        apiProvider.overrideWithValue(dio),
        authProvider.overrideWith(() => _FakeAuth(user)),
        onlineStatusProvider.overrideWith(_FakeOnline.new),
        liveOutboxCurrentUserIdProvider.overrideWithValue(
          () => 'user12345678901',
        ),
        if (retired != null)
          liveOutboxRetireLocalTrailProvider.overrideWithValue(
            (id) async => retired.add(id),
          ),
      ],
    );
  }

  test('summitLog: 4xx on one photo skips it, uploads the rest, retires draft',
      () async {
    final p1 = File('${tempDir.path}/a.jpg')..writeAsBytesSync([1]);
    final p2 = File('${tempDir.path}/b.jpg')..writeAsBytesSync([2]);
    final p3 = File('${tempDir.path}/c.jpg')..writeAsBytesSync([3]);
    final uploaded = <String>[];
    final adapter = _Adapter((o) async {
      if (o.method == 'POST') {
        final name = (o.data as FormData).files.single.value.filename ?? '';
        if (name.contains('b.jpg')) throw _status(413);
        uploaded.add(name);
      }
      return _ok();
    });
    final retired = <String>[];
    final c = make(adapter, retired: retired);
    addTearDown(c.dispose);
    final n = c.read(liveOutboxProvider.notifier);
    await n.ready;
    await n.enqueueSummitLog(
      id: 'sum123456789012',
      trailId: 'trail1234567890',
      authorId: 'act123456789012',
      date: DateTime.utc(2026, 11, 20),
      photoPaths: [p1.path, p2.path, p3.path],
      retireLocalId: 'local-1',
    );
    await n.flush(ignoreBackoff: true);
    expect(uploaded, hasLength(2));
    expect(uploaded[0], contains('a.jpg'));
    expect(uploaded[1], contains('c.jpg'));
    expect(retired, ['local-1']);
    expect(c.read(liveOutboxProvider).items, isEmpty);
  });

  test('review: author resolved at send time from current actor', () async {
    Map<String, dynamic>? sent;
    final adapter = _Adapter((o) async {
      sent = Map<String, dynamic>.from(o.data as Map);
      return _ok();
    });
    final c = make(adapter, user: _user());
    addTearDown(c.dispose);
    await c.read(authProvider.future);
    final n = c.read(liveOutboxProvider.notifier);
    await n.ready;
    final item = await n.enqueueReview(
      id: 'rev123456789012',
      trailId: 'trail1234567890',
      authorId: '',
      rating: 4,
    );
    expect(item.payload['author'], 'act123456789012');
    await n.flush(ignoreBackoff: true);
    expect(sent?['author'], 'act123456789012');
    expect(c.read(liveOutboxProvider).items, isEmpty);
  });

  test('review: unknown author keeps the item queued and sends nothing',
      () async {
    final adapter = _Adapter((o) async => _ok());
    final c = make(adapter);
    addTearDown(c.dispose);
    final n = c.read(liveOutboxProvider.notifier);
    await n.ready;
    await n.enqueueReview(
      id: 'rev123456789012',
      trailId: 'trail1234567890',
      authorId: '',
      rating: 4,
    );
    await n.flush(ignoreBackoff: true);
    expect(adapter.requests, isEmpty);
    expect(c.read(liveOutboxProvider).items, hasLength(1));
  });
}
