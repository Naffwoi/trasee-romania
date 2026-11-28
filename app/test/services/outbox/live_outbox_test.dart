import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';
import 'package:hiiko/services/trail_live_service.dart';

class _CapturedReportCall {
  _CapturedReportCall({
    required this.trailId,
    required this.category,
    required this.note,
    required this.lat,
    required this.lon,
    required this.ele,
    required this.alongTrackM,
    required this.photoJpegBytes,
    required this.photoVerified,
  });

  final String? trailId;
  final TrailReportCategory category;
  final String? note;
  final double lat;
  final double lon;
  final double? ele;
  final double? alongTrackM;
  final Uint8List? photoJpegBytes;
  final bool photoVerified;
}

class _CapturedVoteCall {
  _CapturedVoteCall({required this.reportId, required this.vote});

  final String reportId;
  final TrailReportVoteType vote;
}

class _FakeTrailLiveService extends TrailLiveService {
  _FakeTrailLiveService()
    : super(dio: Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1')));

  final List<_CapturedReportCall> reportCalls = [];
  final List<_CapturedVoteCall> voteCalls = [];

  Future<TrailReportModel> Function(_CapturedReportCall call)? onCreateReport;
  Future<TrailReportModel> Function(_CapturedVoteCall call)? onVoteReport;

  @override
  bool get isConfigured => true;

  @override
  Future<TrailReportModel> createReport({
    String? trailId,
    required TrailReportCategory category,
    String? note,
    required double lat,
    required double lon,
    double? ele,
    double? alongTrackM,
    Uint8List? photoJpegBytes,
    bool photoVerified = false,
  }) async {
    final call = _CapturedReportCall(
      trailId: trailId,
      category: category,
      note: note,
      lat: lat,
      lon: lon,
      ele: ele,
      alongTrackM: alongTrackM,
      photoJpegBytes: photoJpegBytes,
      photoVerified: photoVerified,
    );
    reportCalls.add(call);
    if (onCreateReport != null) return onCreateReport!(call);
    return TrailReportModel(
      id: 'srv-rep-${reportCalls.length}',
      trailId: trailId,
      category: category,
      kind: category.defaultKind,
      isPermanent: category.isPermanent,
      note: note ?? '',
      lat: lat,
      lon: lon,
    );
  }

  @override
  Future<TrailReportModel> voteReport({
    required String reportId,
    required TrailReportVoteType vote,
  }) async {
    final call = _CapturedVoteCall(reportId: reportId, vote: vote);
    voteCalls.add(call);
    if (onVoteReport != null) return onVoteReport!(call);
    return TrailReportModel(
      id: reportId,
      category: TrailReportCategory.bear,
      kind: 'hazard',
      isPermanent: false,
      lat: 45.5,
      lon: 25.5,
    );
  }
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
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

DioException _dioStatusError(
  int statusCode, {
  Object? data,
  Map<String, List<String>>? headers,
}) {
  final req = RequestOptions(path: '/test');
  return DioException(
    requestOptions: req,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(
      requestOptions: req,
      statusCode: statusCode,
      data: data,
      headers: Headers.fromMap(headers ?? const {}),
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
  late _FakeTrailLiveService fakeLive;
  late Dio fakeDio;
  late _RecordingAdapter adapter;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('live_outbox_test_');
    fakeNow = DateTime.utc(2026, 11, 19, 12, 0, 0);
    fakeLive = _FakeTrailLiveService();
    adapter = _RecordingAdapter((options) async {
      return ResponseBody.fromString(
        '{"id":"t1","name":"Updated","created":"2026-11-19T10:00:00.000Z","updated":"2026-11-19T12:05:00.000Z"}',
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
    bool initiallyOnline = true,
    Duration periodicInterval = const Duration(minutes: 5),
    void Function(String trailId)? onInvalidateTrail,
    String? Function()? currentUserId,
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
        liveOutboxPeriodicIntervalProvider.overrideWithValue(periodicInterval),
        trailLiveServiceProvider.overrideWithValue(fakeLive),
        apiProvider.overrideWithValue(fakeDio),
        onlineStatusProvider.overrideWith(() => _FakeOnlineStatus(initiallyOnline)),
        if (onInvalidateTrail != null)
          liveOutboxTrailInvalidatorProvider.overrideWithValue(onInvalidateTrail),
        if (currentUserId != null)
          liveOutboxCurrentUserIdProvider.overrideWithValue(currentUserId),
      ],
    );
  }

  test('enqueueReport copies photo, flushes once, and deletes photo file', () async {
    final container = makeContainer(initiallyOnline: false);
    addTearDown(container.dispose);

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    final photoBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 42]);
    final item = await notifier.enqueueReport(
      trailId: 'trail-1',
      category: TrailReportCategory.bear,
      note: 'Near cabana',
      lat: 45.41,
      lon: 25.45,
      ele: 1650.0,
      alongTrackM: 4200.0,
      photoJpegBytes: photoBytes,
      photoVerified: true,
    );

    expect(item.files, hasLength(1));
    expect(await File(item.files.first).exists(), isTrue);
    expect(container.read(liveOutboxProvider).items, hasLength(1));
    expect(fakeLive.reportCalls, isEmpty);

    await notifier.flush();

    expect(fakeLive.reportCalls, hasLength(1));
    final call = fakeLive.reportCalls.single;
    expect(call.trailId, 'trail-1');
    expect(call.category, TrailReportCategory.bear);
    expect(call.note, 'Near cabana');
    expect(call.photoJpegBytes, photoBytes);
    expect(call.photoVerified, isTrue);

    expect(container.read(liveOutboxProvider).items, isEmpty);
    expect(await File(item.files.first).exists(), isFalse);
  });

  test('enqueueVote flushes via TrailLiveService.voteReport', () async {
    final container = makeContainer(initiallyOnline: false);
    addTearDown(container.dispose);

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    await notifier.enqueueVote(
      reportId: 'rep-99',
      vote: TrailReportVoteType.confirm,
    );
    await notifier.flush();

    expect(fakeLive.voteCalls, hasLength(1));
    expect(fakeLive.voteCalls.single.reportId, 'rep-99');
    expect(fakeLive.voteCalls.single.vote, TrailReportVoteType.confirm);
    expect(container.read(liveOutboxProvider).items, isEmpty);
  });

  test('exponential backoff 30s -> 60s -> 120s -> 240s -> 480s -> 900s (15m cap) for connection/5xx/429', () async {
    final container = makeContainer(initiallyOnline: true);
    addTearDown(container.dispose);

    var errorToThrow = _dioConnectionError();
    fakeLive.onVoteReport = (_) async => throw errorToThrow;

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    await notifier.enqueueVote(reportId: 'r1', vote: TrailReportVoteType.confirm);

    final expectedBackoffs = <Duration>[
      const Duration(seconds: 30),
      const Duration(seconds: 60),
      const Duration(seconds: 120),
      const Duration(seconds: 240),
      const Duration(seconds: 480),
      const Duration(minutes: 15),
      const Duration(minutes: 15),
    ];
    final errors = <DioException>[
      _dioConnectionError(),
      DioException(
        requestOptions: RequestOptions(path: '/test'),
        type: DioExceptionType.receiveTimeout,
      ),
      _dioStatusError(500),
      _dioStatusError(503),
      _dioStatusError(429),
      _dioStatusError(502),
      _dioConnectionError(),
    ];

    for (var i = 0; i < expectedBackoffs.length; i++) {
      errorToThrow = errors[i];
      await notifier.flush();
      expect(fakeLive.voteCalls, hasLength(i + 1));

      final item = container.read(liveOutboxProvider).items.single;
      expect(item.attempts, i + 1);
      expect(item.nextAttemptAt, fakeNow.add(expectedBackoffs[i]));

      // Flushing 1 second before nextAttemptAt is skipped.
      fakeNow = fakeNow.add(expectedBackoffs[i] - const Duration(seconds: 1));
      await notifier.flush();
      expect(fakeLive.voteCalls, hasLength(i + 1));

      // Advance final second so next loop iteration is due.
      fakeNow = fakeNow.add(const Duration(seconds: 1));
    }
  });

  test('non-409 4xx drops item and deletes its copied photo', () async {
    final container = makeContainer(initiallyOnline: true);
    addTearDown(container.dispose);

    fakeLive.onCreateReport = (_) async => throw _dioStatusError(400);

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    final item = await notifier.enqueueReport(
      category: TrailReportCategory.iceMud,
      lat: 45.5,
      lon: 25.5,
      photoJpegBytes: Uint8List.fromList([1, 2, 3]),
    );
    expect(await File(item.files.first).exists(), isTrue);

    await notifier.flush();

    expect(fakeLive.reportCalls, hasLength(1));
    expect(container.read(liveOutboxProvider).items, isEmpty);
    expect(await File(item.files.first).exists(), isFalse);
  });

  test('onlineStatusProvider false -> true flushes queued report once', () async {
    final container = makeContainer(initiallyOnline: false);
    addTearDown(container.dispose);

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    await notifier.enqueueReport(
      category: TrailReportCategory.deer,
      lat: 45.3,
      lon: 25.3,
    );
    expect(fakeLive.reportCalls, isEmpty);

    container.read(onlineStatusProvider.notifier).markOnline();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(fakeLive.reportCalls, hasLength(1));
    expect(container.read(liveOutboxProvider).items, isEmpty);
  });

  test('periodic timer flushes queued items while pending items exist', () async {
    final container = makeContainer(
      initiallyOnline: true,
      periodicInterval: const Duration(milliseconds: 40),
    );
    addTearDown(container.dispose);

    var shouldFail = true;
    fakeLive.onVoteReport = (call) async {
      if (shouldFail) throw _dioConnectionError();
      return TrailReportModel(
        id: call.reportId,
        category: TrailReportCategory.bear,
        kind: 'hazard',
        isPermanent: false,
        lat: 45.5,
        lon: 25.5,
      );
    };

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    await notifier.enqueueVote(reportId: 'r-timer', vote: TrailReportVoteType.confirm);
    await notifier.flush();
    expect(fakeLive.voteCalls, hasLength(1));

    // Allow next attempt and advance fake clock past 30s backoff; periodic timer picks it up.
    shouldFail = false;
    fakeNow = fakeNow.add(const Duration(seconds: 35));
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(fakeLive.voteCalls, hasLength(2));
    expect(container.read(liveOutboxProvider).items, isEmpty);
  });

  test('enqueueTrailEdit sends X-Expected-Updated, copies & deletes photos', () async {
    final invalidated = <String>[];
    final container = makeContainer(
      initiallyOnline: false,
      onInvalidateTrail: invalidated.add,
    );
    addTearDown(container.dispose);

    final sourcePhoto = File('${tempDir.path}/picked_photo.jpg');
    await sourcePhoto.writeAsBytes([10, 20, 30, 40]);

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    final item = await notifier.enqueueTrailEdit(
      trailId: 't1',
      baseUpdated: '2026-11-19T10:00:00.000Z',
      fields: const {
        'name': 'Omu Peak',
        'description': 'Clear ridge',
        'public': 'true',
        'completed': 'false',
        'difficulty': 'moderate',
        'distance': '12.5',
        'elevation_gain': '850.0',
        'elevation_loss': '850.0',
        'duration': '3600.0',
        'author': 'actor-1',
        'tags': ['tag-1', 'tag-2'],
      },
      newPhotos: [sourcePhoto],
      removedPhotos: const ['old_photo_abc.jpg'],
    );

    expect(item.files, hasLength(1));
    expect(item.files.first, isNot(sourcePhoto.path));
    expect(await File(item.files.first).exists(), isTrue);

    // Even if original picker cache file is evicted, outbox copy survives!
    await sourcePhoto.delete();

    await notifier.flush();

    expect(adapter.requests, hasLength(1));
    final req = adapter.requests.single;
    expect(req.path, '/trail/form/t1');
    expect(req.headers['X-Expected-Updated'], '2026-11-19T10:00:00.000Z');
    final formData = req.data as FormData;
    expect(
      formData.fields.where((e) => e.key == 'name').single.value,
      'Omu Peak',
    );
    expect(
      formData.fields.where((e) => e.key == 'photos-').single.value,
      'old_photo_abc.jpg',
    );
    expect(
      formData.fields.where((e) => e.key == 'tags').map((e) => e.value).toList(),
      ['tag-1', 'tag-2'],
    );
    expect(formData.files.where((e) => e.key == 'photos+'), hasLength(1));

    expect(container.read(liveOutboxProvider).items, isEmpty);
    expect(await File(item.files.first).exists(), isFalse);
    expect(invalidated, ['t1']);
  });

  test('409 conflict on trail_edit moves item to conflict state and supports Keep Mine + Take Server', () async {
    final invalidated = <String>[];
    var returnConflict = true;

    adapter = _RecordingAdapter((options) async {
      if (returnConflict && options.headers['X-Expected-Updated'] != null) {
        return ResponseBody.fromString(
          '{"code":"conflict","message":"Record was modified","details":{"server":{"id":"t1","name":"Server Title","updated":"2026-11-19T11:30:00.000Z"}}}',
          409,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      return ResponseBody.fromString(
        '{"id":"t1","name":"My Title","created":"2026-11-19T10:00:00.000Z","updated":"2026-11-19T12:10:00.000Z"}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });
    fakeDio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
      ..httpClientAdapter = adapter;

    final container = makeContainer(
      initiallyOnline: true,
      onInvalidateTrail: invalidated.add,
    );
    addTearDown(container.dispose);

    final photoA = File('${tempDir.path}/a.jpg')..writeAsBytesSync([1, 2]);
    final photoB = File('${tempDir.path}/b.jpg')..writeAsBytesSync([3, 4]);

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    // Item A -> Keep Mine
    final itemA = await notifier.enqueueTrailEdit(
      trailId: 't1',
      baseUpdated: '2026-11-19T10:00:00.000Z',
      fields: const {'name': 'My Title', 'author': 'a1'},
      newPhotos: [photoA],
    );
    // Item B -> Take Server
    final itemB = await notifier.enqueueTrailEdit(
      trailId: 't2',
      baseUpdated: '2026-11-19T10:00:00.000Z',
      fields: const {'name': 'My Title B', 'author': 'a1'},
      newPhotos: [photoB],
    );

    await notifier.flush();

    final stateAfterConflict = container.read(liveOutboxProvider);
    expect(stateAfterConflict.conflictItems, hasLength(2));
    expect(
      stateAfterConflict.conflictItems[0].serverRecord?['name'],
      'Server Title',
    );
    // Copied photos must still exist while in conflict.
    expect(await File(itemA.files.first).exists(), isTrue);
    expect(await File(itemB.files.first).exists(), isTrue);

    // Subsequent normal flush does not re-send conflicted items.
    final reqsBefore = adapter.requests.length;
    await notifier.flush();
    expect(adapter.requests.length, reqsBefore);

    // Keep Mine on itemA -> resends WITHOUT X-Expected-Updated!
    final ok = await notifier.resolveConflictKeepMine(itemA.id);
    expect(ok, isTrue);
    final keepMineReq = adapter.requests.last;
    expect(keepMineReq.path, '/trail/form/t1');
    expect(keepMineReq.headers.containsKey('X-Expected-Updated'), isFalse);
    expect(await File(itemA.files.first).exists(), isFalse);
    expect(invalidated, contains('t1'));

    // Take Server on itemB -> drops item, deletes file, invalidates trailProvider('t2').
    await notifier.resolveConflictTakeServer(itemB.id);
    expect(container.read(liveOutboxProvider).items, isEmpty);
    expect(await File(itemB.files.first).exists(), isFalse);
    expect(invalidated, contains('t2'));
  });

  test('onAppResumed triggers flush', () async {
    final container = makeContainer(initiallyOnline: false);
    addTearDown(container.dispose);

    final notifier = container.read(liveOutboxProvider.notifier);
    await notifier.ready;

    await notifier.enqueueVote(
      reportId: 'r-resume',
      vote: TrailReportVoteType.dismiss,
    );
    expect(fakeLive.voteCalls, isEmpty);

    await notifier.onAppResumed();
    expect(fakeLive.voteCalls, hasLength(1));
  });

  testWidgets(
    'offline report queued from screen is sent once when online even after screen is disposed',
    (tester) async {
      final store = LiveOutboxStore(
        customFile: File('${tempDir.path}/outbox_widget.json'),
        customFilesDir: Directory('${tempDir.path}/files_widget'),
        now: () => fakeNow,
      );
      final onlineNotifier = _FakeOnlineStatus(false);

      final showScreen = ValueNotifier<bool>(true);
      addTearDown(showScreen.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveOutboxClockProvider.overrideWithValue(() => fakeNow),
            liveOutboxStoreProvider.overrideWithValue(store),
            trailLiveServiceProvider.overrideWithValue(fakeLive),
            apiProvider.overrideWithValue(fakeDio),
            onlineStatusProvider.overrideWith(() => onlineNotifier),
          ],
          child: MaterialApp(
            home: ValueListenableBuilder<bool>(
              valueListenable: showScreen,
              builder: (context, visible, _) {
                if (!visible) return const SizedBox.shrink();
                return Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    onPressed: () {
                      ref
                          .read(liveOutboxProvider.notifier)
                          .enqueueReport(
                            trailId: 't-nav',
                            category: TrailReportCategory.fallenTreeTerrain,
                            note: 'Tree across path',
                            lat: 45.4,
                            lon: 25.4,
                          );
                    },
                    child: const Text('Submit'),
                  ),
                );
              },
            ),
          ),
        ),
      );

      Future<void> pumpRealIo() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        await tester.pump();
      }

      // Submit report while offline.
      await tester.tap(find.text('Submit'));
      await pumpRealIo();
      expect(fakeLive.reportCalls, isEmpty);
      expect(store.cachedItems, hasLength(1));

      // Dispose the submitting screen completely.
      showScreen.value = false;
      await tester.pumpAndSettle();
      expect(find.text('Submit'), findsNothing);

      // Regain signal after screen is gone -> keepAlive outbox flushes once!
      onlineNotifier.markOnline();
      await pumpRealIo();

      expect(fakeLive.reportCalls, hasLength(1));
      expect(fakeLive.reportCalls.single.trailId, 't-nav');
      expect(
        fakeLive.reportCalls.single.category,
        TrailReportCategory.fallenTreeTerrain,
      );
    },
  );

  test(
    'resolveConflictKeepMine while offline retries later without X-Expected-Updated',
    () async {
      var phase = 'conflict';
      adapter = _RecordingAdapter((options) async {
        if (phase == 'conflict') {
          return ResponseBody.fromString(
            '{"code":"conflict","message":"modified","details":{"server":{"id":"t9"}}}',
            409,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        if (phase == 'offline') {
          throw _dioConnectionError();
        }
        return ResponseBody.fromString(
          '{"id":"t9","name":"Mine","created":"2026-11-19T10:00:00.000Z","updated":"2026-11-19T12:15:00.000Z"}',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      fakeDio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final container = makeContainer(initiallyOnline: true);
      addTearDown(container.dispose);

      final notifier = container.read(liveOutboxProvider.notifier);
      await notifier.ready;

      final item = await notifier.enqueueTrailEdit(
        trailId: 't9',
        baseUpdated: '2026-11-19T10:00:00.000Z',
        fields: const {'name': 'Mine', 'author': 'a1'},
      );
      await notifier.flush();
      expect(container.read(liveOutboxProvider).conflictItems, hasLength(1));

      // User taps Keep Mine while connection drops.
      phase = 'offline';
      final firstAttempt = await notifier.resolveConflictKeepMine(item.id);
      expect(firstAttempt, isFalse);
      expect(container.read(liveOutboxProvider).conflictItems, isEmpty);
      expect(container.read(liveOutboxProvider).pendingItems, hasLength(1));

      // Back online later -> flush sends WITHOUT X-Expected-Updated!
      phase = 'ok';
      fakeNow = fakeNow.add(const Duration(seconds: 35));
      await notifier.flush();
      expect(container.read(liveOutboxProvider).items, isEmpty);
      expect(
        adapter.requests.last.headers.containsKey('X-Expected-Updated'),
        isFalse,
      );
    },
  );

  group('transient client errors keep the item (bug 2)', () {
    for (final spec in <({String name, int status, Object? body})>[
      (name: '401', status: 401, body: null),
      (name: '408', status: 408, body: null),
      (name: '429', status: 429, body: null),
      (
        name: '403 consent_required',
        status: 403,
        body: {'code': 'consent_required', 'message': 'consent'},
      ),
    ]) {
      test('${spec.name} keeps the report, its photo, and backs off', () async {
        final container = makeContainer(initiallyOnline: true);
        addTearDown(container.dispose);
        fakeLive.onCreateReport = (_) async =>
            throw _dioStatusError(spec.status, data: spec.body);
        final notifier = container.read(liveOutboxProvider.notifier);
        await notifier.ready;
        final item = await notifier.enqueueReport(
          category: TrailReportCategory.iceMud,
          lat: 45.5,
          lon: 25.5,
          photoJpegBytes: Uint8List.fromList([1, 2, 3]),
        );
        await notifier.flush();

        final items = container.read(liveOutboxProvider).items;
        expect(items, hasLength(1), reason: '${spec.name} must not drop');
        expect(items.single.nextAttemptAt.isAfter(fakeNow), isTrue);
        expect(await File(item.files.first).exists(), isTrue);
      });
    }

    test('403 without consent_required is still permanent', () async {
      final container = makeContainer(initiallyOnline: true);
      addTearDown(container.dispose);
      fakeLive.onCreateReport = (_) async =>
          throw _dioStatusError(403, data: {'code': 'forbidden'});
      final notifier = container.read(liveOutboxProvider.notifier);
      await notifier.ready;
      await notifier.enqueueReport(
        category: TrailReportCategory.iceMud,
        lat: 45.5,
        lon: 25.5,
      );
      await notifier.flush();
      expect(container.read(liveOutboxProvider).items, isEmpty);
    });

    test('keep-mine with 401 keeps the edit queued', () async {
      var phase = 'conflict';
      adapter = _RecordingAdapter((options) async {
        if (phase == 'conflict') {
          return ResponseBody.fromString(
            '{"code":"conflict","message":"m","details":{"server":{"id":"t9","name":"S"}}}',
            409,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString('{}', 401);
      });
      fakeDio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final container = makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(liveOutboxProvider.notifier);
      await notifier.ready;
      final item = await notifier.enqueueTrailEdit(
        trailId: 't9',
        baseUpdated: '2026-11-19T10:00:00.000Z',
        fields: const {'name': 'Mine', 'author': 'a1'},
      );
      await notifier.flush();
      phase = 'unauth';
      expect(await notifier.resolveConflictKeepMine(item.id), isFalse);
      expect(container.read(liveOutboxProvider).pendingItems, hasLength(1));
    });
  });

  group('trail edit coalescing and self-conflicts (bug 3)', () {
    test('two edits of one trail merge into one item with the FIRST precondition',
        () async {
      final container = makeContainer(initiallyOnline: false);
      addTearDown(container.dispose);
      final notifier = container.read(liveOutboxProvider.notifier);
      await notifier.ready;
      final p1 = File('${tempDir.path}/p1.jpg')..writeAsBytesSync([1]);
      final p2 = File('${tempDir.path}/p2.jpg')..writeAsBytesSync([2]);

      await notifier.enqueueTrailEdit(
        trailId: 't1',
        baseUpdated: '2026-11-19T10:00:00.000Z',
        fields: const {'name': 'First', 'description': 'd1', 'author': 'a1'},
        newPhotos: [p1],
        removedPhotos: const ['old1.jpg'],
      );
      await notifier.enqueueTrailEdit(
        trailId: 't1',
        baseUpdated: '2026-11-19T10:00:00.000Z',
        fields: const {'name': 'Second', 'description': 'd1', 'author': 'a1'},
        newPhotos: [p2],
        removedPhotos: const ['old2.jpg'],
      );

      final items = container.read(liveOutboxProvider).items;
      expect(items, hasLength(1));
      final merged = items.single;
      expect(merged.files, hasLength(2));
      expect((merged.payload['fields'] as Map)['name'], 'Second');
      expect(merged.payload['baseUpdated'], '2026-11-19T10:00:00.000Z');
      expect(
        (merged.payload['removedPhotos'] as List).toSet(),
        {'old1.jpg', 'old2.jpg'},
      );
    });

    test('merge keeps the first baseUpdated even if later edit differs', () async {
      final container = makeContainer(initiallyOnline: false);
      addTearDown(container.dispose);
      final notifier = container.read(liveOutboxProvider.notifier);
      await notifier.ready;
      await notifier.enqueueTrailEdit(
        trailId: 't1',
        baseUpdated: '2026-11-19T10:00:00.000Z',
        fields: const {'name': 'A', 'author': 'a1'},
      );
      await notifier.enqueueTrailEdit(
        trailId: 't1',
        baseUpdated: '2026-11-19T10:30:00.000Z',
        fields: const {'name': 'B', 'author': 'a1'},
      );
      final items = container.read(liveOutboxProvider).items;
      expect(items, hasLength(1));
      expect(items.single.payload['baseUpdated'], '2026-11-19T10:00:00.000Z');
    });

    test('409 whose server record already equals the edit counts as success',
        () async {
      final invalidated = <String>[];
      adapter = _RecordingAdapter((options) async {
        return ResponseBody.fromString(
          '{"code":"conflict","message":"m","details":{"server":{"id":"t1",'
          '"name":"Mine","description":"desc","public":true,"completed":false,'
          '"difficulty":"easy","distance":1234.5,"tags":["tag1"],'
          '"photos":["abc_pic_x1y2z3.jpg"],"updated":"2026-11-19 12:00:00.000Z"}}}',
          409,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      fakeDio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final container = makeContainer(onInvalidateTrail: invalidated.add);
      addTearDown(container.dispose);
      final notifier = container.read(liveOutboxProvider.notifier);
      await notifier.ready;
      await notifier.enqueueTrailEdit(
        trailId: 't1',
        baseUpdated: '2026-11-19T10:00:00.000Z',
        fields: const {
          'name': 'Mine',
          'description': 'desc',
          'public': 'true',
          'completed': 'false',
          'difficulty': 'easy',
          'distance': '1234.5',
          'tags': ['tag1'],
          'author': 'a1',
        },
      );
      await notifier.flush();
      final state = container.read(liveOutboxProvider);
      expect(state.items, isEmpty);
      expect(state.hasConflicts, isFalse);
      expect(invalidated, ['t1']);
    });

    test('409 with a genuinely different server record still conflicts', () async {
      adapter = _RecordingAdapter((options) async {
        return ResponseBody.fromString(
          '{"code":"conflict","message":"m","details":{"server":{"id":"t1",'
          '"name":"Other","description":"desc"}}}',
          409,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      fakeDio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final container = makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(liveOutboxProvider.notifier);
      await notifier.ready;
      await notifier.enqueueTrailEdit(
        trailId: 't1',
        baseUpdated: '2026-11-19T10:00:00.000Z',
        fields: const {'name': 'Mine', 'description': 'desc', 'author': 'a1'},
      );
      await notifier.flush();
      expect(container.read(liveOutboxProvider).conflictItems, hasLength(1));
    });

    test('keep-mine does not re-send photos already on the server', () async {
      var phase = 'conflict';
      final container = makeContainer();
      addTearDown(container.dispose);
      final notifier = container.read(liveOutboxProvider.notifier);
      await notifier.ready;

      final onServer = File('${tempDir.path}/onserver.jpg')..writeAsBytesSync([1]);
      final fresh = File('${tempDir.path}/fresh.jpg')..writeAsBytesSync([2]);
      final item = await notifier.enqueueTrailEdit(
        trailId: 't1',
        baseUpdated: '2026-11-19T10:00:00.000Z',
        fields: const {'name': 'Mine', 'author': 'a1'},
        newPhotos: [onServer, fresh],
      );
      // Rewrite the server photo list so it holds the outbox copy's stem.
      final stem = item.files.first.split(Platform.pathSeparator).last;
      final dot = stem.lastIndexOf('.');
      final serverName = '${stem.substring(0, dot)}_x1y2z3${stem.substring(dot)}';
      adapter = _RecordingAdapter((options) async {
        if (phase == 'conflict') {
          return ResponseBody.fromString(
            '{"code":"conflict","message":"m","details":{"server":{"id":"t1",'
            '"name":"Other","photos":["$serverName"]}}}',
            409,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString(
          '{"id":"t1","name":"Mine","created":"2026-11-19T10:00:00.000Z","updated":"2026-11-19T12:10:00.000Z"}',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      fakeDio.httpClientAdapter = adapter;

      await notifier.flush();
      expect(container.read(liveOutboxProvider).conflictItems, hasLength(1));
      phase = 'ok';
      expect(await notifier.resolveConflictKeepMine(item.id), isTrue);

      final form = adapter.requests.last.data as FormData;
      final names = form.files.map((e) => e.value.filename).toList();
      expect(names, hasLength(1));
      expect(names.single, item.files.last.split(Platform.pathSeparator).last);
    });
  });

  group('outbox owner (bug 5)', () {
    test('items from a different account are dropped with their files', () async {
      var user = 'userA';
      final container = makeContainer(currentUserId: () => user);
      addTearDown(container.dispose);
      final notifier = container.read(liveOutboxProvider.notifier);
      await notifier.ready;
      final photo = File('${tempDir.path}/o.jpg')..writeAsBytesSync([1]);
      final item = await notifier.enqueueTrailEdit(
        trailId: 't1',
        baseUpdated: '2026-11-19T10:00:00.000Z',
        fields: const {'name': 'Mine', 'author': 'a1'},
        newPhotos: [photo],
      );
      expect(item.ownerUserId, 'userA');
      expect(LiveOutboxItem.tryFromJson(item.toJson())!.ownerUserId, 'userA');

      user = 'userB';
      await notifier.flush();
      expect(adapter.requests, isEmpty);
      expect(container.read(liveOutboxProvider).items, isEmpty);
      expect(await File(item.files.first).exists(), isFalse);
    });

    test(
      'null currentUserId (e.g. 401 session expiry) keeps owned items and files without dispatching',
      () async {
        String? user = 'userA';
        final container = makeContainer(
          initiallyOnline: false,
          currentUserId: () => user,
        );
        addTearDown(container.dispose);
        final notifier = container.read(liveOutboxProvider.notifier);
        await notifier.ready;

        final editPhoto = File('${tempDir.path}/edit_photo.jpg')
          ..writeAsBytesSync([1, 2, 3]);
        final logPhoto = File('${tempDir.path}/log_photo.jpg')
          ..writeAsBytesSync([4, 5, 6]);

        final editItem = await notifier.enqueueTrailEdit(
          trailId: 't1',
          baseUpdated: '2026-11-19T10:00:00.000Z',
          fields: const {'name': 'Offline Edit', 'author': 'a1'},
          newPhotos: [editPhoto],
        );
        final summitItem = await notifier.enqueueSummitLog(
          trailId: 't1',
          authorId: 'a1',
          date: DateTime.utc(2026, 11, 19, 11, 0),
          text: 'Great summit',
          gpxData: '<gpx/>',
          photoPaths: [logPhoto.path],
        );
        final reportItem = await notifier.enqueueReport(
          trailId: 't1',
          category: TrailReportCategory.bear,
          lat: 45.4,
          lon: 25.4,
          photoJpegBytes: Uint8List.fromList([7, 8, 9]),
        );

        final allQueued = [editItem, summitItem, reportItem];
        for (final queued in allQueued) {
          expect(queued.ownerUserId, 'userA');
          expect(queued.files, isNotEmpty);
          for (final path in queued.files) {
            expect(await File(path).exists(), isTrue);
          }
        }

        // Simulate 401 expiry clearing UserEntity -> _currentUserId() returns null.
        user = null;
        await notifier.flush(ignoreBackoff: true);

        // Nothing dispatched, all items and copied files are preserved.
        expect(adapter.requests, isEmpty);
        expect(fakeLive.reportCalls, isEmpty);
        expect(fakeLive.voteCalls, isEmpty);
        final kept = container.read(liveOutboxProvider).items;
        expect(kept.map((e) => e.id).toSet(), allQueued.map((e) => e.id).toSet());
        for (final queued in allQueued) {
          for (final path in queued.files) {
            expect(await File(path).exists(), isTrue);
          }
        }

        // Once userA signs back in, preserved items flush cleanly.
        user = 'userA';
        await notifier.flush(ignoreBackoff: true);
        expect(container.read(liveOutboxProvider).items, isEmpty);
        expect(adapter.requests, isNotEmpty);
        expect(fakeLive.reportCalls, hasLength(1));
      },
    );

    test('items of the current account and guest items still flush', () async {
      String? user;
      final container = makeContainer(currentUserId: () => user);
      addTearDown(container.dispose);
      final notifier = container.read(liveOutboxProvider.notifier);
      await notifier.ready;
      await notifier.enqueueVote(
        reportId: 'r-guest',
        vote: TrailReportVoteType.confirm,
      );
      user = 'userA';
      await notifier.enqueueTrailEdit(
        trailId: 't1',
        baseUpdated: '2026-11-19T10:00:00.000Z',
        fields: const {'name': 'Mine', 'author': 'a1'},
      );
      await notifier.flush();
      expect(adapter.requests, hasLength(1));
      expect(fakeLive.voteCalls, hasLength(1));
      expect(container.read(liveOutboxProvider).items, isEmpty);
    });
  });

  group('trailEditRequiresNetwork (bug 1)', () {
    Trail base() => Trail(
      id: 't1',
      name: 'T',
      author: 'a1',
      created: DateTime.utc(2026, 1, 1),
      updated: DateTime.utc(2026, 1, 2),
    );
    Waypoint wp(String id, String name) => Waypoint(
      id: id,
      created: DateTime.utc(2026, 1, 1),
      updated: DateTime.utc(2026, 1, 1),
      name: name,
      lat: 1,
      lon: 2,
      author: 'a1',
    );

    test('field-only edits do not need the network', () {
      final old = base();
      expect(trailEditRequiresNetwork(old, old.copyWith(name: 'New')), isFalse);
    });

    test('added, edited and deleted waypoints need the network', () {
      final withWp = base().copyWith(
        expand: TrailExpand(waypointsViaTrail: [wp('w1', 'A')]),
      );
      final added = base().copyWith(
        expand: TrailExpand(waypointsViaTrail: [wp('w1', 'A'), wp('w2', 'B')]),
      );
      final edited = base().copyWith(
        expand: TrailExpand(waypointsViaTrail: [wp('w1', 'Changed')]),
      );
      final deleted = base().copyWith(
        expand: const TrailExpand(waypointsViaTrail: []),
      );
      expect(trailEditRequiresNetwork(withWp, added), isTrue);
      expect(trailEditRequiresNetwork(withWp, edited), isTrue);
      expect(trailEditRequiresNetwork(withWp, deleted), isTrue);
      expect(trailEditRequiresNetwork(withWp, withWp), isFalse);
    });

    test('a changed GPX needs the network', () {
      final old = base().copyWith(expand: const TrailExpand(gpxData: '<gpx/>'));
      final changed = old.copyWith(expand: const TrailExpand(gpxData: '<gpx2/>'));
      expect(trailEditRequiresNetwork(old, changed), isTrue);
      expect(trailEditRequiresNetwork(old, old), isFalse);
    });
  });
}
