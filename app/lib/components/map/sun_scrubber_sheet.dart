import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/sun_calc.dart';

/// Terracotta copper sun accent (HSV hue ~21.6°; zero gold/yellow).
const Color kSunScrubberTerracotta = Color(0xFFD98B5F);

/// Earliest scrubbable minute of the day (`05:00`).
const int kSunScrubberMinMinute = 5 * 60;

/// Latest scrubbable minute of the day (`22:00`).
const int kSunScrubberMaxMinute = 22 * 60;

/// Pure snapshot of sun telemetry and formatted wall-clock labels for a given
/// timestamp and geographic coordinate.
@immutable
class SunScrubberSnapshot {
  const SunScrubberSnapshot({
    required this.timestamp,
    required this.wallClock,
    required this.minuteOfDay,
    required this.azimuthDeg,
    required this.altitudeDeg,
    required this.sunrise,
    required this.sunset,
    required this.timeLabel,
    required this.sunriseLabel,
    required this.sunsetLabel,
    required this.dayProgress,
  });

  final DateTime timestamp;
  final DateTime wallClock;
  final int minuteOfDay;
  final double azimuthDeg;
  final double altitudeDeg;
  final DateTime? sunrise;
  final DateTime? sunset;
  final String timeLabel;
  final String sunriseLabel;
  final String sunsetLabel;

  /// Normalized `[0.0, 1.0]` position along `[sunrise, sunset]` (or `[05:00, 22:00]`
  /// when sunrise/sunset are unavailable in polar latitudes).
  final double dayProgress;
}

DateTime _toWallClock(DateTime dt, Duration? displayUtcOffset) {
  if (displayUtcOffset != null) {
    return dt.toUtc().add(displayUtcOffset);
  }
  return dt.toLocal();
}

String _formatHhMm(DateTime wallClock) {
  final hh = wallClock.hour.toString().padLeft(2, '0');
  final mm = wallClock.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

DateTime _dateTimeAtWallMinute(
  DateTime anchor,
  int totalMinutes,
  Duration? displayUtcOffset,
) {
  final clamped = totalMinutes.clamp(0, 23 * 60 + 59);
  final h = clamped ~/ 60;
  final m = clamped % 60;
  if (displayUtcOffset != null) {
    final shifted = anchor.toUtc().add(displayUtcOffset);
    final wallUtc = DateTime.utc(shifted.year, shifted.month, shifted.day, h, m);
    return wallUtc.subtract(displayUtcOffset);
  }
  final local = anchor.toLocal();
  return DateTime(local.year, local.month, local.day, h, m);
}

/// Computes exact solar azimuth, altitude, sunrise/sunset, and normalized arc
/// progress from [getSunPosition] and [getSunTimes].
SunScrubberSnapshot computeSunScrubberSnapshot(
  DateTime timestamp,
  double lat,
  double lon, {
  Duration? displayUtcOffset,
}) {
  final wall = _toWallClock(timestamp, displayUtcOffset);
  final minuteOfDay = wall.hour * 60 + wall.minute;
  final sun = getSunPosition(timestamp, lat, lon);
  final times = getSunTimes(timestamp, lat, lon);

  final sunriseWall = times.sunrise != null
      ? _toWallClock(times.sunrise!, displayUtcOffset)
      : null;
  final sunsetWall = times.sunset != null
      ? _toWallClock(times.sunset!, displayUtcOffset)
      : null;

  double progress;
  if (times.sunrise != null && times.sunset != null) {
    final spanMs =
        times.sunset!.millisecondsSinceEpoch -
        times.sunrise!.millisecondsSinceEpoch;
    if (spanMs > 0) {
      progress =
          ((timestamp.millisecondsSinceEpoch -
                  times.sunrise!.millisecondsSinceEpoch) /
              spanMs)
              .clamp(0.0, 1.0);
    } else {
      progress = 0.5;
    }
  } else {
    progress =
        ((minuteOfDay - kSunScrubberMinMinute) /
                (kSunScrubberMaxMinute - kSunScrubberMinMinute))
            .clamp(0.0, 1.0);
  }

  return SunScrubberSnapshot(
    timestamp: timestamp,
    wallClock: wall,
    minuteOfDay: minuteOfDay,
    azimuthDeg: sun.azimuthDeg,
    altitudeDeg: sun.altitudeDeg,
    sunrise: times.sunrise,
    sunset: times.sunset,
    timeLabel: _formatHhMm(wall),
    sunriseLabel: sunriseWall != null ? _formatHhMm(sunriseWall) : '—',
    sunsetLabel: sunsetWall != null ? _formatHhMm(sunsetWall) : '—',
    dayProgress: progress,
  );
}

/// Opens the map sun-position scrubber bottom sheet (`RD8-1`).
Future<DateTime?> showSunScrubberSheet(
  BuildContext context, {
  required double lat,
  required double lon,
  DateTime? initialTime,
  ValueChanged<DateTime>? onTimeChanged,
  ValueChanged<double>? onAzimuthChanged,
  DateTime Function()? nowProvider,
  Duration? displayUtcOffset,
}) {
  final tokens = OutdoorTokens.of(context);
  return showModalBottomSheet<DateTime>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: tokens.surfaceCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => SunScrubberSheet(
      lat: lat,
      lon: lon,
      initialTime: initialTime,
      onTimeChanged: onTimeChanged,
      onAzimuthChanged: onAzimuthChanged,
      nowProvider: nowProvider,
      displayUtcOffset: displayUtcOffset,
    ),
  );
}

