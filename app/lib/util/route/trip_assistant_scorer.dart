import 'dart:math' as math;

import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart'
    show stripRomanianDiacritics;
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/gpx/gpx.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/valhalla.dart';

/// Query criteria for the offline-capable Trip Assistant (`CI-11`, `I4-1`).
class TripAssistantQuery {
  const TripAssistantQuery({
    this.massifName,
    this.maxDistanceKm,
    this.maxElevationGainM,
    this.maxDurationMinutes,
    this.preferredDifficulty, // 'easy', 'moderate', 'hard'
    required this.departureTime,
    this.requireFamilyFriendlyOrWater = false,
    this.requireSunsetSafe = false,
    this.requireTrainAccessible = false,
    this.paceLevel,
  });

  final String? massifName;
  final double? maxDistanceKm;
  final double? maxElevationGainM;
  final int? maxDurationMinutes;
  final String? preferredDifficulty;
  final DateTime departureTime;
  final bool requireFamilyFriendlyOrWater;
  final bool requireSunsetSafe;
  final bool requireTrainAccessible;
  final FitnessPaceLevel? paceLevel;
}

/// Trail input bundled with optional recent reports/massif metadata.
class TripAssistantCandidate {
  const TripAssistantCandidate({
    required this.trail,
    this.recentComments = const <Comment>[],
    this.massifName,
    this.hasWaterSource,
    this.hasShelter,
    this.maxElevationM,
  });

  final Trail trail;
  final List<Comment> recentComments;
  final String? massifName;
  final bool? hasWaterSource;
  final bool? hasShelter;
  final double? maxElevationM;
}

/// Scored trail recommendation with explainable reason tags (`I4-1`).
class TripCandidateScore {
  const TripCandidateScore({
    required this.trail,
    required this.score,
    required this.reasons,
    this.solarStatus,
    this.estimatedDurationMinutes = 0,
    this.estimatedReturnTime,
    this.isNearMiss = false,
    this.nearMissLabel,
  });

  final Trail trail;
  final double score;
  final List<String> reasons;
  final LightSafetyStatus? solarStatus;
  final int estimatedDurationMinutes;
  final DateTime? estimatedReturnTime;
  final bool isNearMiss;
  final String? nearMissLabel;
}

/// Evaluation result separating exact matches from near-miss top-3 fallbacks.
class TripAssistantEvaluation {
  const TripAssistantEvaluation({
    required this.exactMatches,
    required this.nearMissAlternatives,
  });

  final List<TripCandidateScore> exactMatches;
  final List<TripCandidateScore> nearMissAlternatives;
}

/// Deterministic 100-point multi-criteria trail recommender (`I4-1`):
/// - 35% estimated duration & distance budget fit (`estimateSegmentDurationSeconds` / trail stats)
/// - 25% daylight safety margin (`RidgeSunsetCalculator`)
/// - 20% condition freshness & hazard penalties (`<= 7` days)
/// - 20% preference fit (difficulty, water/family-friendly, train access)
class TripAssistantScorer {
  const TripAssistantScorer._();

  static const Map<String, (double lat, double lon)> _massifCenters = {
    'bucegi': (45.4309, 25.4721),
    'fagaras': (45.5921, 24.6474),
    'retezat': (45.3662, 22.8939),
    'parang': (45.3401, 23.5411),
    'rodna': (47.5619, 24.7600),
    'piatra_craiului': (45.5245, 25.2145),
    'piatra craiului': (45.5245, 25.2145),
    'ceahlau': (46.9653, 25.9477),
    'ciucas': (45.5211, 25.9270),
    'postavarul': (45.5688, 25.5667),
    'piatra_mare': (45.5499, 25.6459),
    'piatra mare': (45.5499, 25.6459),
    'iezer': (45.5092, 24.9489),
    'iezer-papusa': (45.5092, 24.9489),
    'cozia': (45.3210, 24.3370),
    'buila': (45.2421, 24.1228),
    'buila-vanturarita': (45.2421, 24.1228),
    'lotrului': (45.5318, 23.8060),
    'cindrel': (45.5797, 23.7944),
    'sureanu': (45.5497, 23.5367),
    'tarcu': (45.2814, 22.5339),
    'godeanu': (45.2773, 22.6739),
    'valcan': (45.3079, 23.2652),
    'mehedinti': (44.8716, 22.4436),
    'semenic': (45.1806, 22.0561),
    'bihor': (46.4410, 22.6886),
    'vladeasa': (46.7592, 22.7942),
    'gilau': (46.4911, 23.2292),
    'trascau': (46.4464, 23.5877),
    'calimani': (47.1197, 25.1825),
    'rarau': (47.4435, 25.5292),
    'hasmas': (46.6961, 25.8161),
    'harghita': (46.4561, 25.5767),
    'maramures': (47.9224, 24.3892),
    'gutai': (47.7003, 23.8489),
    'penteleu': (45.5641, 26.2810),
  };

