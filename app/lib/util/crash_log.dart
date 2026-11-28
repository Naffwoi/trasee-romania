/// On-device crash log (Wave F E1, DF-6): uncaught Flutter/Dart/isolate
/// errors, lifecycle changes, skipped bad camera values and notes, one JSON
/// object per line in `<app documents>/crash_log.jsonl`, last 200 entries.
/// Nothing is uploaded; the user shares the file from Despre.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show ErrorCallback, PlatformDispatcher;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/util/crash_loop_guard.dart';

const String kCrashLogFileName = 'crash_log.jsonl';
const String kCrashLogForegroundFlagName = 'crash_log.foreground';
const String kErrorLogBundleName = 'error-log.zip';
const int kCrashLogMaxEntries = 200;
const int kCrashLogTrimEvery = 50;
const int kCrashLogMaxMessageChars = 2000;
const int kCrashLogMaxStackChars = 4000;
const Duration kCrashLogDuplicateWindow = Duration(seconds: 2);

class CrashLog {
  CrashLog({
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
    this.maxEntries = kCrashLogMaxEntries,
  }) : _directory = directory ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  /// Replaceable in tests.
  static CrashLog instance = CrashLog();

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;
  final int maxEntries;

  File? _file;
  File? _foregroundFlag;
  final List<String> _pending = <String>[];
  int _appendsSinceTrim = 0;
  bool? _previousRunEndedCleanly;
  Future<void>? _initFuture;
  String? _lastErrorText;
  DateTime? _lastErrorAt;

  /// Null until [init] completed (or when the directory is unavailable).
  bool? get previousRunEndedCleanly => _previousRunEndedCleanly;

  /// Resolves the directory, trims the file and flushes early records.
  Future<void> init() => _initFuture ??= _init();

  Future<void> _init() async {
    try {
      final dir = await _directory();
      final file = File(p.join(dir.path, kCrashLogFileName));
      final flag = File(p.join(dir.path, kCrashLogForegroundFlagName));
      _previousRunEndedCleanly = !flag.existsSync();
      _file = file;
      _foregroundFlag = flag;
      _trimSync();
      final early = List<String>.of(_pending);
      _pending.clear();
      for (final line in early) {
        _appendSync(line);
      }
    } catch (_) {
      // No directory: records stay in memory (bounded) and are lost.
    }
  }

  /// Appends one JSON line; never throws.
  void record(
    String kind,
    String message, {
    Map<String, Object?> data = const <String, Object?>{},
  }) {
    try {
      final line = jsonEncode(<String, Object?>{
        't': _clock().toUtc().toIso8601String(),
        'kind': kind,
        'msg': _clip(message, kCrashLogMaxMessageChars),
        if (data.isNotEmpty) 'data': _jsonSafe(data),
      });
      if (_file == null) {
        if (_pending.length < maxEntries) _pending.add(line);
        return;
      }
      _appendSync(line);
    } catch (_) {}
  }

  /// True when [text] repeats the previous error within
  /// [kCrashLogDuplicateWindow] (the same uncaught error reaches both the
  /// platform dispatcher and the isolate error listener).
  bool _isDuplicateError(String text) {
    final now = _clock();
    final dup =
        _lastErrorText == text &&
        _lastErrorAt != null &&
        now.difference(_lastErrorAt!) < kCrashLogDuplicateWindow;
    _lastErrorText = text;
    _lastErrorAt = now;
    return dup;
  }

  /// Creates the foreground flag while the app is on screen, removes it when
  /// it leaves. Never throws.
  void markForeground(bool foreground) {
    final flag = _foregroundFlag;
    if (flag == null) return;
    try {
      if (foreground) {
        if (!flag.existsSync()) flag.writeAsStringSync('1', flush: true);
      } else if (flag.existsSync()) {
        flag.deleteSync();
      }
    } catch (_) {}
  }

  /// Path of `crash_log.jsonl`, trimmed to the last [maxEntries] lines.
  Future<String> filePath() async {
    await init();
    try {
      _trimSync();
    } catch (_) {}
    final file = _file;
    if (file != null) return file.path;
    return p.join((await _directory()).path, kCrashLogFileName);
  }

  void _appendSync(String line) {
    final file = _file!;
    file.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    _appendsSinceTrim++;
    if (_appendsSinceTrim >= kCrashLogTrimEvery) _trimSync();
  }

