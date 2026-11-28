import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

PendingMySosEntry _entry(SosOriginCredentials c) => PendingMySosEntry(
  clientSosId: c.clientSosId,
  sosClaimSecret: c.sosClaimSecret,
  sosClaimHash: c.sosClaimHash,
  reason: SosReason.lost,
  lat: 45.5,
  lon: 25.2,
  createdEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
);

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sos_outbox_dur');
    file = File('${dir.path}/outbox.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('recordCancelSync is on disk before it returns', () async {
    final store = SosOutboxAndRelayStore(customFile: file);
    await store.ensureLoaded();
    final c = SosOriginCredentials.mint(_token);
    await store.setMyPendingSos(_entry(c));

    final r = store.recordCancelSync(clientSosId: c.clientSosId);
    expect(r, isNotNull);
    // No await: read the file right now.
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(json.containsKey('myPendingSos'), isFalse);
    expect((json['pendingSosResolves'] as List), hasLength(1));
    expect((json['cancelledSosIds'] as Map).keys, contains(c.clientSosId));
  });

  test('concurrent writes are serialized and atomic', () async {
    final store = SosOutboxAndRelayStore(customFile: file);
    await store.ensureLoaded();
    final creds = List.generate(8, (_) => SosOriginCredentials.mint(_token));
    await Future.wait([
      for (final c in creds) store.setMyPendingSos(_entry(c)),
      for (final c in creds) store.markSosCancelled(c.clientSosId),
    ]);
    expect(File('${file.path}.tmp').existsSync(), isFalse);
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect((json['cancelledSosIds'] as Map).length, 8);
    expect(
      (json['myPendingSos'] as Map)['clientSosId'],
      creds.last.clientSosId,
    );
  });

  test(
    'a transient read failure keeps the file, stays unloaded and retries',
    () async {
      final c = SosOriginCredentials.mint(_token);
      final seed = SosOutboxAndRelayStore(customFile: file);
      await seed.ensureLoaded();
      await seed.setMyPendingSos(_entry(c));
      final original = file.readAsStringSync();

      // iOS file protection before first unlock: the file exists but cannot be
      // read yet.
      Process.runSync('chmod', ['000', file.path]);
      addTearDown(() => Process.runSync('chmod', ['600', file.path]));

      final store = SosOutboxAndRelayStore(customFile: file);
      await store.ensureLoaded();
      expect(File('${file.path}.corrupt').existsSync(), isFalse);
      // A write while unreadable must not replace the unread outbox.
      await store.markSosCancelled('0123456789abcdef');
      Process.runSync('chmod', ['600', file.path]);
      expect(file.readAsStringSync(), original);

      // Readable again: the next operation reads it and keeps both.
      await store.markSosCancelled('fedcba9876543210');
      expect(store.myPendingSos?.clientSosId, c.clientSosId);
      expect(store.isSosCancelled('0123456789abcdef'), isTrue);
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect((json['myPendingSos'] as Map)['clientSosId'], c.clientSosId);
      expect(
        (json['cancelledSosIds'] as Map).keys,
        containsAll(['0123456789abcdef', 'fedcba9876543210']),
      );
      expect(File('${file.path}.corrupt').existsSync(), isFalse);
    },
  );

  test('a corrupt file is set aside, not overwritten', () async {
    file.writeAsStringSync('{"myPendingSos": {broken');
    final store = SosOutboxAndRelayStore(customFile: file);
    await store.ensureLoaded();
    expect(store.myPendingSos, isNull);
    final aside = File('${file.path}.corrupt');
    expect(aside.existsSync(), isTrue);
    expect(aside.readAsStringSync(), '{"myPendingSos": {broken');
    // The next write creates a fresh file and leaves the corrupt copy alone.
    await store.markSosCancelled('0123456789abcdef');
    expect(aside.readAsStringSync(), '{"myPendingSos": {broken');
    expect(jsonDecode(file.readAsStringSync()), isA<Map>());
  });

  test(
    'a partly bad file keeps what parses and a copy of the original',
    () async {
      final c = SosOriginCredentials.mint(_token);
      final good = _entry(c).toJson();
      final raw = jsonEncode({
        'version': 1,
        'myPendingSos': good,
        'relayQueue': [
          {'garbage': true},
        ],
      });
      file.writeAsStringSync(raw);
      final store = SosOutboxAndRelayStore(customFile: file);
      await store.ensureLoaded();
      expect(store.myPendingSos?.clientSosId, c.clientSosId);
      expect(File('${file.path}.corrupt').readAsStringSync(), raw);
    },
  );

  test('an echo of a cancelled alert is not queued as a relay', () async {
    final store = SosOutboxAndRelayStore(customFile: file);
    await store.ensureLoaded();
    final c = SosOriginCredentials.mint(_token);
    await store.markSosCancelled(c.clientSosId);
    final r = await store.upsertRelayedAlert(
      clientSosId: c.clientSosId,
      sosClaimHash: c.sosClaimHash,
      lat: 1,
      lon: 1,
      packetEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    expect(r, isNull);
    expect(store.relayQueue, isEmpty);
  });

  test(
    'item 6: an unreadable outbox is moved aside, never overwritten',
    () async {
      // Not valid UTF-8: reading it as a string throws.
      final bytes = <int>[0xff, 0xfe, 0xfd, 0x00, 0x7b];
      file.writeAsBytesSync(bytes);
      final store = SosOutboxAndRelayStore(customFile: file);
      await store.ensureLoaded();
      expect(store.myPendingSos, isNull);

      final c = SosOriginCredentials.mint(_token);
      await store.setMyPendingSos(_entry(c));

      final aside = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains('.corrupt'))
          .toList();
      expect(aside, hasLength(1), reason: 'the old bytes are kept');
      expect(aside.single.readAsBytesSync(), bytes);
      // And the new write went to a fresh file.
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect((json['myPendingSos'] as Map)['clientSosId'], c.clientSosId);
    },
  );
}
