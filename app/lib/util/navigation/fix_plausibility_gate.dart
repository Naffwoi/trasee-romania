import 'package:hiiko/util/navigation/nav_fix.dart';

enum FixRejectReason {
  invalid,
  poorAccuracy,
  afterTierChange,
  tooFast,
  moreThanSteps,
  outOfOrderTimestamp,
  belowMinDistance,
}

class GateVerdict {
  const GateVerdict.accept({this.reanchored = false}) : reason = null;
  const GateVerdict.reject(FixRejectReason this.reason) : reanchored = false;
  final FixRejectReason? reason; // null = accepted
  final bool reanchored; // accepted through the 3-agreeing-fixes rule
  bool get accepted => reason == null;
}

/// Cheap first line of defence in front of the Kalman filter (A1). Decides
/// per fix whether it is physically possible, given the last ACCEPTED fix,
/// the fix's own timestamps and (when known) the steps walked in between.
class FixPlausibilityGate {
  FixPlausibilityGate({
    this.maxAccuracyM = 50.0, // 35.0 while recording
    this.maxSpeedMps = 3.5, // 15.0 for cycling
  });

  final double maxAccuracyM;
  final double maxSpeedMps;

  /// First fix after a GPS tier change must be at least this good.
  static const double tierChangeMaxAccuracyM = 15.0;

  /// Speed limit while the engine says vehicle (cable car, car).
  static const double vehicleMaxSpeedMps = 15.0;

  /// Longest plausible step; a hiker's stride is 0.45–1.0 m (A7).
  static const double maxStepLengthM = 0.9;

  /// Rule 4 needs a few seconds of steps; step counters report late.
  static const Duration minStepCheckInterval = Duration(seconds: 5);

  /// Rule 5: this many consecutive rejected, mutually agreeing fixes re-anchor.
  static const int reanchorAgreeingFixes = 3;

  /// Rule 5 with a step counter: at least this many steps since the last
  /// accepted fix, otherwise the "jump" contradicts the legs.
  static const int reanchorMinSteps = 10;

  /// Rule 5 escape hatch: a cluster of agreeing rejected fixes that has lasted
  /// this long (and has [persistentClusterMinFixes] fixes) re-anchors even
  /// with 0 steps — the anchor itself was wrong.
  static const Duration persistentClusterSpan = Duration(seconds: 120);
  static const int persistentClusterMinFixes = 5;

  /// Minimum time elapsed before [belowMinDistance] yields to a keep-alive
  /// heartbeat fix so long pauses do not create recording gaps.
  static const Duration minStepHeartbeatInterval = Duration(seconds: 10);
  static const double minStepFloorM = 3.0;
  static const double minStepCeilingM = 20.0;
  static const double minStepAccuracyFactor = 0.75;
  static const int minStepBypassSteps = 3;

  NavFix? _lastAccepted;
  bool _afterTierChange = false;
  final List<NavFix> _cluster = <NavFix>[];

  NavFix? get lastAccepted => _lastAccepted;

  void markTierChange() => _afterTierChange = true;

  void reset() {
    _lastAccepted = null;
    _afterTierChange = false;
    _cluster.clear();
  }

