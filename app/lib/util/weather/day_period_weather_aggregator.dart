import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

/// Four mountain-weather day periods used to surface diurnal freeze-thaw and
/// wind-hold hazards without exposing raw 24-hour tables (`K2-2`).
enum MountainDayPeriod { overnight, morning, midday, afternoon }

/// Single hourly weather forecast sample fed into [DayPeriodWeatherAggregator].
@immutable
class HourlyWeatherPoint {
  const HourlyWeatherPoint({
    required this.time,
    required this.tempC,
    this.windGustKmh = 0.0,
    this.precipMm = 0.0,
    this.precipProbabilityPct = 0,
  });

  final DateTime time;
  final double tempC;
  final double windGustKmh;
  final double precipMm;
  final int precipProbabilityPct;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is HourlyWeatherPoint &&
        other.time == time &&
        other.tempC == tempC &&
        other.windGustKmh == windGustKmh &&
        other.precipMm == precipMm &&
        other.precipProbabilityPct == precipProbabilityPct;
  }

  @override
  int get hashCode =>
      Object.hash(time, tempC, windGustKmh, precipMm, precipProbabilityPct);
}

/// Aggregated weather metrics and mountain hazard flags for one [MountainDayPeriod].
@immutable
class DayPeriodWeatherSummary {
  const DayPeriodWeatherSummary({
    required this.period,
    required this.tempMinC,
    required this.tempMaxC,
    required this.maxWindGustKmh,
    required this.precipMm,
    required this.precipProbabilityPct,
    this.overnightFreezeWarning = false,
    bool? windHoldWarning,
    this.hasData = true,
  }) : windHoldWarning =
           windHoldWarning ??
           (hasData &&
               maxWindGustKmh >= DayPeriodWeatherAggregator.windHoldThresholdKmh);

  final MountainDayPeriod period;
  final double tempMinC;
  final double tempMaxC;
  final double maxWindGustKmh;
  final double precipMm;
  final int precipProbabilityPct;
  final bool overnightFreezeWarning;
  final bool windHoldWarning;
  final bool hasData;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DayPeriodWeatherSummary &&
        other.period == period &&
        other.tempMinC == tempMinC &&
        other.tempMaxC == tempMaxC &&
        other.maxWindGustKmh == maxWindGustKmh &&
        other.precipMm == precipMm &&
        other.precipProbabilityPct == precipProbabilityPct &&
        other.overnightFreezeWarning == overnightFreezeWarning &&
        other.windHoldWarning == windHoldWarning &&
        other.hasData == hasData;
  }

  @override
  int get hashCode => Object.hash(
    period,
    tempMinC,
    tempMaxC,
    maxWindGustKmh,
    precipMm,
    precipProbabilityPct,
    overnightFreezeWarning,
    windHoldWarning,
    hasData,
  );
}

/// Aggregates hourly weather forecasts into 4 deterministic mountain day
/// periods (`overnight`, `morning`, `midday`, `afternoon`).
abstract final class DayPeriodWeatherAggregator {
  /// Wind gust threshold (km/h) at or above which lift wind-hold risk triggers.
  static const double windHoldThresholdKmh = 55.0;

  /// Maps an hour-of-day (`0..23`) to its [MountainDayPeriod] bucket:
  /// - `overnight`: `16..23` and `0..5` (16–06)
  /// - `morning`: `6..9` (06–10)
  /// - `midday`: `10..12` (10–13)
  /// - `afternoon`: `13..15` (13–16)
  static MountainDayPeriod periodForHour(int hour) {
    if (hour >= 6 && hour <= 9) return MountainDayPeriod.morning;
    if (hour >= 10 && hour <= 12) return MountainDayPeriod.midday;
    if (hour >= 13 && hour <= 15) return MountainDayPeriod.afternoon;
    return MountainDayPeriod.overnight;
  }

