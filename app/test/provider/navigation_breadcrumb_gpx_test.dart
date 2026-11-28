import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 9);

Wpt _w(double north, int ms) => Wpt(
  lat: _frame.lat(north),
  lon: _frame.lon(0),
  time: _t0.add(Duration(milliseconds: ms)),
);

List<int> _segSizes(Gpx gpx) =>
    gpx.trks.single.trksegs.map((s) => s.trkpts.length).toList();

void main() {
  group('buildBreadcrumbGpx', () {
    test('empty breadcrumb → no track', () {
      expect(buildBreadcrumbGpx(const []).trks, isEmpty);
    });

    test('a continuous walk is one segment, points unchanged and in order', () {
      final pts = [for (var i = 0; i <= 10; i++) _w(6.0 * i, 5000 * i)];
      final gpx = buildBreadcrumbGpx(pts);
      expect(_segSizes(gpx), [11]);
      expect(gpx.trks.single.trksegs.single.trkpts, pts);
    });

    test('a gap over 120 s splits; exactly 120 s does not', () {
      expect(_segSizes(buildBreadcrumbGpx([_w(0, 0), _w(5, 120000)])), [2]);
      expect(_segSizes(buildBreadcrumbGpx([_w(0, 0), _w(5, 120001)])), [1, 1]);
    });

    test('an implied speed above maxSpeedMps splits', () {
      final pts = [_w(0, 0), _w(2, 2000), _w(52, 4000), _w(54, 6000)];
      expect(_segSizes(buildBreadcrumbGpx(pts, maxSpeedMps: 6)), [2, 2]);
      expect(_segSizes(buildBreadcrumbGpx(pts, maxSpeedMps: 30)), [4]);
    });

    test('dt below 1 s counts as 1 s', () {
      final pts = [_w(0, 0), _w(5, 200)]; // 25 m/s by the clock, 5 m/s as 1 s
      expect(_segSizes(buildBreadcrumbGpx(pts, maxSpeedMps: 6)), [2]);
    });

    test('points without a time never split', () {
      final pts = [
        _w(0, 0),
        Wpt(lat: _frame.lat(500), lon: _frame.lon(0)),
        _w(1000, 600000),
      ];
      expect(_segSizes(buildBreadcrumbGpx(pts, maxSpeedMps: 6)), [3]);
    });
  });

  group('Navigation.onPosition time', () {
    NavigateResponse response() => NavigateResponse(
      shape: const [
        [47.000, 9.000],
        [47.001, 9.000],
      ],
      maneuvers: const [
        NavigateManeuver(
          instruction: 'Start',
          length: 111,
          beginShapeIndex: 0,
          bearing: 0,
        ),
        NavigateManeuver(
          instruction: 'Arrive',
          length: 0,
          beginShapeIndex: 1,
          bearing: 0,
        ),
      ],
    );

    test("the breadcrumb point carries the fix's own time when given", () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final r = response();
      final n = container.read(navigationProvider(r).notifier);
      final fixTime = DateTime.utc(2026, 11, 21, 8, 59, 58);
      n.onPosition(const Geographic(lat: 47.0, lon: 9.0), time: fixTime);
      n.onPosition(const Geographic(lat: 47.0001, lon: 9.0));
      final crumb = container.read(navigationProvider(r)).breadcrumb;
      expect(crumb[0].time, fixTime);
      expect(
        DateTime.now().difference(crumb[1].time!).inSeconds.abs(),
        lessThan(5),
      );
    });
  });
}
