import 'dart:math' as math;

const double _degToRad = math.pi / 180.0;
const double _radToDeg = 180.0 / math.pi;

/// Normalizes [deg] into the half-open interval `[0.0, 360.0)`.
double normalizeHeading(double deg) {
  if (!deg.isFinite) return 0.0;
  final mod = deg % 360.0;
  if (mod < 0) {
    final wrapped = mod + 360.0;
    return wrapped >= 360.0 ? 0.0 : wrapped;
  }
  return (mod == 0 || mod >= 360.0) ? 0.0 : mod;
}

/// Shortest signed angular delta in `(-180.0, 180.0]` from [fromDeg] to [toDeg].
double shortestAngleDelta(double fromDeg, double toDeg) {
  final diff = ((toDeg - fromDeg + 540.0) % 360.0) - 180.0;
  return diff == -180.0 ? 180.0 : diff;
}

/// Interpolates along the shortest arc between [fromDeg] and [toDeg].
double lerpBearing(double fromDeg, double toDeg, double t) {
  return normalizeHeading(fromDeg + shortestAngleDelta(fromDeg, toDeg) * t);
}

/// Maps compass/heading accuracy in degrees to the flashlight cone's half-angle.
///
/// Unknown accuracy (`null`/NaN) draws the medium cone: since Wave F the
/// compass reports its real accuracy, so "unknown" means a sensor that cannot
/// say how good it is, not a good one.
double coneHalfAngleFromAccuracy(double? accuracyDeg) {
  if (accuracyDeg == null || accuracyDeg.isNaN) return 35.0;
  if (accuracyDeg < 0 || accuracyDeg > 35.0) return 45.0;
  if (accuracyDeg > 15.0) return 35.0;
  return 25.0;
}

/// Circular low-pass filter on the unit circle with deadband suppression to
/// avoid 359 <-> 0 wraparound jumps and jitter while stationary.
class CircularHeadingFilter {
  CircularHeadingFilter({
    this.alpha = 0.22,
    this.deadbandDeg = 0.5,
  });

  final double alpha;
  final double deadbandDeg;

  double? _sinSum;
  double? _cosSum;
  double? _lastEmitted;

  double? get current => _lastEmitted;

  void reset() {
    _sinSum = null;
    _cosSum = null;
    _lastEmitted = null;
  }

  double? update(double rawDeg) {
    if (!rawDeg.isFinite) return null;
    final normalized = normalizeHeading(rawDeg);
    final rad = normalized * _degToRad;
    final s = math.sin(rad);
    final c = math.cos(rad);

    if (_sinSum == null || _cosSum == null || _lastEmitted == null) {
      _sinSum = s;
      _cosSum = c;
      _lastEmitted = normalized;
      return _lastEmitted;
    }

    _sinSum = alpha * s + (1.0 - alpha) * _sinSum!;
    _cosSum = alpha * c + (1.0 - alpha) * _cosSum!;

    final smoothed = normalizeHeading(
      math.atan2(_sinSum!, _cosSum!) * _radToDeg,
    );
    if (shortestAngleDelta(_lastEmitted!, smoothed).abs() < deadbandDeg) {
      return null;
    }
    _lastEmitted = smoothed;
    return smoothed;
  }
}

/// Heading derived from a device→world rotation matrix (contract C-5).
class MatrixHeading {
  const MatrixHeading(this.deg, {required this.upright});

  /// 0..360, clockwise from true north.
  final double deg;

  /// True = the direction of the back camera was used (phone held upright).
  final bool upright;
}

/// Tilt from the nearest flat pose above which the phone counts as upright.
const double kUprightEnterTiltDeg = 50.0;

/// Tilt from the nearest flat pose below which an upright phone counts as
/// flat again (10° hysteresis band around 45°).
const double kUprightExitTiltDeg = 40.0;

