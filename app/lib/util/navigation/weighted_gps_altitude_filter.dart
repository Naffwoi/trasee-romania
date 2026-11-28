import 'dart:math' as math;

/// Configuration for [WeightedGpsAltitudeFilter] (CI-3).
class AltitudeEwmaConfig {
  const AltitudeEwmaConfig({
    this.windowSize = 8,
    this.accuracyWeightingStrength = 1.5,
    this.recencyWeightingStrength = 0.35,
    this.elevationChangeThresholdM = 2.0,
    this.distanceThresholdM = 5.0,
    this.maxVerticalAccuracyM = 100.0,
  });

  final int windowSize;
  final double accuracyWeightingStrength;
  final double recencyWeightingStrength;
  final double elevationChangeThresholdM;
  final double distanceThresholdM;
  final double maxVerticalAccuracyM;
}

class _AltSample {
  const _AltSample({
    required this.altitudeM,
    required this.effVAcc,
    required this.time,
  });

  final double altitudeM;
  final double effVAcc;
  final DateTime time;
}

/// Accuracy- and recency-weighted EWMA filter for raw GPS altitude (CI-3).
///
/// Used when the device has no active barometer
/// (`BaroAltitudeFilter.hasBaroSamples == false`) or as a secondary reference.
class WeightedGpsAltitudeFilter {
  WeightedGpsAltitudeFilter({this.config = const AltitudeEwmaConfig()});

  final AltitudeEwmaConfig config;
  final List<_AltSample> _samples = <_AltSample>[];

  double? _lastCommittedEle;
  double? _lastCommittedDistM;
  double _elevationGainM = 0.0;
  double _elevationLossM = 0.0;

  double? get committedAltitudeM => _lastCommittedEle;
  double get elevationGainM => _elevationGainM;
  double get elevationLossM => _elevationLossM;

  /// Pushes a GPS altitude sample and returns the smoothed altitude, or `null`
  /// when [altitudeM] is non-finite or an explicit [verticalAccuracyM] is
  /// `<= 0` or `> config.maxVerticalAccuracyM`.
  double? push({
    required double altitudeM,
    required double? verticalAccuracyM,
    required double horizontalAccuracyM,
    required double cumulativeDistanceM,
    required DateTime time,
  }) {
    if (!altitudeM.isFinite || !cumulativeDistanceM.isFinite) return null;
    if (verticalAccuracyM != null &&
        (!verticalAccuracyM.isFinite ||
            verticalAccuracyM <= 0 ||
            verticalAccuracyM > config.maxVerticalAccuracyM)) {
      return null;
    }

    final effHAcc = horizontalAccuracyM.isFinite && horizontalAccuracyM > 0
        ? horizontalAccuracyM
        : 10.0;
    final effVAcc = verticalAccuracyM ?? math.max(effHAcc * 1.5, 6.0);

    _samples.add(
      _AltSample(altitudeM: altitudeM, effVAcc: effVAcc, time: time),
    );
    while (_samples.length > config.windowSize) {
      _samples.removeAt(0);
    }

    final n = _samples.length;
    var weightedSum = 0.0;
    var weightTotal = 0.0;
    for (var k = 0; k < n; k++) {
      final sample = _samples[k];
      final wAcc =
          1.0 / math.pow(sample.effVAcc, config.accuracyWeightingStrength);
      final wRec = math.exp(-config.recencyWeightingStrength * (n - 1 - k));
      final w = wAcc * wRec;
      weightedSum += sample.altitudeM * w;
      weightTotal += w;
    }
    final eleFiltered = weightTotal > 0 ? weightedSum / weightTotal : altitudeM;

    if (_lastCommittedEle == null) {
      _lastCommittedEle = eleFiltered;
      _lastCommittedDistM = cumulativeDistanceM;
    } else {
      final delta = eleFiltered - _lastCommittedEle!;
      final distSinceCommit =
          cumulativeDistanceM - (_lastCommittedDistM ?? 0.0);
      if (delta.abs() >= config.elevationChangeThresholdM &&
          distSinceCommit >= config.distanceThresholdM) {
        if (delta > 0) {
          _elevationGainM += delta;
        } else {
          _elevationLossM += -delta;
        }
        _lastCommittedEle = eleFiltered;
        _lastCommittedDistM = cumulativeDistanceM;
      }
    }

    return eleFiltered;
  }

  void reset() {
    _samples.clear();
    _lastCommittedEle = null;
    _lastCommittedDistM = null;
    _elevationGainM = 0.0;
    _elevationLossM = 0.0;
  }
}
