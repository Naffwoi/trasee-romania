/// Barometric altitude = relative barometer altitude + an offset learned
/// slowly from the terrain model (Wave F A8).
///
/// Pure Dart, no clock of its own: every call carries its timestamp.
class BaroAltitudeFilter {
  /// Time constant of the offset low pass. Weather moves the pressure by
  /// ~1 hPa (≈ 8.5 m) over hours; DEM anchors are noisy by ±5–15 m per fix.
  static const Duration tau = Duration(minutes: 10);

  /// Longest interval one anchor may "learn" for (GPS pause, tunnel, app in
  /// background): without the clamp, one anchor after an hour would replace
  /// the offset outright.
  static const Duration maxLearnStep = Duration(seconds: 60);

  /// Anchors that disagree with the current offset by more than this are a
  /// wrong DEM pixel (cliff edge, bridge) or a bad fix, not drift.
  static const double outlierM = 50.0;

  /// This many outliers in a row mean the offset itself is wrong (barometer
  /// restarted, airplane-mode jump): seed again.
  static const int reseedAfterOutliers = 20;

  /// Fix accuracy (horizontal, m) required for a terrain anchor. At 10 m on
  /// a 30° slope the DEM under the fix is within ±6 m.
  static const double maxAnchorAccuracyM = 10.0;

  /// A baro value older than this is not used (sensor stopped).
  static const Duration maxBaroAge = Duration(seconds: 10);

  /// Samples averaged (1 Hz native → 5 s), removes ±0.3 m sensor noise.
  static const int smoothSamples = 5;

  final List<double> _recent = <double>[];
  double? _relM;
  DateTime? _relAt;
  double? _offset;
  DateTime? _lastAnchorAt;
  int _outliersInRow = 0;
  int _generation = 0;

  /// Increments when the offset is seeded or re-seeded (a step in altitude
  /// that must not count as climb) and on [reset].
  int get generation => _generation;

  /// Smoothed relative altitude (m since the barometer started), or null.
  double? get relativeM => _relM;

  /// Relative + offset (0 before the first anchor). Continuous between
  /// generations; use it for gain/loss.
  double? get continuousAltitudeM {
    final rel = _relM;
    if (rel == null) return null;
    return rel + (_offset ?? 0.0);
  }

  /// Whether at least one valid barometer sample has been observed since start
  /// or last [reset].
  bool get hasBaroSamples => _relM != null;

  bool hasBaro(DateTime now) {
    final at = _relAt;
    if (at == null) return false;
    return now.difference(at).abs() <= maxBaroAge;
  }

  /// Absolute altitude (m above sea level), or null without a fresh baro
  /// sample or before the first anchor.
  double? altitudeM(DateTime now) {
    final offset = _offset;
    final rel = _relM;
    if (offset == null || rel == null || !hasBaro(now)) return null;
    return rel + offset;
  }

  void addBaro(double relM, DateTime at) {
    if (!relM.isFinite) return;
    _recent.add(relM);
    if (_recent.length > smoothSamples) _recent.removeAt(0);
    var sum = 0.0;
    for (final v in _recent) {
      sum += v;
    }
    _relM = sum / _recent.length;
    _relAt = at;
  }

  /// Feeds the terrain elevation under a fix. Returns true when used.
  bool addAnchor(
    double demEleM, {
    required double accuracyM,
    required DateTime at,
  }) {
    if (!demEleM.isFinite || !accuracyM.isFinite) return false;
    if (accuracyM > maxAnchorAccuracyM) return false;
    final rel = _relM;
    if (rel == null || !hasBaro(at)) return false;
    final target = demEleM - rel;
    final offset = _offset;
    if (offset == null) {
      _seed(target, at);
      return true;
    }
    final err = target - offset;
    if (err.abs() > outlierM) {
      _outliersInRow++;
      if (_outliersInRow >= reseedAfterOutliers) {
        _seed(target, at);
        return true;
      }
      return false;
    }
    _outliersInRow = 0;
    final last = _lastAnchorAt ?? at;
    var dtMs = at.difference(last).inMilliseconds;
    if (dtMs < 0) dtMs = 0;
    if (dtMs > maxLearnStep.inMilliseconds) dtMs = maxLearnStep.inMilliseconds;
    final k = dtMs / (tau.inMilliseconds + dtMs);
    _offset = offset + k * err;
    _lastAnchorAt = at;
    return true;
  }

  void reset() {
    _recent.clear();
    _relM = null;
    _relAt = null;
    _offset = null;
    _lastAnchorAt = null;
    _outliersInRow = 0;
    _generation++;
  }

  void _seed(double offset, DateTime at) {
    _offset = offset;
    _lastAnchorAt = at;
    _outliersInRow = 0;
    _generation++;
  }
}