  static TripAssistantEvaluation evaluate({
    required TripAssistantQuery query,
    required List<TripAssistantCandidate> candidates,
    DemTileGrid? dem,
    DateTime? now,
    bool isRo = true,
    FitnessPaceLevel? paceLevel,
  }) {
    if (candidates.isEmpty) {
      return const TripAssistantEvaluation(
        exactMatches: <TripCandidateScore>[],
        nearMissAlternatives: <TripCandidateScore>[],
      );
    }

    final refNow = now ?? query.departureTime;
    final effectiveDem = dem ?? DemTileGrid();
    final effectivePace =
        paceLevel ?? query.paceLevel ?? FitnessPaceLevel.moderate;

    final exact = <TripCandidateScore>[];
    final nearMissPool =
        <({TripCandidateScore item, double violationSeverity})>[];

    for (final candidate in candidates) {
      final eval = _scoreCandidate(
        query: query,
        candidate: candidate,
        dem: effectiveDem,
        now: refNow,
        isRo: isRo,
        paceLevel: effectivePace,
      );

      if (eval.violationSeverity <= 0.0) {
        exact.add(eval.item);
      } else {
        nearMissPool.add((
          item: eval.item,
          violationSeverity: eval.violationSeverity,
        ));
      }
    }

    exact.sort(_compareScores);
    if (exact.isNotEmpty) {
      return TripAssistantEvaluation(
        exactMatches: exact,
        nearMissAlternatives: const <TripCandidateScore>[],
      );
    }

    nearMissPool.sort((a, b) {
      final byViolation = a.violationSeverity.compareTo(b.violationSeverity);
      if (byViolation != 0) return byViolation;
      return _compareScores(a.item, b.item);
    });

    return TripAssistantEvaluation(
      exactMatches: const <TripCandidateScore>[],
      nearMissAlternatives: nearMissPool
          .take(3)
          .map((e) => e.item)
          .toList(growable: false),
    );
  }

  static int _compareScores(TripCandidateScore a, TripCandidateScore b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    final byRating = b.trail.ratingAvg.compareTo(a.trail.ratingAvg);
    if (byRating != 0) return byRating;
    return a.trail.name.compareTo(b.trail.name);
  }

