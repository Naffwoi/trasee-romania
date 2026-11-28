import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart' as geo;
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/util/navigation/fix_plausibility_gate.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';
import 'package:hiiko/util/navigation/nav_fix_pipeline.dart';

/// Field data of the 2026-11-21 hike (DF-7). Not committed by default:
/// every test that needs it skips with [fieldFixturesSkipReason].
const String fieldFixtureDir = 'test/fixtures/field/2026-11-21';

/// `skip:` value — null (run) when the fixtures are present.
String? get fieldFixturesSkipReason {
  final ok =
      File('$fieldFixtureDir/strava_stream_10s.json').existsSync() &&
      File('$fieldFixtureDir/app_recording.gpx').existsSync();
  return ok ? null : 'field fixtures not present (DF-7)';
}

/// Half-open index window `[start, end)` into the Strava 10 s stream.
class IndexWindow {
  const IndexWindow(this.start, this.end);
  final int start;
  final int end;
  bool contains(int i) => i >= start && i < end;
}

/// Stops measured on `strava_stream_10s.json` (plan Correction 17).
const IndexWindow terasaStop = IndexWindow(916, 976);
const IndexWindow jumpyStop = IndexWindow(1165, 1330);
const IndexWindow longBreak = IndexWindow(1557, 1855);

/// Synthetic GPS holes (no fixes at all): 3 min, 5 min and 16 min, like T2.
const List<IndexWindow> replayGaps = [
  IndexWindow(300, 318),
  IndexWindow(600, 630),
  IndexWindow(1400, 1496),
];

/// One Strava point: lat, lon, elevation (m).
typedef StravaPoint = ({double lat, double lon, double ele});

/// `{"scalars": [...], "n": 24274, "pts": [[lat, lon, eleInt, distMInt], ...]}`
/// — every 10th point of the 1 Hz stream, so point i is at i × 10 s.
List<StravaPoint> loadStravaPoints([String dir = fieldFixtureDir]) {
  final json =
      jsonDecode(File('$dir/strava_stream_10s.json').readAsStringSync())
          as Map<String, Object?>;
  return [
    for (final p in (json['pts']! as List).cast<List<Object?>>())
      (
        lat: (p[0]! as num).toDouble(),
        lon: (p[1]! as num).toDouble(),
        ele: (p[2]! as num).toDouble(),
      ),
  ];
}

/// `app_recording.gpx` as fixes (the GPX has no accuracy: 10 m assumed).
List<NavFix> loadAppRecording([String dir = fieldFixtureDir]) {
  final text = File('$dir/app_recording.gpx').readAsStringSync();
  final pt = RegExp(r'<trkpt\b([^>]*)>(.*?)</trkpt>', dotAll: true);
  final lat = RegExp(r'lat="([-\d.]+)"');
  final lon = RegExp(r'lon="([-\d.]+)"');
  final time = RegExp(r'<time>([^<]+)</time>');
  return [
    for (final m in pt.allMatches(text))
      NavFix(
        lat: double.parse(lat.firstMatch(m.group(1)!)!.group(1)!),
        lon: double.parse(lon.firstMatch(m.group(1)!)!.group(1)!),
        accuracyM: 10,
        time: DateTime.parse(time.firstMatch(m.group(2)!)!.group(1)!),
      ),
  ];
}

/// Where the replay sends filtered fixes and the freeze flag (the real
/// `NavigationStatsNotifier` in the test).
abstract class ReplayStatsSink {
  void onFilteredFix(FilteredFix fix, {required bool reanchor});
  void setStationary(bool stationary);
  double get distanceMeters;
}

class ReplayResult {
  ReplayResult({
    required this.truthDistanceM,
    required this.statsDistanceM,
    required this.dots,
    required this.filtered,
    required this.jumpyMedian,
    required this.gateRejects,
    required this.kalmanRejects,
    required this.reanchors,
  });

  /// Length of the 1 Hz truth path (interpolated Strava, jumpy stop = its
  /// median point).
  final double truthDistanceM;
  final double statsDistanceM;

  /// Held dot (camera rule: a stationary, non-re-anchored fix does not move
  /// it) per second that had an accepted fix.
  final Map<int, ({double lat, double lon})> dots;
  final Map<int, FilteredFix> filtered;
  final ({double lat, double lon}) jumpyMedian;
  final int gateRejects;
  final int kalmanRejects;
  final int reanchors;
}

