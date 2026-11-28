import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 9);

FilteredFix _ff(
  double north, {
  double acc = 5,
  double speed = 1.2,
  double? alt,
  int s = 0,
}) => FilteredFix(
  lat: _frame.lat(north),
  lon: _frame.lon(0),
  accuracyM: acc,
  time: _t0.add(Duration(seconds: s)),
  speedMps: speed,
  stationary: false,
  altitudeM: alt,
);

void main() {
  late ProviderContainer container;
  late NavigateResponse response;

  setUp(() {
    container = ProviderContainer();
    response = NavigateResponse(
      shape: const [
        [47.0, 9.0],
        [47.001, 9.0],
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
    // Autodispose provider: keep it alive for the whole test.
    container.listen(navigationStatsProvider(response), (_, _) {});
  });
  tearDown(() => container.dispose());

  NavigationStatsNotifier n() =>
      container.read(navigationStatsProvider(response).notifier);
  NavigationStats read() => container.read(navigationStatsProvider(response));

  test('steps below 5 m do not count until the anchor is 5 m away', () {
    n().onFilteredFix(_ff(0));
    n().onFilteredFix(_ff(3));
    expect(read().distanceMeters, 0);
    n().onFilteredFix(_ff(6));
    expect(read().distanceMeters, closeTo(6, 0.01));
  });

  test('the minimum step grows with accuracy / 2', () {
    n().onFilteredFix(_ff(0, acc: 20));
    n().onFilteredFix(_ff(8, acc: 20));
    expect(read().distanceMeters, 0);
    n().onFilteredFix(_ff(12, acc: 20));
    expect(read().distanceMeters, closeTo(12, 0.01));
  });

  test('a re-anchor moves the anchor without adding distance', () {
    n().onFilteredFix(_ff(0));
    n().onFilteredFix(_ff(500), reanchor: true);
    expect(read().distanceMeters, 0);
    n().onFilteredFix(_ff(510));
    expect(read().distanceMeters, closeTo(10, 0.01));
  });

  test('speed comes from the filter; NaN → 0', () {
    n().onFilteredFix(_ff(0, speed: 1.2));
    expect(read().currentSpeedKmh, closeTo(4.32, 1e-9));
    n().onFilteredFix(_ff(0, speed: double.nan));
    expect(read().currentSpeedKmh, 0);
  });

  test('stationary freezes distance and speed', () {
    n().onFilteredFix(_ff(0));
    n().setStationary(true);
    n().onFilteredFix(_ff(50));
    expect(read().distanceMeters, 0);
    expect(read().currentSpeedKmh, 0);
  });

  test('elevation uses EWMA GPS altitude filter with distance and noise thresholds', () {
    // 0 m horizontal movement -> elevation jump does not accumulate
    n().onFilteredFix(_ff(0, alt: 1450, s: 0));
    n().onFilteredFix(_ff(0, alt: 1460, s: 2));
    expect(read().elevationGainMeters, 0.0);

    // Steady climb over >= 5 m distance accumulates via WeightedGpsAltitudeFilter
    for (var i = 1; i <= 20; i++) {
      n().onFilteredFix(_ff(i * 5.0, alt: 1450.0 + i * 1.0, s: i * 4));
    }
    expect(read().elevationGainMeters, greaterThan(15.0));
    expect(read().elevationGainMeters, lessThanOrEqualTo(20.5));
  });

  test('stats consume raw lat/lon and ignore displayLat/displayLon', () {
    n().onFilteredFix(_ff(0, s: 0));
    n().onFilteredFix(
      FilteredFix(
        lat: _frame.lat(10),
        lon: _frame.lon(0),
        accuracyM: 5,
        time: _t0.add(const Duration(seconds: 8)),
        speedMps: 1.2,
        stationary: false,
        displayLat: _frame.lat(500),
        displayLon: _frame.lon(500),
      ),
    );
    expect(read().distanceMeters, closeTo(10, 0.05));
  });

  test('minDistanceStepM is 5 m', () {
    expect(NavigationStatsNotifier.minDistanceStepM, 5.0);
  });
}
