import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/group_session_store.dart';
import 'package:hiiko/services/trail_live_service.dart';

const _code = 'K7P42X9M';
const _selfId = 'a1b2c3d4e5f6';
final _now = DateTime.utc(2026, 11, 21, 11, 19);

class _MemoryStore extends GroupSessionStore {
  _MemoryStore({this.active})
    : super(directory: () async => Directory.systemTemp);

  StoredGroupSession? active;
  StoredGroupSession? lastLeft;
  int saves = 0;

  @override
  Future<StoredGroupSession?> load() async => active;
  @override
  Future<void> save(StoredGroupSession session) async {
    saves++;
    active = session;
  }

  @override
  Future<void> clear() async => active = null;
  @override
  Future<StoredGroupSession?> loadLastLeft() async => lastLeft;
  @override
  Future<void> saveLastLeft(StoredGroupSession session) async =>
      lastLeft = session;
  @override
  Future<void> clearLastLeft() async => lastLeft = null;
}

class _FakeGroupService extends TrailLiveService {
  _FakeGroupService()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://example.test/api/v1')),
        tokenLoader: () async => '0' * 64,
      );

  Object? joinError;
  Object? createError;
  int joinCalls = 0;
  DateTime serverExpiresAt = DateTime.utc(2026, 11, 21, 23, 19);

  GroupSessionModel _session(String code) => GroupSessionModel(
    code: code,
    trailId: 'trail_bucegi1',
    expiresAt: serverExpiresAt,
    selfMemberId: _selfId,
    members: <GroupMemberModel>[
      const GroupMemberModel(
        memberId: _selfId,
        displayName: 'Grigore',
        lat: 45.44,
        lon: 25.55,
        isSelf: true,
      ),
      const GroupMemberModel(
        memberId: 'b1b2c3d4e5f6',
        displayName: 'Maria',
        lat: 45.4401,
        lon: 25.55,
      ),
    ],
  );

  @override
  Future<GroupSessionModel> joinGroup({
    required String code,
    required String displayName,
  }) async {
    joinCalls++;
    final e = joinError;
    if (e != null) throw e;
    return _session(code);
  }

  @override
  Future<GroupSessionModel> createGroup({
    String? trailId,
    required String displayName,
    String? preferredCode,
  }) async {
    final e = createError;
    if (e != null) throw e;
    return _session(_code);
  }

  @override
  Future<void> leaveGroup(String code) async {}
}

DioException _http(int status) {
  final ro = RequestOptions(path: '/live/groups/$_code/join');
  return DioException(
    requestOptions: ro,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: ro, statusCode: status),
  );
}

DioException _offline() => DioException(
  requestOptions: RequestOptions(path: '/live/groups/$_code/join'),
  type: DioExceptionType.connectionError,
);

StoredGroupSession _stored({
  bool offline = false,
  DateTime? expiresAt,
  String code = _code,
}) => StoredGroupSession(
  code: code,
  selfMemberId: _selfId,
  trailId: 'trail_bucegi1',
  isOfflineBleGroup: offline,
  displayName: 'Grigore',
  expiresAt: expiresAt ?? DateTime.utc(2026, 11, 21, 21, 43),
  savedAt: DateTime.utc(2026, 11, 21, 9, 43),
);