  /// [stepsSinceLastAccepted] is null when the phone has no step counter.
  /// [vehicle] (cable car, car, bike): speed limit [vehicleMaxSpeedMps] and
  /// no step rule.
  GateVerdict evaluate(
    NavFix fix, {
    int? stepsSinceLastAccepted,
    bool vehicle = false,
  }) {
    if (!fix.isValid) return const GateVerdict.reject(FixRejectReason.invalid);

    // Rule 1: accuracy ceiling.
    if (fix.accuracyM > maxAccuracyM) {
      return const GateVerdict.reject(FixRejectReason.poorAccuracy);
    }

    // Rule 2: the first fix after a tier change is usually a cold, poor one.
    if (_afterTierChange) {
      _afterTierChange = false;
      if (fix.accuracyM > tierChangeMaxAccuracyM) {
        return const GateVerdict.reject(FixRejectReason.afterTierChange);
      }
    }

    final last = _lastAccepted;
    if (last == null) {
      _accept(fix);
      return const GateVerdict.accept();
    }

    final dtS = fix.time.difference(last.time).inMicroseconds / 1e6;
    if (dtS <= 0) {
      // Older than (or a duplicate of) the last accepted fix.
      return const GateVerdict.reject(FixRejectReason.outOfOrderTimestamp);
    }
    final d = navDistanceM(last.lat, last.lon, fix.lat, fix.lon);

    FixRejectReason? reason;
    // Rule 3: speed limit with the fix's own time.
    final vmax = vehicle ? _max(maxSpeedMps, vehicleMaxSpeedMps) : maxSpeedMps;
    final speedLimitM = _max(2 * fix.accuracyM, vmax * dtS + fix.accuracyM);
    if (d > speedLimitM) {
      reason = FixRejectReason.tooFast;
    } else if (!vehicle &&
        stepsSinceLastAccepted != null &&
        dtS >= minStepCheckInterval.inMicroseconds / 1e6 &&
        d >
            stepsSinceLastAccepted * maxStepLengthM +
                2 * _max(fix.accuracyM, last.accuracyM)) {
      // Rule 4: farther than the legs can carry you.
      reason = FixRejectReason.moreThanSteps;
    }

    if (reason == null) {
      // Accuracy-scaled minimum movement filter (DI-2), bypassed on >= 10 s
      // keep-alive heartbeats or when pedometer confirms > 3 steps walked.
      if (dtS < minStepHeartbeatInterval.inSeconds &&
          (stepsSinceLastAccepted == null ||
              stepsSinceLastAccepted <= minStepBypassSteps)) {
        final minStepM = _max(
          minStepFloorM,
          _min(minStepCeilingM, fix.accuracyM * minStepAccuracyFactor),
        );
        if (d < minStepM) {
          return const GateVerdict.reject(FixRejectReason.belowMinDistance);
        }
      }
      _accept(fix);
      return const GateVerdict.accept();
    }

    // Rule 5: re-anchor on agreeing rejected fixes.
    _addToCluster(fix);
    if (_cluster.length >= reanchorAgreeingFixes) {
      final stepsAllow =
          stepsSinceLastAccepted == null ||
          stepsSinceLastAccepted >= reanchorMinSteps;
      final span = _cluster.last.time.difference(_cluster.first.time);
      final persistent =
          _cluster.length >= persistentClusterMinFixes &&
          span >= persistentClusterSpan;
      if (stepsAllow || persistent) {
        _accept(fix);
        return const GateVerdict.accept(reanchored: true);
      }
    }
    return GateVerdict.reject(reason);
  }

  void _accept(NavFix fix) {
    _lastAccepted = fix;
    _cluster.clear();
  }

  /// A rejected fix joins the cluster when it agrees with the cluster's last
  /// member: within twice the larger accuracy plus what walking at
  /// [maxSpeedMps] covers between them. Otherwise it starts a new cluster.
  void _addToCluster(NavFix fix) {
    if (_cluster.isNotEmpty) {
      final prev = _cluster.last;
      final dtS = fix.time.difference(prev.time).inMicroseconds / 1e6;
      final tol =
          2 * _max(fix.accuracyM, prev.accuracyM) +
          maxSpeedMps * _min(_max(0, dtS), clusterMaxGapS);
      if (navDistanceM(prev.lat, prev.lon, fix.lat, fix.lon) > tol) {
        _cluster.clear();
      }
    }
    _cluster.add(fix);
  }

  /// Walking allowance between two cluster members is capped at 5 s, so a
  /// still phone's scattered jumps 10 s apart never "agree".
  static const double clusterMaxGapS = 5.0;

  static double _max(double a, double b) => a > b ? a : b;
  static double _min(double a, double b) => a < b ? a : b;
}
