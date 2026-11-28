import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 9);

MountainMotionEvent _steps(int total, DateTime at) => MountainMotionEvent(
  kind: MountainMotionEventKind.steps,
  stepsTotal: total,
  at: at,
);

const _still = MountainMotionEvent(
  kind: MountainMotionEventKind.motionSample,
  stepBandVariance: 0.002,
  isMovingHardware: false,
);
const _moving = MountainMotionEvent(
  kind: MountainMotionEventKind.motionSample,
  stepBandVariance: 0.85,
  isMovingHardware: true,
);

void _fix(
  MountainPowerEngine e,
  double east,
  double north, {
  double speed = 0,
  double acc = 8,
  bool accepted = true,
}) => e.ingestGpsFix(
  lat: _frame.lat(north),
  lon: _frame.lon(east),
  speedMps: speed,
  accuracyM: acc,
  accepted: accepted,
);

void main() {
  test(
    'with a counter: 25 min of GPS jitter and 0 steps stays asleep; the '
    'GPS check runs 10 min into sleep, then every 2 min; 12 steps wake it',
    () {
      var now = _t0;
      final tiers = <MountainGpsTier>[];
      final checks = <DateTime>[];
      final engine = MountainPowerEngine(
        clock: () => now,
        onGpsTierChanged: tiers.add,
        onGpsCheckRequested: () => checks.add(now),
      );
      addTearDown(engine.dispose);
      engine.ingestMotionEvent(_steps(0, now));

      final r = math.Random(1);
      for (var s = 1; s <= 1500; s++) {
        now = _t0.add(Duration(seconds: s));
        final jump = s % 30 == 0;
        _fix(
          engine,
          jump ? 200 : 10 * (r.nextDouble() - 0.5),
          jump ? 50 : 10 * (r.nextDouble() - 0.5),
          speed: 1.5 * r.nextDouble(),
          acc: 9,
          accepted: s % 3 != 0,
        );
        engine.ingestMotionEvent(_moving); // table bumps: ignored with a counter
        engine.evaluateTick();
      }
      expect(engine.state, MountainPowerState.stationaryCabanaSleep);
      expect(tiers, [MountainGpsTier.stationarySleep]);
      expect(checks, hasLength(7));
      expect(checks.first, _t0.add(const Duration(seconds: 690)));
      expect(checks[1], _t0.add(const Duration(seconds: 810)));

      now = _t0.add(const Duration(seconds: 1501));
      engine.ingestMotionEvent(_steps(12, now));
      expect(engine.state, MountainPowerState.movingActive);
      expect(engine.isStatsFrozen, isFalse);
      expect(tiers.last, MountainGpsTier.foreground3m);
    },
  );

  test(
    'onStatsFrozenChanged: true exactly 15 s after the last step, false on '
    'the next 10 steps',
    () {
      var now = _t0;
      final frozen = <bool>[];
      final engine = MountainPowerEngine(
        clock: () => now,
        onStatsFrozenChanged: frozen.add,
      );
      addTearDown(engine.dispose);
      for (var s = 0; s <= 30; s += 2) {
        now = _t0.add(Duration(seconds: s));
        engine.ingestMotionEvent(_steps(s ~/ 2 * 3, now));
      }
      for (var s = 31; s <= 44; s++) {
        now = _t0.add(Duration(seconds: s));
        engine.evaluateTick();
      }
      expect(frozen, isEmpty);
      now = _t0.add(const Duration(seconds: 45));
      engine.evaluateTick();
      expect(frozen, [true]);
      now = _t0.add(const Duration(seconds: 60));
      engine.ingestMotionEvent(_steps(57, now));
      expect(frozen, [true, false]);
    },
  );

  group('without a counter', () {
    MountainPowerEngine stillEngine(void Function(DateTime) setNow) {
      final engine = MountainPowerEngine(clock: () => _clockNow);
      setNow(_t0);
      _fix(engine, 0, 0, speed: 1.3, acc: 6);
      setNow(_t0.add(const Duration(seconds: 20)));
      engine.ingestMotionEvent(_still);
      _fix(engine, 0, 0, speed: 0.05, acc: 7);
      return engine;
    }

    test(
      'rejected fixes and poor-accuracy speed do not wake; 3 consistent '
      'displaced fixes do',
      () {
        final engine = stillEngine((t) => _clockNow = t);
        addTearDown(engine.dispose);
        expect(engine.isStatsFrozen, isTrue);

        _clockNow = _t0.add(const Duration(seconds: 21));
        _fix(engine, 0, 0, speed: 1.0, acc: 25);
        _clockNow = _t0.add(const Duration(seconds: 22));
        _fix(engine, 300, 0, speed: 1.2, acc: 8, accepted: false);
        _clockNow = _t0.add(const Duration(seconds: 23));
        _fix(engine, 40, 0);
        _clockNow = _t0.add(const Duration(seconds: 24));
        _fix(engine, 42, 0);
        expect(engine.isStatsFrozen, isTrue);
        _clockNow = _t0.add(const Duration(seconds: 25));
        _fix(engine, 44, 0);
        expect(engine.isStatsFrozen, isFalse);
      },
    );

    test('displaced fixes that disagree with each other never wake', () {
      final engine = stillEngine((t) => _clockNow = t);
      addTearDown(engine.dispose);
      for (var i = 0; i < 20; i++) {
        _clockNow = _t0.add(Duration(seconds: 21 + i));
        _fix(engine, i.isEven ? 40 : -40, 0);
      }
      expect(engine.isStatsFrozen, isTrue);
    });

    test('motion samples must say "moving" for 20 s to wake', () {
      final engine = stillEngine((t) => _clockNow = t);
      addTearDown(engine.dispose);
      _clockNow = _t0.add(const Duration(seconds: 30));
      engine.ingestMotionEvent(_moving);
      _clockNow = _t0.add(const Duration(seconds: 49));
      engine.evaluateTick();
      expect(engine.isStatsFrozen, isTrue);
      _clockNow = _t0.add(const Duration(seconds: 50));
      engine.evaluateTick();
      expect(engine.isStatsFrozen, isFalse);
    });
  });

  test('cycling: no step counter, vehicle while not standing', () {
    var now = _t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);
    engine.ingestMotionEvent(_steps(0, now));
    expect(engine.hasStepCounter, isTrue);
    engine.setCycling(true);
    expect(engine.hasStepCounter, isFalse);
    expect(engine.recentSteps(const Duration(seconds: 20)), isNull);
    expect(engine.stepsPerSecond, isNull);
    _fix(engine, 0, 0, speed: 5, acc: 5);
    expect(engine.isVehicle, isTrue);
    now = _t0.add(const Duration(seconds: 5));
    engine.ingestMotionEvent(_still);
    _fix(engine, 0, 0, speed: 0, acc: 5);
    expect(engine.isVehicle, isFalse);
  });

  test(
    'cable car with a counter: vehicle after ≥ 30 m of fast fixes, not '
    'frozen with 0 steps; ends after 3 slow fixes, frozen 15 s later',
    () {
      var now = _t0;
      final engine = MountainPowerEngine(clock: () => now);
      addTearDown(engine.dispose);
      engine.ingestMotionEvent(_steps(0, now));
      for (var s = 2; s <= 120; s += 2) {
        now = _t0.add(Duration(seconds: s));
        _fix(engine, 5.0 * s, 0, speed: 5, acc: 8);
        engine.evaluateTick();
        if (s == 6) expect(engine.isVehicle, isFalse, reason: 'only 20 m so far');
        if (s == 10) expect(engine.isVehicle, isTrue); // 40 m of progress
      }
      expect(engine.isStatsFrozen, isFalse);
      expect(engine.state, MountainPowerState.movingActive);

      for (final s in [122, 124, 126]) {
        now = _t0.add(Duration(seconds: s));
        _fix(engine, 600, 0, speed: 0.5, acc: 8);
      }
      expect(engine.isVehicle, isFalse);
      now = _t0.add(const Duration(seconds: 138));
      engine.evaluateTick();
      expect(engine.isStatsFrozen, isFalse);
      now = _t0.add(const Duration(seconds: 139));
      engine.evaluateTick();
      expect(engine.isStatsFrozen, isTrue);
    },
  );

  test('walking with a counter: a fast GPS speed alone is not a vehicle', () {
    var now = _t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);
    for (var s = 0; s <= 40; s += 2) {
      now = _t0.add(Duration(seconds: s));
      engine.ingestMotionEvent(_steps(s * 2, now)); // 2 steps/s
      _fix(engine, 1.4 * s, 0, speed: 3.5, acc: 8); // GPS speed spike
    }
    expect(engine.isVehicle, isFalse);
  });
}

var _clockNow = _t0;