ProviderContainer _container(_MemoryStore store, _FakeGroupService service) =>
    ProviderContainer(
      overrides: [
        groupSessionStoreProvider.overrideWithValue(store),
        groupSessionClockProvider.overrideWithValue(() => _now),
        trailLiveServiceProvider.overrideWithValue(service),
      ],
    );

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GlobalGroupSessionController restore (B1)', () {
    test('200: restores the server group after a process death', () async {
      final store = _MemoryStore(active: _stored());
      final service = _FakeGroupService();
      final c = _container(store, service);
      addTearDown(c.dispose);

      expect(c.read(globalGroupSessionProvider), isNull);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;
      await _settle();

      final s = c.read(globalGroupSessionProvider);
      expect(s, isNotNull);
      expect(s!.code, _code);
      expect(s.isOfflineBleGroup, isFalse);
      expect(s.members, hasLength(2));
      expect(service.joinCalls, 1);
      expect(ctrl.waitingForNetworkNotifier.value, isFalse);
      expect(ctrl.sessionNotifier.value?.code, _code);
      expect(store.active!.expiresAt, DateTime.utc(2026, 11, 21, 23, 19));
    });

    test('expired file is cleared without any network call', () async {
      final store = _MemoryStore(
        active: _stored(expiresAt: DateTime.utc(2026, 11, 21, 11, 0)),
      );
      final service = _FakeGroupService();
      final c = _container(store, service);
      addTearDown(c.dispose);

      await c.read(globalGroupSessionProvider.notifier).restoreDone;
      expect(c.read(globalGroupSessionProvider), isNull);
      expect(store.active, isNull);
      expect(service.joinCalls, 0);
    });

    test('404: the group has ended, file cleared, state stays null', () async {
      final store = _MemoryStore(active: _stored());
      final service = _FakeGroupService()..joinError = _http(404);
      final c = _container(store, service);
      addTearDown(c.dispose);

      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;
      expect(c.read(globalGroupSessionProvider), isNull);
      expect(store.active, isNull);
      expect(ctrl.waitingForNetworkNotifier.value, isFalse);
      expect(ctrl.rejoinCodeFor('trail_bucegi1'), isNull);
    });

    test('network error: restored as waiting and retried with backoff', () {
      fakeAsync((async) {
        final store = _MemoryStore(active: _stored());
        final service = _FakeGroupService()..joinError = _offline();
        final c = _container(store, service);

        final ctrl = c.read(globalGroupSessionProvider.notifier);
        async.flushMicrotasks();

        final waiting = c.read(globalGroupSessionProvider);
        expect(waiting?.code, _code);
        expect(waiting!.hasMembersSnapshot, isFalse);
        expect(ctrl.waitingForNetworkNotifier.value, isTrue);
        expect(service.joinCalls, 1);
        expect(store.active, isNotNull, reason: 'kept for the next start');

        async.elapse(const Duration(seconds: 14));
        expect(service.joinCalls, 1);
        async.elapse(const Duration(seconds: 2)); // 16 s: first retry
        expect(service.joinCalls, 2);
        expect(ctrl.waitingForNetworkNotifier.value, isTrue);

        service.joinError = null;
        async.elapse(const Duration(seconds: 31)); // second retry at +30 s
        expect(service.joinCalls, 3);
        expect(ctrl.waitingForNetworkNotifier.value, isFalse);
        expect(c.read(globalGroupSessionProvider)!.members, hasLength(2));

        async.elapse(const Duration(minutes: 5));
        expect(service.joinCalls, 3, reason: 'no retry after success');
        c.dispose();
      });
    });

    test('coming back online retries at once', () {
      fakeAsync((async) {
        final store = _MemoryStore(active: _stored());
        final service = _FakeGroupService()..joinError = _offline();
        final c = _container(store, service);
        final ctrl = c.read(globalGroupSessionProvider.notifier);
        async.flushMicrotasks();
        expect(service.joinCalls, 1);

        c.read(onlineStatusProvider.notifier).markOffline();
        async.flushMicrotasks();
        service.joinError = null;
        c.read(onlineStatusProvider.notifier).markOnline();
        async.flushMicrotasks();

        expect(service.joinCalls, 2);
        expect(ctrl.waitingForNetworkNotifier.value, isFalse);
        c.dispose();
      });
    });

    test('offline Bluetooth group restores locally without a call', () async {
      final store = _MemoryStore(active: _stored(offline: true));
      final service = _FakeGroupService();
      final c = _container(store, service);
      addTearDown(c.dispose);

      await c.read(globalGroupSessionProvider.notifier).restoreDone;
      final s = c.read(globalGroupSessionProvider);
      expect(s?.code, _code);
      expect(s!.isOfflineBleGroup, isTrue);
      expect(s.selfMemberId, _selfId);
      expect(service.joinCalls, 0);
    });

    test('a group created during the restore wins', () async {
      final store = _MemoryStore(active: _stored(code: 'C7QU5H47'));
      final service = _FakeGroupService();
      final c = _container(store, service);
      addTearDown(c.dispose);

      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.createGroup('Grigore', trailId: 'trail_bucegi1');
      await ctrl.restoreDone;
      await _settle();
      expect(c.read(globalGroupSessionProvider)!.code, _code);
      expect(store.active!.code, _code);
      expect(ctrl.waitingForNetworkNotifier.value, isFalse);
    });
  });

  group('GlobalGroupSessionController persistence', () {
    test('create saves, leave clears and offers rejoin on the same trail', () async {
      final store = _MemoryStore();
      final service = _FakeGroupService();
      final c = _container(store, service);
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      await ctrl.createGroup('Grigore', trailId: 'trail_bucegi1');
      await _settle();
      expect(store.active?.code, _code);
      expect(store.active!.displayName, 'Grigore');

      await ctrl.leaveGroup();
      await _settle();
      expect(store.active, isNull);
      expect(store.lastLeft?.code, _code);
      expect(ctrl.rejoinCodeFor('trail_bucegi1'), _code);
      expect(ctrl.rejoinCodeFor(null), _code);
      expect(ctrl.rejoinCodeFor('other_trail'), isNull);
    });

    test('syncExternalSession saves navigation groups and throttles expiresAt', () async {
      final store = _MemoryStore();
      final c = _container(store, _FakeGroupService());
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      final base = GroupSessionModel(
        code: _code,
        selfMemberId: _selfId,
        expiresAt: DateTime.utc(2026, 11, 21, 23, 19),
      );
      ctrl.syncExternalSession(base, displayName: 'Ana');
      await _settle();
      expect(store.saves, 1);
      expect(store.active!.displayName, 'Ana');

      ctrl.syncExternalSession(
        base.copyWith(expiresAt: DateTime.utc(2026, 11, 21, 23, 24)),
      );
      await _settle();
      expect(store.saves, 1, reason: '5 min of TTL movement is not saved');

      ctrl.syncExternalSession(
        base.copyWith(expiresAt: DateTime.utc(2026, 11, 21, 23, 30)),
      );
      await _settle();
      expect(store.saves, 2);
    });

    test('markGroupExpired: no rejoin offer for an ended group', () async {
      final store = _MemoryStore();
      final c = _container(store, _FakeGroupService());
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;
      ctrl.syncExternalSession(
        GroupSessionModel(
          code: _code,
          selfMemberId: _selfId,
          expiresAt: DateTime.utc(2026, 11, 21, 23, 19),
        ),
        displayName: 'Ana',
      );
      await _settle();

      ctrl.syncExternalSession(null); // navigation saw the 404
      ctrl.markGroupExpired(_code);
      await _settle();
      expect(store.active, isNull);
      expect(store.lastLeft, isNull);
      expect(ctrl.rejoinCodeFor(null), isNull);
    });
  });

  group('GlobalGroupSessionController no silent failures (B2)', () {
    test('create falls back to Bluetooth only on a network error', () async {
      final service = _FakeGroupService()..createError = _offline();
      final c = _container(_MemoryStore(), service);
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      final s = await ctrl.createGroup('Grigore');
      expect(s!.isOfflineBleGroup, isTrue);
      expect(s.code, hasLength(8));
    });

    test('create with HTTP 403 throws instead of inventing a group', () async {
      final service = _FakeGroupService()..createError = _http(403);
      final c = _container(_MemoryStore(), service);
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      await expectLater(
        ctrl.createGroup('Grigore'),
        throwsA(
          isA<GroupActionException>().having(
            (e) => e.kind,
            'kind',
            GroupErrorKind.other,
          ),
        ),
      );
      expect(c.read(globalGroupSessionProvider), isNull);
    });

    test('join 404 throws expired and creates no Bluetooth group', () async {
      final service = _FakeGroupService()..joinError = _http(404);
      final c = _container(_MemoryStore(), service);
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      await expectLater(
        ctrl.joinGroup(_code, 'Grigore'),
        throwsA(
          isA<GroupActionException>().having(
            (e) => e.kind,
            'kind',
            GroupErrorKind.expired,
          ),
        ),
      );
      expect(c.read(globalGroupSessionProvider), isNull);
    });

    test('join network error joins over Bluetooth with the same code', () async {
      final service = _FakeGroupService()..joinError = _offline();
      final c = _container(_MemoryStore(), service);
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      final s = await ctrl.joinGroup(_code, 'Grigore');
      expect(s!.isOfflineBleGroup, isTrue);
      expect(s.code, _code);
    });
  });
}
