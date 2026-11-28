import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/models/planned_trip.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/services/planned_trips_repository.dart';

typedef _AdapterHandler =
    Future<ResponseBody> Function(RequestOptions options);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  _AdapterHandler handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Object data, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
    },
  );
}

DioException _offlineError(RequestOptions options) {
  return DioException(
    requestOptions: options,
    type: DioExceptionType.connectionError,
    error: const SocketException('Network unreachable'),
  );
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('planned_trips_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('PlannedTrip and PlannedTripMember JSON round-trip preserves fields', () {
    final start = DateTime.utc(2026, 12, 5, 7, 0);
    final end = DateTime.utc(2026, 12, 6, 18, 0);
    final created = DateTime.utc(2026, 11, 26, 9, 0);

    final trip = PlannedTrip(
      id: 'trip-1',
      title: 'Omu Ridge Traverse',
      trailId: 'trail-bucegi',
      massifId: 'bucegi',
      startDate: start,
      endDate: end,
      inviteCode: 'ABCD2345',
      liveGroupCode: 'WXYZ6789',
      sportMode: 'skiTouring',
      notes: 'Bring crampons',
      isOwner: true,
      members: [
        PlannedTripMember(
          tripId: 'trip-1',
          displayName: 'Andrei',
          status: PlannedTripMemberStatus.going,
          isOwner: true,
          createdAt: created,
        ),
        const PlannedTripMember(
          tripId: 'trip-1',
          displayName: 'Mara',
          status: PlannedTripMemberStatus.invited,
          isOwner: false,
        ),
      ],
    );

    final decoded = PlannedTrip.fromJson(trip.toJson());
    expect(decoded.id, 'trip-1');
    expect(decoded.title, 'Omu Ridge Traverse');
    expect(decoded.trailId, 'trail-bucegi');
    expect(decoded.massifId, 'bucegi');
    expect(decoded.startDate, start);
    expect(decoded.endDate, end);
    expect(decoded.inviteCode, 'ABCD2345');
    expect(decoded.liveGroupCode, 'WXYZ6789');
    expect(decoded.sportMode, 'skiTouring');
    expect(decoded.notes, 'Bring crampons');
    expect(decoded.isOwner, isTrue);
    expect(decoded.companionsCount, 2);
    expect(decoded.members, hasLength(2));
    expect(decoded.members.first.displayName, 'Andrei');
    expect(decoded.members.first.status, PlannedTripMemberStatus.going);
    expect(decoded.members.first.isOwner, isTrue);
    expect(decoded.members.first.createdAt, created);
    expect(decoded.members[1].status, PlannedTripMemberStatus.invited);
    expect(decoded.members[1].isOwner, isFalse);

    expect(trip.isUpcoming(DateTime.utc(2026, 12, 6, 17, 59)), isTrue);
    expect(trip.isUpcoming(DateTime.utc(2026, 12, 6, 18, 0)), isTrue);
    expect(trip.isUpcoming(DateTime.utc(2026, 12, 6, 18, 1)), isFalse);
  });

  test(
    'fetchTrips persists atomically to planned_trips_cache.json and returns cached trips offline',
    () async {
      var online = true;
      final adapter = _FakeAdapter((options) async {
        if (!online) {
          throw _offlineError(options);
        }
        return _jsonBody(<String, Object?>{
          'trips': [
            <String, Object?>{
              'id': 'trip-42',
              'title': 'Piatra Craiului Ridge',
              'trailId': 'trail-pc',
              'massifId': 'piatra-craiului',
              'startDate': '2026-12-10T08:00:00Z',
              'endDate': '2026-12-10T17:00:00Z',
              'inviteCode': 'QWER2345',
              'liveGroupCode': '',
              'sportMode': 'hiking',
              'notes': 'Early start',
              'isOwner': true,
              'companionsCount': 1,
              'members': [
                <String, Object?>{
                  'tripId': 'trip-42',
                  'displayName': 'Elena',
                  'status': 'going',
                  'isOwner': true,
                },
              ],
            },
          ],
        });
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      final repo = PlannedTripsRepository(
        dio: dio,
        directoryProvider: () async => tempDir,
        tokenLoader: () async => 'a' * 64,
      );

      final fresh = await repo.fetchTrips();
      expect(fresh, hasLength(1));
      expect(fresh.single.fromCache, isFalse);
      expect(fresh.single.id, 'trip-42');
      expect(fresh.single.liveGroupCode, isNull);
      expect(adapter.requests.single.headers['X-Device-Token'], 'a' * 64);

      final cacheFile = File(p.join(tempDir.path, 'planned_trips_cache.json'));
      expect(await cacheFile.exists(), isTrue);
      final siblings = cacheFile.parent.listSync();
      expect(siblings.where((e) => e.path.contains('.tmp.')), isEmpty);

      // Offline fallback returns cached trips with fromCache = true
      online = false;
      final cached = await repo.fetchTrips();
      expect(cached, hasLength(1));
      expect(cached.single.fromCache, isTrue);
      expect(cached.single.id, 'trip-42');
      expect(cached.single.title, 'Piatra Craiului Ridge');
      expect(cached.single.members.single.displayName, 'Elena');
    },
  );

  test(
    'createTrip, joinTrip, activateGroup, and deleteTrip mutate remote & local cache',
    () async {
      final serverTrips = <String, Map<String, dynamic>>{};

      final adapter = _FakeAdapter((options) async {
        if (options.method == 'POST' && options.path.endsWith('/trips')) {
          final body = Map<String, dynamic>.from(options.data as Map);
          final created = <String, dynamic>{
            'id': 'trip-new',
            'title': body['title'],
            'trailId': body['trailId'] ?? '',
            'massifId': body['massifId'] ?? '',
            'startDate': body['startDate'],
            'endDate': body['endDate'],
            'inviteCode': 'JOIN2345',
            'liveGroupCode': '',
            'sportMode': body['sportMode'] ?? 'hiking',
            'notes': body['notes'] ?? '',
            'isOwner': true,
            'companionsCount': 1,
            'members': [
              <String, dynamic>{
                'tripId': 'trip-new',
                'displayName': body['displayName'] ?? 'Drumeț',
                'status': 'going',
                'isOwner': true,
              },
            ],
          };
          serverTrips['trip-new'] = created;
          return _jsonBody(created);
        }

        if (options.method == 'POST' && options.path.endsWith('/join')) {
          final body = Map<String, dynamic>.from(options.data as Map);
          final existing = serverTrips['trip-new']!;
          final members = List<Map<String, dynamic>>.from(
            existing['members'] as List,
          );
          members.add(<String, dynamic>{
            'tripId': 'trip-new',
            'displayName': body['displayName'] ?? 'Guest',
            'status': 'going',
            'isOwner': false,
          });
          existing['members'] = members;
          existing['companionsCount'] = members.length;
          return _jsonBody(existing);
        }

        if (options.method == 'POST' &&
            options.path.endsWith('/activate-group')) {
          final existing = serverTrips['trip-new']!;
          existing['liveGroupCode'] = 'LIVE2345';
          return _jsonBody(<String, dynamic>{
            'liveGroupCode': 'LIVE2345',
            'trip': existing,
          });
        }

        if (options.method == 'DELETE' &&
            options.path.endsWith('/trips/trip-new')) {
          serverTrips.remove('trip-new');
          return _jsonBody(<String, dynamic>{'ok': true, 'id': 'trip-new'});
        }

        if (options.method == 'GET' && options.path.endsWith('/trips')) {
          return _jsonBody(<String, dynamic>{
            'trips': serverTrips.values.toList(),
          });
        }

        throw StateError('Unexpected request ${options.method} ${options.path}');
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      final repo = PlannedTripsRepository(
        dio: dio,
        directoryProvider: () async => tempDir,
        tokenLoader: () async => 'b' * 64,
      );

      final created = await repo.createTrip(
        title: 'Bucegi Tour',
        trailId: 't-1',
        massifId: 'bucegi',
        startDate: DateTime.utc(2026, 12, 20, 8, 0),
        endDate: DateTime.utc(2026, 12, 20, 16, 0),
        sportMode: 'skiTouring',
        notes: 'Avalanche kit',
        displayName: 'Andrei',
      );
      expect(created.id, 'trip-new');
      expect(created.inviteCode, 'JOIN2345');

      final joined = await repo.joinTrip(
        tripId: 'trip-new',
        inviteCode: 'JOIN2345',
        displayName: 'Radu',
      );
      expect(joined.companionsCount, 2);

      final activation = await repo.activateGroup('trip-new');
      expect(activation.liveGroupCode, 'LIVE2345');
      expect(activation.trip.liveGroupCode, 'LIVE2345');

      // Verify cache has liveGroupCode
      final cachedBeforeDelete = await repo.loadCachedTrips();
      expect(cachedBeforeDelete.single.liveGroupCode, 'LIVE2345');
      expect(cachedBeforeDelete.single.companionsCount, 2);

      await repo.deleteTrip('trip-new');
      final cachedAfterDelete = await repo.loadCachedTrips();
      expect(cachedAfterDelete, isEmpty);
    },
  );

  test(
    'splitUpcomingAndPast separates and orders upcoming vs past trips deterministically',
    () {
      final now = DateTime.utc(2026, 11, 26, 12, 0);
      final trips = [
        PlannedTrip(
          id: 'past-older',
          title: 'Old Hike',
          startDate: DateTime.utc(2026, 11, 10, 8, 0),
          endDate: DateTime.utc(2026, 11, 10, 17, 0),
          inviteCode: 'AAAA2222',
        ),
        PlannedTrip(
          id: 'upcoming-later',
          title: 'December Ridge',
          startDate: DateTime.utc(2026, 12, 15, 8, 0),
          endDate: DateTime.utc(2026, 12, 16, 17, 0),
          inviteCode: 'BBBB2222',
        ),
        PlannedTrip(
          id: 'past-recent',
          title: 'Yesterday Hike',
          startDate: DateTime.utc(2026, 11, 25, 8, 0),
          endDate: DateTime.utc(2026, 11, 25, 17, 0),
          inviteCode: 'CCCC2222',
        ),
        PlannedTrip(
          id: 'upcoming-soon',
          title: 'Tomorrow Hike',
          startDate: DateTime.utc(2026, 11, 27, 8, 0),
          endDate: DateTime.utc(2026, 11, 27, 17, 0),
          inviteCode: 'DDDD2222',
        ),
        PlannedTrip(
          id: 'upcoming-today-boundary',
          title: 'Ending Right Now',
          startDate: DateTime.utc(2026, 11, 26, 8, 0),
          endDate: DateTime.utc(2026, 11, 26, 12, 0),
          inviteCode: 'EEEE2222',
        ),
      ];

      final split = PlannedTripsRepository.splitUpcomingAndPast(
        trips,
        now: now,
      );

      expect(split.upcoming.map((t) => t.id).toList(), [
        'upcoming-today-boundary',
        'upcoming-soon',
        'upcoming-later',
      ]);
      expect(split.past.map((t) => t.id).toList(), [
        'past-recent',
        'past-older',
      ]);
    },
  );

  test(
    'Riverpod plannedTripsProvider (AsyncNotifierProvider) hydrates and mutates state',
    () async {
      final adapter = _FakeAdapter((options) async {
        if (options.method == 'GET') {
          return _jsonBody(<String, Object?>{
            'trips': [
              <String, Object?>{
                'id': 'trip-r1',
                'title': 'Ceahlau Sunrise',
                'startDate': '2026-12-02T05:00:00Z',
                'endDate': '2026-12-02T16:00:00Z',
                'inviteCode': 'CEAH2345',
                'isOwner': true,
                'members': <Object?>[],
              },
            ],
          });
        }
        return _jsonBody(<String, Object?>{'ok': true});
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWithValue(dio),
          plannedTripsDirectoryProvider.overrideWithValue(() async => tempDir),
          plannedTripsDeviceTokenProvider.overrideWithValue(
            () async => 'c' * 64,
          ),
        ],
      );
      addTearDown(container.dispose);

      final initial = await container.read(plannedTripsProvider.future);
      expect(initial, hasLength(1));
      expect(initial.single.id, 'trip-r1');

      await container.read(plannedTripsProvider.notifier).deleteTrip('trip-r1');
      final afterDelete = container.read(plannedTripsProvider).value;
      expect(afterDelete, isEmpty);
    },
  );
}
