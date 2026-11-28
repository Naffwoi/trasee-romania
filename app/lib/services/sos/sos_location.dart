import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:geolocator/geolocator.dart' as geo;
import 'package:hiiko/provider/foreground_position_stream_provider.dart';

/// Holds a live GPS subscription while the SOS dialog is open, so the dialog
/// shows a moving position and the send uses the freshest fix (live position,
/// else last known, else the fix the screen already had).
class SosLocationSession {
  SosLocationSession(
    ForegroundPositionStream foreground, {
    LocationMarkerPosition? seed,

    /// When [seed] was measured. Unknown (null) counts as the oldest.
    DateTime? seedAt,
    DateTime Function()? clock,
  }) : _foreground = foreground,
       _lastKnown = null,
       _clock = clock ?? DateTime.now,
       _liveAt = seedAt,
       _seedCandidate = seed == null
           ? null
           : SosFixCandidate(
               lat: seed.latitude,
               lon: seed.longitude,
               accuracy: seed.accuracy > 0 ? seed.accuracy : null,
               at: seedAt,
               isLive: false,
             ),
       live = ValueNotifier<LocationMarkerPosition?>(seed) {
    try {
      foreground.acquire();
      _acquired = true;
      _sub = foreground.replaying.listen((p) {
        if (p != null && !_disposed) {
          final now = _clock();
          _liveAt = now;
          _streamCandidate = SosFixCandidate(
            lat: p.latitude,
            lon: p.longitude,
            accuracy: p.accuracy > 0 ? p.accuracy : null,
            at: now,
            isLive: true,
          );
          liveStream.value = p;
          live.value = p;
        }
      }, onError: (Object _) {});
    } catch (_) {
      // No GPS receiver (tests, denied): the seed / last known still apply.
    }
  }

  /// Test seam: no GPS stream, injected last-known lookup.
  SosLocationSession.forTesting({
    LocationMarkerPosition? seed,
    DateTime? seedAt,
    required Future<geo.Position?> Function() lastKnown,
    DateTime Function()? clock,
  }) : _foreground = null,
       _lastKnown = lastKnown,
       _clock = clock ?? DateTime.now,
       _liveAt = seedAt,
       _seedCandidate = seed == null
           ? null
           : SosFixCandidate(
               lat: seed.latitude,
               lon: seed.longitude,
               accuracy: seed.accuracy > 0 ? seed.accuracy : null,
               at: seedAt,
               isLive: false,
             ),
       live = ValueNotifier<LocationMarkerPosition?>(seed);

  final ForegroundPositionStream? _foreground;
  final Future<geo.Position?> Function()? _lastKnown;
  final DateTime Function() _clock;
  DateTime? _liveAt;
  final SosFixCandidate? _seedCandidate;
  SosFixCandidate? _lastKnownCandidate;
  SosFixCandidate? _streamCandidate;
  final ValueNotifier<LocationMarkerPosition?> live;

  /// Only live GPS stream fixes (never seed or OS last-known cache).
  final ValueNotifier<LocationMarkerPosition?> liveStream =
      ValueNotifier<LocationMarkerPosition?>(null);
  StreamSubscription<LocationMarkerPosition?>? _sub;
  bool _acquired = false;
  bool _disposed = false;

