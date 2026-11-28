import 'dart:math' as math;

import 'package:hiiko/util/navigation/nav_fix.dart';

enum MotionMode { still, walking, vehicle }

/// 4-state constant-velocity Kalman filter in a local east/north frame,
/// aided by the step counter (A7, DF-8). See the plan for the maths.
class StepKalmanFilter {
  StepKalmanFilter({double strideM = defaultStrideM})
    : _strideM = strideM.clamp(minStrideM, maxStrideM).toDouble();

  // Process noise spectral densities (white-noise acceleration).
  static const double qWalking = 0.2; // m²/s³
  static const double qVehicle = 3.0; // m²/s³
  static const double qStillPosition = 0.05; // m²/s, position random walk
  // Measurement model.
  static const double minFixSigmaM = 4.0;
  static const double tierChangeVarianceFactor = 4.0;
  static const double speedPriorSigmaMps = 0.3;
  static const double chiSquare2Dof99 = 9.21;
  // Velocity is forgotten after this long without an accepted fix.
  static const Duration velocityForgetAfter = Duration(seconds: 30);
  static const double forgottenVelocitySigmaMps = 1.5;
  // Initial velocity uncertainty.
  static const double initVelocitySigmaWalkMps = 1.0;
  static const double initVelocitySigmaVehicleMps = 5.0;
  // Re-anchor on rejected fixes that agree with each other.
  static const int resetAgreeingFixes = 3;
  static const int resetAgreeingFixesStill = 5;
  static const Duration resetMinSpanStill = Duration(seconds: 120);
  // Output.
  static const double minOutputAccuracyM = 3.0;
  static const double courseMinSpeedMps = 0.5;
  // Stride learning.
  static const double defaultStrideM = 0.72;
  static const double minStrideM = 0.45;
  static const double maxStrideM = 1.0;
  static const double strideAlpha = 0.1;
  static const Duration strideMinSpan = Duration(seconds: 60);
  static const int strideMinSteps = 50;

  double _strideM;
  double get strideM => _strideM;

  LocalFrame? _frame;
  // State x = [e, n, ve, vn].
  final List<double> _x = List<double>.filled(4, 0);
  // Covariance P, row-major 4×4.
  final List<double> _p = List<double>.filled(16, 0);
  DateTime? _t; // time of the state
  DateTime? _lastUpdate;
  bool _velocityForgotten = false;
  double? _lastAltitudeM;
  final List<NavFix> _rejected = <NavFix>[];

  bool get isInitialized => _frame != null;

  void reset() {
    _frame = null;
    _t = null;
    _lastUpdate = null;
    _velocityForgotten = false;
    _rejected.clear();
    for (var i = 0; i < 4; i++) {
      _x[i] = 0;
    }
    for (var i = 0; i < 16; i++) {
      _p[i] = 0;
    }
  }

  /// Advances the state to [now] without a measurement (1 s tick).
  /// Returns null before the first accepted fix.
  FilteredFix? predict(
    DateTime now, {
    required MotionMode mode,
    double? stepsPerSecond,
  }) {
    if (!isInitialized) return null;
    _propagate(now, mode);
    return _output(now, mode);
  }