/// Turns the 9-value row-major device→world matrix of contract C-3 (world X =
/// east, Y = true north, Z = up) into a heading.
///
/// Column j of [m] is device axis j in world coordinates. Near flat the
/// heading is the top edge (device +Y = `(m[1], m[4])` on the ground); held
/// upright it is the back camera (device −Z = `(−m[2], −m[5])`). Tilt is
/// `acos(m[8])` (0 face-up, 90 upright, 180 face-down); [wasUpright] is the
/// previous result's flag and applies the 50°/40° hysteresis. Returns null for
/// a malformed matrix (wrong length, non-finite value, horizontal component
/// shorter than 0.5, which a rotation matrix can never produce).
MatrixHeading? headingFromRotationMatrix(
  List<double> m, {
  bool wasUpright = false,
}) {
  if (m.length != 9) return null;
  for (final v in m) {
    if (!v.isFinite) return null;
  }
  final tiltDeg = math.acos(m[8].clamp(-1.0, 1.0)) * _radToDeg;
  final fromFlat = tiltDeg <= 90.0 ? tiltDeg : 180.0 - tiltDeg;
  final upright = wasUpright
      ? fromFlat > kUprightExitTiltDeg
      : fromFlat > kUprightEnterTiltDeg;
  final east = upright ? -m[2] : m[1];
  final north = upright ? -m[5] : m[4];
  final norm = math.sqrt(east * east + north * north);
  if (!norm.isFinite || norm < 0.5) return null;
  return MatrixHeading(
    normalizeHeading(math.atan2(east, north) * _radToDeg),
    upright: upright,
  );
}

/// Re-expresses [m] in the axes of the screen as currently drawn.
///
/// [rotationDeg] is how far the UI is rotated from the natural portrait
/// orientation, Android `Display.getRotation()` convention: 90 = device turned
/// 90° counter-clockwise (screen-up = device +X, screen-right = device −Y),
/// 180 = upside down, 270 = turned clockwise (screen-up = device −X). The Z
/// column is unchanged, so the camera direction never depends on it. Any
/// other value returns [m] itself.
List<double> remapForDisplayRotation(List<double> m, int rotationDeg) {
  if (m.length != 9) return m;
  switch (rotationDeg) {
    case 90:
      return <double>[
        -m[1], m[0], m[2], //
        -m[4], m[3], m[5], //
        -m[7], m[6], m[8],
      ];
    case 180:
      return <double>[
        -m[0], -m[1], m[2], //
        -m[3], -m[4], m[5], //
        -m[6], -m[7], m[8],
      ];
    case 270:
      return <double>[
        m[1], -m[0], m[2], //
        m[4], -m[3], m[5], //
        m[7], -m[6], m[8],
      ];
    default:
      return m;
  }
}

/// Decides when the GPS course replaces the magnetometer on foot (what Google
/// Maps does while walking): after [enterAfter] of consecutive fixes faster
/// than [enterSpeedMps] with accuracy ≤ [maxAccuracyM], a valid course and —
/// when a step counter exists — at least [minStepsPerSecond]. Leaves at once
/// on a fix slower than [exitSpeedMps], with poor accuracy, without a course,
/// or with steps below [minStepsPerSecond].
class WalkingCourseArbiter {
  static const double enterSpeedMps = 0.8;
  static const double exitSpeedMps = 0.5;
  static const double maxAccuracyM = 20.0;
  static const double minStepsPerSecond = 0.3;
  static const Duration enterAfter = Duration(seconds: 5);
  static const Duration staleAfter = Duration(seconds: 5);

  /// Accuracy reported for a GPS course on foot (cone half-angle 35°).
  static const double courseAccuracyDeg = 20.0;

  DateTime? _walkingSince;
  DateTime? _lastWalkingFixAt;
  double? _course;
  bool _active = false;

  bool get active => _active;

  /// Feeds one fix; returns the course to show, or null to use the compass.
  double? onFix({
    required DateTime at,
    double? courseDeg,
    double? speedMps,
    required double accuracyM,
    double? stepsPerSecond,
  }) {
    final courseOk = courseDeg != null && courseDeg.isFinite && courseDeg >= 0;
    final speed = speedMps != null && speedMps.isFinite ? speedMps : 0.0;
    final stepsSayStill =
        stepsPerSecond != null && stepsPerSecond < minStepsPerSecond;
    final threshold = _active ? exitSpeedMps : enterSpeedMps;
    final walkingFix =
        courseOk &&
        accuracyM.isFinite &&
        accuracyM <= maxAccuracyM &&
        !stepsSayStill &&
        speed > threshold;
    if (!walkingFix) {
      reset();
      return null;
    }
    _walkingSince ??= at;
    _lastWalkingFixAt = at;
    _course = normalizeHeading(courseDeg);
    if (!_active && at.difference(_walkingSince!) >= enterAfter) {
      _active = true;
    }
    return _active ? _course : null;
  }

  /// True when the course is active but no walking fix came for
  /// [staleAfter] (GPS paused): the compass should take over again.
  bool isStale(DateTime now) =>
      _active &&
      (_lastWalkingFixAt == null ||
          now.difference(_lastWalkingFixAt!) > staleAfter);

  void reset() {
    _walkingSince = null;
    _lastWalkingFixAt = null;
    _course = null;
    _active = false;
  }
}
