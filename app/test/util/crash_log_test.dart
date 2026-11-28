import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:hiiko/util/crash_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  var now = DateTime.utc(2026, 11, 21, 9, 31);

  CrashLog newLog() => CrashLog(
    directory: () async => dir,
    clock: () => now,
  );

  List<Map<String, dynamic>> readLines() {
    final f = File('${dir.path}/crash_log.jsonl');
    if (!f.existsSync()) return const [];
    return f
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('crash_log_test');
    now = DateTime.utc(2026, 11, 21, 9, 31);
  });

  tearDown(() {
    resetCrashLoggingForTest();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('record writes one JSON line with time, kind, msg and data', () async {
    final log = newLog();
    await log.init();
    log.record('note', 'hello', data: {'a': 1, 'b': 'x'});
    final lines = readLines();
    expect(lines, hasLength(1));
    expect(lines.single['t'], '2026-11-21T09:31:00.000Z');
    expect(lines.single['kind'], 'note');
    expect(lines.single['msg'], 'hello');
    expect(lines.single['data'], {'a': 1, 'b': 'x'});
  });

  test('non-finite numbers in data are written as strings', () async {
    final log = newLog();
    await log.init();
    log.record(
      'bad_camera',
      'move skipped',
      data: {
        'lat': double.nan,
        'lon': double.infinity,
        'zoom': double.negativeInfinity,
        'nested': {'v': double.nan},
        'list': [1.5, double.nan],
      },
    );
    final data = readLines().single['data'] as Map<String, dynamic>;
    expect(data['lat'], 'NaN');
    expect(data['lon'], 'Infinity');
    expect(data['zoom'], '-Infinity');
    expect((data['nested'] as Map)['v'], 'NaN');
    expect(data['list'], [1.5, 'NaN']);
  });

  test('keeps only the last 200 entries', () async {
    final log = newLog();
    await log.init();
    for (var i = 0; i < 250; i++) {
      log.record('note', 'n$i');
    }
    final lines = readLines();
    expect(lines, hasLength(200));
    expect(lines.first['msg'], 'n50');
    expect(lines.last['msg'], 'n249');
  });

  test('records made before init are flushed by init', () async {
    final log = newLog();
    log.record('note', 'early');
    expect(File('${dir.path}/crash_log.jsonl').existsSync(), isFalse);
    await log.init();
    expect(readLines().single['msg'], 'early');
  });

  test('a foreground flag left by the previous run means unclean exit', () async {
    File('${dir.path}/crash_log.foreground').writeAsStringSync('1');
    final log = newLog();
    await log.init();
    expect(log.previousRunEndedCleanly, isFalse);
  });

  test('no foreground flag means the previous run ended cleanly', () async {
    final log = newLog();
    await log.init();
    expect(log.previousRunEndedCleanly, isTrue);
    log.markForeground(true);
    expect(File('${dir.path}/crash_log.foreground').existsSync(), isTrue);
    log.markForeground(false);
    expect(File('${dir.path}/crash_log.foreground').existsSync(), isFalse);
  });

  test('record never throws when the directory cannot be resolved', () async {
    final log = CrashLog(directory: () async => throw StateError('no dir'));
    await log.init();
    expect(() => log.record('note', 'x'), returnsNormally);
  });

  test('installCrashLogging routes FlutterError and writes a start line', () async {
    PackageInfo.setMockInitialValues(
      appName: 'app',
      packageName: 'pkg',
      version: '0.2.1',
      buildNumber: '33',
      buildSignature: '',
    );
    final log = newLog();
    CrashLog.instance = log;
    await installCrashLogging();
    FlutterError.reportError(
      FlutterErrorDetails(exception: StateError('boom'), library: 'test'),
    );
    final kinds = readLines().map((l) => l['kind']).toList();
    expect(kinds, contains('start'));
    expect(kinds, contains('flutter_error'));
    final start = readLines().firstWhere((l) => l['kind'] == 'start');
    expect((start['data'] as Map)['version'], '0.2.1 (33)');
    expect((start['data'] as Map)['previousRunEndedCleanly'], isTrue);
  });

  test('buildErrorLogBundle zips the log and the extra files', () async {
    final log = newLog();
    CrashLog.instance = log;
    await log.init();
    log.record('note', 'in zip');
    final extra = File('${dir.path}/launches.json')..writeAsStringSync('{}');
    final missing = '${dir.path}/nav_trace.jsonl';
    final out = Directory('${dir.path}/out')..createSync();
    final zip = await buildErrorLogBundle(
      extraPaths: [extra.path, missing],
      outDir: () async => out,
    );
    final archive = ZipDecoder().decodeBytes(zip.readAsBytesSync());
    expect(archive.files.map((f) => f.name).toSet(), {
      'crash_log.jsonl',
      'launches.json',
    });
  });
}
