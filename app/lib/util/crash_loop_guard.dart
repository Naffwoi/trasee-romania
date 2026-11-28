/// Breaks relaunch crash loops (Wave F E0b, contract C-7).
///
/// Every start is appended to `<app documents>/launches.json` (last 5) with
/// how long it stayed alive. Two previous launches in a row that died before
/// 30 s without going to background → safe start: navigation restores the
/// session but opens without follow camera and terrain overlays.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/util/crash_log.dart';
import 'package:hiiko/util/io/atomic_write.dart';

const String kLaunchesFileName = 'launches.json';
const Duration kCrashLoopAliveThreshold = Duration(seconds: 30);
const Duration kSafeStartClearAfter = Duration(minutes: 2);
const int kLaunchHistoryMax = 5;
const int kShortLaunchesForSafeStart = 2;

class LaunchRecord {
  const LaunchRecord({required this.at, this.aliveS = 0, this.bg = false});

  final DateTime at;
  final int aliveS;
  final bool bg;

  bool get isShort => aliveS < kCrashLoopAliveThreshold.inSeconds && !bg;

  LaunchRecord copyWith({int? aliveS, bool? bg}) =>
      LaunchRecord(at: at, aliveS: aliveS ?? this.aliveS, bg: bg ?? this.bg);

  Map<String, Object?> toJson() => <String, Object?>{
    'at': at.toUtc().toIso8601String(),
    'aliveS': aliveS,
    'bg': bg,
  };

  /// Null for anything that is not a well-formed record.
  static LaunchRecord? tryParse(Object? json) {
    if (json is! Map) return null;
    final at = json['at'];
    final alive = json['aliveS'];
    final bg = json['bg'];
    if (at is! String || alive is! int || alive < 0) return null;
    final parsed = DateTime.tryParse(at);
    if (parsed == null) return null;
    return LaunchRecord(at: parsed, aliveS: alive, bg: bg is bool && bg);
  }
}

class CrashLoopGuard {
  CrashLoopGuard({
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
  }) : _directory = directory ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  /// Replaceable in tests.
  static CrashLoopGuard instance = CrashLoopGuard();

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;

  final ValueNotifier<bool> _safeStart = ValueNotifier<bool>(false);
  List<LaunchRecord> _history = <LaunchRecord>[];
  int _consecutiveShort = 0;
  bool _launched = false;
  File? _file;
  Timer? _aliveTimer;
  Timer? _clearTimer;

  /// True when the two previous launches both died before 30 s.
  bool get isSafeStart => _safeStart.value;

  /// Number of launches in a row that died before 30 s (0, 1, 2…).
  int get consecutiveShortLaunches => _consecutiveShort;

  /// Turns false after 2 min alive or [markSessionCleared].
  ValueListenable<bool> get safeStartListenable => _safeStart;

  /// Call once at start, before runApp. Records the launch and decides.
  Future<void> onLaunch({bool startTimers = true}) async {
    if (_launched) return;
    _launched = true;
    try {
      final dir = await _directory();
      final file = File(p.join(dir.path, kLaunchesFileName));
      _file = file;
      final previous = await _read(file);
      var count = 0;
      for (final r in previous.reversed) {
        if (!r.isShort) break;
        count++;
      }
      _consecutiveShort = count;
      _safeStart.value = count >= kShortLaunchesForSafeStart;
      _history = <LaunchRecord>[...previous, LaunchRecord(at: _clock())];
      if (_history.length > kLaunchHistoryMax) {
        _history = _history.sublist(_history.length - kLaunchHistoryMax);
      }
      await _write();
      if (_safeStart.value) {
        CrashLog.instance.record(
          'note',
          'safe start',
          data: <String, Object?>{'shortLaunches': count},
        );
      }
    } catch (_) {
      _safeStart.value = false;
    }
    if (startTimers) {
      _aliveTimer = Timer(
        kCrashLoopAliveThreshold,
        () => unawaited(markAlive(kCrashLoopAliveThreshold)),
      );
      _clearTimer = Timer(
        kSafeStartClearAfter,
        () => unawaited(markAlive(kSafeStartClearAfter)),
      );
    }
  }

  /// Records that the current launch has been alive for [alive].
  Future<void> markAlive(Duration alive) async {
    try {
      if (_history.isNotEmpty) {
        final last = _history.last;
        _history[_history.length - 1] = last.copyWith(
          aliveS: math.max(last.aliveS, alive.inSeconds),
        );
      }
      if (alive >= kSafeStartClearAfter) _safeStart.value = false;
      await _write();
    } catch (_) {}
  }

  /// The current launch went to background: it no longer counts as a crash.
  Future<void> markBackgrounded() async {
    try {
      if (_history.isEmpty || _history.last.bg) return;
      _history[_history.length - 1] = _history.last.copyWith(bg: true);
      await _write();
    } catch (_) {}
  }

  /// The user answered „Nu” to the restore prompt (C7). The caller deletes
  /// the saved session; this only resets the launch history so the next
  /// start is normal.
  Future<void> markSessionCleared() async {
    try {
      _consecutiveShort = 0;
      _safeStart.value = false;
      _history = _history.isEmpty
          ? <LaunchRecord>[]
          : <LaunchRecord>[_history.last];
      await _write();
    } catch (_) {}
  }

  Future<String> filePath() async {
    final file = _file;
    if (file != null) return file.path;
    return p.join((await _directory()).path, kLaunchesFileName);
  }

  void dispose() {
    _aliveTimer?.cancel();
    _clearTimer?.cancel();
  }

  Future<List<LaunchRecord>> _read(File file) async {
    if (!await file.exists()) return <LaunchRecord>[];
    try {
      final json = jsonDecode(await file.readAsString());
      final list = json is Map ? json['launches'] : null;
      if (list is! List) throw const FormatException('launches');
      return <LaunchRecord>[for (final e in list) ?LaunchRecord.tryParse(e)];
    } catch (_) {
      try {
        await file.delete();
      } catch (_) {}
      return <LaunchRecord>[];
    }
  }

  Future<void> _write() async {
    final file = _file;
    if (file == null) return;
    await atomicWriteString(
      file,
      jsonEncode(<String, Object?>{
        'launches': [for (final r in _history) r.toJson()],
        'safeStart': _safeStart.value,
      }),
    );
  }
}