  static ({TripCandidateScore item, double violationSeverity}) _scoreCandidate({
    required TripAssistantQuery query,
    required TripAssistantCandidate candidate,
    required DemTileGrid dem,
    required DateTime now,
    required bool isRo,
    required FitnessPaceLevel paceLevel,
  }) {
    final trail = candidate.trail;
    final reasons = <String>[];
    final nearMissNotes = <String>[];
    var violationSeverity = 0.0;

    // 1. Duration & distance estimation + 35% budget fit.
    final baseDurationSec = _estimateTrailDurationSeconds(trail);
    final estDurationSec = math.max(
      1,
      (baseDurationSec * paceLevel.durationMultiplier).round(),
    );
    final estMinutes = math.max(1, (estDurationSec / 60.0).round());
    final distKm = trail.distance / 1000.0;

    var budgetScore = 32.0;
    if (query.maxDurationMinutes != null && query.maxDurationMinutes! > 0) {
      final budgetMin = query.maxDurationMinutes!;
      final ratio = estMinutes / budgetMin;
      if (ratio <= 1.0) {
        budgetScore = ratio <= 0.85
            ? 35.0
            : (35.0 - (ratio - 0.85) * 20.0).clamp(26.0, 35.0);
      } else {
        final overMin = estMinutes - budgetMin;
        budgetScore = (35.0 * (1.0 - (ratio - 1.0) * 1.5)).clamp(0.0, 35.0);
        violationSeverity += (overMin / budgetMin) * 100.0;
        nearMissNotes.add(
          isRo ? '+$overMin min peste limită' : '+$overMin min over budget',
        );
      }
    }

    if (query.maxDistanceKm != null &&
        query.maxDistanceKm! > 0 &&
        trail.distance > 0) {
      final maxKm = query.maxDistanceKm!;
      final ratio = distKm / maxKm;
      if (ratio <= 1.0) {
        final distFit = ratio <= 0.85
            ? 35.0
            : (35.0 - (ratio - 0.85) * 20.0).clamp(26.0, 35.0);
        budgetScore = query.maxDurationMinutes != null
            ? (budgetScore + distFit) / 2.0
            : distFit;
      } else {
        final overKm = distKm - maxKm;
        final distFit = (35.0 * (1.0 - (ratio - 1.0) * 1.5)).clamp(0.0, 35.0);
        budgetScore = query.maxDurationMinutes != null
            ? (budgetScore + distFit) / 2.0
            : distFit;
        violationSeverity += (overKm / maxKm) * 100.0;
        nearMissNotes.add(
          isRo
              ? '+${formatDecimal(overKm, maxDecimals: 1, fixedDecimals: true, locale: 'ro')} km peste limită'
              : '+${formatDecimal(overKm, maxDecimals: 1, fixedDecimals: true, locale: 'en')} km over limit',
        );
      }
    }

    if (query.maxElevationGainM != null &&
        query.maxElevationGainM! > 0 &&
        trail.elevationGain > query.maxElevationGainM!) {
      final overGain = (trail.elevationGain - query.maxElevationGainM!).round();
      budgetScore = math.max(0.0, budgetScore - 10.0);
      violationSeverity += (overGain / query.maxElevationGainM!) * 80.0;
      nearMissNotes.add(
        isRo
            ? '+${formatGroupedInt(overGain)} m D+ peste limită'
            : '+${formatGroupedInt(overGain)} m climb over limit',
      );
    }

    // 2. Massif filter check.
    if (query.massifName != null && query.massifName!.trim().isNotEmpty) {
      if (!_matchesMassif(candidate, query.massifName!.trim())) {
        violationSeverity += 250.0;
        nearMissNotes.add(
          isRo
              ? 'Alt masiv (${trail.location ?? candidate.massifName ?? "Carpați"})'
              : 'Other massif (${trail.location ?? candidate.massifName ?? "Carpathians"})',
        );
      }
    }

    // 3. Daylight safety margin (25%) using RidgeSunsetCalculator.
    final coords = _trailCoordinate(trail);
    final refEle = candidate.maxElevationM ?? (trail.elevationGain > 0 ? 1400.0 : 900.0);
    final sunsetRes = computeLocalRidgeSunset(
      dem,
      coords.lat,
      coords.lon,
      refEle,
      query.departureTime,
    );
    final returnTime = query.departureTime.add(Duration(seconds: estDurationSec));
    final solarStatus = _evaluateReturnSolarStatus(
      returnTime: returnTime,
      sunsetRes: sunsetRes,
    );

    final double daylightScore;
    switch (solarStatus) {
      case LightSafetyStatus.daylightSafe:
        daylightScore = 25.0;
        reasons.add(
          isRo
              ? 'Întoarcere la ${_hhmm(returnTime)} pe lumină'
              : 'Return at ${_hhmm(returnTime)} in daylight',
        );
        break;
      case LightSafetyStatus.ridgeShade:
        daylightScore = 13.0;
        reasons.add(
          isRo
              ? 'Umbră pe versant la ${_hhmm(returnTime)}'
              : 'Ridge shade by ${_hhmm(returnTime)}',
        );
        break;
      case LightSafetyStatus.twilightWarning:
        daylightScore = query.requireSunsetSafe ? -10.0 : 4.0;
        if (query.requireSunsetSafe) {
          violationSeverity += 120.0;
          nearMissNotes.add(
            isRo ? 'Întoarcere după apus' : 'Returns after sunset',
          );
        }
        break;
      case LightSafetyStatus.nightDanger:
        daylightScore = query.requireSunsetSafe ? -25.0 : 0.0;
        if (query.requireSunsetSafe) {
          violationSeverity += 200.0;
          nearMissNotes.add(
            isRo ? 'Risc de noapte pe traseu' : 'Nightfall risk',
          );
        }
        break;
    }

    // 4. Condition freshness & hazard penalties <= 7 days (20%).
    final allComments = <Comment>[
      ...candidate.recentComments,
      ...?trail.expand?.commentsViaTrail,
    ];
    final seenCommentIds = <String>{};
    var condScore = 12.0;
    var hasSpringFlow = false;
    var hasGoodMarking = false;
    var hasIceOrFallenTree = false;
    final wantsEasyOrFamily =
        _normalizeDifficulty(query.preferredDifficulty) ==
            TrailDifficulty.easy ||
        query.requireFamilyFriendlyOrWater;

    for (final c in allComments) {
      if (!seenCommentIds.add(c.id)) continue;
      final ageDays = now.difference(c.created).inDays;
      if (ageDays > 7 || ageDays < -1) continue;

      for (final raw in c.conditions) {
        final cond = TrailCondition.fromWire(raw);
        if (cond == null) continue;
        switch (cond) {
          case TrailCondition.markingGood:
            hasGoodMarking = true;
            condScore += 4.0;
            break;
          case TrailCondition.springFlows:
            hasSpringFlow = true;
            condScore += 4.0;
            break;
          case TrailCondition.quiet:
            condScore += 2.0;
            break;
          case TrailCondition.ice:
          case TrailCondition.fallenTree:
            hasIceOrFallenTree = true;
            condScore -= wantsEasyOrFamily ? 14.0 : 8.0;
            break;
          case TrailCondition.snow:
          case TrailCondition.mud:
          case TrailCondition.markingFaded:
            condScore -= 4.0;
            break;
          case TrailCondition.crowded:
            condScore -= 1.0;
            break;
        }
      }
    }
    condScore = condScore.clamp(0.0, 20.0);
    if (hasGoodMarking) {
      reasons.add(isRo ? 'Marcaj bun' : 'Well marked');
    }
    if (hasIceOrFallenTree) {
      reasons.add(isRo ? 'Atenție: raport gheață/obstacol' : 'Hazard reported');
    }

    // 5. Preferences (20%): difficulty + water/family + train access.
    var prefScore = 0.0;
    final wantedDiff = _normalizeDifficulty(query.preferredDifficulty);
    if (wantedDiff != null) {
      if (trail.difficulty == wantedDiff) {
        prefScore += 8.0;
      } else if (trail.difficulty == null) {
        prefScore += 4.0;
      } else if ((trail.difficulty == TrailDifficulty.easy &&
              wantedDiff == TrailDifficulty.moderate) ||
          (trail.difficulty == TrailDifficulty.moderate &&
              wantedDiff == TrailDifficulty.difficult)) {
        prefScore += 4.0;
      } else {
        if (wantedDiff == TrailDifficulty.easy &&
            trail.difficulty == TrailDifficulty.difficult) {
          violationSeverity += 90.0;
          nearMissNotes.add(isRo ? 'Dificultate grea' : 'Difficult trail');
        }
      }
    } else {
      prefScore += 6.0;
    }

    final hasWater = _hasWaterOrShelter(candidate, hasSpringFlow);
    final isFamilyFriendly =
        hasWater ||
        trail.isWaterGorge ||
        trail.difficulty == TrailDifficulty.easy;
    if (query.requireFamilyFriendlyOrWater) {
      if (isFamilyFriendly) {
        prefScore += 8.0;
      } else {
        violationSeverity += 90.0;
        nearMissNotes.add(isRo ? 'Fără sursă de apă confirmată' : 'No water');
      }
    } else {
      prefScore += hasWater ? 8.0 : 4.0;
    }
    if (hasWater) {
      reasons.add(isRo ? 'Izvor / apă' : 'Water source');
    }

    if (query.requireTrainAccessible) {
      if (trail.trainAccessible) {
        prefScore += 4.0;
        reasons.add(isRo ? 'Acces cu trenul' : 'Train accessible');
      } else {
        violationSeverity += 80.0;
        nearMissNotes.add(isRo ? 'Fără acces tren' : 'No train access');
      }
    } else {
      prefScore += trail.trainAccessible ? 4.0 : 2.0;
      if (trail.trainAccessible) {
        reasons.add(isRo ? 'Acces cu trenul' : 'Train accessible');
      }
    }

    if (trail.elevationGain > 0) {
      reasons.add('${trail.elevationGain.round()}m D+');
    }

    final totalScore = (budgetScore + daylightScore + condScore + prefScore)
        .clamp(0.0, 100.0);

    final isNearMiss = violationSeverity > 0.0;
    return (
      item: TripCandidateScore(
        trail: trail,
        score: totalScore,
        reasons: reasons.take(3).toList(growable: false),
        solarStatus: solarStatus,
        estimatedDurationMinutes: estMinutes,
        estimatedReturnTime: returnTime,
        isNearMiss: isNearMiss,
        nearMissLabel: isNearMiss && nearMissNotes.isNotEmpty
            ? nearMissNotes.first
            : null,
      ),
      violationSeverity: violationSeverity,
    );
  }

