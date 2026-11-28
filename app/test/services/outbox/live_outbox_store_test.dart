import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';

void main() {
  late Directory tempDir;
  late DateTime fakeNow;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('live_outbox_store_test_');
    fakeNow = DateTime.utc(2026, 11, 19, 10, 0, 0);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  LiveOutboxStore makeStore({File? file}) {
    return LiveOutboxStore(
      customFile: file ?? File('${tempDir.path}/outbox.json'),
      customFilesDir: Directory('${tempDir.path}/files'),
      now: () => fakeNow,
    );
  }

  test('items survive reload from disk with atomic JSON persistence', () async {
    final file = File('${tempDir.path}/outbox.json');
    final store1 = makeStore(file: file);

    final report = LiveOutboxItem(
      id: 'item-1',
      kind: LiveOutboxKind.report,
      payload: const {'category': 'bear', 'lat': 45.5, 'lon': 25.5},
      files: const ['/tmp/fake.jpg'],
      createdAt: fakeNow,
      attempts: 1,
      nextAttemptAt: fakeNow.add(const Duration(seconds: 30)),
    );
    final edit = LiveOutboxItem(
      id: 'item-2',
      kind: LiveOutboxKind.trailEdit,
      payload: const {'trailId': 't1', 'name': 'Bucegi'},
      files: const [],
      createdAt: fakeNow,
      attempts: 2,
      nextAttemptAt: fakeNow.add(const Duration(minutes: 1)),
      state: LiveOutboxItemState.conflict,
      serverRecord: const {'id': 't1', 'name': 'Server Bucegi'},
    );

    await store1.add(report);
    await store1.add(edit);

    // No leftover .tmp file after atomic rename.
    expect(await File('${file.path}.tmp').exists(), isFalse);
    expect(await file.exists(), isTrue);

    final store2 = makeStore(file: file);
    final loaded = await store2.loadItems();
    expect(loaded, hasLength(2));

    expect(loaded[0].id, 'item-1');
    expect(loaded[0].kind, LiveOutboxKind.report);
    expect(loaded[0].payload['category'], 'bear');
    expect(loaded[0].files, ['/tmp/fake.jpg']);
    expect(loaded[0].attempts, 1);
    expect(loaded[0].state, LiveOutboxItemState.pending);
    expect(loaded[0].serverRecord, isNull);

    expect(loaded[1].id, 'item-2');
    expect(loaded[1].kind, LiveOutboxKind.trailEdit);
    expect(loaded[1].state, LiveOutboxItemState.conflict);
    expect(loaded[1].serverRecord?['name'], 'Server Bucegi');
  });

  test('corrupt JSON file is moved aside safely and store recovers empty', () async {
    final file = File('${tempDir.path}/outbox.json');
    await file.writeAsString('{not valid json!!!');

    final store = makeStore(file: file);
    final loaded = await store.loadItems();
    expect(loaded, isEmpty);

    // Corrupt file quarantined alongside original path.
    final entries = tempDir.listSync().map((e) => e.path).toList();
    expect(
      entries.any((p) => p.contains('outbox.json.corrupt')),
      isTrue,
      reason: 'Expected corrupt file to be quarantined: $entries',
    );

    // Subsequent writes succeed cleanly.
    await store.add(
      LiveOutboxItem(
        id: 'after-recovery',
        kind: LiveOutboxKind.vote,
        payload: const {'reportId': 'r1', 'vote': 'confirm'},
        files: const [],
        createdAt: fakeNow,
        attempts: 0,
        nextAttemptAt: fakeNow,
      ),
    );
    final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    expect((raw['items'] as List).length, 1);
  });

  test('expiry rules per D11: report 2h, vote 24h, trail_edit never expires', () async {
    final store = makeStore();
    final photoPath = await store.writeBytesToOutbox(
      Uint8List.fromList([1, 2, 3, 4]),
      extension: '.jpg',
    );
    expect(photoPath, isNotNull);
    expect(await File(photoPath!).exists(), isTrue);

    await store.add(
      LiveOutboxItem(
        id: 'rep',
        kind: LiveOutboxKind.report,
        payload: const {'category': 'bear'},
        files: [photoPath],
        createdAt: fakeNow,
        attempts: 0,
        nextAttemptAt: fakeNow,
      ),
    );
    await store.add(
      LiveOutboxItem(
        id: 'vot',
        kind: LiveOutboxKind.vote,
        payload: const {'reportId': 'r1', 'vote': 'confirm'},
        files: const [],
        createdAt: fakeNow,
        attempts: 0,
        nextAttemptAt: fakeNow,
      ),
    );
    await store.add(
      LiveOutboxItem(
        id: 'edt',
        kind: LiveOutboxKind.trailEdit,
        payload: const {'trailId': 't1'},
        files: const [],
        createdAt: fakeNow,
        attempts: 0,
        nextAttemptAt: fakeNow,
      ),
    );

    // At +1h59m: all 3 still live.
    fakeNow = fakeNow.add(const Duration(hours: 1, minutes: 59));
    expect((await store.loadItems()).map((i) => i.id), ['rep', 'vot', 'edt']);

    // At +2h01m: report expired and its copied photo deleted; vote + edit stay.
    fakeNow = fakeNow.add(const Duration(minutes: 2));
    expect((await store.loadItems()).map((i) => i.id), ['vot', 'edt']);
    expect(await File(photoPath).exists(), isFalse);

    // At +24h01m from start: vote expired; trail_edit still lives.
    fakeNow = DateTime.utc(2026, 11, 20, 10, 1, 0);
    expect((await store.loadItems()).map((i) => i.id), ['edt']);

    // Even 30 days later: trail_edit never expires.
    fakeNow = fakeNow.add(const Duration(days: 30));
    expect((await store.loadItems()).map((i) => i.id), ['edt']);
  });

  test('concurrent add and flush-style remove/update are serialized safely', () async {
    final file = File('${tempDir.path}/outbox.json');
    final store = makeStore(file: file);

    await store.add(
      LiveOutboxItem(
        id: 'seed-0',
        kind: LiveOutboxKind.vote,
        payload: const {'reportId': 'r0', 'vote': 'confirm'},
        files: const [],
        createdAt: fakeNow,
        attempts: 0,
        nextAttemptAt: fakeNow,
      ),
    );

    // Fire 10 concurrent adds while removing seed-0 and updating another item.
    final futures = <Future<Object?>>[
      for (var i = 1; i <= 10; i++)
        store.add(
          LiveOutboxItem(
            id: 'concurrent-$i',
            kind: LiveOutboxKind.report,
            payload: {'idx': i},
            files: const [],
            createdAt: fakeNow,
            attempts: 0,
            nextAttemptAt: fakeNow,
          ),
        ),
      store.remove('seed-0'),
      store.update(
        'concurrent-5',
        (cur) => cur.copyWith(attempts: cur.attempts + 1),
      ),
    ];
    await Future.wait(futures);

    // Reload from disk in a fresh store instance to verify no lost updates.
    final storeReloaded = makeStore(file: file);
    final items = await storeReloaded.loadItems();
    expect(items.map((e) => e.id).toSet(), {
      for (var i = 1; i <= 10; i++) 'concurrent-$i',
    });
    final updated5 = items.firstWhere((e) => e.id == 'concurrent-5');
    expect(updated5.attempts, 1);
  });
}
