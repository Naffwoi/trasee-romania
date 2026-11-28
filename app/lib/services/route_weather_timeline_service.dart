import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show immutable, visibleForTesting;
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/util/io/atomic_write.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show toblerSpeedKmh;
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show FitnessPaceLevel;
import 'package:hiiko/util/navigation/sun_calc.dart' show getSunTimes;

typedef WeatherPoint = ({double lat, double lon, double? ele});
typedef WeatherCacheDirProvider = Future<Directory> Function();
typedef WeatherClock = DateTime Function();

/// A single time-shifted checkpoint along a trail or planned route (`CJ-7`).
@immutable
class RouteWeatherCheckpoint {
  const RouteWeatherCheckpoint({
    required this.labelKey,
    required this.distanceM,
    required this.elevationM,
    required this.estimatedTime,
    this.temperatureC,
    this.windKmh,
    this.precipProbabilityPct,
    this.weatherCode,
    this.isAfterRidgeSunset = false,
    this.ridgeSunset,
  });

  /// Checkpoint role identifier: `'start'`, `'mid'`, `'peak'`, or `'finish'`.
  final String labelKey;
  final double distanceM;
  final double elevationM;
  final DateTime estimatedTime;
  final double? temperatureC;
  final double? windKmh;
  final int? precipProbabilityPct;
  final int? weatherCode;
  final bool isAfterRidgeSunset;

  /// Local/UTC ridge sunset timestamp computed offline via [RidgeSunsetCalculator].
  final DateTime? ridgeSunset;

  RouteWeatherCheckpoint copyWith({
    String? labelKey,
    double? distanceM,
    double? elevationM,
    DateTime? estimatedTime,
    double? temperatureC,
    double? windKmh,
    int? precipProbabilityPct,
    int? weatherCode,
    bool? isAfterRidgeSunset,
    DateTime? ridgeSunset,
  }) {
    return RouteWeatherCheckpoint(
      labelKey: labelKey ?? this.labelKey,
      distanceM: distanceM ?? this.distanceM,
      elevationM: elevationM ?? this.elevationM,
      estimatedTime: estimatedTime ?? this.estimatedTime,
      temperatureC: temperatureC ?? this.temperatureC,
      windKmh: windKmh ?? this.windKmh,
      precipProbabilityPct: precipProbabilityPct ?? this.precipProbabilityPct,
      weatherCode: weatherCode ?? this.weatherCode,
      isAfterRidgeSunset: isAfterRidgeSunset ?? this.isAfterRidgeSunset,
      ridgeSunset: ridgeSunset ?? this.ridgeSunset,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RouteWeatherCheckpoint &&
        other.labelKey == labelKey &&
        other.distanceM == distanceM &&
        other.elevationM == elevationM &&
        other.estimatedTime == estimatedTime &&
        other.temperatureC == temperatureC &&
        other.windKmh == windKmh &&
        other.precipProbabilityPct == precipProbabilityPct &&
        other.weatherCode == weatherCode &&
        other.isAfterRidgeSunset == isAfterRidgeSunset &&
        other.ridgeSunset == ridgeSunset;
  }

  @override
  int get hashCode => Object.hash(
    labelKey,
    distanceM,
    elevationM,
    estimatedTime,
    temperatureC,
    windKmh,
    precipProbabilityPct,
    weatherCode,
    isAfterRidgeSunset,
    ridgeSunset,
  );
}

/// Time-shifted weather & solar-safety forecast along a route (`CJ-7`).
@immutable
class RouteWeatherTimeline {
  const RouteWeatherTimeline({
    required this.checkpoints,
    required this.isOfflineFallback,
    required this.generatedAt,
  });

