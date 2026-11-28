import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/trail/trail_save_provider.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      '{"id":"trail1234567890","name":"Updated","created":"2026-11-19T10:00:00.000Z","updated":"2026-11-19T12:00:00.000Z"}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Trail sampleTrail({DateTime? updated}) => Trail(
    id: 'trail1234567890',
    name: 'Bucegi',
    author: 'actor1234567890',
    created: DateTime.utc(2026, 11, 19, 10, 0, 0),
    updated: updated ?? DateTime.utc(2026, 11, 19, 11, 15, 30, 123),
  );

  test('updateTrail attaches X-Expected-Updated header by default', () async {
    final adapter = _RecordingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
      ..httpClientAdapter = adapter;

    final container = ProviderContainer(
      overrides: [apiProvider.overrideWithValue(dio)],
    );
    addTearDown(container.dispose);

    final oldTrail = sampleTrail();
    final newTrail = oldTrail.copyWith(name: 'Updated');

    await container
        .read(trailSaveProvider.notifier)
        .updateTrail(
          oldTrail,
          newTrail,
          authorId: oldTrail.author,
          newPhotos: const [],
          removedPhotoFilenames: const [],
        );

    expect(adapter.requests, hasLength(1));
    final req = adapter.requests.single;
    expect(req.path, '/trail/form/trail1234567890');
    expect(
      req.headers['X-Expected-Updated'],
      '2026-11-19T11:15:30.123Z',
    );
  });

  test('updateTrail omits X-Expected-Updated when sendPrecondition is false', () async {
    final adapter = _RecordingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
      ..httpClientAdapter = adapter;

    final container = ProviderContainer(
      overrides: [apiProvider.overrideWithValue(dio)],
    );
    addTearDown(container.dispose);

    final oldTrail = sampleTrail();
    final newTrail = oldTrail.copyWith(name: 'Force Updated');

    await container
        .read(trailSaveProvider.notifier)
        .updateTrail(
          oldTrail,
          newTrail,
          authorId: oldTrail.author,
          newPhotos: const [],
          removedPhotoFilenames: const [],
          sendPrecondition: false,
        );

    expect(adapter.requests, hasLength(1));
    expect(
      adapter.requests.single.headers.containsKey('X-Expected-Updated'),
      isFalse,
    );
  });
}
