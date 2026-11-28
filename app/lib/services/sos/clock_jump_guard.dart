import 'dart:async';

import 'package:flutter/services.dart' show MethodChannel;

/// Reads the platform's "elapsed since boot, INCLUDING time asleep" clock.
/// Null when the platform has no such clock (tests, web, desktop).
typedef ElapsedSinceBootReader = Future<Duration?> Function();

const MethodChannel _bootClockChannel = MethodChannel(
  'ro.hiiko.app/ble_proximity',
);

/// Default native reader: method `elapsedSinceBootMs` of the BLE plugin.
///
/// - Android: `SystemClock.elapsedRealtime()` (counts deep sleep).
/// - iOS: `clock_gettime_nsec_np(CLOCK_MONOTONIC)`; on Darwin that clock keeps
///   counting while the device sleeps (clock_gettime(3)), unlike
///   `CLOCK_UPTIME_RAW` / `mach_absolute_time`.
Future<Duration?> nativeElapsedSinceBoot() async {
  try {
    final ms = await _bootClockChannel.invokeMethod<int>('elapsedSinceBootMs');
    return ms == null ? null : Duration(milliseconds: ms);
  } catch (_) {
    return null;
  }
}

/// Detects the phone's wall clock being set or corrected (NTP, manual change,
/// time-zone-free "network time" fixes) while the app runs.
///
/// The wall clock is paired with a monotonic clock that KEEPS COUNTING WHILE
/// THE DEVICE SLEEPS (see [nativeElapsedSinceBoot]). On every [check] the time
/// that passed on the wall clock is compared with the time that passed on that
/// clock; a difference above [threshold] is a jump. The caller then shifts
/// every locally stored timestamp by the jump, so a local age (`now - stamp`)
/// stays right across the correction.
///
/// A Dart `Stopwatch` must NOT be used for this: it stops while the phone
/// sleeps, so every sleep longer than [threshold] would look like a forward
/// jump and shift stored timestamps.
///
/// The native clock is asynchronous while [check] is synchronous: call
/// [refresh] (cheap) before the moments that matter (retry tick, resume,
/// stamping); [check] consumes the newest sample, once.
///
/// - Reboot: the elapsed clock restarts, so it goes BACKWARD between two
///   samples. The baseline is then renewed and nothing is corrected (the wall
///   clock can not be compared with a clock that restarted).
/// - Without the native clock (tests, other platforms) only a BACKWARD jump is
///   corrected, measured against a `Stopwatch` (which can only under-count,
///   never fake a backward jump); a forward jump is ignored, since sleep would
///   be indistinguishable from it.
///
/// The wall clock of a phone can be hours wrong: it must never be what decides
/// that an SOS is over. This guard is how local timestamps stay meaningful.
class ClockJumpGuard {
  /// [elapsedSinceBoot] is the asynchronous native reader (default: the BLE
  /// plugin channel). [monotonic] is a synchronous elapsed-including-sleep
  /// source (tests); when given it replaces the native reader.
  ClockJumpGuard({
    DateTime Function()? wallClock,
    Duration Function()? monotonic,
    ElapsedSinceBootReader? elapsedSinceBoot,
    this.threshold = const Duration(minutes: 2),
  }) : _wallClock = wallClock ?? DateTime.now,
       _syncElapsed = monotonic,
       _reader = monotonic != null
           ? null
           : (elapsedSinceBoot ?? nativeElapsedSinceBoot) {
    _watch.start();
    _lastWall = _wallClock().toUtc();
    _lastWatch = _watch.elapsed;
    final sync = _syncElapsed;
    if (sync != null) _lastElapsed = sync();
  }

  /// A wall-vs-monotonic difference above this is a jump.
  final Duration threshold;

  final DateTime Function() _wallClock;
  final Duration Function()? _syncElapsed;
  final ElapsedSinceBootReader? _reader;
  final Stopwatch _watch = Stopwatch();

  late DateTime _lastWall;
  late Duration _lastWatch;
  Duration? _lastElapsed;

  /// Newest native sample not yet consumed by [check].
  ({DateTime wall, Duration elapsed})? _pending;

  /// Null: not known yet; false: unavailable (fallback mode).
  bool? _nativeOk;

  /// Samples the native clock. Safe to call often; never throws.
  Future<void> refresh() async {
    final reader = _reader;
    if (reader == null) return;
    try {
      final elapsed = await reader();
      if (elapsed == null) {
        _nativeOk = false;
        return;
      }
      _pending = (wall: _wallClock().toUtc(), elapsed: elapsed);
      _nativeOk = true;
    } catch (_) {
      _nativeOk = false;
    }
  }

  /// Seconds the wall clock moved beyond real time since the previous check
  /// (positive: it jumped forward, negative: backward), or 0 when there was no
  /// jump. Each jump is reported exactly once: the baseline is renewed.
  int check() {
    final sync = _syncElapsed;
    if (sync != null) return _compare(_wallClock().toUtc(), sync());
    if (_nativeOk == true) {
      final p = _pending;
      if (p == null) return 0;
      _pending = null;
      return _compare(p.wall, p.elapsed);
    }
    return _fallbackCheck();
  }

  int _compare(DateTime wall, Duration elapsed) {
    final lastElapsed = _lastElapsed;
    final lastWall = _lastWall;
    _lastWall = wall;
    _lastElapsed = elapsed;
    _lastWatch = _watch.elapsed;
    if (lastElapsed == null) return 0; // first native sample: baseline only
    if (elapsed < lastElapsed) return 0; // reboot: nothing comparable
    final jump = wall.difference(lastWall) - (elapsed - lastElapsed);
    if (jump.abs() <= threshold) return 0;
    return jump.inSeconds;
  }

  int _fallbackCheck() {
    final wall = _wallClock().toUtc();
    final watch = _watch.elapsed;
    final jump = wall.difference(_lastWall) - (watch - _lastWatch);
    _lastWall = wall;
    _lastWatch = watch;
    // Only backward: a sleeping phone makes the stopwatch lag, which looks
    // like a forward jump but is not one.
    if (jump >= -threshold) return 0;
    return jump.inSeconds;
  }
}
