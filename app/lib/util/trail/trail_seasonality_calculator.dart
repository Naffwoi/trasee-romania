import 'dart:math' as math;

import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/util/gpx/conversion.dart' show parseGpxElevation;

/// Relative monthly popularity band for trail seasonality (`CJ-9`).
enum SeasonPopularity { low, medium, high }

/// Popularity score and tier for a single calendar month (`1..12`).
class SeasonalityMonthBucket {
  const SeasonalityMonthBucket({
    required this.month,
    required this.popularity,
    required this.score,
  });

  /// Calendar month (`1` = January .. `12` = December).
  final int month;
  final SeasonPopularity popularity;

  /// Normalized popularity score in `[0.0, 1.0]`.
  final double score;
}

/// 12-month Carpathian trail seasonality summary (`CJ-9`).
class TrailSeasonalityProfile {
  const TrailSeasonalityProfile({
    required this.months,
    required this.bestMonths,
    required this.alpineWinterAdvisory,
  });

  /// Exactly 12 monthly buckets ordered January (`1`) through December (`12`).
  final List<SeasonalityMonthBucket> months;

  /// Recommended peak calendar months (`1..12`).
  final List<int> bestMonths;

  /// True when `maxElevationM >= 1800.0` (winter alpine equipment advisory).
  final bool alpineWinterAdvisory;
}

/// Computes a 12-month seasonality profile combining weighted `summit_logs`
/// (`x1.0`), `trail_view_photos` (`x0.6`), and an altitudinal Carpathian
/// Bayesian prior (`x4.0` virtual samples) so sparse trails never show an empty
/// chart (`CJ-9`, `J3-4`).
class TrailSeasonalityCalculator {
  static const double summitLogWeight = 1.0;
  static const double trailViewPhotoWeight = 0.6;
  static const double priorVirtualSamples = 4.0;
  static const double alpineWinterElevationThresholdM = 1800.0;

  static const double _highThreshold = 0.68;
  static const double _mediumThreshold = 0.34;

  /// Extracts maximum finite elevation (metres) from [trail]'s GPX track/routes.
  static double? maxElevationFromTrail(Trail trail) {
    final gpx = trail.expand?.gpx;
    if (gpx == null) return null;
    double? best;
    for (final trk in gpx.trks) {
      for (final seg in trk.trksegs) {
        for (final w in seg.trkpts) {
          final ele = parseGpxElevation(w.ele);
          if (ele != null && (best == null || ele > best)) {
            best = ele;
          }
        }
      }
    }
    if (best != null) return best;
    for (final rte in gpx.rtes) {
      for (final w in rte.rtepts) {
        final ele = parseGpxElevation(w.ele);
        if (ele != null && (best == null || ele > best)) {
          best = ele;
        }
      }
    }
    return best;
  }

  /// Carpathian altitudinal prior in `[0.0, 1.0]` for month `1..12`.
  static List<double> _altitudinalPrior(double? maxElevationM) {
    final ele = maxElevationM ?? 1350.0;
    if (ele >= alpineWinterElevationThresholdM) {
      // High Carpathian crests (>= 1800 m):
      // Jul-Aug peak (high), Jun/Sep shoulder (medium), May/Oct marginal,
      // Nov-Apr snow/winter (low).
      return const <double>[
        0.08, // Jan
        0.08, // Feb
        0.10, // Mar
        0.14, // Apr
        0.36, // May
        0.60, // Jun
        1.00, // Jul
        1.00, // Aug
        0.60, // Sep
        0.36, // Oct
        0.10, // Nov
        0.08, // Dec
      ];
    }
    if (ele < 1200.0) {
      // Foothills / sub-Carpathian (< 1200 m): extended Apr-Nov season.
      return const <double>[
        0.15, // Jan
        0.15, // Feb
        0.22, // Mar
        0.55, // Apr
        0.88, // May
        0.96, // Jun
        1.00, // Jul
        1.00, // Aug
        0.92, // Sep
        0.80, // Oct
        0.50, // Nov
        0.15, // Dec
      ];
    }
    // Mid-mountain Carpathians (1200..1799 m).
    return const <double>[
      0.10, // Jan
      0.10, // Feb
      0.14, // Mar
      0.30, // Apr
      0.60, // May
      0.90, // Jun
      1.00, // Jul
      1.00, // Aug
      0.86, // Sep
      0.56, // Oct
      0.22, // Nov
      0.10, // Dec
    ];
  }

  static SeasonPopularity _classify(double score) {
    if (score >= _highThreshold) return SeasonPopularity.high;
    if (score >= _mediumThreshold) return SeasonPopularity.medium;
    return SeasonPopularity.low;
  }

  static TrailSeasonalityProfile compute({
    List<SummitLog> summitLogs = const [],
    List<TrailViewPhoto> trailViewPhotos = const [],
    double? maxElevationM,
  }) {
    final obs = List<double>.filled(12, 0.0);

    for (final log in summitLogs) {
      final parsed = DateTime.tryParse(log.date) ?? log.created;
      final m = parsed.month;
      if (m >= 1 && m <= 12) {
        obs[m - 1] += summitLogWeight;
      }
    }

    for (final photo in trailViewPhotos) {
      final m = photo.capturedMonth;
      if (m >= 1 && m <= 12) {
        obs[m - 1] += trailViewPhotoWeight;
      }
    }

    var totalObs = 0.0;
    var maxObs = 0.0;
    for (final v in obs) {
      totalObs += v;
      if (v > maxObs) maxObs = v;
    }

    final prior = _altitudinalPrior(maxElevationM);
    final alpha = totalObs > 0
        ? totalObs / (totalObs + priorVirtualSamples)
        : 0.0;
    final refObs = math.max(maxObs * 0.50, 1e-9);

    final buckets = <SeasonalityMonthBucket>[];
    final highMonths = <int>[];
    final mediumMonths = <int>[];

    for (var i = 0; i < 12; i++) {
      final emp = maxObs > 0 ? (obs[i] / refObs).clamp(0.0, 1.0) : 0.0;
      final score = ((1.0 - alpha) * prior[i] + alpha * emp).clamp(0.0, 1.0);
      final pop = _classify(score);
      final month = i + 1;
      buckets.add(
        SeasonalityMonthBucket(month: month, popularity: pop, score: score),
      );
      if (pop == SeasonPopularity.high) {
        highMonths.add(month);
      } else if (pop == SeasonPopularity.medium) {
        mediumMonths.add(month);
      }
    }

    final bestMonths = highMonths.isNotEmpty
        ? highMonths
        : (mediumMonths.isNotEmpty ? mediumMonths : const <int>[7, 8]);

    final alpineWinterAdvisory =
        maxElevationM != null &&
        maxElevationM.isFinite &&
        maxElevationM >= alpineWinterElevationThresholdM;

    return TrailSeasonalityProfile(
      months: List<SeasonalityMonthBucket>.unmodifiable(buckets),
      bestMonths: List<int>.unmodifiable(bestMonths),
      alpineWinterAdvisory: alpineWinterAdvisory,
    );
  }
}
