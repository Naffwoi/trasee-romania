import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/util/map/polyline_simplify.dart';

typedef _P = ({double? lat, double? lon});

List<_P> _simplify(List<_P> pts, {double tol = 3, int max = 2000}) =>
    simplifyPolylineMetres<_P>(
      pts,
      latOf: (p) => p.lat,
      lonOf: (p) => p.lon,
      toleranceM: tol,
      maxPoints: max,
    );

void main() {
  const lat0 = 45.48;
  const lon0 = 25.59;
  const mPerDegLat = 110540.0;

  test('a straight line collapses to its two ends', () {
    final pts = [
      for (var i = 0; i < 3000; i++) (lat: lat0 + i * 1e-5, lon: lon0),
    ];
    final out = _simplify(pts);
    expect(out, hasLength(2));
    expect(out.first, pts.first);
    expect(out.last, pts.last);
  });

  test('corners bigger than the tolerance are kept', () {
    // 100 m north, 100 m east, 100 m north (an S shape).
    final pts = <_P>[
      (lat: lat0, lon: lon0),
      (lat: lat0 + 50 / mPerDegLat, lon: lon0),
      (lat: lat0 + 100 / mPerDegLat, lon: lon0),
      (lat: lat0 + 100 / mPerDegLat, lon: lon0 + 0.0013),
      (lat: lat0 + 200 / mPerDegLat, lon: lon0 + 0.0013),
    ];
    final out = _simplify(pts);
    expect(out, [pts[0], pts[2], pts[3], pts[4]]);
  });

  test('wiggles below 3 m disappear, above 3 m stay', () {
    List<_P> zig(double ampM) => [
      for (var i = 0; i < 50; i++)
        (
          lat: lat0 + i * 20 / mPerDegLat,
          lon: lon0 + (i.isEven ? 0 : ampM / 78000),
        ),
    ];
    expect(_simplify(zig(1)).length, lessThan(5));
    expect(_simplify(zig(8)).length, greaterThan(40));
  });

  test('a long noisy walk is capped at maxPoints, ends kept', () {
    final rnd = math.Random(7);
    var lat = lat0, lon = lon0;
    final pts = <_P>[];
    for (var i = 0; i < 30000; i++) {
      lat += (rnd.nextDouble() - 0.5) * 2e-4;
      lon += (rnd.nextDouble() - 0.5) * 2e-4;
      pts.add((lat: lat, lon: lon));
    }
    final out = _simplify(pts);
    expect(out.length, lessThanOrEqualTo(2000));
    expect(out.length, greaterThanOrEqualTo(2));
    expect(out.first, pts.first);
    expect(out.last, pts.last);
  });

  test('invalid points are dropped, never returned', () {
    final pts = <_P>[
      (lat: lat0, lon: lon0),
      (lat: double.nan, lon: lon0),
      (lat: null, lon: lon0),
      (lat: lat0 + 0.001, lon: double.infinity),
      (lat: 91, lon: lon0),
      (lat: lat0 + 0.002, lon: lon0),
    ];
    final out = _simplify(pts);
    expect(out, [pts[0], pts[5]]);
  });

  test('0, 1 and 2 valid points come back as they are', () {
    expect(_simplify(const []), isEmpty);
    final one = <_P>[(lat: lat0, lon: lon0)];
    expect(_simplify(one), one);
  });

  test('closed loop keeps its far point', () {
    final pts = <_P>[
      (lat: lat0, lon: lon0),
      (lat: lat0 + 0.001, lon: lon0),
      (lat: lat0, lon: lon0),
    ];
    expect(_simplify(pts), pts);
  });

  test('simplifyBreadcrumbForMap works on Wpt and keeps the stored list', () {
    final crumbs = [
      for (var i = 0; i < 3000; i++) Wpt(lat: lat0 + i * 1e-5, lon: lon0),
    ];
    final out = simplifyBreadcrumbForMap(crumbs);
    expect(out, hasLength(2));
    expect(crumbs, hasLength(3000));
  });
}
