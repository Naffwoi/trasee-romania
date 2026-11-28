import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpx/gpx.dart' show Gpx;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/services/route_weather_timeline_service.dart'
    show WeatherPoint;
import 'package:hiiko/util/gpx/conversion.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/route_avalanche_exposure_analyzer.dart';
import 'package:hiiko/util/trail/trail_seasonality_calculator.dart';
import 'package:hiiko/util/weather/day_period_weather_aggregator.dart';

/// Identity-keyed memo for [computeTrailMetrics] — a full pass over every
/// trackpoint. [Expando] keys weakly on the parsed [Gpx] object, so entries
/// vanish with the trail model — no manual invalidation, no leak.
final Expando<GpxTrailMetrics> _metricsMemo = Expando<GpxTrailMetrics>();
final Expando<List<WeatherPoint>> _weatherPointsMemo =
    Expando<List<WeatherPoint>>();
final Expando<List<(double, double)>> _trackCoordsMemo =
    Expando<List<(double, double)>>();
final Expando<({double? value})> _maxElevationMemo =
    Expando<({double? value})>();
final Expando<({DemTileGrid? demGrid, RouteAvalancheExposureReport report})>
_avalancheReportMemo =
    Expando<({DemTileGrid? demGrid, RouteAvalancheExposureReport report})>();

RouteAvalancheExposureReport memoizedAvalancheReport(
  Gpx gpx,
  DemTileGrid? demGrid,
) {
  final cached = _avalancheReportMemo[gpx];
  if (cached != null && identical(cached.demGrid, demGrid)) {
    return cached.report;
  }
  final pts = memoizedWeatherPoints(gpx);
  final report = pts.length >= 2
      ? RouteAvalancheExposureAnalyzer.analyzeLatLon(
          [for (final pt in pts) (lat: pt.lat, lon: pt.lon)],
          demTileGrid: demGrid,
        )
      : RouteAvalancheExposureReport.empty;
  _avalancheReportMemo[gpx] = (demGrid: demGrid, report: report);
  return report;
}

/// Parses an Open-Meteo `hourly` payload into [HourlyWeatherPoint] samples
/// for [DayPeriodWeatherAggregator]. Returns an empty list on unrecognized
/// or malformed inputs.
List<HourlyWeatherPoint> parseOpenMeteoDayPeriodSlots(dynamic rawData) {
  Map<String, dynamic>? root;
  if (rawData is Map<String, dynamic>) {
    root = rawData;
  } else if (rawData is Map) {
    root = Map<String, dynamic>.from(rawData);
  } else if (rawData is String && rawData.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(rawData);
      if (decoded is Map) root = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return const <HourlyWeatherPoint>[];
    }
  }
  if (root == null) return const <HourlyWeatherPoint>[];
  final rawHourly = root['hourly'];
  if (rawHourly is! Map) return const <HourlyWeatherPoint>[];
  final hourly = Map<String, dynamic>.from(rawHourly);

  final times = hourly['time'];
  final temps = hourly['temperature_2m'];
  if (times is! List || temps is! List) return const <HourlyWeatherPoint>[];
  final gusts = hourly['wind_gusts_10m'];
  final precips = hourly['precipitation'];
  final probs = hourly['precipitation_probability'];

  final count = math.min(times.length, temps.length);
  final points = <HourlyWeatherPoint>[];
  for (var i = 0; i < count; i++) {
    final rawTime = times[i];
    final temp = (temps[i] as num?)?.toDouble();
    if (rawTime is! String || temp == null || !temp.isFinite) continue;
    final parsed = DateTime.tryParse(rawTime.trim());
    if (parsed == null) continue;
    final gust = (gusts is List && i < gusts.length)
        ? ((gusts[i] as num?)?.toDouble() ?? 0.0)
        : 0.0;
    final precip = (precips is List && i < precips.length)
        ? ((precips[i] as num?)?.toDouble() ?? 0.0)
        : 0.0;
    final prob = (probs is List && i < probs.length)
        ? ((probs[i] as num?)?.toInt() ?? 0)
        : 0;
    points.add(
      HourlyWeatherPoint(
        time: parsed,
        tempC: temp,
        windGustKmh: gust.isFinite ? gust : 0.0,
        precipMm: precip.isFinite ? precip : 0.0,
        precipProbabilityPct: prob.clamp(0, 100),
      ),
    );
  }
  return points;
}

/// Fetches today's hourly forecast from Open-Meteo at the same coordinate and
/// rounded mountain elevation used by `/live/trail/$id/environment`, aggregating
/// into 4 mountain day-period blocks (`K2-2`, `K2-3`).
final trailDayPeriodsProvider = FutureProvider.autoDispose
    .family<
      List<DayPeriodWeatherSummary>,
      ({double lat, double lon, double? elevationM})
    >((ref, coords) async {
      if (!coords.lat.isFinite ||
          !coords.lon.isFinite ||
          (coords.lat == 0.0 && coords.lon == 0.0)) {
        return const <DayPeriodWeatherSummary>[];
      }
      try {
        final dio = ref.watch(apiProvider);
        final queryParameters = <String, dynamic>{
          'latitude': coords.lat.toStringAsFixed(4),
          'longitude': coords.lon.toStringAsFixed(4),
          'hourly':
              'temperature_2m,wind_gusts_10m,precipitation,precipitation_probability',
          'forecast_days': 1,
          'timezone': 'auto',
        };
        final ele = coords.elevationM;
        if (ele != null && ele.isFinite && ele > 0) {
          final eleParam = math.max(200.0, (ele / 100.0).round() * 100.0);
          queryParameters['elevation'] = eleParam.toStringAsFixed(0);
        }
        final res = await dio.get<dynamic>(
          'https://api.open-meteo.com/v1/forecast',
          queryParameters: queryParameters,
        );
        final slots = parseOpenMeteoDayPeriodSlots(res.data);
        if (slots.isEmpty) return const <DayPeriodWeatherSummary>[];
        return DayPeriodWeatherAggregator.aggregate(slots);
      } catch (_) {
        return const <DayPeriodWeatherSummary>[];
      }
    });

double? memoizedMaxElevation(Trail trail) {
  final cached = _maxElevationMemo[trail];
  if (cached != null) return cached.value;
  final val = TrailSeasonalityCalculator.maxElevationFromTrail(trail);
  _maxElevationMemo[trail] = (value: val);
  return val;
}

GpxTrailMetrics memoizedTrailMetrics(Gpx gpx) =>
    _metricsMemo[gpx] ??= computeTrailMetrics(gpx);

List<WeatherPoint> memoizedWeatherPoints(Gpx gpx) {
  return _weatherPointsMemo[gpx] ??= () {
    var pts = gpx.trks
        .expand((t) => t.trksegs)
        .expand((s) => s.trkpts)
        .where(hasUsablePosition)
        .toList(growable: false);
    if (pts.isEmpty) {
      pts = gpx.rtes
          .expand((r) => r.rtepts)
          .where(hasUsablePosition)
          .toList(growable: false);
    }
    return List<WeatherPoint>.unmodifiable([
      for (final pt in pts)
        (lat: pt.lat!, lon: pt.lon!, ele: parseGpxElevation(pt.ele)),
    ]);
  }();
}

List<(double, double)> extractTrailTrackCoords(Gpx? gpx) {
  if (gpx == null) return const [];
  return _trackCoordsMemo[gpx] ??= List<(double, double)>.unmodifiable([
    for (final trk in gpx.trks)
      for (final seg in trk.trksegs)
        for (final pt in seg.trkpts)
          if (pt.lat != null && pt.lon != null) (pt.lat!, pt.lon!),
  ]);
}