  /// Folds in a fix that already passed the gate. Returns null when the fix
  /// is rejected by the innovation test (d² > 9.21).
  FilteredFix? update(
    NavFix fix, {
    required MotionMode mode,
    double? stepsPerSecond,
    bool afterTierChange = false,
  }) {
    if (!fix.isValid) return null;
    if (!isInitialized) {
      _init(fix, mode);
      return _output(fix.time, mode);
    }
    _propagate(fix.time, mode);

    final frame = _frame!;
    final ze = frame.east(fix.lon);
    final zn = frame.north(fix.lat);
    final sigma = math.max(fix.accuracyM, minFixSigmaM);
    final r = sigma * sigma * (afterTierChange ? tierChangeVarianceFactor : 1.0);

    // Innovation and its covariance S = H P Hᵀ + R (H picks e, n).
    final ye = ze - _x[0];
    final yn = zn - _x[1];
    final s00 = _p[0] + r;
    final s01 = _p[1];
    final s10 = _p[4];
    final s11 = _p[5] + r;
    final det = s00 * s11 - s01 * s10;
    if (!(det > 0) || !det.isFinite) {
      _init(fix, mode);
      return _output(fix.time, mode);
    }
    final i00 = s11 / det, i01 = -s01 / det, i10 = -s10 / det, i11 = s00 / det;
    final d2 = ye * (i00 * ye + i01 * yn) + yn * (i10 * ye + i11 * yn);

    if (d2 > chiSquare2Dof99) {
      if (_registerRejected(fix, mode)) {
        _init(fix, mode);
        return _output(fix.time, mode);
      }
      return null;
    }
    _rejected.clear();

    // Speed pseudo-measurement first (walking only), then position.
    if (mode == MotionMode.walking && stepsPerSecond != null) {
      _speedUpdate(stepsPerSecond * _strideM);
    }
    _positionUpdate(ye: ze - _x[0], yn: zn - _x[1], r: r);
    if (mode == MotionMode.still) _zeroVelocity();

    _lastUpdate = fix.time;
    _velocityForgotten = false;
    if (fix.altitudeM != null && fix.altitudeM!.isFinite) {
      _lastAltitudeM = fix.altitudeM;
    }
    return _output(fix.time, mode);
  }

  /// One stride sample: [distanceM] walked by GPS over [span] with [steps]
  /// counted. Ignored unless span ≥ 60 s and steps ≥ 50; the sample must be
  /// within 0.3–1.3 m (else it is GPS noise), then clamped to 0.45–1.0 m and
  /// smoothed with α = 0.1.
  void learnStride({
    required double distanceM,
    required int steps,
    required Duration span,
  }) {
    if (span < strideMinSpan || steps < strideMinSteps) return;
    if (!distanceM.isFinite || distanceM <= 0) return;
    final sample = distanceM / steps;
    if (sample < 0.3 || sample > 1.3) return;
    final clamped = sample.clamp(minStrideM, maxStrideM).toDouble();
    _strideM = (1 - strideAlpha) * _strideM + strideAlpha * clamped;
  }

  // ---------------------------------------------------------------------------

  void _init(NavFix fix, MotionMode mode) {
    _frame = LocalFrame(fix.lat, fix.lon);
    _x[0] = 0;
    _x[1] = 0;
    _x[2] = 0;
    _x[3] = 0;
    for (var i = 0; i < 16; i++) {
      _p[i] = 0;
    }
    final sigma = math.max(fix.accuracyM, minFixSigmaM);
    final v = mode == MotionMode.vehicle
        ? initVelocitySigmaVehicleMps
        : (mode == MotionMode.still ? 0.0 : initVelocitySigmaWalkMps);
    _p[0] = sigma * sigma;
    _p[5] = sigma * sigma;
    _p[10] = v * v;
    _p[15] = v * v;
    _t = fix.time;
    _lastUpdate = fix.time;
    _velocityForgotten = false;
    _rejected.clear();
    if (fix.altitudeM != null && fix.altitudeM!.isFinite) {
      _lastAltitudeM = fix.altitudeM;
    }
  }