  void _trimSync() {
    _appendsSinceTrim = 0;
    final file = _file;
    if (file == null || !file.existsSync()) return;
    List<String> lines;
    try {
      lines = file
          .readAsLinesSync()
          .where((l) => l.trim().isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      file.deleteSync();
      return;
    }
    if (lines.length <= maxEntries) return;
    final kept = lines.sublist(lines.length - maxEntries);
    final tmp = File('${file.path}.tmp');
    tmp.writeAsStringSync('${kept.join('\n')}\n', flush: true);
    tmp.renameSync(file.path);
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';

  static Object? _jsonSafe(Object? v) {
    if (v == null || v is bool || v is String || v is int) return v;
    if (v is double) return v.isFinite ? v : v.toString();
    if (v is num) return v.toDouble().isFinite ? v : v.toString();
    if (v is Map) {
      return <String, Object?>{
        for (final e in v.entries) '${e.key}': _jsonSafe(e.value),
      };
    }
    if (v is Iterable) return <Object?>[for (final e in v) _jsonSafe(e)];
    return _clip(v.toString(), kCrashLogMaxMessageChars);
  }
}

bool _installed = false;
FlutterExceptionHandler? _previousFlutterHandler;
ErrorCallback? _previousPlatformHandler;
RawReceivePort? _isolateErrorPort;
AppLifecycleListener? _lifecycleListener;

/// Installs the error hooks and the lifecycle recorder, then writes a
/// `start` line. Call right after `WidgetsFlutterBinding.ensureInitialized()`.
Future<void> installCrashLogging() async {
  if (_installed) return;
  _installed = true;
  final log = CrashLog.instance;
  await log.init();

  _previousFlutterHandler = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    CrashLog.instance.record(
      'flutter_error',
      details.exceptionAsString(),
      data: <String, Object?>{
        'library': details.library,
        'context': details.context?.toString(),
        'stack': CrashLog._clip(
          details.stack?.toString() ?? '',
          kCrashLogMaxStackChars,
        ),
      },
    );
    final previous = _previousFlutterHandler;
    if (previous != null) {
      previous(details);
    } else {
      FlutterError.presentError(details);
    }
  };

  _previousPlatformHandler = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    final text = '$error';
    final current = CrashLog.instance;
    if (!current._isDuplicateError(text)) {
      current.record(
        'dart_error',
        text,
        data: <String, Object?>{
          'stack': CrashLog._clip(stack.toString(), kCrashLogMaxStackChars),
        },
      );
    }
    return _previousPlatformHandler?.call(error, stack) ?? false;
  };

  _isolateErrorPort = RawReceivePort((Object? pair) {
    if (pair is! List || pair.isEmpty) return;
    final text = '${pair.first}';
    final current = CrashLog.instance;
    if (current._isDuplicateError(text)) return;
    current.record(
      'isolate_error',
      text,
      data: <String, Object?>{
        'stack': CrashLog._clip(
          pair.length > 1 ? '${pair[1]}' : '',
          kCrashLogMaxStackChars,
        ),
      },
    );
  });
  Isolate.current.addErrorListener(_isolateErrorPort!.sendPort);

  _lifecycleListener = AppLifecycleListener(
    onStateChange: (AppLifecycleState state) {
      final current = CrashLog.instance;
      current.record('lifecycle', state.name);
      switch (state) {
        case AppLifecycleState.resumed:
          current.markForeground(true);
        case AppLifecycleState.paused:
        case AppLifecycleState.hidden:
        case AppLifecycleState.detached:
          current.markForeground(false);
          CrashLoopGuard.instance.markBackgrounded().ignore();
        case AppLifecycleState.inactive:
          break;
      }
    },
  );
  log.markForeground(true);

  var version = '?';
  try {
    final info = await PackageInfo.fromPlatform();
    version = info.buildNumber.isEmpty
        ? info.version
        : '${info.version} (${info.buildNumber})';
  } catch (_) {}
  log.record(
    'start',
    'app started',
    data: <String, Object?>{
      'version': version,
      'previousRunEndedCleanly': log.previousRunEndedCleanly,
      'os': defaultTargetPlatform.name,
    },
  );
}

/// Restores the previous handlers. Tests only.
@visibleForTesting
void resetCrashLoggingForTest() {
  if (!_installed) return;
  _installed = false;
  FlutterError.onError = _previousFlutterHandler;
  PlatformDispatcher.instance.onError = _previousPlatformHandler;
  final port = _isolateErrorPort;
  if (port != null) {
    Isolate.current.removeErrorListener(port.sendPort);
    port.close();
  }
  _isolateErrorPort = null;
  _lifecycleListener?.dispose();
  _lifecycleListener = null;
}

/// Zips `crash_log.jsonl` plus every existing file in [extraPaths]
/// (launches.json, nav trace files) into `<temp>/error-log.zip`.
/// Missing extra files are skipped.
Future<File> buildErrorLogBundle({
  List<String> extraPaths = const <String>[],
  Future<Directory> Function()? outDir,
}) async {
  final logPath = await CrashLog.instance.filePath();
  final archive = Archive();
  final seen = <String>{};
  for (final path in <String>[logPath, ...extraPaths]) {
    if (!seen.add(path)) continue;
    final file = File(path);
    if (!file.existsSync()) continue;
    archive.addFile(
      ArchiveFile.bytes(p.basename(path), await file.readAsBytes()),
    );
  }
  final bytes = ZipEncoder().encodeBytes(archive);
  final dir = await (outDir ?? getTemporaryDirectory)();
  final out = File(p.join(dir.path, kErrorLogBundleName));
  await out.writeAsBytes(bytes, flush: true);
  return out;
}
