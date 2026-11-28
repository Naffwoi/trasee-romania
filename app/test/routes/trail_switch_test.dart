import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/actions/launch_navigation.dart'
    show TrailPageNavAction, trailPageNavAction;
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show NavTrackPoint;
import 'package:hiiko/util/navigation/trail_switch_route.dart';

List<NavTrackPoint> _trail() => buildNavTrackPoints([
  for (var i = 0; i <= 10; i++)
    (lat: 45.0, lon: 25.0 + i * 0.001, ele: 1000.0 + i * 10),
]);

class _Calls {
  int valhalla = 0;
  int terrain = 0;
}

/// A fake router that returns a 3-point line ending exactly at the target.
List<SwitchPoint> _line(double lat, double lon, SwitchPoint end) => [
  (lat: lat, lon: lon, ele: 1100.0),
  (lat: (lat + end.lat) / 2, lon: (lon + end.lon) / 2, ele: 1050.0),
  end,
];

Future<TrailSwitchPlan> _plan({
  required double? lat,
  required double? lon,
  required bool online,
  required _Calls calls,
  bool valhallaWorks = true,
  bool terrainWorks = true,
  List<NavTrackPoint>? trail,
}) => planTrailSwitch(
  userLat: lat,
  userLon: lon,
  trailPoints: trail ?? _trail(),
  online: online,
  valhallaApproach: (tail) async {
    calls.valhalla++;
    if (!valhallaWorks) return null;
    final t = tail.first;
    return _line(lat!, lon!, (lat: t.lat, lon: t.lon, ele: t.ele));
  },
  terrainApproach: (join) async {
    calls.terrain++;
    if (!terrainWorks) return null;
    return _line(lat!, lon!, (lat: join.lat, lon: join.lon, ele: join.ele));
  },
);

void main() {
  group('planTrailSwitch', () {
    test('no position', () async {
      final calls = _Calls();
      final plan = await _plan(lat: null, lon: 25, online: true, calls: calls);
      expect(plan.failure, TrailSwitchFailure.noPosition);
      expect(calls.valhalla + calls.terrain, 0);
    });

    test('a trail with fewer than 2 valid points', () async {
      final plan = await _plan(
        lat: 45.001,
        lon: 25.003,
        online: true,
        calls: _Calls(),
        trail: _trail().take(1).toList(),
      );
      expect(plan.failure, TrailSwitchFailure.badTrail);
    });

    test('more than 3 km away is refused with the distance', () async {
      final calls = _Calls();
      final plan = await _plan(lat: 45.06, lon: 25.005, online: true, calls: calls);
      expect(plan.failure, TrailSwitchFailure.tooFar);
      expect(plan.distanceToTrailM, greaterThan(kTrailSwitchMaxApproachM));
      expect(calls.valhalla + calls.terrain, 0);
    });

    test('within 50 m joins directly, no router call', () async {
      final calls = _Calls();
      final plan = await _plan(lat: 45.0002, lon: 25.0035, online: true, calls: calls);
      expect(plan.failure, isNull);
      expect(plan.approach, TrailSwitchApproach.none);
      expect(plan.approachM, 0);
      expect(calls.valhalla + calls.terrain, 0);
      expect(plan.route.last.lon, closeTo(25.010, 1e-9));
    });

    test('online uses Valhalla and not the terrain router', () async {
      final calls = _Calls();
      final plan = await _plan(lat: 45.002, lon: 25.0035, online: true, calls: calls);
      expect(plan.approach, TrailSwitchApproach.valhalla);
      expect(calls.valhalla, 1);
      expect(calls.terrain, 0);
      expect(plan.approachM, greaterThan(200));
      expect(plan.route.first.lat, closeTo(45.002, 1e-9));
    });

    test('offline switch uses the terrain router', () async {
      final calls = _Calls();
      final plan = await _plan(lat: 45.002, lon: 25.0035, online: false, calls: calls);
      expect(plan.approach, TrailSwitchApproach.terrain);
      expect(calls.valhalla, 0);
      expect(calls.terrain, 1);
    });

    test('Valhalla failing online falls back to terrain', () async {
      final calls = _Calls();
      final plan = await _plan(
        lat: 45.002,
        lon: 25.0035,
        online: true,
        calls: calls,
        valhallaWorks: false,
      );
      expect(plan.approach, TrailSwitchApproach.terrain);
      expect(calls.valhalla, 1);
      expect(calls.terrain, 1);
    });

    test('nothing works: a straight line, still a valid route', () async {
      final plan = await _plan(
        lat: 45.002,
        lon: 25.0035,
        online: false,
        calls: _Calls(),
        terrainWorks: false,
      );
      expect(plan.failure, isNull);
      expect(plan.approach, TrailSwitchApproach.straight);
      expect(plan.route.length, greaterThan(9));
    });

    test('a router that throws counts as a failure, not a crash', () async {
      final plan = await planTrailSwitch(
        userLat: 45.002,
        userLon: 25.0035,
        trailPoints: _trail(),
        online: true,
        valhallaApproach: (_) async => throw StateError('boom'),
        terrainApproach: (_) async => throw StateError('boom'),
      );
      expect(plan.approach, TrailSwitchApproach.straight);
    });

    test('an approach that ends far from the trail is rejected', () async {
      final calls = _Calls();
      final plan = await planTrailSwitch(
        userLat: 45.002,
        userLon: 25.0035,
        trailPoints: _trail(),
        online: true,
        valhallaApproach: (_) async {
          calls.valhalla++;
          return _line(45.002, 25.0035, (lat: 45.01, lon: 25.0, ele: 0.0));
        },
        terrainApproach: (_) async => null,
      );
      expect(calls.valhalla, 1);
      expect(plan.approach, TrailSwitchApproach.straight);
    });
  });

  group('trailPageNavAction', () {
    const nav = ActiveNavSession(
      trailId: 'a',
      trailName: 'A',
      isRecordingOnly: false,
    );
    const rec = ActiveNavSession(
      trailId: null,
      trailName: '',
      isRecordingOnly: true,
    );

    test('no hike: start', () {
      expect(
        trailPageNavAction(
          hostState: NavHostState.none,
          session: null,
          trailId: 'a',
        ),
        TrailPageNavAction.start,
      );
    });

    test('same trail or a recording: back to the hike', () {
      expect(
        trailPageNavAction(
          hostState: NavHostState.minimised,
          session: nav,
          trailId: 'a',
        ),
        TrailPageNavAction.returnToHike,
      );
      expect(
        trailPageNavAction(
          hostState: NavHostState.minimised,
          session: rec,
          trailId: 'b',
        ),
        TrailPageNavAction.returnToHike,
      );
    });

    test('another trail while navigating: switch', () {
      expect(
        trailPageNavAction(
          hostState: NavHostState.minimised,
          session: nav,
          trailId: 'b',
        ),
        TrailPageNavAction.switchTrail,
      );
    });

    test('an unsynced trail (empty id) never offers a switch', () {
      expect(
        trailPageNavAction(
          hostState: NavHostState.minimised,
          session: nav,
          trailId: '',
        ),
        TrailPageNavAction.returnToHike,
      );
    });
  });
}