  void _propagate(DateTime now, MotionMode mode) {
    final t = _t;
    if (t == null) return;
    final dt = now.difference(t).inMicroseconds / 1e6;
    if (dt <= 0) return;
    _t = now;

    if (mode == MotionMode.still) {
      // Zero-velocity update: velocity is known to be 0, position may only
      // wander by qStillPosition·dt.
      _zeroVelocity();
      _p[0] += qStillPosition * dt;
      _p[5] += qStillPosition * dt;
      return;
    }

    // Constant velocity: x' = F x, F = [[I, dt·I], [0, I]].
    _x[0] += _x[2] * dt;
    _x[1] += _x[3] * dt;

    // P' = F P Fᵀ, written out per 2×2 block (A = pos, B = pos-vel, D = vel).
    final p = _p;
    // Row/col index helper: p[r*4+c].
    final a00 = p[0] + dt * (p[2] + p[8]) + dt * dt * p[10];
    final a01 = p[1] + dt * (p[3] + p[9]) + dt * dt * p[11];
    final a10 = p[4] + dt * (p[6] + p[12]) + dt * dt * p[14];
    final a11 = p[5] + dt * (p[7] + p[13]) + dt * dt * p[15];
    final b02 = p[2] + dt * p[10];
    final b03 = p[3] + dt * p[11];
    final b12 = p[6] + dt * p[14];
    final b13 = p[7] + dt * p[15];
    final c20 = p[8] + dt * p[10];
    final c21 = p[9] + dt * p[11];
    final c30 = p[12] + dt * p[14];
    final c31 = p[13] + dt * p[15];
    p[0] = a00;
    p[1] = a01;
    p[4] = a10;
    p[5] = a11;
    p[2] = b02;
    p[3] = b03;
    p[6] = b12;
    p[7] = b13;
    p[8] = c20;
    p[9] = c21;
    p[12] = c30;
    p[13] = c31;
    // Velocity block unchanged by F.

    // + Q (white-noise acceleration, per axis).
    final q = mode == MotionMode.vehicle ? qVehicle : qWalking;
    final qpp = q * dt * dt * dt / 3;
    final qpv = q * dt * dt / 2;
    final qvv = q * dt;
    p[0] += qpp;
    p[5] += qpp;
    p[2] += qpv;
    p[8] += qpv;
    p[7] += qpv;
    p[13] += qpv;
    p[10] += qvv;
    p[15] += qvv;

    // Without a fix for 30 s the direction of travel is unknown.
    final lu = _lastUpdate;
    if (!_velocityForgotten &&
        lu != null &&
        now.difference(lu) >= velocityForgetAfter) {
      _velocityForgotten = true;
      _x[2] = 0;
      _x[3] = 0;
      for (final i in const [2, 3, 6, 7, 8, 9, 11, 12, 13, 14]) {
        p[i] = 0;
      }
      const v2 = forgottenVelocitySigmaMps * forgottenVelocitySigmaMps;
      p[10] = v2;
      p[15] = v2;
    }
  }

  void _zeroVelocity() {
    _x[2] = 0;
    _x[3] = 0;
    for (final i in const [2, 3, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]) {
      _p[i] = 0;
    }
  }

  /// Standard update for z = H x + v, H = [[1,0,0,0],[0,1,0,0]], R = r·I,
  /// Joseph form for P so it stays symmetric positive semi-definite.
  void _positionUpdate({
    required double ye,
    required double yn,
    required double r,
  }) {
    final p = _p;
    final s00 = p[0] + r, s01 = p[1], s10 = p[4], s11 = p[5] + r;
    final det = s00 * s11 - s01 * s10;
    if (!(det > 0)) return;
    final i00 = s11 / det, i01 = -s01 / det, i10 = -s10 / det, i11 = s00 / det;
    // K = P Hᵀ S⁻¹ (4×2): column j of P Hᵀ is P's column j (j = 0, 1).
    final k = List<double>.filled(8, 0); // row-major 4×2
    for (var row = 0; row < 4; row++) {
      final ph0 = p[row * 4 + 0];
      final ph1 = p[row * 4 + 1];
      k[row * 2 + 0] = ph0 * i00 + ph1 * i10;
      k[row * 2 + 1] = ph0 * i01 + ph1 * i11;
    }
    for (var row = 0; row < 4; row++) {
      _x[row] += k[row * 2] * ye + k[row * 2 + 1] * yn;
    }
    _josephUpdate(k, 2, (col) => col, r);
  }

  /// Pseudo-measurement z = |v| = cadence × stride, σ = 0.3 m/s.
  /// Linearised: H = [0, 0, ve/|v|, vn/|v|]. Skipped when |v| < 0.3 m/s
  /// (no direction to linearise around).
  void _speedUpdate(double speedPrior) {
    if (!speedPrior.isFinite || speedPrior < 0) return;
    final ve = _x[2], vn = _x[3];
    final sp = math.sqrt(ve * ve + vn * vn);
    if (sp < 0.3) return;
    final h2 = ve / sp, h3 = vn / sp;
    final p = _p;
    const r = speedPriorSigmaMps * speedPriorSigmaMps;
    // P Hᵀ (4×1).
    final ph = List<double>.generate(
      4,
      (row) => p[row * 4 + 2] * h2 + p[row * 4 + 3] * h3,
    );
    final s = h2 * ph[2] + h3 * ph[3] + r;
    if (!(s > 0)) return;
    final y = speedPrior - sp;
    final k = List<double>.generate(4, (row) => ph[row] / s);
    for (var row = 0; row < 4; row++) {
      _x[row] += k[row] * y;
    }
    // Joseph form with H = [0,0,h2,h3].
    final ikh = List<double>.filled(16, 0);
    for (var row = 0; row < 4; row++) {
      for (var col = 0; col < 4; col++) {
        final h = col == 2 ? h2 : (col == 3 ? h3 : 0.0);
        ikh[row * 4 + col] = (row == col ? 1.0 : 0.0) - k[row] * h;
      }
    }
    _setJoseph(ikh, (row, col) => k[row] * k[col] * r);
  }

