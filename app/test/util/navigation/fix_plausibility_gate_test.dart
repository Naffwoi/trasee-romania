import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/cold_start_warmup_gate.dart';
import 'package:hiiko/util/navigation/fix_plausibility_gate.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 8);

/// A fix [east]/[north] metres from the test origin, [s] seconds after _t0.
NavFix _at(double east, double north, int s, double acc) => NavFix(
  lat: _frame.lat(north),
  lon: _frame.lon(east),
  accuracyM: acc,
  time: _t0.add(Duration(seconds: s)),
  speedMps: 1.2,
);

void main() {
  group('NavFix', () {
    test(
      'isValid rejects NaN, infinite, out-of-range and non-positive accuracy',
      () {
        expect(_at(0, 0, 0, 5).isValid, isTrue);
        expect(
          NavFix(lat: double.nan, lon: 25, accuracyM: 5, time: _t0).isValid,
          isFalse,
        );
        expect(
          NavFix(
            lat: 45,
            lon: double.infinity,
            accuracyM: 5,
            time: _t0,
          ).isValid,
          isFalse,
        );
        expect(
          NavFix(lat: 91, lon: 25, accuracyM: 5, time: _t0).isValid,
          isFalse,
        );
        expect(
          NavFix(lat: 45, lon: 181, accuracyM: 5, time: _t0).isValid,
          isFalse,
        );
        expect(
          NavFix(lat: 45, lon: 25, accuracyM: 0, time: _t0).isValid,
          isFalse,
        );
      },
    );

    test('LocalFrame round-trips and navDistanceM agrees with it', () {
      final f = _at(300, 400, 0, 5);
      expect(navDistanceM(47.0, 9.0, f.lat, f.lon), closeTo(500, 0.5));
      expect(_frame.east(f.lon), closeTo(300, 1e-6));
      expect(_frame.north(f.lat), closeTo(400, 1e-6));
    });
  });

  group('FixPlausibilityGate', () {
    test(
      'the two field jumps (374 m / 67 s, 34 m / 5 s) are rejected as tooFast',
      () {
        var gate = FixPlausibilityGate();
        expect(gate.evaluate(_at(0, 0, 0, 10)).accepted, isTrue);
        expect(
          gate.evaluate(_at(0, 374, 67, 10)).reason,
          FixRejectReason.tooFast,
        );

        gate = FixPlausibilityGate();
        gate.evaluate(_at(0, 0, 0, 10));
        expect(
          gate.evaluate(_at(0, 34, 5, 10)).reason,
          FixRejectReason.tooFast,
        );
      },
    );

    test('a normal 1.2 m/s walk with step progress is accepted fix after fix', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 5));
      for (var s = 1; s <= 60; s++) {
        final v = gate.evaluate(
          _at(1.2 * s, 0, s, 5),
          stepsSinceLastAccepted: 4,
        );
        expect(v.accepted, isTrue, reason: 'fix $s');
        expect(v.reanchored, isFalse);
      }
    });

    test('30 m in 20 s with 0 steps is rejected as moreThanSteps', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 5));
      expect(
        gate.evaluate(_at(30, 0, 20, 5), stepsSinceLastAccepted: 0).reason,
        FixRejectReason.moreThanSteps,
      );
    });

    test('a 400 m jump while 0 steps stays rejected, even 3 agreeing fixes', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 8));
      for (var i = 1; i <= 3; i++) {
        final v = gate.evaluate(
          _at(0, 400.0 + i, 60 + i, 8),
          stepsSinceLastAccepted: 0,
        );
        expect(v.accepted, isFalse, reason: 'fix $i');
      }
    });

    test('three agreeing far fixes re-anchor without a step counter', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 8));
      expect(gate.evaluate(_at(0, 401, 61, 8)).accepted, isFalse);
      expect(gate.evaluate(_at(0, 402, 62, 8)).accepted, isFalse);
      final third = gate.evaluate(_at(0, 403, 63, 8));
      expect(third.accepted, isTrue);
      expect(third.reanchored, isTrue);
      expect(gate.lastAccepted!.lat, closeTo(_frame.lat(403), 1e-9));
    });

    test(
      'three agreeing far fixes re-anchor when the legs walked (600 steps)',
      () {
        final gate = FixPlausibilityGate();
        gate.evaluate(_at(0, 0, 0, 8));
        gate.evaluate(_at(0, 401, 61, 8), stepsSinceLastAccepted: 600);
        gate.evaluate(_at(0, 402, 62, 8), stepsSinceLastAccepted: 600);
        final third = gate.evaluate(
          _at(0, 403, 63, 8),
          stepsSinceLastAccepted: 600,
        );
        expect(third.reanchored, isTrue);
      },
    );

    test(
      'with 0 steps, 5 agreeing fixes spanning 120 s re-anchor (wrong anchor)',
      () {
        final gate = FixPlausibilityGate();
        gate.evaluate(_at(0, 0, 0, 10));
        final verdicts = [
          for (var i = 0; i < 5; i++)
            gate.evaluate(
              _at(300, 0, 30 + 30 * i, 10),
              stepsSinceLastAccepted: 0,
            ),
        ];
        expect(verdicts.take(4).every((v) => !v.accepted), isTrue);
        expect(verdicts.last.accepted, isTrue);
        expect(verdicts.last.reanchored, isTrue);
      },
    );

    test('scattered jumps never agree, so they never re-anchor', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 9));
      // 10 s apart, all >= 250 m from the anchor and > 35 m from each other.
      const offsets = [
        [300.0, 0.0],
        [-250.0, 150.0],
        [0.0, -320.0],
        [260.0, 220.0],
        [-300.0, -60.0],
      ];
      for (var i = 0; i < offsets.length; i++) {
        final o = offsets[i];
        expect(
          gate.evaluate(_at(o[0], o[1], 10 * (i + 1), 9)).accepted,
          isFalse,
          reason: 'jump $i',
        );
      }
    });

    test(
      'first fix after a tier change with 40 m accuracy is rejected, the next one is not',
      () {
        final gate = FixPlausibilityGate();
        gate.evaluate(_at(0, 0, 0, 5));
        gate.markTierChange();
        expect(
          gate.evaluate(_at(1, 0, 1, 40)).reason,
          FixRejectReason.afterTierChange,
        );
        expect(
          gate.evaluate(_at(20, 0, 10, 40)).accepted,
          isTrue,
        );
      },
    );

    test(
      'a poor-accuracy fix after a tier change keeps the flag for the next fix',
      () {
        final gate = FixPlausibilityGate();
        gate.evaluate(_at(0, 0, 0, 5));
        gate.markTierChange();
        expect(
          gate.evaluate(_at(1, 0, 1, 60)).reason,
          FixRejectReason.poorAccuracy,
        );
        expect(
          gate.evaluate(_at(2, 0, 2, 20)).reason,
          FixRejectReason.afterTierChange,
        );
      },
    );

    test('accuracy ceilings: 50 m navigating, 35 m recording', () {
      expect(
        FixPlausibilityGate().evaluate(_at(0, 0, 0, 60)).reason,
        FixRejectReason.poorAccuracy,
      );
      expect(FixPlausibilityGate().evaluate(_at(0, 0, 0, 40)).accepted, isTrue);
      expect(
        FixPlausibilityGate(maxAccuracyM: 35).evaluate(_at(0, 0, 0, 40)).reason,
        FixRejectReason.poorAccuracy,
      );
    });

    test(
      'invalid fixes are rejected as invalid; out-of-order timestamps as outOfOrderTimestamp',
      () {
        final gate = FixPlausibilityGate();
        expect(
          gate
              .evaluate(NavFix(lat: double.nan, lon: 25, accuracyM: 5, time: _t0))
              .reason,
          FixRejectReason.invalid,
        );
        final anchor = _at(0, 0, 10, 5);
        gate.evaluate(anchor);
        expect(
          gate.evaluate(_at(10, 0, 9, 5)).reason,
          FixRejectReason.outOfOrderTimestamp,
        );
        expect(
          gate.evaluate(_at(10, 0, 10, 5)).reason,
          FixRejectReason.outOfOrderTimestamp,
        );
        // Gate state did not advance on out-of-order rejections.
        expect(gate.lastAccepted!.time, anchor.time);
        expect(gate.lastAccepted!.lat, anchor.lat);
      },
    );

    test('vehicle: 150 m in 10 s passes only with vehicle: true', () {
      var gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 8));
      expect(
        gate.evaluate(_at(150, 0, 10, 8)).reason,
        FixRejectReason.tooFast,
      );
      gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 8));
      expect(
        gate
            .evaluate(
              _at(150, 0, 10, 8),
              stepsSinceLastAccepted: 0,
              vehicle: true,
            )
            .accepted,
        isTrue,
      );
    });

    test('reset forgets the anchor', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 5));
      gate.reset();
      expect(gate.lastAccepted, isNull);
      expect(gate.evaluate(_at(5000, 0, 1, 5)).accepted, isTrue);
    });

    test(
      'accuracy-scaled distance gate (DI-2): 16 m accuracy -> 12 m threshold',
      () {
        final gate = FixPlausibilityGate();
        final origin = NavFix(lat: 45.5, lon: 25.5, accuracyM: 8.0, time: _t0);
        expect(gate.evaluate(origin).accepted, isTrue);

        // 9.5 m east in 3 s with accuracyM = 16.0 -> minStepM = 12.0 m -> rejected
        final frame = LocalFrame(45.5, 25.5);
        final shortStep = NavFix(
          lat: frame.lat(0),
          lon: frame.lon(9.5),
          accuracyM: 16.0,
          time: _t0.add(const Duration(seconds: 3)),
        );
        final rShort = gate.evaluate(shortStep);
        expect(rShort.accepted, isFalse);
        expect(rShort.reason, FixRejectReason.belowMinDistance);
        expect(gate.lastAccepted!.lon, origin.lon);

        // 12.5 m east in 4 s with accuracyM = 16.0 -> >= 12.0 m -> accepted
        final validStep = NavFix(
          lat: frame.lat(0),
          lon: frame.lon(12.5),
          accuracyM: 16.0,
          time: _t0.add(const Duration(seconds: 4)),
        );
        expect(gate.evaluate(validStep).accepted, isTrue);
      },
    );

    test(
      'distance gate clamps minStepM to [3.0, 20.0] and allows >=10s heartbeat and >3 steps',
      () {
        final gate = FixPlausibilityGate();
        expect(gate.evaluate(_at(0, 0, 0, 2)).accepted, isTrue);

        // accuracy 2.0 -> 2.0 * 0.75 = 1.5, clamped to 3.0 m
        expect(
          gate.evaluate(_at(2.5, 0, 2, 2)).reason,
          FixRejectReason.belowMinDistance,
        );
        // >= 10 s heartbeat bypasses belowMinDistance even at 2.5 m
        expect(gate.evaluate(_at(2.5, 0, 10, 2)).accepted, isTrue);

        // accuracy 40.0 -> 40 * 0.75 = 30, clamped to 20.0 m; >3 steps bypasses it
        expect(
          gate.evaluate(_at(18.0, 0, 16, 40)).reason,
          FixRejectReason.belowMinDistance,
        );
        expect(
          gate
              .evaluate(_at(18.0, 0, 16, 40), stepsSinceLastAccepted: 4)
              .accepted,
          isTrue,
        );
      },
    );
  });

  group('ColdStartWarmupGate', () {
    test(
      'requires 6 good fixes (<= 12 m) before locking; poor fixes do not count',
      () {
        final gate = ColdStartWarmupGate();
        expect(gate.isLocked, isFalse);

        // 5 good fixes < 15s -> still warming up
        for (var i = 0; i < 5; i++) {
          expect(gate.evaluate(_at(i * 2.0, 0, i, 9.0), sessionStart: _t0), isFalse);
          expect(gate.isLocked, isFalse);
          expect(gate.acceptedWarmupFixes, i + 1);
        }

        // Poor fix (22 m > 12 m) does not increment warmup counter or lock
        expect(gate.evaluate(_at(10, 0, 6, 22.0), sessionStart: _t0), isFalse);
        expect(gate.acceptedWarmupFixes, 5);
        expect(gate.isLocked, isFalse);

        // 6th good fix locks permanently
        expect(gate.evaluate(_at(12, 0, 7, 9.0), sessionStart: _t0), isTrue);
        expect(gate.isLocked, isTrue);
        expect(gate.acceptedWarmupFixes, 6);

        // Reset clears lock and counter
        gate.reset();
        expect(gate.isLocked, isFalse);
        expect(gate.acceptedWarmupFixes, 0);
      },
    );

    test(
      'canyon/forest fallback unlocks after 15 s even when fixes are 18 m',
      () {
        final gate = ColdStartWarmupGate();
        for (var s = 0; s < 15; s += 3) {
          expect(
            gate.evaluate(_at(s * 1.0, 0, s, 18.0), sessionStart: _t0),
            isFalse,
          );
        }
        expect(gate.acceptedWarmupFixes, 0);
        expect(gate.isLocked, isFalse);

        expect(
          gate.evaluate(_at(15.0, 0, 15, 18.0), sessionStart: _t0),
          isTrue,
        );
        expect(gate.isLocked, isTrue);
      },
    );
  });
}
