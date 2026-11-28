import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/util/trail/trail_time_check.dart';

/// Builds a synthetic out-and-back trail near Predeal (45.504, 25.574)
/// climbing from 1030 m to a 1620 m summit at the midpoint and returning.
/// Uses 13 waypoints so EtaCalculator's 5-point elevation smoother preserves
/// the climb and descent slopes accurately.
Gpx _predealGpx({bool includeEle = true}) {
  const steps = 6;
  final pts = <Wpt>[];
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    pts.add(
      Wpt(
        lat: 45.5040 + 0.0200 * t,
        lon: 25.5740 + 0.0200 * t,
        ele: includeEle ? 1030.0 + 590.0 * t : null,
      ),
    );
  }
  for (var i = steps - 1; i >= 0; i--) {
    final t = i / steps;
    pts.add(
      Wpt(
        lat: 45.5040 + 0.0200 * t,
        lon: 25.5740 + 0.0200 * t,
        ele: includeEle ? 1030.0 + 590.0 * t : null,
      ),
    );
  }
  return Gpx()
    ..trks = [
      Trk(trksegs: [Trkseg(trkpts: pts)]),
    ];
}

void main() {
  group('computeTrailTimeCheck', () {
    test('Predeal Nov 20 at 10:00 EET with 2h trail is ok', () {
      // 2026-11-20 10:00 EET (UTC+2) == 08:00 UTC
      final now = DateTime.utc(2026, 11, 20, 8, 0);
      final check = computeTrailTimeCheck(
        gpx: _predealGpx(),
        now: now,
        displayDurationSec: 7200,
      );

      expect(check, isNotNull);
      expect(check!.status, TrailTimeStatus.ok);
      expect(check.finishAt, now.add(const Duration(hours: 2)));
      expect(check.arriveTop.isAfter(now), isTrue);
      expect(check.arriveTop.isBefore(check.finishAt), isTrue);
      // Uphill half takes more than 50% of Tobler walking time.
      final toTopSec = check.arriveTop.difference(now).inSeconds;
      expect(toTopSec, greaterThan(3600));
      expect(toTopSec, lessThan(7200));
      expect(check.topLat, 45.5240);
      expect(check.topLon, 25.5940);
      expect(check.topEle, 1620.0);
    });

    test('Predeal Nov 20 at 15:30 EET with 2h trail is late and latestStart ~14:44 EET +-2m', () {
      // 2026-11-20 15:30 EET (UTC+2) == 13:30 UTC
      final now = DateTime.utc(2026, 11, 20, 13, 30);
      final check = computeTrailTimeCheck(
        gpx: _predealGpx(),
        now: now,
        displayDurationSec: 7200,
      );

      expect(check, isNotNull);
      expect(check!.status, TrailTimeStatus.late);
      expect(check.finishAt.isAfter(check.sunset), isTrue);

      // 14:44 EET == 12:44 UTC (+- 2 minutes).
      final expectedLatestStartUtc = DateTime.utc(2026, 11, 20, 12, 44);
      final diffMin = check.latestStart
          .toUtc()
          .difference(expectedLatestStartUtc)
          .inSeconds
          .abs() /
          60.0;
      expect(
        diffMin,
        lessThanOrEqualTo(2.0),
        reason: 'latestStart=${check.latestStart.toUtc()} vs expected $expectedLatestStartUtc',
      );
    });

    test('finishing within 30 min before sunset is tight', () {
      // 2026-11-20 14:25 EET == 12:25 UTC -> finishes 14:25 UTC (~19 min before ~14:44 UTC sunset)
      final now = DateTime.utc(2026, 11, 20, 12, 25);
      final check = computeTrailTimeCheck(
        gpx: _predealGpx(),
        now: now,
        displayDurationSec: 7200,
      );

      expect(check, isNotNull);
      expect(check!.status, TrailTimeStatus.tight);
      expect(check.finishAt.isBefore(check.sunset), isTrue);
      expect(
        check.sunset.difference(check.finishAt),
        lessThanOrEqualTo(const Duration(minutes: 30)),
      );
    });

    test('returns null when now is after sunset', () {
      // 2026-11-20 17:30 EET == 15:30 UTC (after ~14:44 UTC sunset)
      final now = DateTime.utc(2026, 11, 20, 15, 30);
      expect(
        computeTrailTimeCheck(
          gpx: _predealGpx(),
          now: now,
          displayDurationSec: 7200,
        ),
        isNull,
      );
    });

    test('returns null when GPX has no track or route points', () {
      expect(
        computeTrailTimeCheck(
          gpx: Gpx(),
          now: DateTime.utc(2026, 11, 20, 8, 0),
          displayDurationSec: 7200,
        ),
        isNull,
      );
    });

    test('sets topEle to null when GPX carries no elevation tags', () {
      final now = DateTime.utc(2026, 11, 20, 8, 0);
      final check = computeTrailTimeCheck(
        gpx: _predealGpx(includeEle: false),
        now: now,
        displayDurationSec: 7200,
      );

      expect(check, isNotNull);
      expect(check!.topEle, isNull);
      expect(check.finishAt, now.add(const Duration(hours: 2)));
    });

    test('falls back to Tobler ETA when displayDurationSec is omitted', () {
      final now = DateTime.utc(2026, 11, 20, 8, 0);
      final check = computeTrailTimeCheck(
        gpx: _predealGpx(),
        now: now,
      );

      expect(check, isNotNull);
      expect(check!.finishAt.isAfter(now), isTrue);
      expect(check.arriveTop.isAfter(now), isTrue);
      expect(check.arriveTop.isBefore(check.finishAt), isTrue);
    });
  });

  group('computeTrailTopPoint', () {
    test('returns topLat, topLon, topEle even after sunset when timeCheck is null', () {
      // 2026-11-20 17:30 EET == 15:30 UTC (after ~14:44 UTC sunset)
      final afterSunset = DateTime.utc(2026, 11, 20, 15, 30);
      final gpx = _predealGpx();

      expect(
        computeTrailTimeCheck(
          gpx: gpx,
          now: afterSunset,
          displayDurationSec: 7200,
        ),
        isNull,
      );

      final top = computeTrailTopPoint(gpx);
      expect(top, isNotNull);
      expect(top!.lat, 45.5240);
      expect(top.lon, 25.5940);
      expect(top.ele, 1620.0);
    });

    test('returns null elevation when GPX has no elevation tags', () {
      final top = computeTrailTopPoint(_predealGpx(includeEle: false));
      expect(top, isNotNull);
      expect(top!.lat, 45.5240);
      expect(top.lon, 25.5940);
      expect(top.ele, isNull);
    });

    test('returns null when GPX is null or empty', () {
      expect(computeTrailTopPoint(null), isNull);
      expect(computeTrailTopPoint(Gpx()), isNull);
    });
  });
}
