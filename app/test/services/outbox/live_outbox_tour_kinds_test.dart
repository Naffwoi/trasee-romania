import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    // Drain multipart stream if any so FormData finalizes cleanly.
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeOnlineStatus extends OnlineStatus {
  _FakeOnlineStatus(this._initial);
  final bool _initial;

  @override
  bool build() => _initial;
}

DioException _dioStatusError(int statusCode, {Object? data}) {
  final req = RequestOptions(path: '/test');
  return DioException(
    requestOptions: req,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(
      requestOptions: req,
      statusCode: statusCode,
      data: data,
    ),
  );
}

DioException _dioConnectionError() {
  return DioException(
    requestOptions: RequestOptions(path: '/test'),
    type: DioExceptionType.connectionError,
    error: const SocketException('No route to host'),
  );
}

void main() {
  late Directory tempDir;
  late DateTime fakeNow;
  late _RecordingAdapter adapter;
  late Dio fakeDio;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('live_outbox_tour_test_');
    fakeNow = DateTime.utc(2026, 11, 20, 10, 0, 0);
    adapter = _RecordingAdapter((_) async {
      return ResponseBody.fromString(
        '{"id":"ok1234567890123"}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });
    fakeDio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
      ..httpClientAdapter = adapter;
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  ProviderContainer makeContainer({
    bool initiallyOnline = false,
    void Function(String)? onInvalidateTrail,
    void Function(String)? onInvalidateComment,
    void Function(String)? onInvalidateSummitLog,
    Future<void> Function(String)? onRetireLocalTrail,
  }) {
    final store = LiveOutboxStore(
      customFile: File('${tempDir.path}/outbox.json'),
      customFilesDir: Directory('${tempDir.path}/files'),
      now: () => fakeNow,
    );
    return ProviderContainer(
      overrides: [
        liveOutboxClockProvider.overrideWithValue(() => fakeNow),
        liveOutboxStoreProvider.overrideWithValue(store),
        apiProvider.overrideWithValue(fakeDio),
        onlineStatusProvider.overrideWith(
          () => _FakeOnlineStatus(initiallyOnline),
        ),
        liveOutboxCurrentUserIdProvider.overrideWithValue(() => 'user12345678901'),
        if (onInvalidateTrail != null)
          liveOutboxTrailInvalidatorProvider.overrideWithValue(onInvalidateTrail),
        if (onInvalidateComment != null)
          liveOutboxCommentInvalidatorProvider.overrideWithValue(
            onInvalidateComment,
          ),
        if (onInvalidateSummitLog != null)
          liveOutboxSummitLogInvalidatorProvider.overrideWithValue(
            onInvalidateSummitLog,
          ),
        if (onRetireLocalTrail != null)
          liveOutboxRetireLocalTrailProvider.overrideWithValue(
            onRetireLocalTrail,
          ),
      ],
    );
  }

  test('summitLog and review kinds round-trip wire values and never expire', () async {
    expect(LiveOutboxKind.summitLog.wireValue, 'summit_log');
    expect(LiveOutboxKind.review.wireValue, 'review');
    expect(LiveOutboxKind.fromWire('summit_log'), LiveOutboxKind.summitLog);
    expect(LiveOutboxKind.fromWire('review'), LiveOutboxKind.review);
    expect(LiveOutboxKind.summitLog.ttl, isNull);
    expect(LiveOutboxKind.review.ttl, isNull);

    final store = LiveOutboxStore(
      customFile: File('${tempDir.path}/ttl.json'),
      customFilesDir: Directory('${tempDir.path}/ttl_files'),
      now: () => fakeNow,
    );
    await store.add(
      LiveOutboxItem(
        id: 'sl-1',
        kind: LiveOutboxKind.summitLog,
        payload: const {'id': 'abc123456789012', 'trail': 't1'},
        createdAt: fakeNow,
        nextAttemptAt: fakeNow,
      ),
    );
    await store.add(
      LiveOutboxItem(
        id: 'rv-1',
        kind: LiveOutboxKind.review,
        payload: const {'id': 'def123456789012', 'trail': 't1'},
        createdAt: fakeNow,
        nextAttemptAt: fakeNow,
      ),
    );

    fakeNow = fakeNow.add(const Duration(days: 60));
    final loaded = await store.loadItems();
    expect(loaded.map((i) => i.id), ['sl-1', 'rv-1']);
  });

  test('review: replay after lost response (409 already_exists) counts as 1 success', () async {
    final invalidatedComments = <String>[];
    final invalidatedTrails = <String>[];

    adapter = _RecordingAdapter((options) async {
      expect(options.method, 'PUT');
      expect(options.path, '/comment');
      final body = options.data as Map<String, dynamic>;
      expect(body['id'], 'rev123456789012');
      expect(body['trail'], 'trail1234567890');
      expect(body['rating'], 5);
      expect(body['conditions'], ['marcaj_bun', 'liniste']);
      expect(body['text'], 'Potecă excelentă!');

      // Simulate replay after previous request succeeded on server but response was lost.
      throw _dioStatusError(
        409,
        data: const {
          'code': 'already_exists',
          'error': 'already_exists',
          'message': 'Record already exists',
        },
      );
    });
    fakeDio.httpClientAdapter = adapter;

    final container = makeContainer(
      onInvalidateComment: invalidatedComments.add,
      onInvalidateTrail: invalidatedTrails.add,
    );
    addTearDown(container.dispose);

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    await notifier.enqueueReview(
      id: 'rev123456789012',
      trailId: 'trail1234567890',
      authorId: 'act123456789012',
      rating: 5,
      conditions: const ['marcaj_bun', 'liniste'],
      text: 'Potecă excelentă!',
    );

    await notifier.flush(ignoreBackoff: true);

    expect(adapter.requests, hasLength(1));
    expect(container.read(liveOutboxProvider).items, isEmpty);
    expect(invalidatedComments, ['trail1234567890']);
    expect(invalidatedTrails, ['trail1234567890']);
  });

  test('summitLog: failure on photo 2/3 -> resume uploads only photos 2..3 and retires local trail', () async {
    final p1 = File('${tempDir.path}/src_1.jpg')..writeAsBytesSync([1, 2, 3]);
    final p2 = File('${tempDir.path}/src_2.jpg')..writeAsBytesSync([4, 5, 6]);
    final p3 = File('${tempDir.path}/src_3.jpg')..writeAsBytesSync([7, 8, 9]);

    final retiredLocalIds = <String>[];
    final invalidatedComments = <String>[];
    final invalidatedSummitLogs = <String>[];
    final invalidatedTrails = <String>[];

    var postCallCount = 0;
    final uploadedPhotoNames = <String>[];

    adapter = _RecordingAdapter((options) async {
      if (options.method == 'PUT' && options.path == '/summit-log/form') {
        final form = options.data as FormData;
        final fields = Map.fromEntries(form.fields);
        expect(fields['id'], 'sum123456789012');
        expect(fields['trail'], 'trail1234567890');
        expect(form.files.map((e) => e.key), ['gpx']);
        return ResponseBody.fromString(
          '{"id":"sum123456789012"}',
          201,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      if (options.method == 'POST' &&
          options.path == '/summit-log/form/sum123456789012') {
        postCallCount++;
        final form = options.data as FormData;
        expect(form.files, hasLength(1));
        expect(form.files.single.key, 'photos+');
        final filename = form.files.single.value.filename ?? '';

        // Fail on the first attempt of photo 2/3!
        if (postCallCount == 2) {
          throw _dioStatusError(502, data: const {'message': 'Bad gateway'});
        }
        uploadedPhotoNames.add(filename);
        return ResponseBody.fromString(
          '{"id":"sum123456789012"}',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      throw StateError('Unexpected request: ${options.method} ${options.path}');
    });
    fakeDio.httpClientAdapter = adapter;

    final container = makeContainer(
      onRetireLocalTrail: (localId) async => retiredLocalIds.add(localId),
      onInvalidateComment: invalidatedComments.add,
      onInvalidateSummitLog: invalidatedSummitLogs.add,
      onInvalidateTrail: invalidatedTrails.add,
    );
    addTearDown(container.dispose);

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    final item = await notifier.enqueueSummitLog(
      id: 'sum123456789012',
      trailId: 'trail1234567890',
      authorId: 'act123456789012',
      date: DateTime.utc(2026, 11, 20, 8, 0),
      distanceM: 12400,
      elevationGainM: 980,
      elevationLossM: 975,
      durationS: 14400,
      gpxData: '<gpx version="1.1"></gpx>',
      photoPaths: [p1.path, p2.path, p3.path],
      retireLocalId: 'local-1700000000-0',
    );

    // 1 GPX + 3 photos copied into outbox directory.
    expect(item.files, hasLength(4));
    for (final path in item.files) {
      expect(await File(path).exists(), isTrue);
    }

    // Pass 1: PUT succeeds, photo 1 succeeds, photo 2 fails with 502.
    await notifier.flush(ignoreBackoff: true);

    final queuedAfterFailure = container.read(liveOutboxProvider).items.single;
    expect(queuedAfterFailure.payload['created'], isTrue);
    expect(queuedAfterFailure.payload['nextPhotoIndex'], 1);
    expect(retiredLocalIds, isEmpty);
    expect(uploadedPhotoNames, hasLength(1));
    expect(uploadedPhotoNames[0], contains('src_1.jpg'));

    // Pass 2 (resume): skips PUT and photo 1, uploads photos 2 and 3, retires local trail, cleans files.
    await notifier.flush(ignoreBackoff: true);

    expect(container.read(liveOutboxProvider).items, isEmpty);
    expect(uploadedPhotoNames, hasLength(3));
    expect(uploadedPhotoNames[1], contains('src_2.jpg'));
    expect(uploadedPhotoNames[2], contains('src_3.jpg'));

    // PUT was called ONLY once across both passes!
    expect(
      adapter.requests.where((r) => r.method == 'PUT').length,
      1,
    );
    expect(retiredLocalIds, ['local-1700000000-0']);
    expect(invalidatedComments, ['trail1234567890']);
    expect(invalidatedSummitLogs, ['trail1234567890']);
    expect(invalidatedTrails, ['trail1234567890']);

    for (final path in item.files) {
      expect(await File(path).exists(), isFalse);
    }
  });

  test('summitLog: replay after lost PUT response (409 already_exists) succeeds and finishes photos', () async {
    final p1 = File('${tempDir.path}/only.jpg')..writeAsBytesSync([9, 9, 9]);
    var putCalls = 0;
    var postCalls = 0;

    adapter = _RecordingAdapter((options) async {
      if (options.method == 'PUT' && options.path == '/summit-log/form') {
        putCalls++;
        throw _dioStatusError(
          409,
          data: const {'code': 'already_exists', 'error': 'already_exists'},
        );
      }
      if (options.method == 'POST' &&
          options.path == '/summit-log/form/sum999999999999') {
        postCalls++;
        return ResponseBody.fromString(
          '{"id":"sum999999999999"}',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      throw StateError('Unexpected: ${options.method} ${options.path}');
    });
    fakeDio.httpClientAdapter = adapter;

    final container = makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    await notifier.enqueueSummitLog(
      id: 'sum999999999999',
      trailId: 'trail1234567890',
      date: DateTime.utc(2026, 11, 20),
      distanceM: 5000,
      elevationGainM: 300,
      durationS: 3600,
      gpxData: '<gpx/>',
      photoPaths: [p1.path],
    );

    await notifier.flush(ignoreBackoff: true);

    expect(putCalls, 1);
    expect(postCalls, 1);
    expect(container.read(liveOutboxProvider).items, isEmpty);
  });

  test('offline -> summitLog and review stay queued with files intact', () async {
    final p1 = File('${tempDir.path}/off.jpg')..writeAsBytesSync([1, 2]);
    final retiredLocalIds = <String>[];

    adapter = _RecordingAdapter((_) async => throw _dioConnectionError());
    fakeDio.httpClientAdapter = adapter;

    final container = makeContainer(
      onRetireLocalTrail: (id) async => retiredLocalIds.add(id),
    );
    addTearDown(container.dispose);
    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    final sl = await notifier.enqueueSummitLog(
      id: 'sumoffline12345',
      trailId: 'trail1234567890',
      date: DateTime.utc(2026, 11, 20),
      distanceM: 6000,
      elevationGainM: 400,
      durationS: 5000,
      gpxData: '<gpx/>',
      photoPaths: [p1.path],
      retireLocalId: 'local-999-0',
    );
    await notifier.enqueueReview(
      id: 'revoffline12345',
      trailId: 'trail1234567890',
      rating: 4,
      conditions: const ['noroi'],
      text: 'Alunecos pe coborâre',
    );

    await notifier.flush(ignoreBackoff: true);

    final items = container.read(liveOutboxProvider).items;
    expect(items, hasLength(2));
    expect(items.every((i) => i.state == LiveOutboxItemState.pending), isTrue);
    expect(retiredLocalIds, isEmpty);
    for (final path in sl.files) {
      expect(await File(path).exists(), isTrue);
    }
  });
}
