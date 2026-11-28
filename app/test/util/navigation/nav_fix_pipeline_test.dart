import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/util/navigation/fix_plausibility_gate.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';
import 'package:hiiko/util/navigation/nav_fix_pipeline.dart';
import 'package:hiiko/util/navigation/step_kalman_filter.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 9);

geo.Position _pos(
  double east,
  double north,
  int s, {
  double acc = 5,
  double speed = 1.2,
  double heading = 90,
  double altitude = 1450,
  double altitudeAccuracy = 3,
}) => geo.Position(
  latitude: _frame.lat(north),
  longitude: _frame.lon(east),
  timestamp: _t0.add(Duration(seconds: s)),
  accuracy: acc,
  altitude: altitude,
  altitudeAccuracy: altitudeAccuracy,
  heading: heading,
  headingAccuracy: 10,
  speed: speed,
  speedAccuracy: 0.5,
);

class _Rig {
  _Rig({
    bool isRecording = false,
    bool isCycling = false,
    geo.Position? seed,
    StrideStore? strideStore,
    List<({double lat, double lon})>? trailContext,
    int? Function()? activeSegmentHint,
  }) {
    engine = MountainPowerEngine(
      clock: () => now,
      onStatsFrozenChanged: frozenEvents.add,
    );
    pipeline = NavFixPipeline(
      engine: engine,
      isRecording: isRecording,
      isCycling: isCycling,
      consumeTierChange: () {
        final v = tierChange;
        tierChange = false;
        return v;
      },
      isActive: () => active,
      seed: seed,
      strideStore: strideStore,
      clock: () => now,
      startTicker: false,
      trailContext: trailContext,
      activeSegmentHint: activeSegmentHint,
    );
  }

  DateTime now = _t0;
  bool tierChange = false;
  bool active = true;
  final frozenEvents = <bool>[];
  late final MountainPowerEngine engine;
  late final NavFixPipeline pipeline;

  NavFixResult at(
    int s,
    double east,
    double north, {
    double acc = 5,
    double speed = 1.2,
  }) {
    now = _t0.add(Duration(seconds: s));
    return pipeline.onPosition(_pos(east, north, s, acc: acc, speed: speed));
  }

  void steps(int s, int total) {
    now = _t0.add(Duration(seconds: s));
    engine.ingestMotionEvent(
      MountainMotionEvent(
        kind: MountainMotionEventKind.steps,
        stepsTotal: total,
        at: now,
      ),
    );
  }

  void dispose() {
    pipeline.dispose();
    engine.dispose();
  }
}

