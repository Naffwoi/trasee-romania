import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/crash_log.dart';
import 'package:hiiko/util/crash_loop_guard.dart';

class _RecordingCrashLog extends CrashLog {
  final List<String> kinds = <String>[];

  @override
  void record(
    String kind,
    String message, {
    Map<String, Object?> data = const {},
  }) {
    kinds.add(kind);
  }
}

void main() {
  late Directory dir;
  late DateTime now;
  late _RecordingCrashLog log;

  CrashLoopGuard newGuard() =>
      CrashLoopGuard(directory: () async => dir, clock: () => now);

  /// One app start that dies after [alive] (no timers in tests).
  Future<CrashLoopGuard> launch({
    Duration alive = Duration.zero,
    bool bg = false,
  }) async {
    final g = newGuard();
    await g.onLaunch(startTimers: false);
    if (alive > Duration.zero) await g.markAlive(alive);
    if (bg) await g.markBackgrounded();
    now = now.add(const Duration(seconds: 5));
    return g;
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('crash_loop_guard_test');
    now = DateTime.utc(2026, 11, 21, 11, 19, 5);
    log = _RecordingCrashLog();
    CrashLog.instance = log;
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('first launch ever is a normal start', () async {
    final g = await launch();
    expect(g.isSafeStart, isFalse);
    expect(g.consecutiveShortLaunches, 0);
    final json =
        jsonDecode(File('${dir.path}/launches.json').readAsStringSync()) as Map;
    expect((json['launches'] as List), hasLength(1));
    expect(json['safeStart'], isFalse);
  });

  test('two short launches in a row → safe start, logged once', () async {
    await launch();
    await launch();
    final third = await launch();
    expect(third.consecutiveShortLaunches, 2);
    expect(third.isSafeStart, isTrue);
    expect(log.kinds.where((k) => k == 'note'), hasLength(1));
  });

  test('one long launch in between → normal start', () async {
    await launch();
    await launch(alive: const Duration(seconds: 31));
    final third = await launch();
    expect(third.consecutiveShortLaunches, 0);
    expect(third.isSafeStart, isFalse);
  });

  test('only the trailing short launches count', () async {
    await launch();
    await launch();
    await launch(alive: const Duration(minutes: 5));
    await launch();
    final g = await launch();
    expect(g.consecutiveShortLaunches, 1);
    expect(g.isSafeStart, isFalse);
  });

  test('a launch sent to background before 30 s is not a crash', () async {
    await launch(bg: true);
    await launch(bg: true);
    final g = await launch();
    expect(g.consecutiveShortLaunches, 0);
  });

  test('2 min alive clears the safe start and notifies', () async {
    await launch();
    await launch();
    final g = newGuard();
    await g.onLaunch(startTimers: false);
    expect(g.isSafeStart, isTrue);
    var notified = false;
    g.safeStartListenable.addListener(() => notified = true);
    await g.markAlive(const Duration(seconds: 30));
    expect(g.isSafeStart, isTrue);
    await g.markAlive(const Duration(minutes: 2));
    expect(g.isSafeStart, isFalse);
    expect(notified, isTrue);
  });

  test('markSessionCleared resets the history', () async {
    await launch();
    await launch();
    final g = newGuard();
    await g.onLaunch(startTimers: false);
    expect(g.isSafeStart, isTrue);
    await g.markSessionCleared();
    expect(g.isSafeStart, isFalse);
    expect(g.consecutiveShortLaunches, 0);
    final next = await launch();
    expect(next.consecutiveShortLaunches, 1); // only the cleared launch itself
  });

  test('history keeps the last 5 launches', () async {
    for (var i = 0; i < 8; i++) {
      await launch(alive: const Duration(minutes: 3));
    }
    final json =
        jsonDecode(File('${dir.path}/launches.json').readAsStringSync()) as Map;
    expect((json['launches'] as List), hasLength(5));
  });

  test('a corrupt file is replaced, bad entries are skipped', () async {
    File('${dir.path}/launches.json').writeAsStringSync('{not json');
    final g = await launch();
    expect(g.consecutiveShortLaunches, 0);
    File('${dir.path}/launches.json').writeAsStringSync(
      jsonEncode({
        'launches': [
          {'at': 'yesterday', 'aliveS': 'x'},
          {'at': '2026-11-21T11:00:00.000Z', 'aliveS': 3, 'bg': false},
        ],
      }),
    );
    final h = await launch();
    expect(h.consecutiveShortLaunches, 1);
  });

  test('an unavailable directory never throws', () async {
    final g = CrashLoopGuard(directory: () async => throw StateError('no dir'));
    await g.onLaunch(startTimers: false);
    expect(g.isSafeStart, isFalse);
    await g.markAlive(const Duration(minutes: 2));
    await g.markBackgrounded();
    await g.markSessionCleared();
  });
}
