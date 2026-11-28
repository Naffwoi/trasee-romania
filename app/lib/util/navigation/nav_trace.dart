import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:hiiko/util/navigation/fix_plausibility_gate.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

/// Where the dot on the map came from (contract C-6).
enum DotSource { raw, filtered, snapped, fused, tether, coast, frozen }

/// Append-only JSON-lines field trace, so the next hike explains itself
/// (Wave F A5). See the plan for the line schema. Never throws.
class NavTrace {
  NavTrace({
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
    this.maxBytes = 5 * 1024 * 1024,
  }) : _directory = directory ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  /// Replaceable in tests (contract C-6).
  static NavTrace instance = NavTrace();

  static const String fileName = 'nav_trace.jsonl';
  static const String previousFileName = 'nav_trace.1.jsonl';

  /// A crash loses at most this much.
  static const Duration flushInterval = Duration(seconds: 2);
  static const int flushLines = 200;

  /// Dot throttle for repeated dots from the same source.
  static const Duration dotMinInterval = Duration(seconds: 1);
  static const double dotMinMoveM = 1.0;

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;
  final int maxBytes;

  Directory? _dir;
  bool _running = false;
  Timer? _timer;
  final List<String> _pending = <String>[];
  Future<void> _chain = Future<void>.value();

  DotSource? _lastDotSource;
  DateTime? _lastDotAt;
  double? _lastDotLat;
  double? _lastDotLon;

  bool get isRunning => _running;

  Future<void> start() async {
    if (_running) return;
    try {
      _dir ??= await _directory();
    } catch (_) {
      return;
    }
    _running = true;
    _lastDotSource = null;
    _write({'k': 'start'});
    _timer = Timer.periodic(flushInterval, (_) => unawaited(flush()));
  }

  Future<void> stop() async {
    if (!_running) return;
    _write({'k': 'stop'});
    _running = false;
    _timer?.cancel();
    _timer = null;
    await flush();
  }

  void fix(NavFix fix, GateVerdict verdict) {
    if (!_running) return;
    final line = <String, Object?>{
      'k': 'fix',
      'ft': fix.time.toUtc().toIso8601String(),
      'lat': _round(fix.lat, 6),
      'lon': _round(fix.lon, 6),
      'acc': _round(fix.accuracyM, 1),
      'spd': _round(fix.speedMps, 2),
      'crs': _round(fix.courseDeg, 1),
      'alt': _round(fix.altitudeM, 1),
      'ok': verdict.accepted,
    };
    final reason = verdict.reason;
    if (reason != null) line['why'] = reason.name;
    if (verdict.reanchored) line['re'] = true;
    _write(line);
  }

  void dot(DotSource source, double lat, double lon) {
    if (!_running || !lat.isFinite || !lon.isFinite) return;
    final now = _clock();
    final lastAt = _lastDotAt;
    if (source == _lastDotSource &&
        lastAt != null &&
        now.difference(lastAt) < dotMinInterval &&
        navDistanceM(_lastDotLat!, _lastDotLon!, lat, lon) < dotMinMoveM) {
      return;
    }
    _lastDotSource = source;
    _lastDotAt = now;
    _lastDotLat = lat;
    _lastDotLon = lon;
    _write({
      'k': 'dot',
      'src': source.name,
      'lat': _round(lat, 6),
      'lon': _round(lon, 6),
    });
  }

  void event(String type, [Map<String, Object?> data = const {}]) {
    if (!_running) return;
    _write({
      'k': 'ev',
      'type': type,
      'data': {for (final e in data.entries) e.key: _clean(e.value)},
    });
  }

  /// Current file first, then the previous one; only files that exist.
  Future<List<String>> files() async {
    try {
      final dir = _dir ??= await _directory();
      return [
        for (final name in const [fileName, previousFileName])
          if (File('${dir.path}/$name').existsSync()) '${dir.path}/$name',
      ];
    } catch (_) {
      return const <String>[];
    }
  }

  /// Appends the pending lines, then rotates if the file got too big.
  /// Serialised: concurrent calls run one after the other.
  Future<void> flush() {
    final next = _chain.then((_) => _flushNow());
    _chain = next.catchError((Object _) {});
    return _chain;
  }

  Future<void> _flushNow() async {
    final dir = _dir;
    if (dir == null || _pending.isEmpty) return;
    final text = '${_pending.join('\n')}\n';
    _pending.clear();
    try {
      final current = File('${dir.path}/$fileName');
      await current.writeAsString(text, mode: FileMode.append, flush: true);
      if (await current.length() > maxBytes) {
        final previous = File('${dir.path}/$previousFileName');
        if (await previous.exists()) await previous.delete();
        await current.rename(previous.path);
      }
    } catch (_) {
      // Diagnostics only: never surface file errors.
    }
  }

  void _write(Map<String, Object?> body) {
    final line = <String, Object?>{
      't': _clock().toUtc().toIso8601String(),
      ...body,
    };
    String encoded;
    try {
      encoded = jsonEncode(line);
    } catch (_) {
      return;
    }
    _pending.add(encoded);
    if (_pending.length >= flushLines) unawaited(flush());
  }

  static double? _round(double? v, int decimals) {
    if (v == null || !v.isFinite) return null;
    return double.parse(v.toStringAsFixed(decimals));
  }

  static Object? _clean(Object? v) {
    if (v == null || v is bool || v is String || v is int) return v;
    if (v is double) return v.isFinite ? v : null;
    if (v is num) return v;
    return v.toString();
  }
}
