import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/fix_plausibility_gate.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';
import 'package:hiiko/util/navigation/nav_trace.dart';

void main() {
  late Directory dir;
  var now = DateTime.utc(2026, 11, 21, 9);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('nav_trace_test');
    now = DateTime.utc(2026, 11, 21, 9);
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  NavTrace make({int maxBytes = 5 * 1024 * 1024}) =>
      NavTrace(directory: () async => dir, clock: () => now, maxBytes: maxBytes);

  List<Map<String, Object?>> lines(String name) {
    final f = File('${dir.path}/$name');
    if (!f.existsSync()) return const [];
    return f
        .readAsLinesSync()
        .where((l) => l.isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, Object?>)
        .toList();
  }

  final fixTime = DateTime.utc(2026, 11, 21, 8, 59, 59);
  final fix = NavFix(
    lat: 45.4839501234,
    lon: 25.5912876543,
    accuracyM: 8.04,
    time: fixTime,
    speedMps: 1.2149,
    altitudeM: double.nan,
  );

  test('does nothing before start; files() is empty', () async {
    final trace = make();
    trace.fix(fix, const GateVerdict.accept());
    trace.event('tier');
    await trace.flush();
    expect(await trace.files(), isEmpty);
  });

  test(
    'writes start, fix, dot, event and stop lines in the exact schema',
    () async {
      final trace = make();
      await trace.start();
      trace.fix(fix, const GateVerdict.reject(FixRejectReason.tooFast));
      trace.fix(fix, const GateVerdict.accept(reanchored: true));
      trace.dot(DotSource.filtered, 45.48395, 25.59129);
      trace.event('tier', {
        'from': 'foreground3m',
        'to': 'stationarySleep',
        'x': double.infinity,
      });
      await trace.stop();

      final l = lines(NavTrace.fileName);
      expect(l.map((e) => e['k']), ['start', 'fix', 'fix', 'dot', 'ev', 'stop']);
      expect(l[1], {
        't': '2026-11-21T09:00:00.000Z',
        'k': 'fix',
        'ft': '2026-11-21T08:59:59.000Z',
        'lat': 45.48395,
        'lon': 25.591288,
        'acc': 8.0,
        'spd': 1.21,
        'crs': null,
        'alt': null,
        'ok': false,
        'why': 'tooFast',
      });
      expect(l[2]['ok'], isTrue);
      expect(l[2]['re'], isTrue);
      expect(l[2].containsKey('why'), isFalse);
      expect(l[3], {
        't': '2026-11-21T09:00:00.000Z',
        'k': 'dot',
        'src': 'filtered',
        'lat': 45.48395,
        'lon': 25.59129,
      });
      expect(l[4]['type'], 'tier');
      expect(l[4]['data'], {
        'from': 'foreground3m',
        'to': 'stationarySleep',
        'x': null,
      });

      // After stop: no-op again.
      trace.event('late');
      await trace.flush();
      expect(lines(NavTrace.fileName).length, 6);
    },
  );

  test('dot throttle: same source < 1 s and < 1 m is dropped', () async {
    final trace = make();
    await trace.start();
    final f = LocalFrame(47.0, 9.0);
    trace.dot(DotSource.filtered, f.lat(0), f.lon(0));
    now = now.add(const Duration(milliseconds: 500));
    trace.dot(DotSource.filtered, f.lat(0.5), f.lon(0)); // dropped
    trace.dot(DotSource.frozen, f.lat(0.5), f.lon(0)); // other source: kept
    trace.dot(DotSource.frozen, f.lat(3), f.lon(0)); // 2.5 m: kept
    now = now.add(const Duration(seconds: 1));
    trace.dot(DotSource.frozen, f.lat(3), f.lon(0)); // 1 s later: kept
    await trace.stop();
    expect(lines(NavTrace.fileName).where((e) => e['k'] == 'dot').length, 4);
  });

  test('rotates above maxBytes and keeps at most two files', () async {
    final trace = make(maxBytes: 400);
    await trace.start();
    for (var i = 0; i < 10; i++) {
      trace.event('steps', {'total': i});
    }
    await trace.flush(); // > 400 bytes → rotated
    expect(
      File('${dir.path}/${NavTrace.previousFileName}').existsSync(),
      isTrue,
    );
    expect(File('${dir.path}/${NavTrace.fileName}').existsSync(), isFalse);

    trace.event('steps', {'total': 99});
    await trace.flush();
    final files = await trace.files();
    expect(files, hasLength(2));
    expect(files.first, endsWith(NavTrace.fileName));
    expect(lines(NavTrace.fileName).single['data'], {'total': 99});

    for (var i = 0; i < 10; i++) {
      trace.event('steps', {'total': 100 + i});
    }
    await trace.stop(); // rotates again: the first rotation's file is gone
    final prev = lines(NavTrace.previousFileName);
    expect(prev.first['data'], {'total': 99});
    expect(File('${dir.path}/${NavTrace.fileName}').existsSync(), isFalse);
    expect(dir.listSync().length, 1); // never more than two
  });

  test('flushes on its own after 200 pending lines', () async {
    final trace = make();
    await trace.start();
    for (var i = 0; i < 200; i++) {
      trace.event('steps', {'total': i});
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // start + 199 events reached 200 pending lines → a flush was scheduled
    // without waiting for the 2 s timer; it takes everything pending (201).
    expect(lines(NavTrace.fileName).length, 201);
    await trace.stop();
  });

  test(
    'a directory that cannot be resolved leaves the trace stopped, never throws',
    () async {
      final trace = NavTrace(
        directory: () async => throw const FileSystemException('no'),
      );
      await trace.start();
      expect(trace.isRunning, isFalse);
      trace.fix(fix, const GateVerdict.accept());
      await trace.stop();
      expect(await trace.files(), isEmpty);
    },
  );

  test('instance is replaceable', () {
    final original = NavTrace.instance;
    final mine = make();
    NavTrace.instance = mine;
    expect(NavTrace.instance, same(mine));
    NavTrace.instance = original;
  });
}