/// Interactive solar-time scrubber sheet displaying live azimuth, altitude,
/// sunrise/sunset, horizon sun arc, and honest tilted-relief hillshade notice.
class SunScrubberSheet extends StatefulWidget {
  const SunScrubberSheet({
    super.key,
    required this.lat,
    required this.lon,
    this.initialTime,
    this.onTimeChanged,
    this.onAzimuthChanged,
    this.nowProvider,
    this.displayUtcOffset,
  });

  final double lat;
  final double lon;
  final DateTime? initialTime;
  final ValueChanged<DateTime>? onTimeChanged;
  final ValueChanged<double>? onAzimuthChanged;
  final DateTime Function()? nowProvider;
  final Duration? displayUtcOffset;

  @override
  State<SunScrubberSheet> createState() => _SunScrubberSheetState();
}

class _SunScrubberSheetState extends State<SunScrubberSheet> {
  late DateTime _simulatedTime;

  @override
  void initState() {
    super.initState();
    _simulatedTime = widget.initialTime ?? (widget.nowProvider ?? DateTime.now)();
  }

  @override
  void didUpdateWidget(covariant SunScrubberSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTime != null &&
        widget.initialTime != oldWidget.initialTime) {
      _simulatedTime = widget.initialTime!;
    }
  }

  void _updateTime(DateTime next) {
    setState(() => _simulatedTime = next);
    widget.onTimeChanged?.call(next);
    final pos = getSunPosition(next, widget.lat, widget.lon);
    widget.onAzimuthChanged?.call(pos.azimuthDeg);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ro';
    final westLabel = localeCode.startsWith('ro') ? 'V' : 'W';

    final snapshot = computeSunScrubberSnapshot(
      _simulatedTime,
      widget.lat,
      widget.lon,
      displayUtcOffset: widget.displayUtcOffset,
    );
    final sliderValue = snapshot.minuteOfDay
        .clamp(kSunScrubberMinMinute, kSunScrubberMaxMinute)
        .toDouble();

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const ValueKey('sun-scrubber-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isDark
                        ? HiikoTokens.darkSurfaceElevated
                        : HiikoTokens.mint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.wb_twilight_rounded,
                    color: kSunScrubberTerracotta,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.sun_scrubber_title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w800,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('sun-scrubber-close-btn'),
                  tooltip: l10n.close,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => Navigator.of(context).maybePop(_simulatedTime),
                  icon: Icon(Icons.close_rounded, color: tokens.inkSecondary),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              height: 108,
              decoration: BoxDecoration(
                color: isDark
                    ? HiikoTokens.darkBackground
                    : HiikoTokens.sage,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: Semantics(
                label:
                    '${l10n.sun_scrubber_azimuth(snapshot.azimuthDeg.round())}, '
                    '${l10n.sun_scrubber_altitude(snapshot.altitudeDeg.round())}',
                child: CustomPaint(
                  key: const ValueKey('sun-scrubber-arc'),
                  painter: _SunHorizonArcPainter(
                    progress: snapshot.dayProgress,
                    altitudeDeg: snapshot.altitudeDeg,
                    isDark: isDark,
                    arcTrackColor: isDark
                        ? HiikoTokens.darkBorder
                        : HiikoTokens.cabinet.withValues(alpha: 0.35),
                    arcProgressColor: kSunScrubberTerracotta,
                    horizonColor: tokens.hairlineBorder,
                    labelColor: tokens.inkSecondary,
                    sunBelowHorizonColor: tokens.inkSecondary,
                    forestAccent: isDark
                        ? HiikoTokens.darkPrimary
                        : HiikoTokens.forest,
                    westLabel: westLabel,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  snapshot.timeLabel,
                  key: const ValueKey('sun-scrubber-time'),
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                    height: 1.1,
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('sun-scrubber-now-btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.actionPrimary,
                    side: BorderSide(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () =>
                      _updateTime((widget.nowProvider ?? DateTime.now)()),
                  icon: const Icon(Icons.schedule_rounded, size: 16),
                  label: Text(
                    l10n.sun_scrubber_now,
                    style: const TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: kSunScrubberTerracotta,
                inactiveTrackColor: tokens.hairlineBorder,
                thumbColor: tokens.actionPrimary,
                overlayColor: tokens.actionPrimary.withValues(alpha: 0.14),
                trackHeight: 4,
              ),
              child: Slider(
                key: const ValueKey('sun-scrubber-slider'),
                min: kSunScrubberMinMinute.toDouble(),
                max: kSunScrubberMaxMinute.toDouble(),
                value: sliderValue,
                onChanged: (value) {
                  final next = _dateTimeAtWallMinute(
                    _simulatedTime,
                    value.round(),
                    widget.displayUtcOffset,
                  );
                  _updateTime(next);
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '05:00',
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 12,
                    color: tokens.inkSecondary,
                  ),
                ),
                Text(
                  '22:00',
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 12,
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _SunMetricTile(
                    icon: Icons.explore_outlined,
                    iconColor: tokens.actionPrimary,
                    text: l10n.sun_scrubber_azimuth(snapshot.azimuthDeg.round()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SunMetricTile(
                    icon: Icons.height_rounded,
                    iconColor: kSunScrubberTerracotta,
                    text: l10n.sun_scrubber_altitude(
                      snapshot.altitudeDeg.round(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _SunMetricTile(
                    icon: Icons.wb_sunny_outlined,
                    iconColor: kSunScrubberTerracotta,
                    text: l10n.sun_scrubber_sunrise(snapshot.sunriseLabel),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SunMetricTile(
                    icon: Icons.wb_twilight_rounded,
                    iconColor: tokens.actionPrimary,
                    text: l10n.sun_scrubber_sunset(snapshot.sunsetLabel),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isDark
                    ? HiikoTokens.darkSurfaceElevated
                    : HiikoTokens.sage,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.terrain_outlined,
                      size: 16,
                      color: tokens.actionPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.sun_scrubber_tilted_note,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: tokens.inkSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SunMetricTile extends StatelessWidget {
  const _SunMetricTile({
    required this.icon,
    required this.iconColor,
    required this.text,
  });

  final IconData icon;
  final Color iconColor;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: isDark ? HiikoTokens.darkBackground : HiikoTokens.sage,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: HiikoTokens.numbers.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: tokens.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SunHorizonArcPainter extends CustomPainter {
  const _SunHorizonArcPainter({
    required this.progress,
    required this.altitudeDeg,
    required this.isDark,
    required this.arcTrackColor,
    required this.arcProgressColor,
    required this.horizonColor,
    required this.labelColor,
    required this.sunBelowHorizonColor,
    required this.forestAccent,
    required this.westLabel,
  });

  final double progress;
  final double altitudeDeg;
  final bool isDark;
  final Color arcTrackColor;
  final Color arcProgressColor;
  final Color horizonColor;
  final Color labelColor;
  final Color sunBelowHorizonColor;
  final Color forestAccent;
  final String westLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final padX = 24.0;
    final horizonY = size.height - 26.0;
    final arcWidth = math.max(1.0, size.width - padX * 2);
    final arcHeight = math.max(24.0, horizonY - 16.0);

    // Subtle below-horizon ground band in muted forest tint.
    final groundRect = Rect.fromLTWH(
      0,
      horizonY,
      size.width,
      size.height - horizonY,
    );
    canvas.drawRect(
      groundRect,
      Paint()..color = forestAccent.withValues(alpha: isDark ? 0.14 : 0.08),
    );

    // Horizon baseline.
    canvas.drawLine(
      Offset(12, horizonY),
      Offset(size.width - 12, horizonY),
      Paint()
        ..color = horizonColor
        ..strokeWidth = 1.2,
    );

    // Full daylight arc (sine curve from E to W).
    final trackPath = Path();
    const steps = 48;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = padX + t * arcWidth;
      final y = horizonY - math.sin(t * math.pi) * arcHeight;
      if (i == 0) {
        trackPath.moveTo(x, y);
      } else {
        trackPath.lineTo(x, y);
      }
    }
    canvas.drawPath(
      trackPath,
      Paint()
        ..color = arcTrackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );

    // Elapsed sun path up to current progress in terracotta.
    final clampedP = progress.clamp(0.0, 1.0);
    if (clampedP > 0.001) {
      final elapsedPath = Path();
      final elapsedSteps = math.max(2, (steps * clampedP).round());
      for (var i = 0; i <= elapsedSteps; i++) {
        final t = (i / elapsedSteps) * clampedP;
        final x = padX + t * arcWidth;
        final y = horizonY - math.sin(t * math.pi) * arcHeight;
        if (i == 0) {
          elapsedPath.moveTo(x, y);
        } else {
          elapsedPath.lineTo(x, y);
        }
      }
      canvas.drawPath(
        elapsedPath,
        Paint()
          ..color = arcProgressColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round,
      );
    }

    // Sun disc position: follow arc when above horizon, dip slightly below when night.
    final sunX = padX + clampedP * arcWidth;
    final aboveHorizon = altitudeDeg >= 0.0;
    final sunY = aboveHorizon
        ? horizonY - math.sin(clampedP * math.pi) * arcHeight
        : (horizonY + (altitudeDeg.abs().clamp(0.0, 18.0) / 18.0) * 14.0)
              .clamp(horizonY + 3.0, size.height - 8.0);
    final sunCenter = Offset(sunX, sunY);

    final sunColor = aboveHorizon ? arcProgressColor : sunBelowHorizonColor;
    // Soft halo ring (terracotta, zero yellow).
    canvas.drawCircle(
      sunCenter,
      11.0,
      Paint()..color = sunColor.withValues(alpha: 0.22),
    );
    canvas.drawCircle(sunCenter, 6.0, Paint()..color = sunColor);
    canvas.drawCircle(
      sunCenter,
      6.0,
      Paint()
        ..color = isDark ? HiikoTokens.darkSurface : Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Horizon cardinal markers: E, S, V/W.
    _drawLabel(canvas, 'E', Offset(padX, horizonY + 5));
    _drawLabel(canvas, 'S', Offset(size.width / 2, horizonY + 5));
    _drawLabel(canvas, westLabel, Offset(size.width - padX, horizonY + 5));
  }

  void _drawLabel(Canvas canvas, String text, Offset topCenter) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: HiikoTokens.fontFamily,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: labelColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(topCenter.dx - tp.width / 2, topCenter.dy));
  }

  @override
  bool shouldRepaint(covariant _SunHorizonArcPainter old) =>
      (old.progress - progress).abs() > 0.002 ||
      (old.altitudeDeg - altitudeDeg).abs() > 0.1 ||
      old.isDark != isDark ||
      old.westLabel != westLabel;
}