  /// Replaces [live] with the OS cached fix when that one is newer than what
  /// the session holds (a seed from screen open, or nothing at all). A fix that
  /// arrived from the live stream is always newer than the OS cache.
  Future<void> seedFromLastKnown({
    Duration timeout = const Duration(milliseconds: 500),
  }) async {
    try {
      final lookup = _lastKnown ?? () => geo.Geolocator.getLastKnownPosition();
      final last = await lookup()
          .then<geo.Position?>((p) => p)
          .timeout(timeout, onTimeout: () => null);
      if (last == null || _disposed) return;
      _lastKnownCandidate = SosFixCandidate(
        lat: last.latitude,
        lon: last.longitude,
        accuracy: last.accuracy > 0 ? last.accuracy : null,
        ele: last.altitude != 0.0 ? last.altitude : null,
        at: last.timestamp,
        isLive: false,
      );
      final heldAt = _liveAt;
      final lastIsNewer =
          live.value == null ||
          heldAt == null ||
          last.timestamp.isAfter(heldAt);
      if (lastIsNewer) {
        _liveAt = last.timestamp;
        live.value = LocationMarkerPosition(
          latitude: last.latitude,
          longitude: last.longitude,
          accuracy: last.accuracy,
        );
      }
    } catch (e) {
      debugPrint('SosLocationSession: last known skipped — $e');
      // Never block opening SOS on platform/permission errors.
    }
  }

  /// Picks the freshest fix among live stream, OS last-known, and screen seed
  /// using [pickFreshestSosFix] (60 s staleness threshold).
  SosFixChoice? pickFreshest({
    DateTime? now,
    Duration staleAfter = const Duration(seconds: 60),
  }) {
    final candidates = <SosFixCandidate>[
      ?_streamCandidate,
      ?_lastKnownCandidate,
      ?_seedCandidate,
    ];
    return pickFreshestSosFix(
      candidates,
      now: now ?? _clock(),
      staleAfter: staleAfter,
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_sub?.cancel());
    if (_acquired) _foreground?.release();
    // [live] / [liveStream] are left to the GC: the dialog's exit animation
    // may still hold a listener on them after the sheet future completed.
  }
}

/// One position the SOS could be sent from.
class SosFixCandidate {
  const SosFixCandidate({
    required this.lat,
    required this.lon,
    this.accuracy,
    this.ele,
    this.at,
    this.isLive = false,
  });

  final double lat;
  final double lon;

  /// Horizontal accuracy in metres; null or <= 0 when unknown.
  final double? accuracy;
  final double? ele;

  /// When it was measured. Unknown (null) counts as the oldest.
  final DateTime? at;

  /// True for the GPS stream of this navigation session (not a cached fix).
  final bool isLive;
}

class SosFixChoice {
  const SosFixChoice(
    this.fix, {
    required this.isApproximate,
    this.isStale = false,
    this.age,
  });
  final SosFixCandidate fix;

  /// The dialog must say the position is approximate.
  final bool isApproximate;

  /// True when the chosen fix is not live and is older than `staleAfter` (or
  /// has an unknown timestamp).
  final bool isStale;

  /// Age of [fix] relative to `now`, or null when [fix.at] is unknown.
  final Duration? age;
}

/// The freshest of [candidates] by timestamp (unknown timestamps are oldest;
/// ties keep the earlier list entry, so list the live fix first). A fix is
/// approximate when its accuracy is unknown, or when it is not live and older
/// than [staleAfter]: an old navigation-start position is never reported as a
/// precise one.
SosFixChoice? pickFreshestSosFix(
  List<SosFixCandidate> candidates, {
  DateTime? now,
  Duration staleAfter = const Duration(seconds: 60),
}) {
  SosFixCandidate? best;
  for (final c in candidates) {
    if (best == null) {
      best = c;
      continue;
    }
    final a = best.at;
    final b = c.at;
    if (b != null && (a == null || b.isAfter(a))) best = c;
  }
  if (best == null) return null;
  final clock = now ?? DateTime.now();
  final rawAge = best.at == null ? null : clock.difference(best.at!);
  final age = rawAge == null
      ? null
      : (rawAge.isNegative ? Duration.zero : rawAge);
  final stale = !best.isLive && (age == null || age > staleAfter);
  final unknownAccuracy = best.accuracy == null || best.accuracy! <= 0;
  return SosFixChoice(
    best,
    isApproximate: unknownAccuracy || stale,
    isStale: stale,
    age: best.isLive ? Duration.zero : age,
  );
}
