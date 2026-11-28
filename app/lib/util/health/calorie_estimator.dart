import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/util/gpx/conversion.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ActivitySportMode;

/// Terrain factor `eta` in Pandolf (1977) / Santee (2001) equations (`CI-12`).
enum TerrainSurfaceFactor {
  asphalt(1.0),
  trail(1.2),
  screeOrMud(1.5),
  snow(1.8);

  const TerrainSurfaceFactor(this.eta);
  final double eta;
}

@immutable
class CalorieTrackSample {
  const CalorieTrackSample({
    required this.lat,
    required this.lon,
    this.elevationM,
    this.time,
  });

  final double lat;
  final double lon;
  final double? elevationM;
  final DateTime? time;
}

@immutable
class CalorieEstimateResult {
  const CalorieEstimateResult({
    required this.totalKcal,
    required this.activeDuration,
    required this.restDuration,
  });

  final double totalKcal;
  final Duration activeDuration;
  final Duration restDuration;

  int get roundedKcal => totalKcal.round();
}

/// Local physiological hike energy estimator (`CI-12`, `I4-4`) implementing the
/// Pandolf (1977) load-carriage metabolic equation with Santee et al. (2001)
/// downhill eccentric-braking correction and basal floor clamping.
class CalorieEstimator {
  const CalorieEstimator._();

  static const double _joulesPerKcal = 4184.0;
  static const double _minMovingSpeedMps = 0.25;
  static const double _maxPlausibleWalkSpeedMps = 4.5;

  /// Resolves the effective [TerrainSurfaceFactor] for [sportMode], using
  /// [TerrainSurfaceFactor.snow] (`1.8`) when [sportMode] is a winter snow
  /// activity and [terrain] was not explicitly specified.
  static TerrainSurfaceFactor resolveTerrainFactor({
    TerrainSurfaceFactor? terrain,
    ActivitySportMode? sportMode,
  }) {
    if (terrain != null) return terrain;
    if (sportMode != null && sportMode.isWinterSnow) {
      return TerrainSurfaceFactor.snow;
    }
    return TerrainSurfaceFactor.trail;
  }

  /// Approximate resting basal metabolic rate in Watts (`~1.15 W/kg`).
  static double basalMetabolicWatts(double bodyWeightKg) {
    final safeW = bodyWeightKg.clamp(35.0, 220.0);
    return 1.15 * safeW;
  }

  /// Instantaneous metabolic power (Watts) for body mass [bodyWeightKg],
  /// backpack mass [packWeightKg], horizontal speed [speedMps], percentage
  /// slope [gradePct] (`[-45..+45]`), and terrain multiplier [eta] (defaulting
  /// from [sportMode], `1.8` on winter snow or `1.2` on trail).
  static double metabolicPowerWatts({
    required double bodyWeightKg,
    required double packWeightKg,
    required double speedMps,
    required double gradePct,
    double? eta,
    ActivitySportMode? sportMode,
  }) {
    final effectiveEta =
        eta ?? resolveTerrainFactor(sportMode: sportMode).eta;
    final w = bodyWeightKg.clamp(35.0, 220.0);
    final l = packWeightKg.clamp(0.0, 80.0);
    final bmrW = basalMetabolicWatts(w);

    if (!speedMps.isFinite || speedMps < _minMovingSpeedMps) {
      // Standing / brief trail rest (~1.3 * BMR, never zero)
      return 1.3 * bmrW;
    }

    final v = speedMps.clamp(_minMovingSpeedMps, _maxPlausibleWalkSpeedMps);
    final g = gradePct.isFinite ? gradePct.clamp(-45.0, 45.0) : 0.0;
    final totalMass = w + l;
    final loadRatio = l / w;

    final standingWork = 1.5 * w + 2.0 * totalMass * (loadRatio * loadRatio);
    final levelLocomotion =
        effectiveEta * totalMass * (1.5 * v * v + 0.75 * v);

    double rawWatts;
    if (g >= 0.0) {
      final climbWork = effectiveEta * totalMass * (0.35 * v * g);
      rawWatts = standingWork + levelLocomotion + climbWork;
    } else {
      // Santee et al. (2001) downhill correction factor: moderate downhill
      // reduces metabolic cost slightly while steep downhill (> ~12%) increases
      // cost via eccentric quadriceps braking.
      final absG = g.abs();
      final santeeCorrection =
          effectiveEta *
          ((totalMass * absG * v) / 3.5 -
              (totalMass * math.pow(absG + 6.0, 2)) / w +
              (25.0 - v * v));
      rawWatts = (standingWork + levelLocomotion) - santeeCorrection;
    }

    return math.max(1.2 * bmrW, rawWatts);
  }

