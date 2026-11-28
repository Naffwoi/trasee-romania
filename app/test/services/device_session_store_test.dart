import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/device_session_store.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('DeviceSessionStore', () {
    test('read returns null when storage is empty', () async {
      final store = DeviceSessionStore();
      expect(await store.read(), isNull);
      expect(store.cachedToken, isNull);
    });

    test('write persists token and sessionId across instances', () async {
      final writer = DeviceSessionStore();
      await writer.write(token: 'wds_abc123', sessionId: 'sess_01');
      expect(writer.cachedToken, 'wds_abc123');

      final reader = DeviceSessionStore();
      final loaded = await reader.read();
      expect(loaded, isNotNull);
      expect(loaded!.token, 'wds_abc123');
      expect(loaded.sessionId, 'sess_01');
      expect(reader.cachedToken, 'wds_abc123');
    });

    test('delete removes persisted token and sessionId', () async {
      FlutterSecureStorage.setMockInitialValues({
        DeviceSessionStore.tokenKey: 'wds_initial',
        DeviceSessionStore.sessionIdKey: 'sess_init',
      });

      final store = DeviceSessionStore();
      final before = await store.read();
      expect(before?.token, 'wds_initial');
      expect(before?.sessionId, 'sess_init');

      await store.delete();
      expect(store.cachedToken, isNull);
      expect(await store.read(), isNull);

      final freshReader = DeviceSessionStore();
      expect(await freshReader.read(), isNull);
    });

    test('ignores whitespace-only token in storage', () async {
      FlutterSecureStorage.setMockInitialValues({
        DeviceSessionStore.tokenKey: '   ',
        DeviceSessionStore.sessionIdKey: 'sess_blank',
      });

      final store = DeviceSessionStore();
      expect(await store.read(), isNull);
    });

    test('write and delete never throw when the keychain is unavailable', () async {
      final store = DeviceSessionStore(storage: const _LockedStorage());
      await store.write(token: 'wds_x', sessionId: 's');
      expect(store.cachedToken, 'wds_x');
      await store.delete();
      expect(store.cachedToken, isNull);
    });
  });
}

class _LockedStorage extends FlutterSecureStorage {
  const _LockedStorage();
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw PlatformException(code: '-25308');
  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw PlatformException(code: '-25308');
}