  final List<RouteWeatherCheckpoint> checkpoints;
  final bool isOfflineFallback;
  final DateTime generatedAt;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! RouteWeatherTimeline ||
        other.isOfflineFallback != isOfflineFallback ||
        other.generatedAt != generatedAt ||
        other.checkpoints.length != checkpoints.length) {
      return false;
    }
    for (var i = 0; i < checkpoints.length; i++) {
      if (checkpoints[i] != other.checkpoints[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(checkpoints),
    isOfflineFallback,
    generatedAt,
  );
}

class _CheckpointSpec {
  const _CheckpointSpec({
    required this.labelKey,
    required this.lat,
    required this.lon,
    required this.distanceM,
    required this.elevationM,
    required this.baseSeconds,
    required this.hasElevation,
  });

  final String labelKey;
  final double lat;
  final double lon;
  final double distanceM;
  final double elevationM;
  final double baseSeconds;
  final bool hasElevation;
}

class _HourlyForecastSlot {
  const _HourlyForecastSlot({
    required this.timeUtc,
    required this.temperatureC,
    required this.windKmh,
    required this.precipProbabilityPct,
    required this.weatherCode,
  });

  final DateTime timeUtc;
  final double temperatureC;
  final double windKmh;
  final int precipProbabilityPct;
  final int weatherCode;

  Map<String, dynamic> toJson() => {
    't': timeUtc.toUtc().toIso8601String(),
    'temp': temperatureC,
    'wind': windKmh,
    'precip': precipProbabilityPct,
    'code': weatherCode,
  };

  static _HourlyForecastSlot? fromJson(Map<String, dynamic> json) {
    final rawTime = json['t'] as String?;
    final parsed = rawTime == null ? null : DateTime.tryParse(rawTime);
    final temp = (json['temp'] as num?)?.toDouble();
    final wind = (json['wind'] as num?)?.toDouble();
    final precip = (json['precip'] as num?)?.toInt();
    final code = (json['code'] as num?)?.toInt();
    if (parsed == null ||
        temp == null ||
        wind == null ||
        precip == null ||
        code == null) {
      return null;
    }
    return _HourlyForecastSlot(
      timeUtc: parsed.toUtc(),
      temperatureC: temp,
      windKmh: wind,
      precipProbabilityPct: precip,
      weatherCode: code,
    );
  }
}

class _CachedForecastEntry {
  const _CachedForecastEntry({
    required this.fetchedAtUtc,
    required this.gridElevationM,
    required this.slots,
  });

  final DateTime fetchedAtUtc;
  final double? gridElevationM;
  final List<_HourlyForecastSlot> slots;

  bool isFreshAt(DateTime nowUtc, Duration ttl) {
    if (nowUtc.isBefore(fetchedAtUtc)) return false;
    return nowUtc.difference(fetchedAtUtc) < ttl;
  }

  Map<String, dynamic> toJson() => {
    'fetchedAt': fetchedAtUtc.toUtc().toIso8601String(),
    if (gridElevationM != null) 'gridElevationM': gridElevationM,
    'slots': [for (final s in slots) s.toJson()],
  };

  static _CachedForecastEntry? fromJson(Map<String, dynamic> json) {
    final rawFetched = json['fetchedAt'] as String?;
    final fetched = rawFetched == null ? null : DateTime.tryParse(rawFetched);
    final rawSlots = json['slots'];
    if (fetched == null || rawSlots is! List) return null;
    final slots = <_HourlyForecastSlot>[];
    for (final item in rawSlots) {
      if (item is Map) {
        final parsed = _HourlyForecastSlot.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (parsed != null) slots.add(parsed);
      }
    }
    if (slots.isEmpty) return null;
    return _CachedForecastEntry(
      fetchedAtUtc: fetched.toUtc(),
      gridElevationM: (json['gridElevationM'] as num?)?.toDouble(),
      slots: slots,
    );
  }
}

/// Computes time-shifted route weather checkpoints (`Start`, `Mid`, `Peak`,
/// `Finish`) from Open-Meteo hourly forecasts with 6-hour atomic disk caching
/// and 100% offline fallback to [RidgeSunsetCalculator] (`CJ-7`, `DJ-9`).
class RouteWeatherTimelineService {
  RouteWeatherTimelineService({
    Dio? dio,
    WeatherCacheDirProvider? cacheDirProvider,
    WeatherClock? clock,
    this.demGrid,
    this.cacheTtl = const Duration(hours: 6),
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 8),
               receiveTimeout: const Duration(seconds: 8),
             ),
           ),
       _cacheDirProvider = cacheDirProvider ?? getApplicationSupportDirectory,
       _clock = clock ?? DateTime.now;

  static const String cacheFileName = 'route_weather_cache.json';
  static const String openMeteoForecastUrl =
      'https://api.open-meteo.com/v1/forecast';
  static const double lapseRateCPer100m = 0.65;
  static const int _maxCacheEntries = 32;
  static const Duration _maxSlotDistance = Duration(minutes: 90);

  final Dio _dio;
  final WeatherCacheDirProvider _cacheDirProvider;
  final WeatherClock _clock;
  final DemTileGrid? demGrid;
  final Duration cacheTtl;

  final Map<String, _CachedForecastEntry> _memoryCache = {};

  /// Clears all in-memory cached weather forecasts.
  void clearMemoryCache() {
    _memoryCache.clear();
  }

  @visibleForTesting
  int get memoryCacheLength => _memoryCache.length;

  void _putMemoryCache(
    String key,
    _CachedForecastEntry entry,
    DateTime nowUtc,
  ) {
    _memoryCache.removeWhere((_, v) => !v.isFreshAt(nowUtc, cacheTtl));
    _memoryCache.remove(key);
    _memoryCache[key] = entry;
    while (_memoryCache.length > _maxCacheEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  /// Returns [now] when earlier than `18:00`, or tomorrow at `07:00` otherwise.
  static DateTime defaultDepartureTime([DateTime? now]) {
    final current = now ?? DateTime.now();
    if (current.hour >= 18) {
      final tomorrow = current.add(const Duration(days: 1));
      return current.isUtc
          ? DateTime.utc(tomorrow.year, tomorrow.month, tomorrow.day, 7, 0)
          : DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 7, 0);
    }
    return current;
  }

  /// Rounds [departure] down to its 30-minute UTC bucket so repeated slider
  /// adjustments reuse cached forecasts without duplicate network requests.
  static DateTime roundDepartureTo30MinBucket(DateTime departure) {
    final utc = departure.toUtc();
    final flooredMin = (utc.minute ~/ 30) * 30;
    return DateTime.utc(utc.year, utc.month, utc.day, utc.hour, flooredMin);
  }

  /// Builds a time-shifted 4-checkpoint timeline, falling back cleanly offline
  /// with elevation, pace-shifted arrival clocks, and [RidgeSunsetCalculator]
  /// safety checks when Open-Meteo is unreachable.
  Future<RouteWeatherTimeline> buildTimeline({
    required List<WeatherPoint> points,
    DateTime? departureTime,
    FitnessPaceLevel paceLevel = FitnessPaceLevel.moderate,
    Duration? baseDuration,
    List<double>? segmentDurationsSeconds,
    bool isCycling = false,
    DemTileGrid? demGrid,
  }) async {
    final prepared = _prepareBaseTimeline(
      points: points,
      departureTime: departureTime,
      paceLevel: paceLevel,
      baseDuration: baseDuration,
      segmentDurationsSeconds: segmentDurationsSeconds,
      isCycling: isCycling,
      demGrid: demGrid,
    );
    if (prepared.specs.isEmpty) {
      return RouteWeatherTimeline(
        checkpoints: const [],
        isOfflineFallback: true,
        generatedAt: prepared.now,
      );
    }

    final queryAnchor = prepared.specs[2]; // peak / high point
    final forecast = await _loadOrFetchForecast(
      lat: queryAnchor.lat,
      lon: queryAnchor.lon,
      departureTime: prepared.departureTime,
      now: prepared.now,
    );
    if (forecast == null) {
      return RouteWeatherTimeline(
        checkpoints: prepared.checkpoints,
        isOfflineFallback: true,
        generatedAt: prepared.now,
      );
    }

    final enriched = <RouteWeatherCheckpoint>[];
    var matchedAnySlot = false;
    for (var i = 0; i < prepared.checkpoints.length; i++) {
      final base = prepared.checkpoints[i];
      final spec = prepared.specs[i];
      final slot = _nearestHourlySlot(forecast.slots, base.estimatedTime);
      if (slot == null) {
        enriched.add(base);
        continue;
      }
      matchedAnySlot = true;
      var adjustedTemp = slot.temperatureC;
      final gridEle = forecast.gridElevationM;
      if (spec.hasElevation && gridEle != null && gridEle.isFinite) {
        adjustedTemp -= lapseRateCPer100m * ((spec.elevationM - gridEle) / 100.0);
      }
      adjustedTemp = (adjustedTemp * 10.0).roundToDouble() / 10.0;

      enriched.add(
        base.copyWith(
          temperatureC: adjustedTemp,
          windKmh: (slot.windKmh * 10.0).roundToDouble() / 10.0,
          precipProbabilityPct: slot.precipProbabilityPct.clamp(0, 100),
          weatherCode: slot.weatherCode,
        ),
      );
    }

    return RouteWeatherTimeline(
      checkpoints: enriched,
      isOfflineFallback: !matchedAnySlot,
      generatedAt: prepared.now,
    );
  }

  /// Synchronously builds the offline solar-safety timeline without network I/O.
  RouteWeatherTimeline buildOfflineTimeline({
    required List<WeatherPoint> points,
    DateTime? departureTime,
    FitnessPaceLevel paceLevel = FitnessPaceLevel.moderate,
    Duration? baseDuration,
    List<double>? segmentDurationsSeconds,
    bool isCycling = false,
    DemTileGrid? demGrid,
  }) {
    final prepared = _prepareBaseTimeline(
      points: points,
      departureTime: departureTime,
      paceLevel: paceLevel,
      baseDuration: baseDuration,
      segmentDurationsSeconds: segmentDurationsSeconds,
      isCycling: isCycling,
      demGrid: demGrid,
    );
    return RouteWeatherTimeline(
      checkpoints: prepared.checkpoints,
      isOfflineFallback: true,
      generatedAt: prepared.now,
    );
  }

  ({
    DateTime now,
    DateTime departureTime,
    List<_CheckpointSpec> specs,
    List<RouteWeatherCheckpoint> checkpoints,
  })
  _prepareBaseTimeline({
    required List<WeatherPoint> points,
    required DateTime? departureTime,
    required FitnessPaceLevel paceLevel,
    required Duration? baseDuration,
    required List<double>? segmentDurationsSeconds,
    required bool isCycling,
    required DemTileGrid? demGrid,
  }) {
    final now = _clock();
    final dep = departureTime ?? defaultDepartureTime(now);
    final resolvedDem = demGrid ?? this.demGrid;
    final specs = _computeCheckpointSpecs(
      points: points,
      demGrid: resolvedDem,
      baseDuration: baseDuration,
      segmentDurationsSeconds: segmentDurationsSeconds,
      isCycling: isCycling,
    );
    if (specs.isEmpty) {
      return (
        now: now,
        departureTime: dep,
        specs: const [],
        checkpoints: const [],
      );
    }
    final checkpoints = _buildBaseCheckpoints(
      specs: specs,
      departureTime: dep,
      paceLevel: paceLevel,
      dem: resolvedDem ?? DemTileGrid(),
    );
    return (
      now: now,
      departureTime: dep,
      specs: specs,
      checkpoints: checkpoints,
    );
  }

  List<_CheckpointSpec> _computeCheckpointSpecs({
    required List<WeatherPoint> points,
    required DemTileGrid? demGrid,
    required Duration? baseDuration,
    required List<double>? segmentDurationsSeconds,
    required bool isCycling,
  }) {
    final valid = points
        .where((pt) => pt.lat.isFinite && pt.lon.isFinite)
        .toList(growable: false);
    if (valid.isEmpty) return const [];

    final n = valid.length;
    final resolvedEles = List<double?>.filled(n, null);
    var hasAnyEle = false;
    for (var i = 0; i < n; i++) {
      final raw = valid[i].ele;
      if (raw != null && raw.isFinite) {
        resolvedEles[i] = raw;
        hasAnyEle = true;
      } else if (demGrid != null) {
        final sampled = demGrid.sampleElevation(valid[i].lat, valid[i].lon);
        if (sampled != null && sampled.isFinite) {
          resolvedEles[i] = sampled;
          hasAnyEle = true;
        }
      }
    }

    final eles = List<double>.filled(n, 0.0);
    if (hasAnyEle) {
      final knownIndices = <int>[
        for (var i = 0; i < n; i++)
          if (resolvedEles[i] != null) i,
      ];
      var cursor = 0;
      for (var i = 0; i < n; i++) {
        if (resolvedEles[i] != null) {
          eles[i] = resolvedEles[i]!;
          while (cursor + 1 < knownIndices.length && knownIndices[cursor + 1] <= i) {
            cursor++;
          }
          continue;
        }
        if (i < knownIndices.first) {
          eles[i] = resolvedEles[knownIndices.first]!;
        } else if (i > knownIndices.last) {
          eles[i] = resolvedEles[knownIndices.last]!;
        } else {
          final prevIdx = knownIndices[cursor];
          final nextIdx = knownIndices[cursor + 1];
          final span = nextIdx - prevIdx;
          final t = span > 0 ? (i - prevIdx) / span : 0.0;
          eles[i] =
              resolvedEles[prevIdx]! +
              (resolvedEles[nextIdx]! - resolvedEles[prevIdx]!) * t;
        }
      }
    }

    final cumDist = List<double>.filled(n, 0.0);
    final cumBaseSec = List<double>.filled(n, 0.0);
    final useExplicitSegments =
        segmentDurationsSeconds != null &&
        valid.length == points.length &&
        segmentDurationsSeconds.length == n - 1;

    for (var i = 1; i < n; i++) {
      final prev = valid[i - 1];
      final cur = valid[i];
      final hop = SphericalGreatCircle(
        Geographic(lat: prev.lat, lon: prev.lon),
      ).distanceTo(Geographic(lat: cur.lat, lon: cur.lon));
      final dDist = (hop.isFinite && hop > 0.0) ? hop : 0.0;
      cumDist[i] = cumDist[i - 1] + dDist;

      double segSec;
      if (useExplicitSegments &&
          segmentDurationsSeconds[i - 1].isFinite &&
          segmentDurationsSeconds[i - 1] >= 0.0) {
        segSec = segmentDurationsSeconds[i - 1];
      } else if (dDist > 0.0) {
        final dEle = hasAnyEle ? (eles[i] - eles[i - 1]) : 0.0;
        final slope = dDist > 0.5 ? dEle / dDist : 0.0;
        final speedMs = toblerSpeedKmh(slope, isCycling: isCycling) / 3.6;
        segSec = dDist / speedMs;
      } else {
        segSec = 0.0;
      }
      cumBaseSec[i] = cumBaseSec[i - 1] + segSec;
    }

    if (!useExplicitSegments &&
        baseDuration != null &&
        baseDuration.inMilliseconds > 0 &&
        cumBaseSec.last > 0.0) {
      final targetSec = baseDuration.inMilliseconds / 1000.0;
      final scale = targetSec / cumBaseSec.last;
      for (var i = 1; i < n; i++) {
        cumBaseSec[i] *= scale;
      }
    }

    // 1. Start checkpoint (index 0).
    final startSpec = _CheckpointSpec(
      labelKey: 'start',
      lat: valid.first.lat,
      lon: valid.first.lon,
      distanceM: 0.0,
      elevationM: eles.first,
      baseSeconds: 0.0,
      hasElevation: hasAnyEle,
    );

    // 2. Mid checkpoint (~35% total distance, linearly interpolated).
    final totalDistM = cumDist.last;
    final midSpec = _interpolateCheckpointAtDistance(
      labelKey: 'mid',
      targetDistM: totalDistM * 0.35,
      valid: valid,
      eles: eles,
      cumDist: cumDist,
      cumBaseSec: cumBaseSec,
      hasElevation: hasAnyEle,
    );

    // 3. Peak checkpoint (highest elevation point across all vertices).
    var peakIdx = 0;
    var bestEle = eles.first;
    for (var i = 1; i < n; i++) {
      if (eles[i] > bestEle) {
        bestEle = eles[i];
        peakIdx = i;
      }
    }
    final peakSpec = _CheckpointSpec(
      labelKey: 'peak',
      lat: valid[peakIdx].lat,
      lon: valid[peakIdx].lon,
      distanceM: cumDist[peakIdx],
      elevationM: eles[peakIdx],
      baseSeconds: cumBaseSec[peakIdx],
      hasElevation: hasAnyEle,
    );

    // 4. Finish checkpoint (last point).
    final finishSpec = _CheckpointSpec(
      labelKey: 'finish',
      lat: valid.last.lat,
      lon: valid.last.lon,
      distanceM: cumDist.last,
      elevationM: eles.last,
      baseSeconds: cumBaseSec.last,
      hasElevation: hasAnyEle,
    );

    return [startSpec, midSpec, peakSpec, finishSpec];
  }

  _CheckpointSpec _interpolateCheckpointAtDistance({
    required String labelKey,
    required double targetDistM,
    required List<WeatherPoint> valid,
    required List<double> eles,
    required List<double> cumDist,
    required List<double> cumBaseSec,
    required bool hasElevation,
  }) {
    if (valid.length == 1 || cumDist.last <= 0.0) {
      final idx = valid.length >= 3 ? (valid.length * 0.35).round() : 0;
      return _CheckpointSpec(
        labelKey: labelKey,
        lat: valid[idx].lat,
        lon: valid[idx].lon,
        distanceM: cumDist[idx],
        elevationM: eles[idx],
        baseSeconds: cumBaseSec[idx],
        hasElevation: hasElevation,
      );
    }

    final d = targetDistM.clamp(0.0, cumDist.last);
    var lo = 0;
    var hi = valid.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (cumDist[mid] <= d) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = cumDist[hi] - cumDist[lo];
    final t = span > 1e-6 ? ((d - cumDist[lo]) / span).clamp(0.0, 1.0) : 0.0;
    return _CheckpointSpec(
      labelKey: labelKey,
      lat: valid[lo].lat + (valid[hi].lat - valid[lo].lat) * t,
      lon: valid[lo].lon + (valid[hi].lon - valid[lo].lon) * t,
      distanceM: d,
      elevationM: eles[lo] + (eles[hi] - eles[lo]) * t,
      baseSeconds: cumBaseSec[lo] + (cumBaseSec[hi] - cumBaseSec[lo]) * t,
      hasElevation: hasElevation,
    );
  }

  List<RouteWeatherCheckpoint> _buildBaseCheckpoints({
    required List<_CheckpointSpec> specs,
    required DateTime departureTime,
    required FitnessPaceLevel paceLevel,
    required DemTileGrid dem,
  }) {
    final depNoon = _anchorNoon(departureTime);
    return [
      for (final spec in specs)
        () {
          final shiftedSec = (spec.baseSeconds * paceLevel.durationMultiplier)
              .round();
          final estTime = departureTime.add(Duration(seconds: shiftedSec));
          final solar = _evaluateRidgeSunset(
            dem: dem,
            lat: spec.lat,
            lon: spec.lon,
            eleM: spec.elevationM,
            departureNoon: depNoon,
            estimatedTime: estTime,
          );
          return RouteWeatherCheckpoint(
            labelKey: spec.labelKey,
            distanceM: spec.distanceM,
            elevationM: spec.elevationM,
            estimatedTime: estTime,
            isAfterRidgeSunset: solar.isAfterRidgeSunset,
            ridgeSunset: solar.ridgeSunset,
          );
        }(),
    ];
  }

  static DateTime _anchorNoon(DateTime dt) => dt.isUtc
      ? DateTime.utc(dt.year, dt.month, dt.day, 12, 0)
      : DateTime(dt.year, dt.month, dt.day, 12, 0);

  ({bool isAfterRidgeSunset, DateTime? ridgeSunset}) _evaluateRidgeSunset({
    required DemTileGrid dem,
    required double lat,
    required double lon,
    required double eleM,
    required DateTime departureNoon,
    required DateTime estimatedTime,
  }) {
    final estNoon = _anchorNoon(estimatedTime);
    final sameDay = computeLocalRidgeSunset(dem, lat, lon, eleM, estNoon);
    final sameDaySunset = sameDay.ridgeSunset;
    if (sameDaySunset != null && !estimatedTime.isBefore(sameDaySunset)) {
      return (
        isAfterRidgeSunset: true,
        ridgeSunset: estimatedTime.isUtc
            ? sameDaySunset
            : sameDaySunset.toLocal(),
      );
    }

    // Overnight arrival before the next day's sunrise still belongs to the
    // previous day's post-sunset darkness window.
    if (estNoon.isAfter(departureNoon)) {
      final sunrise = getSunTimes(estNoon, lat, lon).sunrise;
      if (sunrise != null && estimatedTime.isBefore(sunrise)) {
        final prevNoon = _anchorNoon(
          estimatedTime.subtract(const Duration(days: 1)),
        );
        final prevDay = computeLocalRidgeSunset(
          dem,
          lat,
          lon,
          eleM,
          prevNoon,
        );
        final prevSunset = prevDay.ridgeSunset;
        if (prevSunset != null && estimatedTime.isAfter(prevSunset)) {
          return (
            isAfterRidgeSunset: true,
            ridgeSunset: estimatedTime.isUtc
                ? prevSunset
                : prevSunset.toLocal(),
          );
        }
      }
    }

    return (
      isAfterRidgeSunset: false,
      ridgeSunset: sameDaySunset == null
          ? null
          : (estimatedTime.isUtc ? sameDaySunset : sameDaySunset.toLocal()),
    );
  }

  String _cacheKey(double lat, double lon, DateTime departureTime) {
    final latGrid = ((lat * 20.0).round() / 20.0).toStringAsFixed(2);
    final lonGrid = ((lon * 20.0).round() / 20.0).toStringAsFixed(2);
    final bucket = roundDepartureTo30MinBucket(departureTime).toIso8601String();
    return '$latGrid:$lonGrid:$bucket';
  }

  Future<_CachedForecastEntry?> _loadOrFetchForecast({
    required double lat,
    required double lon,
    required DateTime departureTime,
    required DateTime now,
  }) async {
    final nowUtc = now.toUtc();
    final key = _cacheKey(lat, lon, departureTime);

    final memHit = _memoryCache[key];
    if (memHit != null) {
      if (memHit.isFreshAt(nowUtc, cacheTtl)) {
        // Refresh LRU recency.
        _memoryCache.remove(key);
        _memoryCache[key] = memHit;
        return memHit;
      }
      _memoryCache.remove(key);
    }

    final diskEntries = await _readDiskCache();
    final diskHit = diskEntries[key];
    if (diskHit != null && diskHit.isFreshAt(nowUtc, cacheTtl)) {
      _putMemoryCache(key, diskHit, nowUtc);
      return diskHit;
    }

    try {
      final response = await _dio.get<dynamic>(
        openMeteoForecastUrl,
        queryParameters: <String, dynamic>{
          'latitude': lat.toStringAsFixed(4),
          'longitude': lon.toStringAsFixed(4),
          'hourly':
              'temperature_2m,wind_speed_10m,precipitation_probability,weather_code',
          'forecast_days': 3,
          'timezone': 'UTC',
        },
      );
      final parsed = _parseOpenMeteoResponse(response.data, nowUtc);
      if (parsed == null) return null;

      _putMemoryCache(key, parsed, nowUtc);
      await _writeDiskCache(key, parsed, diskEntries, nowUtc);
      return parsed;
    } catch (_) {
      return null;
    }
  }

  _CachedForecastEntry? _parseOpenMeteoResponse(
    dynamic rawData,
    DateTime fetchedAtUtc,
  ) {
    Map<String, dynamic>? root;
    if (rawData is Map<String, dynamic>) {
      root = rawData;
    } else if (rawData is Map) {
      root = Map<String, dynamic>.from(rawData);
    } else if (rawData is String) {
      try {
        final decoded = jsonDecode(rawData);
        if (decoded is Map) root = Map<String, dynamic>.from(decoded);
      } catch (_) {
        return null;
      }
    }
    if (root == null) return null;

    final rawHourly = root['hourly'];
    if (rawHourly is! Map) return null;
    final hourly = Map<String, dynamic>.from(rawHourly);

    final times = hourly['time'];
    final temps = hourly['temperature_2m'];
    final winds = hourly['wind_speed_10m'];
    final precips = hourly['precipitation_probability'];
    final codes = hourly['weather_code'];
    if (times is! List ||
        temps is! List ||
        winds is! List ||
        precips is! List ||
        codes is! List) {
      return null;
    }

    final utcOffsetSec = (root['utc_offset_seconds'] as num?)?.toInt() ?? 0;
    final gridElevationM = (root['elevation'] as num?)?.toDouble();

    final count = [
      times.length,
      temps.length,
      winds.length,
      precips.length,
      codes.length,
    ].reduce(math.min);
    final slots = <_HourlyForecastSlot>[];
    for (var i = 0; i < count; i++) {
      final rawTime = times[i];
      final temp = (temps[i] as num?)?.toDouble();
      final wind = (winds[i] as num?)?.toDouble();
      final precip = (precips[i] as num?)?.toInt() ?? 0;
      final code = (codes[i] as num?)?.toInt();
      if (rawTime is! String ||
          temp == null ||
          !temp.isFinite ||
          wind == null ||
          !wind.isFinite ||
          code == null) {
        continue;
      }
      final parsedUtc = _parseHourlyTimeToUtc(rawTime, utcOffsetSec);
      if (parsedUtc == null) continue;
      slots.add(
        _HourlyForecastSlot(
          timeUtc: parsedUtc,
          temperatureC: temp,
          windKmh: wind,
          precipProbabilityPct: precip,
          weatherCode: code,
        ),
      );
    }

    if (slots.isEmpty) return null;
    return _CachedForecastEntry(
      fetchedAtUtc: fetchedAtUtc,
      gridElevationM: (gridElevationM != null && gridElevationM.isFinite)
          ? gridElevationM
          : null,
      slots: slots,
    );
  }

  static DateTime? _parseHourlyTimeToUtc(String raw, int utcOffsetSec) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final hasExplicitTz =
        trimmed.endsWith('Z') ||
        RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(trimmed);
    if (hasExplicitTz) {
      return DateTime.tryParse(trimmed)?.toUtc();
    }
    final parsedAsUtc = DateTime.tryParse('${trimmed}Z');
    if (parsedAsUtc == null) return null;
    if (utcOffsetSec == 0) return parsedAsUtc;
    return parsedAsUtc.subtract(Duration(seconds: utcOffsetSec));
  }

  _HourlyForecastSlot? _nearestHourlySlot(
    List<_HourlyForecastSlot> slots,
    DateTime target,
  ) {
    if (slots.isEmpty) return null;
    final targetUtc = target.toUtc();
    _HourlyForecastSlot? best;
    var bestDiffMs = 1 << 62;
    for (final slot in slots) {
      final diffMs = (slot.timeUtc.millisecondsSinceEpoch -
              targetUtc.millisecondsSinceEpoch)
          .abs();
      if (diffMs < bestDiffMs) {
        bestDiffMs = diffMs;
        best = slot;
      }
    }
    if (best == null || bestDiffMs > _maxSlotDistance.inMilliseconds) {
      return null;
    }
    return best;
  }

  Future<Map<String, _CachedForecastEntry>> _readDiskCache() async {
    try {
      final dir = await _cacheDirProvider();
      final file = File(p.join(dir.path, cacheFileName));
      if (!await file.exists()) return const {};
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return const {};
      final entries = <String, _CachedForecastEntry>{};
      for (final kv in raw.entries) {
        if (kv.key is String && kv.value is Map) {
          final parsed = _CachedForecastEntry.fromJson(
            Map<String, dynamic>.from(kv.value as Map),
          );
          if (parsed != null) {
            entries[kv.key as String] = parsed;
          }
        }
      }
      return entries;
    } catch (_) {
      return const {};
    }
  }

  Future<void> _writeDiskCache(
    String newKey,
    _CachedForecastEntry newEntry,
    Map<String, _CachedForecastEntry> existing,
    DateTime nowUtc,
  ) async {
    try {
      final dir = await _cacheDirProvider();
      final merged = <String, _CachedForecastEntry>{};
      for (final kv in existing.entries) {
        if (kv.value.isFreshAt(nowUtc, cacheTtl)) {
          merged[kv.key] = kv.value;
        }
      }
      merged[newKey] = newEntry;

      if (merged.length > _maxCacheEntries) {
        final sorted = merged.entries.toList()
          ..sort(
            (a, b) => b.value.fetchedAtUtc.compareTo(a.value.fetchedAtUtc),
          );
        merged
          ..clear()
          ..addEntries(sorted.take(_maxCacheEntries));
      }

      final payload = <String, dynamic>{
        for (final kv in merged.entries) kv.key: kv.value.toJson(),
      };
      await atomicWriteString(
        File(p.join(dir.path, cacheFileName)),
        jsonEncode(payload),
      );
    } catch (_) {
      // Cache persistence is best-effort; never fail timeline generation.
    }
  }
}
