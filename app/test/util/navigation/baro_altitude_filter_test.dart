import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/baro_altitude_filter.dart';

void main() {
  final t0 = DateTime.utc(2026, 11, 21, 8);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  test('no altitude before the first terrain anchor', () {
    final f = BaroAltitudeFilter()..addBaro(0, at(0));
    expect(f.hasBaro(at(0)), isTrue);
    expect(f.altitudeM(at(0)), isNull);
    expect(f.continuousAltitudeM, 0);
    expect(f.addAnchor(1000, accuracyM: 6, at: at(1)), isTrue);
    expect(f.altitudeM(at(1)), closeTo(1000, 1e-9));
    expect(f.generation, 1);
  });

  test('rejects poor accuracy, stale baro and non-finite input', () {
    final f = BaroAltitudeFilter()..addBaro(0, at(0));
    expect(f.addAnchor(1000, accuracyM: 15, at: at(1)), isFalse);
    expect(f.addAnchor(1000, accuracyM: 6, at: at(11)), isFalse);
    expect(f.addAnchor(double.nan, accuracyM: 6, at: at(1)), isFalse);
    f.addBaro(double.infinity, at(2));
    expect(f.relativeM, 0);
    expect(f.hasBaro(at(11)), isFalse);
  });

  test('mean of the last 5 baro samples', () {
    final f = BaroAltitudeFilter();
    for (final v in [0.0, 0.0, 0.0, 0.0, 5.0]) {
      f.addBaro(v, at(0));
    }
    expect(f.relativeM, closeTo(1, 1e-9));
    f.addBaro(5, at(1));
    expect(f.relativeM, closeTo(2, 1e-9));
  });

  test('offset follows anchors with a 10 minute time constant', () {
    final f = BaroAltitudeFilter();
    f.addBaro(0, at(0));
    f.addAnchor(1000, accuracyM: 6, at: at(0));
    for (var s = 1; s <= 600; s++) {
      f.addBaro(0, at(s));
      f.addAnchor(1010, accuracyM: 6, at: at(s));
    }
    // 1000 + 10 * (1 - (600/601)^600) = 1006.32
    expect(f.altitudeM(at(600)), closeTo(1006.32, 0.05));
    expect(f.generation, 1, reason: 'slow following is not a re-seed');
  });

  test('a long gap is clamped to 60 s of learning', () {
    final f = BaroAltitudeFilter();
    f.addBaro(0, at(0));
    f.addAnchor(1000, accuracyM: 6, at: at(0));
    f.addBaro(0, at(1800));
    f.addAnchor(1010, accuracyM: 6, at: at(1800));
    // k = 60 / (600 + 60)
    expect(f.altitudeM(at(1800)), closeTo(1000 + 10 * 60 / 660, 1e-6));
  });

  test('outliers are ignored; 20 in a row re-seed', () {
    final f = BaroAltitudeFilter();
    f.addBaro(0, at(0));
    f.addAnchor(1000, accuracyM: 6, at: at(0));
    for (var s = 1; s < 20; s++) {
      f.addBaro(0, at(s));
      expect(f.addAnchor(1100, accuracyM: 6, at: at(s)), isFalse);
    }
    expect(f.altitudeM(at(19)), closeTo(1000, 1e-9));
    f.addBaro(0, at(20));
    expect(f.addAnchor(1100, accuracyM: 6, at: at(20)), isTrue);
    expect(f.altitudeM(at(20)), closeTo(1100, 1e-9));
    expect(f.generation, 2);
  });

  test('reset forgets everything and bumps the generation', () {
    final f = BaroAltitudeFilter()..addBaro(3, at(0));
    f.addAnchor(1000, accuracyM: 6, at: at(0));
    f.reset();
    expect(f.relativeM, isNull);
    expect(f.altitudeM(at(0)), isNull);
    expect(f.generation, 2);
  });
}
