import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/navigation/move_or_elapsed_gate.dart';

void main() {
  const origin = ml.Geographic(lat: 45.4457, lon: 25.4563);
  // ~111 m north per 0.001 deg lat -> ~22 m north for +0.0002 deg lat.
  const moved22m = ml.Geographic(lat: 45.4459, lon: 25.4563);
  // ~5.5 m north for +0.00005 deg lat.
  const moved5m = ml.Geographic(lat: 45.44575, lon: 25.4563);

  group('MoveOrElapsedGate', () {
    test('OR mode fires on first fix, then on distance OR elapsed', () {
      final gate = MoveOrElapsedGate(
        minDistanceMeters: 20.0,
        minElapsed: const Duration(seconds: 10),
      );
      final t0 = DateTime.utc(2026, 11, 19, 10, 0, 0);

      expect(gate.checkAndRecord(origin, t0), isTrue);
      expect(gate.lastPosition, origin);
      expect(gate.lastAt, t0);

      // Too close and too soon -> suppressed.
      expect(
        gate.checkAndRecord(moved5m, t0.add(const Duration(seconds: 5))),
        isFalse,
      );

      // Moved >= 20m -> fires even before 10s.
      expect(
        gate.checkAndRecord(moved22m, t0.add(const Duration(seconds: 6))),
        isTrue,
      );

      // Stationary for >= 10s -> fires on elapsed.
      expect(
        gate.checkAndRecord(moved22m, t0.add(const Duration(seconds: 16))),
        isTrue,
      );

      // Reset clears history so next call fires immediately.
      gate.reset();
      expect(gate.lastPosition, isNull);
      expect(
        gate.shouldFire(moved22m, t0.add(const Duration(seconds: 16))),
        isTrue,
      );
    });

    test('AND mode requires both distance and elapsed, with optional maxElapsed override', () {
      final gate = MoveOrElapsedGate(
        minDistanceMeters: 5.0,
        minElapsed: const Duration(seconds: 3),
        requireBoth: true,
      );
      final t0 = DateTime.utc(2026, 11, 19, 10, 0, 0);

      expect(gate.checkAndRecord(origin, t0), isTrue);

      // Moved >= 5m but only 1s elapsed -> suppressed.
      expect(
        gate.checkAndRecord(
          moved22m,
          t0.add(const Duration(seconds: 1)),
          maxElapsedOverride: const Duration(seconds: 15),
        ),
        isFalse,
      );

      // 4s elapsed but stationary (0m) -> suppressed while < maxElapsed.
      expect(
        gate.checkAndRecord(
          origin,
          t0.add(const Duration(seconds: 4)),
          maxElapsedOverride: const Duration(seconds: 15),
        ),
        isFalse,
      );

      // 15s elapsed while stationary -> fires via maxElapsedOverride.
      expect(
        gate.checkAndRecord(
          origin,
          t0.add(const Duration(seconds: 15)),
          maxElapsedOverride: const Duration(seconds: 15),
        ),
        isTrue,
      );

      // Moved >= 5m AND >= 3s elapsed -> fires.
      expect(
        gate.checkAndRecord(
          moved22m,
          t0.add(const Duration(seconds: 18)),
          maxElapsedOverride: const Duration(seconds: 120),
        ),
        isTrue,
      );
    });
  });
}
