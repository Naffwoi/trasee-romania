import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/util/navigation/fix_plausibility_gate.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

import 'replay_harness.dart';

/// The real stats notifier behind the replay.
class _StatsSink implements ReplayStatsSink {
  _StatsSink(this._container, this._response) {
    _container.listen(navigationStatsProvider(_response), (_, _) {});
  }

  final ProviderContainer _container;
  final NavigateResponse _response;

  NavigationStatsNotifier get _n =>
      _container.read(navigationStatsProvider(_response).notifier);

  @override
  void onFilteredFix(FilteredFix fix, {required bool reanchor}) =>
      _n.onFilteredFix(fix, reanchor: reanchor);

  @override
  void setStationary(bool stationary) => _n.setStationary(stationary);

  @override
  double get distanceMeters =>
      _container.read(navigationStatsProvider(_response)).distanceMeters;
}

/// Strava's stop point at Terasa (main plan T9).
const _terasa = (lat: 45.48395, lon: 25.59129);

void main() {
  final skip = fieldFixturesSkipReason;

  group('field replay 2026-11-21 (Strava stream, synthetic 1 Hz GPS)', () {
    late ReplayResult res;

    setUpAll(() {
      if (skip != null) return;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final response = NavigateResponse(
        shape: const [
          [0.0, 0.0],
          [0.001, 0.0],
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
      res = replayStrava(loadStravaPoints(), _StatsSink(container, response));
    });

    test('recorded distance is within 6 % of the true path', () {
      // Measured: truth 13 181 m, stats 12 792 m (ratio 0.971). Before Wave
      // F the same hike recorded 16.7 km on Strava and lost holes in the app.
      final ratio = res.statsDistanceM / res.truthDistanceM;
      expect(ratio, inInclusiveRange(0.94, 1.06), reason: 'ratio $ratio');
    }, skip: skip);

    test('the dot does not move during the 50 min break', () {
      final first = res.dots.entries
          .firstWhere((e) => e.key >= longBreak.start * 10 + 30)
          .value;
      expect(maxDistanceInWindow(res.dots, longBreak, first), lessThan(15));
    }, skip: skip);

    test('at Terasa the dot stays within 25 m of where Strava was (T9)', () {
      expect(maxDistanceInWindow(res.dots, terasaStop, _terasa), lessThan(25));
    }, skip: skip);

    test('in the jumpy stop the dot stays within 25 m of the true spot', () {
      expect(
        maxDistanceInWindow(res.dots, jumpyStop, res.jumpyMedian),
        lessThan(25),
      );
    }, skip: skip);

    test('the gate did real work and re-anchored only rarely', () {
      expect(res.gateRejects, greaterThan(500)); // the stop jumps
      expect(res.reanchors, lessThanOrEqualTo(5));
    }, skip: skip);
  });

  group('field replay 2026-11-21 (the app recording)', () {
    test(
      'the 377 m / 67.9 s and 35 m / 5.0 s jumps are rejected; the gate '
      're-anchors right after; no accepted step > 20 m is faster than 3.5 m/s',
      () {
        final fixes = loadAppRecording();
        expect(fixes, hasLength(454));
        final r = replayAppRecordingThroughGate(fixes);
        final rejected = [
          for (var i = 0; i < r.verdicts.length; i++)
            if (!r.verdicts[i].accepted &&
                r.verdicts[i].reason != FixRejectReason.belowMinDistance)
              i,
        ];
        final minDistRejected = [
          for (var i = 0; i < r.verdicts.length; i++)
            if (!r.verdicts[i].accepted && !rejected.contains(i))
              r.verdicts[i].reason,
        ];
        final reanchored = [
          for (var i = 0; i < r.verdicts.length; i++)
            if (r.verdicts[i].reanchored) i,
        ];
        expect(rejected, [1, 2, 9, 10]);
        expect(minDistRejected, isNotEmpty);
        expect(
          minDistRejected.every((reason) => reason == FixRejectReason.belowMinDistance),
          isTrue,
        );
        expect(r.verdicts[1].reason, FixRejectReason.tooFast);
        expect(r.verdicts[9].reason, FixRejectReason.tooFast);
        expect(reanchored, [3, 11]);
        expect(r.worstAcceptedSpeedOver20m, lessThan(3.5)); // measured 1.24
      },
      skip: skip,
    );
  });
}