  static int _estimateTrailDurationSeconds(Trail trail) {
    if (trail.duration > 0) {
      return trail.duration.round();
    }
    List<Geographic>? poly = trail.expand?.gpx?.allPoints;
    if ((poly == null || poly.length < 2) &&
        trail.polyline != null &&
        trail.polyline!.isNotEmpty) {
      try {
        poly = PolylineUtil.decode(trail.polyline!);
      } catch (_) {
        poly = null;
      }
    }
    if (poly != null && poly.length >= 2) {
      var distM = 0.0;
      for (var i = 1; i < poly.length; i++) {
        distM += SphericalGreatCircle(poly[i - 1]).distanceTo(poly[i]);
      }
      final estSec = estimateMountainMovingDurationSeconds(
        distanceMeters: distM,
        elevationGainMeters: trail.elevationGain,
        elevationLossMeters: trail.elevationLoss,
      );
      return math.max(1, estSec.round());
    }
    if (trail.distance > 0) {
      final estSec = estimateMountainMovingDurationSeconds(
        distanceMeters: trail.distance,
        elevationGainMeters: trail.elevationGain,
        elevationLossMeters: trail.elevationLoss,
      );
      return math.max(1, estSec.round());
    }
    return 7200;
  }

  static LightSafetyStatus _evaluateReturnSolarStatus({
    required DateTime returnTime,
    required RidgeSunsetResult sunsetRes,
  }) {
    final ret = returnTime.toUtc();
    final dusk = sunsetRes.civilDusk?.toUtc();
    final astro = sunsetRes.astroSunset?.toUtc();
    final ridge = sunsetRes.ridgeSunset?.toUtc();

    if (dusk != null && !ret.isBefore(dusk)) {
      return LightSafetyStatus.nightDanger;
    }
    if (astro != null && !ret.isBefore(astro)) {
      return LightSafetyStatus.twilightWarning;
    }
    if (ridge != null && !ret.isBefore(ridge)) {
      return LightSafetyStatus.ridgeShade;
    }
    if (astro != null && astro.difference(ret).inMinutes < 45) {
      return LightSafetyStatus.ridgeShade;
    }
    return LightSafetyStatus.daylightSafe;
  }

