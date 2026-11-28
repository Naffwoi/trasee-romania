import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';
import 'package:hiiko/util/navigation/step_kalman_filter.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 10);

NavFix _fix(double e, double n, int s, double acc) => NavFix(
  lat: _frame.lat(n),
  lon: _frame.lon(e),
  accuracyM: acc,
  time: _t0.add(Duration(seconds: s)),
);

/// Box–Muller; seeded so every run is identical.
double _gauss(math.Random r) {
  final u1 = r.nextDouble().clamp(1e-12, 1.0);
  final u2 = r.nextDouble();
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
}

double _distTo(FilteredFix f, double e, double n) =>
    navDistanceM(_frame.lat(n), _frame.lon(e), f.lat, f.lon);

void main() {
  test('predict is null before the first fix; first fix initialises', () {
    final k = StepKalmanFilter();
    expect(k.predict(_t0, mode: MotionMode.walking), isNull);
    expect(k.isInitialized, isFalse);
    final out = k.update(_fix(0, 0, 0, 5), mode: MotionMode.still)!;
    expect(k.isInitialized, isTrue);
    expect(out.stationary, isTrue);
    expect(out.speedMps, 0);
    expect(out.courseDeg, isNull);
    expect(out.accuracyM, closeTo(5, 1e-9));
  });

  test('invalid fix returns null and leaves the state alone', () {
    final k = StepKalmanFilter();
    expect(
      k.update(
        NavFix(lat: double.nan, lon: 9.0, accuracyM: 5, time: _t0),
        mode: MotionMode.walking,
      ),
      isNull,
    );
    expect(k.isInitialized, isFalse);
  });

  test(
    'still: jitter and 60–400 m jumps every 30 s move the output < 5 m '
    'after the first minute (seed 42)',
    () {
      final r = math.Random(42);
      final k = StepKalmanFilter();
      k.update(_fix(0, 0, 0, 9), mode: MotionMode.still);
      FilteredFix? ref;
      var maxMove = 0.0;
      var maxFromTruth = 0.0;
      var rejected = 0;
      for (var s = 1; s <= 600; s++) {
        var e = 6 * _gauss(r), n = 6 * _gauss(r);
        if (s % 30 == 0) {
          final ang = r.nextDouble() * 2 * math.pi;
          final d = 60 + r.nextDouble() * 340;
          e = d * math.sin(ang);
          n = d * math.cos(ang);
        }
        if (s == 200 || s == 201 || s == 400 || s == 401) {
          e = 300;
          n = 0;
        }
        final out = k.update(_fix(e, n, s, 9), mode: MotionMode.still);
        if (out == null) {
          rejected++;
          continue;
        }
        if (s == 61) ref = out;
        if (s > 61) {
          maxMove = math.max(
            maxMove,
            navDistanceM(ref!.lat, ref.lon, out.lat, out.lon),
          );
        }
        maxFromTruth = math.max(maxFromTruth, _distTo(out, 0, 0));
      }
      expect(maxMove, lessThan(5.0)); // measured 3.29 m
      expect(maxFromTruth, lessThan(6.0)); // measured 4.66 m
      expect(rejected, greaterThanOrEqualTo(20)); // measured 24
    },
  );

  test('straight walk at 1.2 m/s with σ = 8 m noise: RMS < 4.5 m (seed 7)', () {
    final r = math.Random(7);
    final k = StepKalmanFilter();
    var se = 0.0;
    var count = 0;
    for (var s = 0; s <= 600; s++) {
      final te = 1.2 * s;
      final out = k.update(
        _fix(te + 8 * _gauss(r), 8 * _gauss(r), s, 8),
        mode: MotionMode.walking,
        stepsPerSecond: 1.2 / 0.72,
      );
      if (s < 30 || out == null) continue;
      final d = _distTo(out, te, 0);
      se += d * d;
      count++;
    }
    expect(count, greaterThan(500));
    expect(math.sqrt(se / count), lessThan(4.5)); // measured 4.12 m
  });

  test(
    'tunnel: after a 20 s gap the position is 400 m off; the filter '
    're-initialises on the 3rd agreeing fix (seed 3)',
    () {
      final r = math.Random(3);
      final k = StepKalmanFilter();
      for (var s = 0; s <= 120; s++) {
        k.update(
          _fix(1.2 * s + 5 * _gauss(r), 5 * _gauss(r), s, 6),
          mode: MotionMode.walking,
          stepsPerSecond: 1.67,
        );
      }
      final results = <FilteredFix?>[];
      for (var i = 0; i < 4; i++) {
        final s = 140 + i;
        results.add(
          k.update(
            _fix(1.2 * s + 5 * _gauss(r), 400 + 5 * _gauss(r), s, 6),
            mode: MotionMode.walking,
            stepsPerSecond: 1.67,
          ),
        );
      }
      expect(results[0], isNull);
      expect(results[1], isNull);
      expect(results[2], isNotNull);
      expect(_distTo(results[2]!, 1.2 * 142, 400), lessThan(10)); // measured 4.3 m
      expect(_distTo(results[3]!, 1.2 * 143, 400), lessThan(10));
    },
  );

  test(
    'cable car at 5 m/s in vehicle mode: max error < 20 m, nothing '
    'rejected (seed 11)',
    () {
      final r = math.Random(11);
      final k = StepKalmanFilter();
      var maxErr = 0.0;
      var rejected = 0;
      for (var s = 0; s <= 300; s++) {
        final out = k.update(
          _fix(5.0 * s + 6 * _gauss(r), 6 * _gauss(r), s, 8),
          mode: MotionMode.vehicle,
          stepsPerSecond: 0,
        );
        if (out == null) {
          rejected++;
          continue;
        }
        if (s > 20) maxErr = math.max(maxErr, _distTo(out, 5.0 * s, 0));
      }
      expect(rejected, 0);
      expect(maxErr, lessThan(20)); // measured 13.8 m
    },
  );

  test(
    'course while walking east; velocity forgotten 30 s after the last fix '
    '(seed 5)',
    () {
      final r = math.Random(5);
      final k = StepKalmanFilter();
      FilteredFix? last;
      for (var s = 0; s <= 60; s++) {
        last =
            k.update(
              _fix(1.2 * s + 3 * _gauss(r), 3 * _gauss(r), s, 5),
              mode: MotionMode.walking,
              stepsPerSecond: 1.2 / 0.72,
            ) ??
            last;
      }
      expect(last!.courseDeg, closeTo(90, 25)); // measured 76.7°
      expect(last.speedMps, closeTo(1.2, 0.3));

      final at95 = k.predict(
        _t0.add(const Duration(seconds: 95)),
        mode: MotionMode.walking,
      )!;
      final at150 = k.predict(
        _t0.add(const Duration(seconds: 150)),
        mode: MotionMode.walking,
      )!;
      expect(at95.speedMps, 0);
      expect(at95.courseDeg, isNull);
      // The position stopped running once the velocity was forgotten.
      expect(
        navDistanceM(at95.lat, at95.lon, at150.lat, at150.lon),
        lessThan(0.01),
      );
      expect(_frame.east(at150.lon), lessThan(1.2 * 60 + 50));
      expect(at150.accuracyM, greaterThan(last.accuracyM));
    },
  );

  test(
    'afterTierChange: a 25 m step is rejected normally, accepted after a '
    'tier change but only partly applied',
    () {
      StepKalmanFilter settled() {
        final k = StepKalmanFilter();
        for (var s = 0; s <= 10; s++) {
          k.update(_fix(0, 0, s, 5), mode: MotionMode.walking);
        }
        return k;
      }

      expect(
        settled().update(_fix(25, 0, 11, 5), mode: MotionMode.walking),
        isNull,
      );
      final out = settled().update(
        _fix(25, 0, 11, 5),
        mode: MotionMode.walking,
        afterTierChange: true,
      )!;
      expect(_frame.east(out.lon), inInclusiveRange(0.5, 10)); // measured 3.0 m
    },
  );

  test('reset forgets everything', () {
    final k = StepKalmanFilter();
    k.update(_fix(0, 0, 0, 5), mode: MotionMode.walking);
    k.reset();
    expect(k.isInitialized, isFalse);
    expect(k.predict(_t0, mode: MotionMode.walking), isNull);
    final out = k.update(_fix(500, 0, 1, 5), mode: MotionMode.walking)!;
    expect(_distTo(out, 500, 0), lessThan(0.01));
  });

  group('stride', () {
    test('default and constructor clamp', () {
      expect(StepKalmanFilter().strideM, 0.72);
      expect(StepKalmanFilter(strideM: 2).strideM, 1.0);
      expect(StepKalmanFilter(strideM: 0.1).strideM, 0.45);
    });

    test('learns with α = 0.1, ignores short windows and noise, clamps', () {
      final k = StepKalmanFilter();
      k.learnStride(
        distanceM: 74,
        steps: 100,
        span: const Duration(seconds: 60),
      );
      expect(k.strideM, closeTo(0.722, 1e-9));
      k.learnStride(
        distanceM: 74,
        steps: 100,
        span: const Duration(seconds: 59),
      );
      k.learnStride(
        distanceM: 30,
        steps: 49,
        span: const Duration(seconds: 90),
      );
      k.learnStride(
        distanceM: 150,
        steps: 100,
        span: const Duration(seconds: 90),
      );
      k.learnStride(
        distanceM: 20,
        steps: 100,
        span: const Duration(seconds: 90),
      );
      k.learnStride(
        distanceM: double.nan,
        steps: 100,
        span: const Duration(seconds: 90),
      );
      expect(k.strideM, closeTo(0.722, 1e-9));
      k.learnStride(
        distanceM: 120,
        steps: 100,
        span: const Duration(seconds: 60),
      );
      expect(k.strideM, closeTo(0.7498, 1e-9)); // 1.2 clamped to 1.0
    });
  });
}
