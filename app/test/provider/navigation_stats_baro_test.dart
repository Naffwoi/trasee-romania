import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

NavigateResponse _response() => const NavigateResponse(
  shape: [
    [45.40, 25.50],
    [45.41, 25.50],
  ],
  maneuvers: [
    NavigateManeuver(
      instruction: 'Start',
      length: 0.0,
      beginShapeIndex: 0,
      bearing: 0.0,
    ),
  ],
);

Position _pos(DateTime at, {double altitude = 0, double accuracy = 6}) =>
    Position(
      latitude: 45.40,
      longitude: 25.50,
      timestamp: at,
      accuracy: accuracy,
      altitude: altitude,
      altitudeAccuracy: 5,
      heading: 0,
      headingAccuracy: 5,
      speed: 1.0,
      speedAccuracy: 1,
    );

void main() {
  late StreamController<BaroSample> source;
  late ProviderContainer container;
  late NavigationStatsNotifierProvider provider;
  final t0 = DateTime.utc(2026, 11, 21, 8);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  setUp(() {
    source = StreamController<BaroSample>.broadcast(sync: true);
    container = ProviderContainer(
      overrides: [
        baroSampleStreamFactoryProvider.overrideWithValue(() => source.stream),
      ],
    );
    provider = navigationStatsProvider(_response());
    container.listen(provider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await source.close();
  });

  test('2 h replay: drift 1 hPa, noise ±0.3 m, noisy GPS altitude ignored', () {
    final n = container.read(provider.notifier);
    final rnd = Random(42);
    double truth(int s) =>
        s <= 3600 ? 1000 + 600 * s / 3600 : 1600 - 400 * (s - 3600) / 3600;

    source.add(BaroSample(relM: 0, at: at(0)));
    n.onPosition(_pos(at(0), altitude: 1000));
    for (var s = 1; s <= 7200; s++) {
      final drift = 8.5 * s / 7200;
      final noise = rnd.nextDouble() * 0.6 - 0.3;
      source.add(BaroSample(relM: truth(s) - 1000 + drift + noise, at: at(s)));
      if (s % 5 == 0) {
        n.onTerrainElevation(
          truth(s) + rnd.nextDouble() * 10 - 5,
          accuracyM: 6,
          at: at(s),
        );
        // GPS altitude wobbles ±40 m: must not count while baro is fresh.
        n.onPosition(_pos(at(s), altitude: truth(s) + 40 * sin(s / 60)));
      }
    }
    final st = container.read(provider);
    expect(st.elevationGainMeters, closeTo(600, 30));
    expect(st.elevationLossMeters, closeTo(400, 20));
    expect(n.baroAltitudeM, closeTo(1200, 5));
  });

  test('no accumulation while stationary; re-anchors after', () {
    final n = container.read(provider.notifier);
    source.add(BaroSample(relM: 0, at: at(0)));
    n.onPosition(_pos(at(0)));
    n.setStationary(true);
    for (var s = 1; s <= 50; s++) {
      source.add(BaroSample(relM: s.toDouble(), at: at(s)));
    }
    expect(container.read(provider).elevationGainMeters, 0);
    n.setStationary(false);
    for (var s = 51; s <= 60; s++) {
      source.add(BaroSample(relM: 50.0 + (s - 50), at: at(s)));
    }
    // Reference re-anchored at the first sample after unfreezing (mean ~47),
    // then +10 m climbed -> between 3 and 13 m, never the 50 m frozen climb.
    final gain = container.read(provider).elevationGainMeters;
    expect(gain, greaterThanOrEqualTo(3));
    expect(gain, lessThan(14));
  });

  test('GPS elevation takes over when the barometer goes stale', () {
    final n = container.read(provider.notifier);
    source.add(BaroSample(relM: 0, at: at(0)));
    n.onPosition(_pos(at(0), altitude: 900));
    n.onPosition(_pos(at(20), altitude: 1000));
    n.onPosition(_pos(at(21), altitude: 1010));
    expect(container.read(provider).elevationGainMeters, closeTo(10, 1e-9));
    expect(n.baroAltitudeM, isNull);
  });

  test('without any barometer the GPS path is unchanged', () {
    final n = container.read(provider.notifier);
    n.onPosition(_pos(at(0), altitude: 1000));
    n.onPosition(_pos(at(1), altitude: 1005));
    expect(container.read(provider).elevationGainMeters, closeTo(5, 1e-9));
    expect(n.baroAltitudeM, isNull);
  });

  test(
    'handoff: without barometer onFilteredFix uses WeightedGpsAltitudeFilter to damp spikes; '
    'with barometer active BaroAltitudeFilter stays primary',
    () {
      // Case 1: no barometer samples -> onFilteredFix uses WeightedGpsAltitudeFilter
      final nNoBaro = container.read(provider.notifier);
      final frame = LocalFrame(45.40, 25.50);
      final samples = [
        (north: 0.0, ele: 1000.0, vAcc: 3.0, s: 0),
        (north: 10.0, ele: 1025.0, vAcc: 45.0, s: 5),
        (north: 20.0, ele: 1002.0, vAcc: 4.0, s: 10),
        (north: 30.0, ele: 1001.0, vAcc: 3.0, s: 15),
      ];
      for (final p in samples) {
        nNoBaro.onFilteredFix(
          FilteredFix(
            lat: frame.lat(p.north),
            lon: frame.lon(0),
            accuracyM: 5,
            time: at(p.s),
            speedMps: 1.5,
            stationary: false,
            altitudeM: p.ele,
            verticalAccuracyM: p.vAcc,
          ),
        );
      }
      // Without EWMA, raw 1000->1025 would add +25 m gain. With EWMA, 0 m.
      expect(container.read(provider).elevationGainMeters, 0.0);

      // Case 2: active barometer -> BaroAltitudeFilter remains primary over onFilteredFix
      source.add(BaroSample(relM: 0, at: at(20)));
      nNoBaro.onFilteredFix(
        FilteredFix(
          lat: frame.lat(40),
          lon: frame.lon(0),
          accuracyM: 5,
          time: at(21),
          speedMps: 1.5,
          stationary: false,
          altitudeM: 1200, // large GPS alt jump must be ignored while baro is active
          verticalAccuracyM: 3.0,
        ),
      );
      expect(container.read(provider).elevationGainMeters, 0.0);
    },
  );

  test(
    'NAV-04: >10s barometer dropout falls back to WeightedGpsAltitudeFilter instead of raw GPS altitude',
    () {
      final n = container.read(provider.notifier);
      final frame = LocalFrame(45.40, 25.50);

      // Barometer is initially active at t=0..2s.
      source.add(BaroSample(relM: 0, at: at(0)));
      n.onFilteredFix(
        FilteredFix(
          lat: frame.lat(0),
          lon: frame.lon(0),
          accuracyM: 5,
          time: at(0),
          speedMps: 1.5,
          stationary: false,
          altitudeM: 1000,
          verticalAccuracyM: 3.0,
        ),
      );
      source.add(BaroSample(relM: 0, at: at(2)));

      // Barometer drops out for >10s (maxBaroAge = 10s). At t=20s..35s, GPS
      // altitude has a high-vAcc +25 m spike that WeightedGpsAltitudeFilter
      // damps to 0 m gain (raw GPS fallback would wrongly add +25 m).
      final postDropout = [
        (north: 10.0, ele: 1000.0, vAcc: 3.0, s: 20),
        (north: 20.0, ele: 1025.0, vAcc: 45.0, s: 25),
        (north: 30.0, ele: 1002.0, vAcc: 4.0, s: 30),
        (north: 40.0, ele: 1001.0, vAcc: 3.0, s: 35),
      ];
      for (final p in postDropout) {
        n.onFilteredFix(
          FilteredFix(
            lat: frame.lat(p.north),
            lon: frame.lon(0),
            accuracyM: 5,
            time: at(p.s),
            speedMps: 1.5,
            stationary: false,
            altitudeM: p.ele,
            verticalAccuracyM: p.vAcc,
          ),
        );
      }

      expect(n.baroAltitudeM, isNull);
      expect(container.read(provider).elevationGainMeters, 0.0);
    },
  );
}