/// Box–Muller.
double _gauss(math.Random r) {
  final u1 = r.nextDouble().clamp(1e-12, 1.0);
  final u2 = r.nextDouble();
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
}

double _median(List<double> v) {
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

/// Replays the hike at 1 Hz through the REAL power engine, gate, filter and
/// stats, with a synthetic but realistic GPS error model:
/// - walking and clean stops: Gauss–Markov drift (σ 6 m, τ 900 s) plus
///   white noise σ 2 m, reported accuracy 8 m;
/// - clean stops (Terasa, long break): multipath jumps of 60–400 m, 1–3 s
///   long, starting with probability 1/60 per second, accuracy 9 m;
/// - the jumpy stop: the real Strava positions (60–566 m jumps) + σ 1.5 m;
/// - [replayGaps]: no fixes.
/// Steps: truth distance / 0.72 m, delivered every 2 s; 0 during stops.
ReplayResult replayStrava(
  List<StravaPoint> pts,
  ReplayStatsSink stats, {
  int seed = 20261121,
}) {
  final jumpyLat = _median([
    for (var i = jumpyStop.start; i < jumpyStop.end; i++) pts[i].lat,
  ]);
  final jumpyLon = _median([
    for (var i = jumpyStop.start; i < jumpyStop.end; i++) pts[i].lon,
  ]);
  bool still(int i) =>
      terasaStop.contains(i) || jumpyStop.contains(i) || longBreak.contains(i);
  ({double lat, double lon}) truthOf(int i) => jumpyStop.contains(i)
      ? (lat: jumpyLat, lon: jumpyLon)
      : (lat: pts[i].lat, lon: pts[i].lon);
  ({double lat, double lon}) truthAt(int s) {
    final i = s ~/ 10;
    if (i + 1 >= pts.length) return truthOf(pts.length - 1);
    final f = (s % 10) / 10;
    final a = truthOf(i), b = truthOf(i + 1);
    return (lat: a.lat + (b.lat - a.lat) * f, lon: a.lon + (b.lon - a.lon) * f);
  }

  final n = (pts.length - 1) * 10;
  // Cumulative steps per second.
  final cum = List<int>.filled(n + 1, 0);
  var carry = 0.0;
  for (var s = 1; s <= n; s++) {
    if (still(s ~/ 10)) {
      cum[s] = cum[s - 1];
      continue;
    }
    final a = truthAt(s - 1), b = truthAt(s);
    carry += navDistanceM(a.lat, a.lon, b.lat, b.lon) / 0.72;
    final whole = carry.floor();
    carry -= whole;
    cum[s] = cum[s - 1] + whole;
  }

  final t0 = DateTime.utc(2026, 11, 21, 7, 40);
  var now = t0;
  final engine = MountainPowerEngine(
    clock: () => now,
    onStatsFrozenChanged: stats.setStationary,
  );
  final pipeline = NavFixPipeline(
    engine: engine,
    isRecording: true,
    consumeTierChange: () => false,
    isActive: () => true,
    clock: () => now,
    startTicker: false,
  );

  final r = math.Random(seed);
  final decay = math.exp(-1 / 900);
  final drive = math.sqrt(1 - decay * decay);
  var driftE = 0.0, driftN = 0.0;
  var jumpLeft = 0;
  var jumpE = 0.0, jumpN = 0.0;
  var truthDist = 0.0;
  ({double lat, double lon})? lastTruth;
  ({double lat, double lon})? held;
  final dots = <int, ({double lat, double lon})>{};
  final filtered = <int, FilteredFix>{};
  var gateRejects = 0, kalmanRejects = 0, reanchors = 0;

  for (var s = 0; s <= n; s++) {
    final i = s ~/ 10;
    now = t0.add(Duration(seconds: s));
    driftE = decay * driftE + drive * 6 * _gauss(r);
    driftN = decay * driftN + drive * 6 * _gauss(r);
    if (s % 2 == 0) {
      engine.ingestMotionEvent(
        MountainMotionEvent(
          kind: MountainMotionEventKind.steps,
          stepsTotal: cum[s],
          at: now,
        ),
      );
    }
    final tr = truthAt(s);
    final prevTruth = lastTruth;
    final truthStep = prevTruth == null
        ? 0.0
        : navDistanceM(prevTruth.lat, prevTruth.lon, tr.lat, tr.lon);
    truthDist += truthStep;
    lastTruth = tr;

    if (!replayGaps.any((g) => g.contains(i))) {
      double lat, lon;
      var acc = 8.0;
      if (jumpyStop.contains(i)) {
        final f = LocalFrame(pts[i].lat, pts[i].lon);
        lat = f.lat(1.5 * _gauss(r));
        lon = f.lon(1.5 * _gauss(r));
        acc = 9;
      } else {
        var e = driftE + 2 * _gauss(r);
        var nn = driftN + 2 * _gauss(r);
        if (terasaStop.contains(i) || longBreak.contains(i)) {
          if (jumpLeft == 0 && r.nextDouble() < 1 / 60) {
            jumpLeft = 1 + r.nextInt(3);
            final ang = r.nextDouble() * 2 * math.pi;
            final d = 60 + r.nextDouble() * 340;
            jumpE = d * math.sin(ang);
            jumpN = d * math.cos(ang);
          }
          if (jumpLeft > 0) {
            jumpLeft--;
            e = jumpE;
            nn = jumpN;
            acc = 9;
          }
        }
        final f = LocalFrame(tr.lat, tr.lon);
        lat = f.lat(nn);
        lon = f.lon(e);
      }
      final result = pipeline.onPosition(
        geo.Position(
          latitude: lat,
          longitude: lon,
          timestamp: now,
          accuracy: acc,
          altitude: pts[i].ele,
          altitudeAccuracy: 5,
          heading: 0,
          headingAccuracy: 0,
          speed: math.max(0, truthStep + 0.1 * _gauss(r)),
          speedAccuracy: 0.5,
        ),
      );
      final f = result.filtered;
      if (!result.verdict.accepted) {
        gateRejects++;
      } else if (f == null) {
        kalmanRejects++;
      } else {
        if (result.reanchored) reanchors++;
        stats.onFilteredFix(f, reanchor: result.reanchored);
        final h = held;
        // Camera rule (A3): a stationary, non-re-anchored fix never moves
        // the dot.
        if (!(f.stationary && h != null && !result.reanchored)) {
          held = (lat: f.lat, lon: f.lon);
        }
        dots[s] = held!;
        filtered[s] = f;
      }
    }
    pipeline.tick();
  }
  pipeline.dispose();
  engine.dispose();

  return ReplayResult(
    truthDistanceM: truthDist,
    statsDistanceM: stats.distanceMeters,
    dots: dots,
    filtered: filtered,
    jumpyMedian: (lat: jumpyLat, lon: jumpyLon),
    gateRejects: gateRejects,
    kalmanRejects: kalmanRejects,
    reanchors: reanchors,
  );
}

/// Largest distance of any value in [window] (in Strava indices, skipping
/// the first [settleS] seconds) from [ref].
double maxDistanceInWindow(
  Map<int, ({double lat, double lon})> bySecond,
  IndexWindow window,
  ({double lat, double lon}) ref, {
  int settleS = 30,
}) {
  var worst = 0.0;
  bySecond.forEach((s, p) {
    if (s >= window.start * 10 + settleS && s < window.end * 10) {
      worst = math.max(worst, navDistanceM(ref.lat, ref.lon, p.lat, p.lon));
    }
  });
  return worst;
}

/// Gate replay of the app's own recording (A1 acceptance on real data).
({List<GateVerdict> verdicts, double worstAcceptedSpeedOver20m})
replayAppRecordingThroughGate(List<NavFix> fixes) {
  final gate = FixPlausibilityGate();
  final verdicts = <GateVerdict>[];
  NavFix? prev;
  var worst = 0.0;
  for (final f in fixes) {
    final v = gate.evaluate(f);
    verdicts.add(v);
    if (!v.accepted) continue;
    if (!v.reanchored && prev != null) {
      final d = navDistanceM(prev.lat, prev.lon, f.lat, f.lon);
      final dt = f.time.difference(prev.time).inMilliseconds / 1000;
      if (d > 20 && dt > 0) worst = math.max(worst, d / dt);
    }
    prev = f;
  }
  return (verdicts: verdicts, worstAcceptedSpeedOver20m: worst);
}
