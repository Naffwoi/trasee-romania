import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/group_session_store.dart';

StoredGroupSession _session({
  String code = 'K7P42X9M',
  String selfMemberId = 'a1b2c3d4e5f6',
  String? trailId = 'trail_bucegi1',
  bool isOfflineBleGroup = false,
  String displayName = 'Grigore',
  DateTime? expiresAt,
  DateTime? savedAt,
}) {
  final saved = savedAt ?? DateTime.utc(2026, 11, 21, 9, 31);
  return StoredGroupSession(
    code: code,
    selfMemberId: selfMemberId,
    trailId: trailId,
    isOfflineBleGroup: isOfflineBleGroup,
    displayName: displayName,
    expiresAt: expiresAt ?? saved.add(const Duration(hours: 12)),
    savedAt: saved,
  );
}

void main() {
  late Directory dir;
  late GroupSessionStore store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('group_session_store_test');
    store = GroupSessionStore.forDirectory(dir);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  File activeFile() => File('${dir.path}/${GroupSessionStore.fileName}');

  group('GroupSessionStore', () {
    test('a saved group is read back by a new store (process death)', () async {
      await store.save(_session());
      final reopened = GroupSessionStore.forDirectory(dir);
      final loaded = await reopened.load();
      expect(loaded, isNotNull);
      expect(loaded!.code, 'K7P42X9M');
      expect(loaded.selfMemberId, 'a1b2c3d4e5f6');
      expect(loaded.trailId, 'trail_bucegi1');
      expect(loaded.isOfflineBleGroup, isFalse);
      expect(loaded.displayName, 'Grigore');
      expect(loaded.expiresAt, DateTime.utc(2026, 11, 21, 21, 31));
      expect(loaded.savedAt, DateTime.utc(2026, 11, 21, 9, 31));
    });

    test('writes atomically: no .tmp file is left behind', () async {
      await store.save(_session());
      expect(await activeFile().exists(), isTrue);
      expect(await File('${activeFile().path}.tmp').exists(), isFalse);
    });

    test('a file that is not JSON is treated as absent and deleted', () async {
      await activeFile().writeAsString('{"code": "K7P4');
      expect(await store.load(), isNull);
      expect(await activeFile().exists(), isFalse);
    });

    test('a row with invalid values is treated as absent and deleted', () async {
      final bad = <Map<String, Object?>>[
        {..._session().toJson(), 'code': 'BAD'},
        {..._session().toJson(), 'selfMemberId': 'ble-self'},
        {..._session().toJson(), 'displayName': '   '},
        {..._session().toJson(), 'displayName': 'x' * 25},
        {..._session().toJson(), 'trailId': 'bad id/with slash'},
        {..._session().toJson(), 'isOfflineBleGroup': 'no'},
        {..._session().toJson(), 'expiresAt': 'not a date'},
        {
          ..._session().toJson(),
          'expiresAt': DateTime.utc(2026, 11, 21, 8).toIso8601String(),
        },
        {
          ..._session().toJson(),
          'expiresAt': DateTime.utc(2026, 11, 23).toIso8601String(),
        },
      ];
      for (final row in bad) {
        await activeFile().writeAsString(jsonEncode(row));
        expect(await store.load(), isNull, reason: '$row');
        expect(await activeFile().exists(), isFalse, reason: '$row');
      }
    });

    test('save never writes an invalid row', () async {
      await store.save(_session(selfMemberId: 'm1'));
      expect(await activeFile().exists(), isFalse);
    });

    test('clear removes the file and is safe when it is missing', () async {
      await store.save(_session());
      await store.clear();
      expect(await activeFile().exists(), isFalse);
      await store.clear();
      expect(await store.load(), isNull);
    });

    test('the last-left group is kept in its own file', () async {
      await store.save(_session(code: 'K7P42X9M'));
      await store.saveLastLeft(_session(code: 'C7QU5H47'));
      expect((await store.load())!.code, 'K7P42X9M');
      expect((await store.loadLastLeft())!.code, 'C7QU5H47');
      await store.clearLastLeft();
      expect(await store.loadLastLeft(), isNull);
      expect((await store.load())!.code, 'K7P42X9M');
    });

    test('a save followed at once by clear ends cleared (writes are serial)', () async {
      unawaited(store.save(_session()));
      await store.clear();
      expect(await store.load(), isNull);
    });

    test('an unavailable directory reads as absent and never throws', () async {
      final broken = GroupSessionStore(
        directory: () async => throw const FileSystemException('no dir'),
      );
      expect(await broken.load(), isNull);
      await broken.save(_session());
      await broken.clear();
    });
  });

  group('classifyGroupError', () {
    DioException http(int status) {
      final ro = RequestOptions(path: '/live/groups/K7P42X9M/join');
      return DioException(
        requestOptions: ro,
        type: DioExceptionType.badResponse,
        response: Response<Object?>(requestOptions: ro, statusCode: status),
      );
    }

    test('maps statuses and transport errors', () {
      expect(classifyGroupError(http(404)), GroupErrorKind.expired);
      expect(classifyGroupError(http(400)), GroupErrorKind.invalidCode);
      expect(classifyGroupError(http(500)), GroupErrorKind.network);
      expect(classifyGroupError(http(503)), GroupErrorKind.network);
      expect(classifyGroupError(http(429)), GroupErrorKind.network);
      expect(classifyGroupError(http(403)), GroupErrorKind.other);
      expect(
        classifyGroupError(
          DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
        GroupErrorKind.network,
      );
      expect(
        classifyGroupError(const SocketException('down')),
        GroupErrorKind.network,
      );
      expect(classifyGroupError(TimeoutException('t')), GroupErrorKind.network);
      expect(classifyGroupError(StateError('x')), GroupErrorKind.other);
      expect(
        classifyGroupError(const GroupActionException(GroupErrorKind.expired)),
        GroupErrorKind.expired,
      );
    });
  });
}
