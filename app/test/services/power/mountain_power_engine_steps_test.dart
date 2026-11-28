import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';

MountainMotionEvent _steps(int total, DateTime at) => MountainMotionEvent(
  kind: MountainMotionEventKind.steps,
  stepsTotal: total,
  at: at,
);

void main() {
  final t0 = DateTime.utc(2026, 11, 21, 9);

  test('no step events: counter getters are null/false', () {
    final engine = MountainPowerEngine(clock: () => t0);
    addTearDown(engine.dispose);
    expect(engine.hasStepCounter, isFalse);
    expect(engine.recentSteps(const Duration(seconds: 20)), isNull);
    expect(engine.stepsPerSecond, isNull);
    expect(engine.stepsTotal, isNull);
  });

  test('windows, cadence and counter restart offset', () {
    var now = t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);

    // 3 steps every 2 s for 30 s (1.5 steps/s).
    for (var s = 0; s <= 30; s += 2) {
      now = t0.add(Duration(seconds: s));
      engine.ingestMotionEvent(_steps(s ~/ 2 * 3, now));
    }
    expect(engine.hasStepCounter, isTrue);
    expect(engine.stepsTotal, 45);
    expect(engine.recentSteps(const Duration(seconds: 10)), 15);
    expect(engine.stepsPerSecond, closeTo(1.5, 1e-9));

    // Native listener restarted: raw totals start again at 0.
    now = t0.add(const Duration(seconds: 31));
    engine.ingestMotionEvent(_steps(0, now));
    engine.ingestMotionEvent(_steps(4, now));
    expect(engine.stepsTotal, 49);
    expect(
      engine.recentSteps(const Duration(seconds: 1)),
      greaterThanOrEqualTo(4),
    );
  });

  test('recentSteps retains at least 120 seconds of samples (G2 contract)', () {
    var now = t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);

    // 1 step/s for 150 s.
    for (var s = 0; s <= 150; s++) {
      now = t0.add(Duration(seconds: s));
      engine.ingestMotionEvent(_steps(s, now));
    }
    expect(engine.recentSteps(const Duration(seconds: 120)), 120);
    expect(engine.recentSteps(const Duration(seconds: 30)), 30);
    expect(engine.stepsPerSecond, closeTo(1.0, 1e-9));
  });

  test('cadence is null over a span shorter than 10 s', () {
    var now = t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);
    engine.ingestMotionEvent(_steps(0, now));
    now = t0.add(const Duration(seconds: 5));
    engine.ingestMotionEvent(_steps(8, now));
    expect(engine.stepsPerSecond, isNull);
    now = t0.add(const Duration(seconds: 10));
    expect(engine.stepsPerSecond, closeTo(0.8, 1e-9));
  });

  test(
    'with a counter: frozen exactly 15 s after the last step, '
    'GPS speed and motion samples do not unfreeze, 10 steps do',
    () {
      var now = t0;
      final engine = MountainPowerEngine(clock: () => now);
      addTearDown(engine.dispose);
      for (var s = 0; s <= 30; s += 2) {
        now = t0.add(Duration(seconds: s));
        engine.ingestMotionEvent(_steps(s ~/ 2 * 3, now));
      }
      expect(engine.isStatsFrozen, isFalse);

      now = t0.add(const Duration(seconds: 44));
      engine.evaluateTick();
      expect(engine.isStatsFrozen, isFalse);
      now = t0.add(const Duration(seconds: 45));
      engine.evaluateTick();
      expect(engine.isStatsFrozen, isTrue);

      // Multipath: fast "moving" GPS fix and a table bump.
      now = t0.add(const Duration(seconds: 50));
      engine.ingestGpsFix(lat: 47.0, lon: 9.0, speedMps: 1.5, accuracyM: 5);
      engine.ingestMotionEvent(
        const MountainMotionEvent(
          kind: MountainMotionEventKind.motionSample,
          stepBandVariance: 0.9,
          isMovingHardware: true,
        ),
      );
      expect(engine.isStatsFrozen, isTrue);

      // 12 steps arrive in one batch → moving at once.
      now = t0.add(const Duration(seconds: 60));
      engine.ingestMotionEvent(_steps(57, now));
      expect(engine.isStatsFrozen, isFalse);
      expect(engine.state, MountainPowerState.movingActive);
    },
  );

  test('baro and rot events are ignored by the engine', () {
    var now = t0;
    final states = <MountainPowerState>[];
    final engine = MountainPowerEngine(
      clock: () => now,
      onStateChanged: states.add,
    );
    addTearDown(engine.dispose);
    engine.ingestMotionEvent(
      MountainMotionEvent(
        kind: MountainMotionEventKind.baro,
        baroRelM: 2,
        at: now,
      ),
    );
    engine.ingestMotionEvent(
      MountainMotionEvent(
        kind: MountainMotionEventKind.rot,
        rotationMatrix: const [1, 0, 0, 0, 1, 0, 0, 0, 1],
        at: now,
      ),
    );
    now = t0.add(const Duration(minutes: 5));
    engine.evaluateTick();
    expect(states, isEmpty);
    expect(engine.hasStepCounter, isFalse);
  });
}
