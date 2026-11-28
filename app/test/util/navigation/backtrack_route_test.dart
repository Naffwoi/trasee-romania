import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/util/navigation/backtrack_route.dart';

class _IndexTrackingWptList extends ListBase<Wpt> {
  _IndexTrackingWptList(this._inner);

  final List<Wpt> _inner;
  final Set<int> accessedIndices = <int>{};

  @override
  int get length => _inner.length;

  @override
  set length(int newLength) => throw UnsupportedError('read-only');

  @override
  Wpt operator [](int index) {
    accessedIndices.add(index);
    return _inner[index];
  }

  @override
  void operator []=(int index, Wpt value) =>
      throw UnsupportedError('read-only');
}

void main() {
  // Trail runs along lon = 25.0000 (North-South).
  double crossTrackFromLon25(double lat, double lon) {
    return SphericalGreatCircle(
      Geographic(lat: lat, lon: lon),
    ).distanceTo(Geographic(lat: lat, lon: 25.0000));
  }

  group('computeBacktrackRoute', () {
    test(
      'rejoins at the last (most recent) on-trail breadcrumb point in reversed order',
      () {
        final breadcrumb = <Wpt>[
          Wpt(lat: 45.0000, lon: 25.0000, ele: 1000), // on trail (earlier)
          Wpt(lat: 45.0010, lon: 25.0001, ele: 1010), // ~7.9 m off -> LAST on-trail (<= 25 m)
          Wpt(lat: 45.0015, lon: 25.0006, ele: 1000), // ~47 m off
          Wpt(lat: 45.0020, lon: 25.0012, ele: 985), // ~95 m off (current tip)
        ];

        final res = computeBacktrackRoute(
          breadcrumb: breadcrumb,
          crossTrackM: crossTrackFromLon25,
        );

        expect(res, isNotNull);
        expect(res!.rejoinPoint.lat, closeTo(45.0010, 1e-6));
        expect(res.rejoinPoint.lon, closeTo(25.0001, 1e-6));
        // Reversed: starts at current tip (index 3), stops at index 1 (skips index 0).
        expect(res.points, hasLength(3));
        expect(res.points.first.lat, closeTo(45.0020, 1e-6));
        expect(res.points.last.lat, closeTo(45.0010, 1e-6));
        expect(res.distanceM, greaterThan(100.0));
        expect(res.distanceM, lessThan(250.0));
        expect(res.estimatedSeconds, greaterThan(60));
      },
    );

    test('returns null when no on-trail point lies within maxBackM (1 km)', () {
      // Start on-trail, then walk > 1.2 km east off-trail (~0.016 deg lon at 45°N).
      final breadcrumb = <Wpt>[
        Wpt(lat: 45.0000, lon: 25.0000, ele: 1000),
        Wpt(lat: 45.0000, lon: 25.0050, ele: 1000), // ~394 m
        Wpt(lat: 45.0000, lon: 25.0100, ele: 1000), // ~788 m
        Wpt(lat: 45.0000, lon: 25.0160, ele: 1000), // ~1260 m (> 1000 m)
      ];

      final res = computeBacktrackRoute(
        breadcrumb: breadcrumb,
        crossTrackM: crossTrackFromLon25,
      );
      expect(res, isNull);
    });

    test('sums uphill segments along the reversed return path and uses sampler fallback', () {
      // Forward hike went: 1050 m (on trail) -> 1010 m -> 1030 m -> 990 m (current).
      // Reversed return goes: 990 -> 1030 (+40 m) -> 1010 (-20 m) -> 1050 (+40 m) => +80 m ascent!
      final breadcrumb = <Wpt>[
        Wpt(lat: 45.0000, lon: 25.0000, ele: 1050),
        Wpt(lat: 45.0005, lon: 25.0006, ele: 1010),
        Wpt(lat: 45.0010, lon: 25.0010, ele: 1030),
        Wpt(lat: 45.0015, lon: 25.0014), // null ele -> resolved via sampler (990 m)
      ];

      final res = computeBacktrackRoute(
        breadcrumb: breadcrumb,
        crossTrackM: crossTrackFromLon25,
        sampler: (lat, lon) => (lat - 45.0015).abs() < 1e-5 ? 990.0 : null,
      );

      expect(res, isNotNull);
      expect(res!.ascentM, closeTo(80.0, 1e-6));
      expect(res.estimatedSeconds, greaterThan(0));
    });

    test(
      'NAV-05: walks backward from tail without reading/copying O(B) early breadcrumb entries',
      () {
        // 500 early on-trail points, followed by 3 off-trail tail points.
        final raw = <Wpt>[
          for (var i = 0; i < 500; i++)
            Wpt(lat: 45.0000 + i * 0.0001, lon: 25.0000, ele: 1000),
          Wpt(lat: 45.0500, lon: 25.0005, ele: 1000), // ~39 m off
          Wpt(lat: 45.0505, lon: 25.0010, ele: 1000), // ~78 m off
          Wpt(lat: 45.0510, lon: 25.0015, ele: 1000), // ~118 m off (tip)
        ];
        final tracked = _IndexTrackingWptList(raw);

        final res = computeBacktrackRoute(
          breadcrumb: tracked,
          crossTrackM: crossTrackFromLon25,
        );

        expect(res, isNotNull);
        expect(res!.points, hasLength(4));
        // Must only inspect the tail (indices 499..502), never indices 0..490!
        expect(tracked.accessedIndices.every((idx) => idx >= 498), isTrue);
      },
    );

    test(
      'NAV-05: stops early at maxBackM without touching earlier breadcrumb entries and skips invalid tail Wpts',
      () {
        final raw = <Wpt>[
          for (var i = 0; i < 400; i++)
            Wpt(lat: 45.0000 + i * 0.0001, lon: 25.0000, ele: 1000),
          // 15 off-trail steps ~100 m apart east (> 1000 m total)
          for (var j = 1; j <= 15; j++)
            Wpt(lat: 45.0400, lon: 25.0000 + j * 0.0013, ele: 1000),
          Wpt(lat: double.nan, lon: 25.0200, ele: 1000), // invalid tip skipped
        ];
        final tracked = _IndexTrackingWptList(raw);

        final res = computeBacktrackRoute(
          breadcrumb: tracked,
          crossTrackM: crossTrackFromLon25,
        );

        expect(res, isNull);
        expect(tracked.accessedIndices.any((idx) => idx < 395), isFalse);
      },
    );
  });
}
