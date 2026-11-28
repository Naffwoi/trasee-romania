import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';
import 'package:hiiko/util/route/track_position_matcher.dart';

// Straight synthetic trail north along lon 25.0; 1 m north = 1/111320 deg.
const _lon = 25.0;
final _mPerDegLon = 111320.0 * math.cos(45.0 * math.pi / 180.0);

ml.Geographic _at(double northM, {double eastM = 0}) =>
    ml.Geographic(lat: 45.0 + northM / 111320.0, lon: _lon + eastM / _mPerDegLon);

TrackMatchDetail _detail(double northM, double eastM, {bool offTrail = false, int consecutiveOff = 0}) =>
    TrackMatchDetail(
      isOffTrail: offTrail,
      alongTrackMeters: northM,
      crossTrackMeters: eastM.abs(),
      matchedPoint: _at(northM),
      segmentIndex: (northM / 100).floor(),
      consecutiveOffTrailFixes: consecutiveOff,
    );

void main() {
  test('±12 m zig-zag along the trail: after 3 fixes the dot stays on the line', () {
    final s = DisplaySnapper();
    final out = <DisplayPosition>[];
    for (var i = 0; i < 20; i++) {
      final north = i * 10.0;
      final east = i.isEven ? 12.0 : -12.0;
      out.add(s.update(detail: _detail(north, east), fix: _at(north, eastM: east), accuracyM: 10.0));
    }
    expect(out.take(2).every((p) => !p.snapped), isTrue);
    for (final p in out.skip(2)) {
      expect(p.snapped, isTrue);
      expect((p.lon - _lon).abs() * _mPerDegLon, lessThan(0.01));
    }
  });

  test('a real 60 m side step leaves the line after 2 fixes', () {
    final s = DisplaySnapper();
    for (var i = 0; i < 5; i++) {
      s.update(detail: _detail(i * 10.0, 3.0), fix: _at(i * 10.0, eastM: 3.0), accuracyM: 8.0);
    }
    expect(s.isSnapped, isTrue);
    final first = s.update(detail: _detail(50, 60), fix: _at(50, eastM: 60), accuracyM: 8.0);
    expect(first.snapped, isTrue, reason: 'one fix beyond 25 m is not enough');
    final second = s.update(detail: _detail(52, 61), fix: _at(52, eastM: 61), accuracyM: 8.0);
    expect(second.snapped, isFalse);
    expect((second.lon - _lon) * _mPerDegLon, closeTo(61.0, 0.5));
  });

  test('matcher off-trail leaves at once', () {
    final s = DisplaySnapper();
    for (var i = 0; i < 4; i++) {
      s.update(detail: _detail(i * 10.0, 2.0), fix: _at(i * 10.0, eastM: 2.0), accuracyM: 5.0);
    }
    final p = s.update(detail: _detail(40, 20, offTrail: true, consecutiveOff: 1), fix: _at(40, eastM: 20), accuracyM: 5.0);
    expect(p.snapped, isFalse);
  });

  test('an along-track jump (switchback leg change) resets the confidence', () {
    final s = DisplaySnapper();
    s.update(detail: _detail(0, 2), fix: _at(0, eastM: 2), accuracyM: 5.0);
    s.update(detail: _detail(10, 2), fix: _at(10, eastM: 2), accuracyM: 5.0);
    // Ground moved 10 m but along jumped 400 m.
    final p = s.update(detail: _detail(410, 2), fix: _at(20, eastM: 2), accuracyM: 5.0);
    expect(p.snapped, isFalse);
  });

  test('NaN accuracy uses 15 m and never publishes NaN', () {
    final s = DisplaySnapper();
    final p = s.update(detail: _detail(0, 5), fix: _at(0, eastM: 5), accuracyM: double.nan);
    expect(p.accuracyM, 15.0);
    expect(p.lat.isFinite && p.lon.isFinite, isTrue);
  });

  test('recording: onFilteredFix publishes the filtered fix unsnapped', () {
    final c = NavTrackProgressController(
      isRecording: true,
      demGrid: DemTileGrid(),
      isActive: () => true,
      isFrozen: () => false,
      isOnline: () => false,
      isLiveConfigured: () => false,
      localeCode: () => 'ro',
      userAltitudeM: () => null,
      currentGeoFix: () => null,
      lastInterpolatedPosition: () => null,
      onAnimateMarkerTo: (_, _, _) {},
      onPushOffTrailSource: (_) {},
      onPushOffTrailGeoJson: (_) {},
      onOffTrailAlert: (_, _) {},
    );
    addTearDown(c.dispose);
    c.onFilteredFix(FilteredFix(
      lat: 45.0,
      lon: 25.0,
      accuracyM: 6.0,
      time: DateTime.utc(2026, 11, 22),
      speedMps: 1.0,
      stationary: false,
    ));
    expect(c.displayPosition.value?.snapped, isFalse);
    expect(c.displayPosition.value?.lat, 45.0);
    c.onFilteredFix(FilteredFix(
      lat: double.nan,
      lon: 25.0,
      accuracyM: 6.0,
      time: DateTime.utc(2026, 11, 22),
      speedMps: 0.0,
      stationary: true,
    ));
    expect(c.displayPosition.value?.lat, 45.0, reason: 'NaN never published');
  });
}
