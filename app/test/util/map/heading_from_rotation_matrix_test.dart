import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/heading_math.dart';

void main() {
  void expectHeading(
    List<double> m,
    double deg, {
    required bool upright,
    bool wasUpright = false,
  }) {
    final h = headingFromRotationMatrix(m, wasUpright: wasUpright);
    expect(h, isNotNull);
    expect(shortestAngleDelta(h!.deg, deg).abs(), lessThan(1e-6));
    expect(h.upright, upright);
  }

  group('headingFromRotationMatrix', () {
    test('flat face-up: direction of the top edge', () {
      expectHeading([1, 0, 0, 0, 1, 0, 0, 0, 1], 0, upright: false);
      expectHeading([0, 1, 0, -1, 0, 0, 0, 0, 1], 90, upright: false);
      expectHeading([-1, 0, 0, 0, -1, 0, 0, 0, 1], 180, upright: false);
      expectHeading([0, -1, 0, 1, 0, 0, 0, 0, 1], 270, upright: false);
    });

    test('upright: direction the back camera looks', () {
      expectHeading([1, 0, 0, 0, 0, -1, 0, 1, 0], 0, upright: true);
      expectHeading([0, 0, -1, -1, 0, 0, 0, 1, 0], 90, upright: true);
      expectHeading([-1, 0, 0, 0, 0, 1, 0, 1, 0], 180, upright: true);
      expectHeading([0, 0, 1, 1, 0, 0, 0, 1, 0], 270, upright: true);
    });

    test('face-down: top edge, not the camera', () {
      expectHeading([-1, 0, 0, 0, 1, 0, 0, 0, -1], 0, upright: false);
    });

    test('exactly 45 degrees keeps the previous mode (hysteresis)', () {
      const m = <double>[
        1, 0, 0, //
        0, 0.70710678, -0.70710678, //
        0, 0.70710678, 0.70710678,
      ];
      expectHeading(m, 0, upright: false, wasUpright: false);
      expectHeading(m, 0, upright: true, wasUpright: true);
    });

    test('switches to upright above 50 degrees and back below 40', () {
      const at60 = <double>[1, 0, 0, 0, 0.5, -0.8660254, 0, 0.8660254, 0.5];
      expect(headingFromRotationMatrix(at60)!.upright, isTrue);
      // 35 degrees: cos 35 = 0.8191520, sin 35 = 0.5735764
      const at35 = <double>[
        1, 0, 0, //
        0, 0.8191520, -0.5735764, //
        0, 0.5735764, 0.8191520,
      ];
      expect(
        headingFromRotationMatrix(at35, wasUpright: true)!.upright,
        isFalse,
      );
      // 42 degrees from upright stays upright: cos 42 = 0.7431448, sin 42 = 0.6691306
      const at42 = <double>[
        1, 0, 0, //
        0, 0.7431448, -0.6691306, //
        0, 0.6691306, 0.7431448,
      ];
      expect(
        headingFromRotationMatrix(at42, wasUpright: true)!.upright,
        isTrue,
      );
      expect(headingFromRotationMatrix(at42)!.upright, isFalse);
    });

    test('rejects malformed input', () {
      expect(headingFromRotationMatrix(const [1, 0, 0]), isNull);
      expect(
        headingFromRotationMatrix(const [double.nan, 0, 0, 0, 1, 0, 0, 0, 1]),
        isNull,
      );
      expect(headingFromRotationMatrix(List<double>.filled(9, 0)), isNull);
    });
  });

  group('remapForDisplayRotation', () {
    const flatNorth = <double>[1, 0, 0, 0, 1, 0, 0, 0, 1];
    test('landscape turns the screen-up axis', () {
      expect(
        headingFromRotationMatrix(remapForDisplayRotation(flatNorth, 90))!.deg,
        closeTo(90, 1e-9),
      );
      expect(
        headingFromRotationMatrix(remapForDisplayRotation(flatNorth, 180))!.deg,
        closeTo(180, 1e-9),
      );
      expect(
        headingFromRotationMatrix(remapForDisplayRotation(flatNorth, 270))!.deg,
        closeTo(270, 1e-9),
      );
      expect(remapForDisplayRotation(flatNorth, 0), same(flatNorth));
    });

    test('camera direction does not depend on the UI rotation', () {
      const uprightEast = <double>[0, 0, -1, -1, 0, 0, 0, 1, 0];
      for (final r in [0, 90, 180, 270]) {
        final h = headingFromRotationMatrix(
          remapForDisplayRotation(uprightEast, r),
        )!;
        expect(h.upright, isTrue);
        expect(h.deg, closeTo(90, 1e-9));
      }
    });
  });

  group('WalkingCourseArbiter', () {
    final t0 = DateTime.utc(2026, 11, 21, 9, 39);
    test('takes over after 5 s of walking and hands back when still', () {
      final a = WalkingCourseArbiter();
      for (var s = 0; s < 5; s++) {
        expect(
          a.onFix(
            at: t0.add(Duration(seconds: s)),
            courseDeg: 2,
            speedMps: 1.2,
            accuracyM: 8,
            stepsPerSecond: 1.8,
          ),
          isNull,
        );
      }
      expect(
        a.onFix(
          at: t0.add(const Duration(seconds: 5)),
          courseDeg: 2,
          speedMps: 1.2,
          accuracyM: 8,
          stepsPerSecond: 1.8,
        ),
        2,
      );
      expect(a.active, isTrue);
      // 0.6 m/s is inside the hysteresis band: still on course.
      expect(
        a.onFix(
          at: t0.add(const Duration(seconds: 6)),
          courseDeg: 4,
          speedMps: 0.6,
          accuracyM: 8,
          stepsPerSecond: 1.5,
        ),
        4,
      );
      // Steps stop: back to the compass at once.
      expect(
        a.onFix(
          at: t0.add(const Duration(seconds: 7)),
          courseDeg: 4,
          speedMps: 0.9,
          accuracyM: 8,
          stepsPerSecond: 0,
        ),
        isNull,
      );
      expect(a.active, isFalse);
    });

    test('poor accuracy or missing course never takes over', () {
      final a = WalkingCourseArbiter();
      for (var s = 0; s < 10; s++) {
        expect(
          a.onFix(
            at: t0.add(Duration(seconds: s)),
            courseDeg: s.isEven ? 10 : null,
            speedMps: 1.4,
            accuracyM: s.isEven ? 25 : 8,
          ),
          isNull,
        );
      }
    });

    test('without a step counter speed alone decides; stale after 5 s', () {
      final a = WalkingCourseArbiter();
      for (var s = 0; s <= 5; s++) {
        a.onFix(
          at: t0.add(Duration(seconds: s)),
          courseDeg: 180,
          speedMps: 1.1,
          accuracyM: 10,
        );
      }
      expect(a.active, isTrue);
      expect(a.isStale(t0.add(const Duration(seconds: 9))), isFalse);
      expect(a.isStale(t0.add(const Duration(seconds: 11))), isTrue);
    });
  });
}