  /// Aggregates [slots] into all 4 [DayPeriodWeatherSummary] entries in
  /// deterministic order: `overnight`, `morning`, `midday`, `afternoon`.
  static List<DayPeriodWeatherSummary> aggregate(
    Iterable<HourlyWeatherPoint> slots,
  ) {
    final buckets = <MountainDayPeriod, List<HourlyWeatherPoint>>{
      for (final period in MountainDayPeriod.values) period: [],
    };
    for (final slot in slots) {
      buckets[periodForHour(slot.time.hour)]!.add(slot);
    }

    final raw = <MountainDayPeriod, _PeriodMetrics>{
      for (final period in MountainDayPeriod.values)
        period: _computeMetrics(buckets[period]!),
    };

    final overnight = raw[MountainDayPeriod.overnight]!;
    final morning = raw[MountainDayPeriod.morning]!;
    final midday = raw[MountainDayPeriod.midday]!;
    final afternoon = raw[MountainDayPeriod.afternoon]!;

    final overnightFroze = overnight.hasData && overnight.tempMinC <= 0.0;
    final hasDaytimeThawOrMoisture =
        (overnight.hasData &&
            (overnight.tempMaxC > 0.0 || overnight.precipMm > 0.0)) ||
        (midday.hasData && (midday.tempMaxC > 0.0 || midday.precipMm > 0.0)) ||
        (afternoon.hasData &&
            (afternoon.tempMaxC > 0.0 || afternoon.precipMm > 0.0));

    return List<DayPeriodWeatherSummary>.unmodifiable(
      MountainDayPeriod.values.map((period) {
        final metrics = raw[period]!;
        final freezeWarning = switch (period) {
          MountainDayPeriod.overnight => overnightFroze,
          MountainDayPeriod.morning =>
            morning.hasData &&
                overnightFroze &&
                (hasDaytimeThawOrMoisture ||
                    morning.precipMm > 0.0 ||
                    morning.tempMinC <= 0.0),
          MountainDayPeriod.midday || MountainDayPeriod.afternoon => false,
        };

        return DayPeriodWeatherSummary(
          period: period,
          tempMinC: metrics.tempMinC,
          tempMaxC: metrics.tempMaxC,
          maxWindGustKmh: metrics.maxWindGustKmh,
          precipMm: metrics.precipMm,
          precipProbabilityPct: metrics.precipProbabilityPct,
          overnightFreezeWarning: freezeWarning,
          windHoldWarning:
              metrics.hasData && metrics.maxWindGustKmh >= windHoldThresholdKmh,
          hasData: metrics.hasData,
        );
      }),
    );
  }

  static _PeriodMetrics _computeMetrics(List<HourlyWeatherPoint> points) {
    if (points.isEmpty) {
      return const _PeriodMetrics.empty();
    }

    var hasTemp = false;
    var tempMin = double.infinity;
    var tempMax = double.negativeInfinity;
    var maxGust = 0.0;
    var precipTotal = 0.0;
    var maxProb = 0;

    for (final point in points) {
      if (point.tempC.isFinite) {
        hasTemp = true;
        tempMin = math.min(tempMin, point.tempC);
        tempMax = math.max(tempMax, point.tempC);
      }
      if (point.windGustKmh.isFinite && point.windGustKmh > maxGust) {
        maxGust = point.windGustKmh;
      }
      if (point.precipMm.isFinite && point.precipMm > 0.0) {
        precipTotal += point.precipMm;
      }
      final clampedProb = point.precipProbabilityPct.clamp(0, 100);
      if (clampedProb > maxProb) {
        maxProb = clampedProb;
      }
    }

    return _PeriodMetrics(
      hasData: true,
      tempMinC: hasTemp ? tempMin : 0.0,
      tempMaxC: hasTemp ? tempMax : 0.0,
      maxWindGustKmh: maxGust,
      precipMm: precipTotal,
      precipProbabilityPct: maxProb,
    );
  }
}

class _PeriodMetrics {
  const _PeriodMetrics({
    required this.hasData,
    required this.tempMinC,
    required this.tempMaxC,
    required this.maxWindGustKmh,
    required this.precipMm,
    required this.precipProbabilityPct,
  });

  const _PeriodMetrics.empty()
    : hasData = false,
      tempMinC = 0.0,
      tempMaxC = 0.0,
      maxWindGustKmh = 0.0,
      precipMm = 0.0,
      precipProbabilityPct = 0;

  final bool hasData;
  final double tempMinC;
  final double tempMaxC;
  final double maxWindGustKmh;
  final double precipMm;
  final int precipProbabilityPct;
}
