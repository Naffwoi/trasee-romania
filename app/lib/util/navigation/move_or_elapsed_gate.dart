import 'package:maplibre/maplibre.dart' as ml;

/// Movement-and-time throttle gate for GPS-driven periodic actions (off-trail
/// reroutes, rescue routes, SOS updates, BLE group broadcasts).
///
/// Supports three firing modes:
/// - **OR** (`requireBoth: false`, default): fires on first observation or when
///   distance moved >= [minDistanceMeters] OR elapsed time >= [minElapsed].
/// - **AND** (`requireBoth: true`): fires on first observation or when distance
///   moved >= [minDistanceMeters] AND elapsed time >= [minElapsed].
/// - **Hybrid** (`requireBoth: true` + [maxElapsed] or `maxElapsedOverride`):
///   also fires whenever elapsed time >= `maxElapsed`, even while stationary.
class MoveOrElapsedGate {
  MoveOrElapsedGate({
    required this.minDistanceMeters,
    required this.minElapsed,
    this.requireBoth = false,
    this.maxElapsed,
  });

  final double minDistanceMeters;
  final Duration minElapsed;
  final bool requireBoth;
  final Duration? maxElapsed;

  ml.Geographic? _lastPosition;
  DateTime? _lastAt;

  ml.Geographic? get lastPosition => _lastPosition;
  DateTime? get lastAt => _lastAt;

  bool shouldFire(
    ml.Geographic position,
    DateTime now, {
    Duration? minElapsedOverride,
    Duration? maxElapsedOverride,
  }) {
    final prevPos = _lastPosition;
    final prevAt = _lastAt;
    if (prevPos == null || prevAt == null) return true;

    final elapsed = now.difference(prevAt);
    final effectiveMax = maxElapsedOverride ?? maxElapsed;
    if (effectiveMax != null && elapsed >= effectiveMax) {
      return true;
    }

    final movedM = ml.SphericalGreatCircle(prevPos).distanceTo(position);
    final effectiveMinElapsed = minElapsedOverride ?? minElapsed;
    final movedEnough = movedM >= minDistanceMeters;
    final elapsedEnough = elapsed >= effectiveMinElapsed;
    return requireBoth
        ? (movedEnough && elapsedEnough)
        : (movedEnough || elapsedEnough);
  }

  void record(ml.Geographic position, DateTime now) {
    _lastPosition = position;
    _lastAt = now;
  }

  void recordTimestampOnly(DateTime now) {
    _lastAt = now;
  }

  bool checkAndRecord(
    ml.Geographic position,
    DateTime now, {
    Duration? minElapsedOverride,
    Duration? maxElapsedOverride,
  }) {
    if (!shouldFire(
      position,
      now,
      minElapsedOverride: minElapsedOverride,
      maxElapsedOverride: maxElapsedOverride,
    )) {
      return false;
    }
    record(position, now);
    return true;
  }

  void reset() {
    _lastPosition = null;
    _lastAt = null;
  }
}
