import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart'
    show TrailSolarForecast;
import 'package:hiiko/util/navigation/sun_calc.dart' show getSunTimes;

/// Two-tier sunset alert escalation for live navigation (`RD4-6` / D8).
enum SunsetAlertTier { warning30m, afterSunset }

/// Effective sunset resolved either from DEM ridge-shadow calculation or
/// astronomical sunset fallback.
class ResolvedSunset {
  const ResolvedSunset({
    required this.sunsetTime,
    required this.isRidgeSunset,
  });

  final DateTime sunsetTime;
  final bool isRidgeSunset;
}

/// Emitted at most once per tier when the hiker's projected finish approaches
/// or crosses sunset.
class SunsetAlertEvent {
  const SunsetAlertEvent({
    required this.tier,
    required this.sunsetTime,
    required this.isRidgeSunset,
    required this.etaFinish,
  });

  final SunsetAlertTier tier;
  final DateTime sunsetTime;
  final bool isRidgeSunset;
  final DateTime etaFinish;

  bool get isAfterSunset => tier == SunsetAlertTier.afterSunset;
}

/// Gates in-navigation sunset alerts (`warning30m` once, `afterSunset` once;
/// total fires <= 2 per session) with snooze support (`RD4-6`).
class SunsetAlertGate {
  SunsetAlertGate({
    DateTime Function()? clock,
    this.warningLead = defaultWarningLead,
  }) : _clock = clock ?? DateTime.now;

  static const Duration defaultWarningLead = Duration(minutes: 30);
  static const Duration defaultSnoozeDuration = Duration(minutes: 30);

  final DateTime Function() _clock;
  final Duration warningLead;

  bool _warning30mFired = false;
  bool _afterSunsetFired = false;
  DateTime? _snoozedUntil;

  bool get warning30mFired => _warning30mFired;
  bool get afterSunsetFired => _afterSunsetFired;

  bool get isSnoozed {
    final until = _snoozedUntil;
    return until != null && _clock().isBefore(until);
  }

  /// Resolves the effective sunset time: prefers DEM ridge sunset from
  /// [solarForecast] if present, otherwise falls back to astronomical sunset
  /// from [getSunTimes].
  static ResolvedSunset? resolveSunset({
    required DateTime now,
    required double lat,
    required double lon,
    TrailSolarForecast? solarForecast,
  }) {
    final ridge = solarForecast?.finishRidgeSunset.ridgeSunset;
    if (ridge != null) {
      return ResolvedSunset(sunsetTime: ridge, isRidgeSunset: true);
    }
    if (!lat.isFinite || !lon.isFinite) return null;
    final astro = getSunTimes(now, lat, lon).sunset;
    if (astro == null) return null;
    return ResolvedSunset(sunsetTime: astro, isRidgeSunset: false);
  }

  /// Evaluates [etaFinish] against the resolved sunset and fires each tier at
  /// most once per session (monotonic: `warning30m` -> `afterSunset`).
  SunsetAlertEvent? evaluate({
    required DateTime etaFinish,
    required double lat,
    required double lon,
    TrailSolarForecast? solarForecast,
    DateTime? now,
  }) {
    final ts = now ?? _clock();
    final snoozeUntil = _snoozedUntil;
    if (snoozeUntil != null && ts.isBefore(snoozeUntil)) {
      return null;
    }

    final resolved = resolveSunset(
      now: ts,
      lat: lat,
      lon: lon,
      solarForecast: solarForecast,
    );
    if (resolved == null) return null;

    final sunset = resolved.sunsetTime;
    if (etaFinish.isAfter(sunset)) {
      if (_afterSunsetFired) return null;
      _warning30mFired = true;
      _afterSunsetFired = true;
      return SunsetAlertEvent(
        tier: SunsetAlertTier.afterSunset,
        sunsetTime: sunset,
        isRidgeSunset: resolved.isRidgeSunset,
        etaFinish: etaFinish,
      );
    }

    final warningThreshold = sunset.subtract(warningLead);
    if (etaFinish.isAfter(warningThreshold)) {
      if (_warning30mFired) return null;
      _warning30mFired = true;
      return SunsetAlertEvent(
        tier: SunsetAlertTier.warning30m,
        sunsetTime: sunset,
        isRidgeSunset: resolved.isRidgeSunset,
        etaFinish: etaFinish,
      );
    }

    return null;
  }

  /// Suppresses unfired alerts for [duration] starting at [now] (or clock).
  void snooze(Duration duration, {DateTime? now}) {
    if (duration <= Duration.zero) return;
    final ts = now ?? _clock();
    _snoozedUntil = ts.add(duration);
  }

  /// Clears fired-tier latches and any active snooze (for a new session).
  void reset() {
    _warning30mFired = false;
    _afterSunsetFired = false;
    _snoozedUntil = null;
  }
}