  static ({double lat, double lon}) _trailCoordinate(Trail trail) {
    if (trail.lat != null &&
        trail.lon != null &&
        trail.lat!.isFinite &&
        trail.lon!.isFinite &&
        (trail.lat != 0.0 || trail.lon != 0.0)) {
      return (lat: trail.lat!, lon: trail.lon!);
    }
    if (trail.maxLat >= trail.minLat &&
        trail.maxLon >= trail.minLon &&
        (trail.minLat != 0.0 || trail.maxLat != 0.0)) {
      return (
        lat: (trail.minLat + trail.maxLat) / 2.0,
        lon: (trail.minLon + trail.maxLon) / 2.0,
      );
    }
    return (lat: 45.5, lon: 25.0);
  }

  static TrailDifficulty? _normalizeDifficulty(String? raw) {
    if (raw == null) return null;
    switch (raw.trim().toLowerCase()) {
      case 'easy':
      case 'usor':
      case 'usoara':
        return TrailDifficulty.easy;
      case 'moderate':
      case 'mediu':
      case 'medie':
        return TrailDifficulty.moderate;
      case 'hard':
      case 'difficult':
      case 'greu':
      case 'grea':
        return TrailDifficulty.difficult;
      default:
        return null;
    }
  }

  static bool _hasWaterOrShelter(
    TripAssistantCandidate candidate,
    bool hasSpringFlow,
  ) {
    if (candidate.hasWaterSource == true ||
        candidate.hasShelter == true ||
        candidate.trail.isWaterGorge ||
        hasSpringFlow) {
      return true;
    }
    final wpts = candidate.trail.expand?.waypointsViaTrail;
    if (wpts == null) return false;
    for (final w in wpts) {
      final text = _stripDiacritics('${w.name ?? ''} ${w.description ?? ''}');
      if (text.contains('izvor') ||
          text.contains('apa') ||
          text.contains('water') ||
          text.contains('spring') ||
          text.contains('cabana') ||
          text.contains('refugiu')) {
        return true;
      }
    }
    return false;
  }

  static bool _matchesMassif(
    TripAssistantCandidate candidate,
    String wantedMassif,
  ) {
    final normWanted = _stripDiacritics(wantedMassif);
    final explicit = candidate.massifName?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return _stripDiacritics(explicit).contains(normWanted);
    }
    final hay = _stripDiacritics(
      '${candidate.trail.location ?? ''} ${candidate.trail.name}',
    );
    if (hay.contains(normWanted)) return true;

    final center = _massifCenters[normWanted];
    if (center != null) {
      final coords = _trailCoordinate(candidate.trail);
      final distKm =
          haversineMeters(coords.lat, coords.lon, center.$1, center.$2) /
          1000.0;
      if (distKm <= 35.0) return true;
    }
    return false;
  }

  static String _stripDiacritics(String input) {
    return stripRomanianDiacritics(input, asciiOnly: false).toLowerCase();
  }

  static String _hhmm(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}