  /// Integrates metabolic expenditure across consecutive [samples].
  static CalorieEstimateResult estimateFromSamples(
    List<CalorieTrackSample> samples, {
    double bodyWeightKg = 75.0,
    double packWeightKg = 6.0,
    TerrainSurfaceFactor? terrain,
    Duration? fallbackTotalDuration,
    ActivitySportMode? sportMode,
  }) {
    final effectiveTerrain = resolveTerrainFactor(
      terrain: terrain,
      sportMode: sportMode,
    );
    if (samples.length < 2) {
      return const CalorieEstimateResult(
        totalKcal: 0,
        activeDuration: Duration.zero,
        restDuration: Duration.zero,
      );
    }

    final hasTimestamps =
        samples.first.time != null &&
        samples.last.time != null &&
        samples.last.time!.isAfter(samples.first.time!);
    final uniformDtSec = (!hasTimestamps && fallbackTotalDuration != null)
        ? (fallbackTotalDuration.inMilliseconds / 1000.0) / (samples.length - 1)
        : null;

    var totalJoules = 0.0;
    var activeMs = 0;
    var restMs = 0;

    for (var i = 0; i < samples.length - 1; i++) {
      final a = samples[i];
      final b = samples[i + 1];

      double? dtSec;
      if (a.time != null && b.time != null) {
        final diffMs = b.time!.difference(a.time!).inMilliseconds;
        if (diffMs > 0) {
          // Cap multi-hour / overnight background gaps (> 1h) so paused
          // overnight recordings don't accumulate phantom hours of rest burn,
          // while preserving normal 15–45 min hut/summit rest breaks.
          dtSec = math.min(diffMs / 1000.0, 3600.0);
        }
      } else if (uniformDtSec != null && uniformDtSec > 0) {
        dtSec = uniformDtSec;
      }

      final ds = haversineMeters(
        Wpt(lat: a.lat, lon: a.lon),
        Wpt(lat: b.lat, lon: b.lon),
      );
      if (!ds.isFinite) continue;

      // Fallback walking pace (~1.1 m/s) when GPX lacks both timestamps and
      // explicit duration.
      dtSec ??= ds > 0.5 ? (ds / 1.1) : 0.0;
      if (dtSec <= 0) continue;

      final speedMps = ds / dtSec;
      final dEle = (a.elevationM != null && b.elevationM != null)
          ? (b.elevationM! - a.elevationM!)
          : 0.0;
      final gradePct = ds > 0.5 ? (dEle / ds) * 100.0 : 0.0;

      final watts = metabolicPowerWatts(
        bodyWeightKg: bodyWeightKg,
        packWeightKg: packWeightKg,
        speedMps: speedMps,
        gradePct: gradePct,
        eta: effectiveTerrain.eta,
      );
      totalJoules += watts * dtSec;

      final segMs = (dtSec * 1000).round();
      if (speedMps >= _minMovingSpeedMps) {
        activeMs += segMs;
      } else {
        restMs += segMs;
      }
    }

    return CalorieEstimateResult(
      totalKcal: totalJoules / _joulesPerKcal,
      activeDuration: Duration(milliseconds: activeMs),
      restDuration: Duration(milliseconds: restMs),
    );
  }

  /// Fallback summary estimator when per-point GPX samples are unavailable on
  /// a recorded hike (`gpxData == null`). Splits horizontal distance across an
  /// uphill half (`+elevationGainMeters`) and a descent/flat half
  /// (`-elevationLossMeters`) over [duration].
  static CalorieEstimateResult estimateFromSummary({
    required double distanceMeters,
    required double elevationGainMeters,
    double elevationLossMeters = 0.0,
    required Duration duration,
    double bodyWeightKg = 75.0,
    double packWeightKg = 6.0,
    TerrainSurfaceFactor? terrain,
    ActivitySportMode? sportMode,
  }) {
    final effectiveTerrain = resolveTerrainFactor(
      terrain: terrain,
      sportMode: sportMode,
    );
    final totalSec = duration.inMilliseconds / 1000.0;
    if (totalSec <= 0 && distanceMeters <= 0) {
      return const CalorieEstimateResult(
        totalKcal: 0,
        activeDuration: Duration.zero,
        restDuration: Duration.zero,
      );
    }

    final safeDistM = math.max(0.0, distanceMeters);
    final effectiveSec = totalSec > 0 ? totalSec : (safeDistM / 1.1);
    if (effectiveSec <= 0) {
      return const CalorieEstimateResult(
        totalKcal: 0,
        activeDuration: Duration.zero,
        restDuration: Duration.zero,
      );
    }

    final speedMps = safeDistM / effectiveSec;
    if (safeDistM < 1.0 || speedMps < _minMovingSpeedMps) {
      final restWatts = metabolicPowerWatts(
        bodyWeightKg: bodyWeightKg,
        packWeightKg: packWeightKg,
        speedMps: 0.0,
        gradePct: 0.0,
        eta: effectiveTerrain.eta,
      );
      return CalorieEstimateResult(
        totalKcal: (restWatts * effectiveSec) / _joulesPerKcal,
        activeDuration: Duration.zero,
        restDuration: Duration(milliseconds: (effectiveSec * 1000).round()),
      );
    }

    final halfDistM = safeDistM / 2.0;
    final halfSec = effectiveSec / 2.0;
    final upGradePct = (math.max(0.0, elevationGainMeters) / halfDistM) * 100.0;
    final downGradePct =
        -(math.max(0.0, elevationLossMeters) / halfDistM) * 100.0;

    final upWatts = metabolicPowerWatts(
      bodyWeightKg: bodyWeightKg,
      packWeightKg: packWeightKg,
      speedMps: speedMps,
      gradePct: upGradePct,
      eta: effectiveTerrain.eta,
    );
    final downWatts = metabolicPowerWatts(
      bodyWeightKg: bodyWeightKg,
      packWeightKg: packWeightKg,
      speedMps: speedMps,
      gradePct: downGradePct,
      eta: effectiveTerrain.eta,
    );
    final totalJoules = (upWatts + downWatts) * halfSec;
    return CalorieEstimateResult(
      totalKcal: totalJoules / _joulesPerKcal,
      activeDuration: Duration(milliseconds: (effectiveSec * 1000).round()),
      restDuration: Duration.zero,
    );
  }
}