void main() {
  group('navFixFromPosition', () {
    test("keeps the fix's own time; speed, course and altitude rules", () {
      final f = navFixFromPosition(_pos(0, 0, 7));
      expect(f.time, _t0.add(const Duration(seconds: 7)));
      expect(f.speedMps, 1.2);
      expect(f.courseDeg, 90);
      expect(f.altitudeM, 1450);
      expect(navFixFromPosition(_pos(0, 0, 0, speed: 0.3)).courseDeg, isNull);
      expect(
        navFixFromPosition(_pos(0, 0, 0, speed: double.nan)).speedMps,
        isNull,
      );
      expect(navFixFromPosition(_pos(0, 0, 0, speed: -1)).speedMps, isNull);
      expect(
        navFixFromPosition(
          _pos(0, 0, 0, altitude: 0, altitudeAccuracy: 0),
        ).altitudeM,
        isNull,
      );
    });
  });

  test('motionModeOf follows the engine', () {
    final rig = _Rig();
    addTearDown(rig.dispose);
    expect(motionModeOf(rig.engine), MotionMode.walking);
    rig.engine.setCycling(true);
    expect(motionModeOf(rig.engine), MotionMode.vehicle);
  });

  test('the seed is shown but never anchors the gate or the filter', () {
    final seed = _pos(1000, 0, -600);
    final rig = _Rig(seed: seed);
    addTearDown(rig.dispose);
    rig.now = _t0;
    final r0 = rig.pipeline.onPosition(seed);
    expect(r0.isSeed, isTrue);
    expect(r0.filtered!.lat, closeTo(seed.latitude, 1e-12));
    expect(rig.pipeline.lastFiltered, isNull);

    final r1 = rig.at(0, 0, 0);
    expect(r1.isSeed, isFalse);
    expect(r1.accepted, isTrue);
    expect(
      navDistanceM(
        _frame.lat(0),
        _frame.lon(0),
        r1.filtered!.lat,
        r1.filtered!.lon,
      ),
      lessThan(0.01),
    );
  });

  test('a 300 m jump is rejected and produces no filtered fix', () {
    final rig = _Rig();
    addTearDown(rig.dispose);
    for (var s = 0; s <= 12; s += 4) {
      expect(rig.at(s, 1.2 * s, 0).accepted, isTrue, reason: 'fix $s');
    }
    final jump = rig.at(13, 15, 300);
    expect(jump.verdict.reason, FixRejectReason.tooFast);
    expect(jump.filtered, isNull);
    expect(
      rig.pipeline.lastAcceptedRaw!.time,
      _t0.add(const Duration(seconds: 12)),
    );
    expect(rig.at(16, 19.2, 0).accepted, isTrue);
  });

  test('first fix after a tier change must be ≤ 15 m; the flag is used once', () {
    final rig = _Rig();
    addTearDown(rig.dispose);
    rig.at(0, 0, 0);
    rig.tierChange = true;
    expect(
      rig.at(1, 1.2, 0, acc: 20).verdict.reason,
      FixRejectReason.afterTierChange,
    );
    expect(rig.at(10, 16.0, 0, acc: 20).accepted, isTrue);
  });

  test('recording uses the 35 m accuracy ceiling, navigation 50 m', () {
    final rec = _Rig(isRecording: true);
    final nav = _Rig();
    addTearDown(rec.dispose);
    addTearDown(nav.dispose);
    expect(rec.at(0, 0, 0, acc: 40).verdict.reason, FixRejectReason.poorAccuracy);
    expect(nav.at(0, 0, 0, acc: 40).accepted, isTrue);
  });

  test('cycling raises the speed limit from 3.5 to 15 m/s', () {
    final hike = _Rig();
    final bike = _Rig(isCycling: true);
    addTearDown(hike.dispose);
    addTearDown(bike.dispose);
    for (final rig in [hike, bike]) {
      rig.at(0, 0, 0, speed: 10);
    }
    expect(
      hike.at(10, 100, 0, speed: 10).verdict.reason,
      FixRejectReason.tooFast,
    );
    expect(bike.at(10, 100, 0, speed: 10).accepted, isTrue);
    expect(bike.pipeline.isCycling, isTrue);
    expect(bike.engine.hasStepCounter, isFalse);
  });

  test(
    'standing with a counter: the tick pushes the freeze at 15 s and the '
    'filtered fixes become stationary',
    () {
      final rig = _Rig();
      addTearDown(rig.dispose);
      rig.steps(0, 0);
      FilteredFix? last;
      for (var s = 0; s <= 30; s++) {
        last = rig.at(s, s.isEven ? 2 : -2, 0, speed: 0.2).filtered ?? last;
        rig.pipeline.tick();
      }
      expect(rig.frozenEvents, [true]);
      expect(last!.stationary, isTrue);
      expect(last.speedMps, 0);
    },
  );

  test('the tick disposes the pipeline once the screen is gone', () {
    final rig = _Rig();
    addTearDown(rig.dispose);
    rig.at(0, 0, 0);
    rig.active = false;
    expect(rig.pipeline.tick(), isNull);
    expect(rig.at(1, 1.2, 0).accepted, isFalse);
  });

  test(
    'stride is learned while walking with a counter and saved on dispose',
    () async {
      final dir = Directory.systemTemp.createTempSync('stride_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = StrideStore(directory: () async => dir);
      final rig = _Rig(strideStore: store);
      // True stride 0.8 m: 1.5 steps/s at 1.2 m/s.
      for (var s = 0; s <= 62; s++) {
        rig.steps(s, (1.5 * s).floor());
        rig.at(s, 1.2 * s, 0, acc: 3);
        rig.pipeline.tick();
      }
      // One sample of ≈ 71.5 m / 90 steps (the filter lags a little): 0.9 × 0.72
      // + 0.1 × 0.79 ≈ 0.726.
      expect(rig.pipeline.strideM, closeTo(0.727, 0.003));
      rig.pipeline.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await store.load(), closeTo(rig.pipeline.strideM, 0.0006));
    },
  );

  group('StrideStore', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('stride_store'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('missing, garbage and out-of-range files load as null', () async {
      final store = StrideStore(directory: () async => dir);
      expect(await store.load(), isNull);
      File('${dir.path}/${StrideStore.fileName}').writeAsStringSync('{oops');
      expect(await store.load(), isNull);
      File(
        '${dir.path}/${StrideStore.fileName}',
      ).writeAsStringSync('{"strideM": 1.4}');
      expect(await store.load(), isNull);
    });

    test('save then load round-trips, rounded to mm', () async {
      final store = StrideStore(directory: () async => dir, clock: () => _t0);
      await store.save(0.74123);
      expect(await store.load(), 0.741);
      expect(
        File('${dir.path}/${StrideStore.fileName}').readAsStringSync(),
        '{"strideM":0.741,"savedAt":"2026-11-21T09:00:00.000Z"}',
      );
    });
  });

  group('I1-1 & I1-3 warmup and dual-path smoothing', () {
    test('warmup gate marks first 5 good fixes as isWarmup, locks on 6th', () {
      final rig = _Rig();
      addTearDown(rig.dispose);

      for (var i = 0; i < 5; i++) {
        final res = rig.at(i * 2, i * 5.0, 0, acc: 6);
        expect(res.accepted, isTrue);
        expect(res.filtered!.isWarmup, isTrue);
        expect(rig.pipeline.isWarmupLocked, isFalse);
      }

      final sixth = rig.at(10, 25.0, 0, acc: 6);
      expect(sixth.accepted, isTrue);
      expect(sixth.filtered!.isWarmup, isFalse);
      expect(rig.pipeline.isWarmupLocked, isTrue);
    });

    test(
      'dual-path: 50 m off-trail keeps filtered.lat/lon at ~50 m without pulling, '
      'while displayLat/displayLon populate after 3 fixes',
      () {
        final trail = [
          for (var n = 0.0; n <= 100.0; n += 10.0)
            (lat: _frame.lat(n), lon: _frame.lon(0)),
        ];
        final rig = _Rig(trailContext: trail);
        addTearDown(rig.dispose);

        NavFixResult? last;
        for (var i = 0; i < 4; i++) {
          last = rig.at(i * 4, 50.0, i * 6.0, acc: 5);
          expect(last.accepted, isTrue);
          if (i < 2) {
            expect(last.filtered!.displayLat, isNull);
          } else {
            expect(last.filtered!.displayLat, isNotNull);
            expect(last.filtered!.displayLon, isNotNull);
          }
        }
        // Raw/Kalman filtered coordinate remains ~50 m east (not snapped to trail)
        expect(_frame.east(last!.filtered!.lon), closeTo(50.0, 1.0));
        expect(_frame.east(last.filtered!.displayLon!), closeTo(50.0, 1.0));
      },
    );
  });
}