  /// Joseph update for a position measurement: H rows pick states 0 and 1.
  void _josephUpdate(
    List<double> k,
    int m,
    int Function(int) stateOfRow,
    double r,
  ) {
    final ikh = List<double>.filled(16, 0);
    for (var row = 0; row < 4; row++) {
      for (var col = 0; col < 4; col++) {
        var kh = 0.0;
        for (var j = 0; j < m; j++) {
          if (stateOfRow(j) == col) kh += k[row * m + j];
        }
        ikh[row * 4 + col] = (row == col ? 1.0 : 0.0) - kh;
      }
    }
    _setJoseph(ikh, (row, col) {
      var s = 0.0;
      for (var j = 0; j < m; j++) {
        s += k[row * m + j] * k[col * m + j] * r;
      }
      return s;
    });
  }

  /// P = A P Aᵀ + KRKᵀ, then symmetrised.
  void _setJoseph(List<double> a, double Function(int, int) krk) {
    final p = _p;
    final ap = List<double>.filled(16, 0);
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        var s = 0.0;
        for (var l = 0; l < 4; l++) {
          s += a[i * 4 + l] * p[l * 4 + j];
        }
        ap[i * 4 + j] = s;
      }
    }
    final out = List<double>.filled(16, 0);
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        var s = 0.0;
        for (var l = 0; l < 4; l++) {
          s += ap[i * 4 + l] * a[j * 4 + l];
        }
        out[i * 4 + j] = s + krk(i, j);
      }
    }
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        p[i * 4 + j] = 0.5 * (out[i * 4 + j] + out[j * 4 + i]);
      }
    }
  }

  /// Rejected-by-innovation fixes that agree with each other re-initialise
  /// the filter: 3 while walking or in a vehicle, 5 spanning ≥ 120 s while
  /// still (a still phone's multipath jumps must not move the dot).
  bool _registerRejected(NavFix fix, MotionMode mode) {
    if (_rejected.isNotEmpty) {
      final prev = _rejected.last;
      final tol = 2 * math.max(fix.accuracyM, prev.accuracyM) + 3.5 * 5.0;
      if (navDistanceM(prev.lat, prev.lon, fix.lat, fix.lon) > tol) {
        _rejected.clear();
      }
    }
    _rejected.add(fix);
    if (mode == MotionMode.still) {
      return _rejected.length >= resetAgreeingFixesStill &&
          _rejected.last.time.difference(_rejected.first.time) >=
              resetMinSpanStill;
    }
    return _rejected.length >= resetAgreeingFixes;
  }

  FilteredFix _output(DateTime t, MotionMode mode) {
    final frame = _frame!;
    final still = mode == MotionMode.still;
    final ve = still ? 0.0 : _x[2];
    final vn = still ? 0.0 : _x[3];
    final speed = math.sqrt(ve * ve + vn * vn);
    double? course;
    if (speed >= courseMinSpeedMps) {
      course = (math.atan2(ve, vn) * 180 / math.pi + 360) % 360;
    }
    final acc = math.sqrt(math.max(0.0, (_p[0] + _p[5]) / 2));
    return FilteredFix(
      lat: frame.lat(_x[1]),
      lon: frame.lon(_x[0]),
      accuracyM: math.max(minOutputAccuracyM, acc),
      time: t,
      speedMps: speed,
      stationary: still,
      courseDeg: course,
      altitudeM: _lastAltitudeM,
    );
  }
}
