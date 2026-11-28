import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/journal/massifs.dart';
import 'package:hiiko/util/map/polyline_simplify.dart';

enum HikeRecapAspectRatio { story9x16, square1x1 }

enum HikeRecapStyle { dark, slate, light }

/// Maps speed in km/h onto the winter track heatmap ramp:
/// `#22C55E -> #F59E0B -> #EF4444 -> #8B5CF6` (`0 -> 20 -> 40 -> 60+` km/h).
Color winterSpeedHeatmapColor(double speedKmh) {
  const green = Color(0xFF22C55E);
  const amber = Color(0xFFF59E0B);
  const red = Color(0xFFEF4444);
  const violet = Color(0xFF8B5CF6);

  final safe = (speedKmh.isFinite && speedKmh >= 0.0) ? speedKmh : 0.0;
  if (safe <= 20.0) {
    return Color.lerp(green, amber, safe / 20.0)!;
  }
  if (safe <= 40.0) {
    return Color.lerp(amber, red, (safe - 20.0) / 20.0)!;
  }
  if (safe <= 60.0) {
    return Color.lerp(red, violet, (safe - 40.0) / 20.0)!;
  }
  return violet;
}

/// Trims [trimMeters] from both the start and end of [points] (`DI-14` Privacy
/// Zone protection for non-official recordings). If total track length is
/// `<= 2 * trimMeters`, returns an empty list rather than leaking home/car
/// coordinates.
List<(double lat, double lon, double? ele)> trimTrackEndsForPrivacy(
  List<(double lat, double lon, double? ele)> points,
  double trimMeters,
) => trimTrackAndSpeedsForPrivacy(points, trimMeters).points;

/// Trims [trimMeters] symmetrically from both ends of [points] and any
/// parallel [trackSpeedsKmh] list (`DI-14` Privacy Zone protection).
({
  List<(double lat, double lon, double? ele)> points,
  List<double>? speedsKmh,
})
trimTrackAndSpeedsForPrivacy(
  List<(double lat, double lon, double? ele)> points,
  double trimMeters, {
  List<double>? trackSpeedsKmh,
}) {
  final speeds = (trackSpeedsKmh != null && trackSpeedsKmh.isNotEmpty)
      ? trackSpeedsKmh
      : null;
  final hasSpeeds = speeds != null;
  final valid = <(double lat, double lon, double? ele)>[];
  final validSpeeds = hasSpeeds ? <double>[] : null;

  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    if (p.$1.isFinite &&
        p.$2.isFinite &&
        p.$1.abs() <= 90.0 &&
        p.$2.abs() <= 180.0) {
      valid.add(p);
      if (validSpeeds != null && speeds != null) {
        final rawSpeed = i < speeds.length ? speeds[i] : speeds.last;
        validSpeeds.add(
          (rawSpeed.isFinite && rawSpeed >= 0.0) ? rawSpeed : 0.0,
        );
      }
    }
  }
  if (valid.length < 2) {
    return (points: valid, speedsKmh: validSpeeds);
  }
  if (!trimMeters.isFinite || trimMeters <= 0.0) {
    return (points: valid, speedsKmh: validSpeeds);
  }

  final cumDist = List<double>.filled(valid.length, 0.0);
  var totalM = 0.0;
  for (var i = 1; i < valid.length; i++) {
    final prev = valid[i - 1];
    final cur = valid[i];
    final seg = SphericalGreatCircle(
      Geographic(lat: prev.$1, lon: prev.$2),
    ).distanceTo(Geographic(lat: cur.$1, lon: cur.$2));
    if (seg.isFinite && seg > 0.0) {
      totalM += seg;
    }
    cumDist[i] = totalM;
  }

  if (totalM <= trimMeters * 2.0) {
    return (
      points: const <(double lat, double lon, double? ele)>[],
      speedsKmh: hasSpeeds ? const <double>[] : null,
    );
  }

  final minKeepM = trimMeters;
  final maxKeepM = totalM - trimMeters;

  ({(double lat, double lon, double? ele) point, double? speed}) interpolateAt(
    double targetM,
  ) {
    for (var i = 1; i < valid.length; i++) {
      final d0 = cumDist[i - 1];
      final d1 = cumDist[i];
      if (d1 >= targetM) {
        final span = d1 - d0;
        final t = span > 0.0 ? ((targetM - d0) / span).clamp(0.0, 1.0) : 0.0;
        final p0 = valid[i - 1];
        final p1 = valid[i];
        final lat = p0.$1 + (p1.$1 - p0.$1) * t;
        final lon = p0.$2 + (p1.$2 - p0.$2) * t;
        double? ele;
        if (p0.$3 != null && p1.$3 != null) {
          ele = p0.$3! + (p1.$3! - p0.$3!) * t;
        } else {
          ele = p0.$3 ?? p1.$3;
        }
        double? speed;
        if (validSpeeds != null) {
          final s0 = validSpeeds[i - 1];
          final s1 = validSpeeds[i];
          speed = s0 + (s1 - s0) * t;
        }
        return (point: (lat, lon, ele), speed: speed);
      }
    }
    return (point: valid.last, speed: validSpeeds?.last);
  }

  final startInterp = interpolateAt(minKeepM);
  final out = <(double lat, double lon, double? ele)>[startInterp.point];
  final outSpeeds = validSpeeds != null ? <double>[startInterp.speed!] : null;

  for (var i = 1; i < valid.length - 1; i++) {
    final d = cumDist[i];
    if (d > minKeepM && d < maxKeepM) {
      out.add(valid[i]);
      outSpeeds?.add(validSpeeds![i]);
    }
  }

  final endInterp = interpolateAt(maxKeepM);
  out.add(endInterp.point);
  outSpeeds?.add(endInterp.speed!);
  return (points: out, speedsKmh: outSpeeds);
}

class HikeRecapData {
  const HikeRecapData({
    required this.trailName,
    this.massifName,
    required this.date,
    required this.distanceM,
    required this.elevationGainM,
    required this.duration,
    this.trackPoints = const <(double lat, double lon, double? ele)>[],
    this.isOfficialTrail = true,
    this.privacyTrimM = 500.0,
    this.isWinterActivity = false,
    this.runsCount,
    this.verticalDropM,
    this.topSpeedKmh,
    this.trackSpeedsKmh,
  });

  final String trailName;
  final String? massifName;
  final DateTime date;
  final double distanceM;
  final double elevationGainM;
  final Duration duration;
  final List<(double lat, double lon, double? ele)> trackPoints;
  final bool isOfficialTrail;
  final double privacyTrimM;
  final bool isWinterActivity;
  final int? runsCount;
  final double? verticalDropM;
  final double? topSpeedKmh;
  final List<double>? trackSpeedsKmh;

  String? get resolvedMassifName {
    final explicit = massifName?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return massifForTrack(trackPoints)?.name;
  }

  ({
    List<(double lat, double lon, double? ele)> points,
    List<double>? speedsKmh,
  })
  get privacySafeSimplifiedTrackWithSpeeds {
    final hasSpeeds = trackSpeedsKmh != null && trackSpeedsKmh!.isNotEmpty;
    late final List<(double lat, double lon, double? ele)> sourcePoints;
    late final List<double>? sourceSpeeds;
    if (isOfficialTrail) {
      sourcePoints = trackPoints;
      sourceSpeeds = hasSpeeds ? trackSpeedsKmh : null;
    } else {
      final trimmed = trimTrackAndSpeedsForPrivacy(
        trackPoints,
        privacyTrimM,
        trackSpeedsKmh: hasSpeeds ? trackSpeedsKmh : null,
      );
      sourcePoints = trimmed.points;
      sourceSpeeds = trimmed.speedsKmh;
    }
    if (sourcePoints.length < 2) {
      return (points: sourcePoints, speedsKmh: sourceSpeeds);
    }
    if (sourceSpeeds == null || sourceSpeeds.isEmpty) {
      final simplified =
          simplifyPolylineMetres<(double lat, double lon, double? ele)>(
            sourcePoints,
            latOf: (p) => p.$1,
            lonOf: (p) => p.$2,
            toleranceM: 8.0,
            maxPoints: 360,
          );
      return (points: simplified, speedsKmh: null);
    }

    final paired = <((double lat, double lon, double? ele), double)>[
      for (var i = 0; i < sourcePoints.length; i++)
        (
          sourcePoints[i],
          () {
            final raw = i < sourceSpeeds!.length
                ? sourceSpeeds[i]
                : sourceSpeeds.last;
            return (raw.isFinite && raw >= 0.0) ? raw : 0.0;
          }(),
        ),
    ];
    final simplifiedPaired =
        simplifyPolylineMetres<((double lat, double lon, double? ele), double)>(
          paired,
          latOf: (item) => item.$1.$1,
          lonOf: (item) => item.$1.$2,
          toleranceM: 8.0,
          maxPoints: 360,
        );
    return (
      points: <(double lat, double lon, double? ele)>[
        for (final item in simplifiedPaired) item.$1,
      ],
      speedsKmh: <double>[for (final item in simplifiedPaired) item.$2],
    );
  }

  List<(double lat, double lon, double? ele)> get privacySafeSimplifiedTrack =>
      privacySafeSimplifiedTrackWithSpeeds.points;
}

/// Visual recap card (`9:16` Story & `1:1` Square) rendered inside a
/// [RepaintBoundary] for 3.0x PNG export (`I4-3`).
class HikeRecapCard extends StatefulWidget {
  const HikeRecapCard({
    super.key,
    required this.data,
    this.aspectRatio = HikeRecapAspectRatio.story9x16,
    this.style = HikeRecapStyle.slate,
  });

  final HikeRecapData data;
  final HikeRecapAspectRatio aspectRatio;
  final HikeRecapStyle style;

  @override
  State<HikeRecapCard> createState() => _HikeRecapCardState();
}

class _HikeRecapCardState extends State<HikeRecapCard> {
  late List<(double lat, double lon, double? ele)> _simplified;
  List<double>? _simplifiedSpeeds;
  String? _massif;

  HikeRecapData get data => widget.data;
  HikeRecapAspectRatio get aspectRatio => widget.aspectRatio;
  HikeRecapStyle get style => widget.style;

  @override
  void initState() {
    super.initState();
    _recomputeDerived();
  }

  @override
  void didUpdateWidget(HikeRecapCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.data, widget.data)) {
      _recomputeDerived();
    }
  }

  void _recomputeDerived() {
    final paired = widget.data.privacySafeSimplifiedTrackWithSpeeds;
    _simplified = paired.points;
    _simplifiedSpeeds = paired.speedsKmh;
    _massif = widget.data.resolvedMassifName;
  }

  static String _formatDistanceKm(double meters) {
    final km = (meters.isFinite && meters > 0 ? meters : 0.0) / 1000.0;
    return km >= 100
        ? formatGroupedInt(km.round())
        : formatDecimal(km, maxDecimals: 1);
  }

  static String _formatDuration(Duration d) => formatDuration(d);

  static String _formatDate(DateTime dt) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    return '$dd.$mm.${dt.year}';
  }

  ({
    Color bgTop,
    Color bgBottom,
    Color inkPrimary,
    Color inkSecondary,
    Color accent,
    Color cardBorder,
  })
  _palette() {
    switch (style) {
      case HikeRecapStyle.dark:
        return (
          bgTop: const Color(0xDF0B0F17),
          bgBottom: const Color(0xF2121826),
          inkPrimary: const Color(0xFFF8FAFC),
          inkSecondary: const Color(0xFF94A3B8),
          accent: const Color(0xFF4ADE80),
          cardBorder: const Color(0x33CBD5E1),
        );
      case HikeRecapStyle.slate:
        return (
          bgTop: const Color(0xFF0F2922),
          bgBottom: const Color(0xFF172033),
          inkPrimary: const Color(0xFFF8FAFC),
          inkSecondary: const Color(0xFFCBD5E1),
          accent: const Color(0xFF34D399),
          cardBorder: const Color(0x3894A3B8),
        );
      case HikeRecapStyle.light:
        return (
          bgTop: const Color(0xFFF8FAFC),
          bgBottom: const Color(0xFFE2E8F0),
          inkPrimary: const Color(0xFF0F172A),
          inkSecondary: const Color(0xFF475569),
          accent: const Color(0xFF155E34),
          cardBorder: const Color(0xFFCBD5E1),
        );
    }
  }

  List<Widget> _buildWinterBadges(
    AppLocalizations l10n, {
    required Color accent,
    required Color inkPrimary,
    required bool compact,
  }) {
    if (!data.isWinterActivity) return const <Widget>[];
    final badges = <Widget>[];
    if (data.runsCount != null) {
      final safeRuns = math.max(0, data.runsCount!);
      badges.add(
        _WinterRecapBadge(
          badgeKey: const ValueKey('winter-recap-runs-badge'),
          icon: Icons.downhill_skiing_rounded,
          label: l10n.winterRecapRunsBadge(safeRuns),
          accent: accent,
          inkPrimary: inkPrimary,
          compact: compact,
        ),
      );
    }
    if (data.verticalDropM != null) {
      final safeDropM = data.verticalDropM!.isFinite
          ? data.verticalDropM!.abs().round()
          : 0;
      badges.add(
        _WinterRecapBadge(
          badgeKey: const ValueKey('winter-recap-vertical-drop-badge'),
          icon: Icons.south_east_rounded,
          label: l10n.winterRecapVerticalDropBadge(safeDropM),
          accent: accent,
          inkPrimary: inkPrimary,
          compact: compact,
        ),
      );
    }
    if (data.topSpeedKmh != null) {
      final safeTopSpeed =
          (data.topSpeedKmh!.isFinite && data.topSpeedKmh! >= 0.0)
          ? data.topSpeedKmh!
          : 0.0;
      badges.add(
        _WinterRecapBadge(
          badgeKey: const ValueKey('winter-recap-speed-badge'),
          icon: Icons.speed_rounded,
          label: l10n.winterRecapSpeedBadge(formatDecimal(safeTopSpeed, maxDecimals: 1, fixedDecimals: true, locale: l10n.localeName)),
          accent: accent,
          inkPrimary: inkPrimary,
          compact: compact,
        ),
      );
    }
    return badges;
  }

  @override
  Widget build(BuildContext context) {
    final pal = _palette();
    final maybeLocale = Localizations.maybeLocaleOf(context);
    final fallbackLocale =
        (maybeLocale != null &&
            AppLocalizations.delegate.isSupported(maybeLocale))
        ? maybeLocale
        : const Locale('ro');
    final l10n =
        AppLocalizations.of(context) ?? lookupAppLocalizations(fallbackLocale);

    final ratio = aspectRatio == HikeRecapAspectRatio.story9x16
        ? (9.0 / 16.0)
        : 1.0;
    final simplified = _simplified;
    final simplifiedSpeeds = _simplifiedSpeeds;
    final massif = _massif;
    final title = data.trailName.trim().isNotEmpty
        ? data.trailName.trim()
        : 'Tură montană';
    final isStory = aspectRatio == HikeRecapAspectRatio.story9x16;
    final winterBadges = _buildWinterBadges(
      l10n,
      accent: pal.accent,
      inkPrimary: pal.inkPrimary,
      compact: !isStory,
    );
    final hasWinterBadges = winterBadges.isNotEmpty;

    return AspectRatio(
      aspectRatio: ratio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isTightHeight =
              !isStory &&
              hasWinterBadges &&
              constraints.maxHeight.isFinite &&
              constraints.maxHeight < 275;
          final pad = isStory
              ? 20.0
              : (isTightHeight ? 12.0 : (hasWinterBadges ? 14.0 : 16.0));
          final topGap = isStory ? 12.0 : (isTightHeight ? 4.0 : 8.0);
          final trackTopGap = isStory ? 14.0 : (isTightHeight ? 4.0 : 8.0);
          final profileTopGap = isStory ? 10.0 : (isTightHeight ? 4.0 : 6.0);
          final profileHeight = isStory
              ? (hasWinterBadges ? 36.0 : 44.0)
              : (isTightHeight ? 18.0 : (hasWinterBadges ? 24.0 : 32.0));
          final metricsTopGap = isStory ? 14.0 : (isTightHeight ? 4.0 : 8.0);
          final badgesTopGap = isStory ? 10.0 : (isTightHeight ? 4.0 : 6.0);
          final footerTopGap = isStory ? 10.0 : (isTightHeight ? 3.0 : 6.0);

          final Widget winterBadgeSection;
          if (!isStory) {
            winterBadgeSection = Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  key: const ValueKey('winter-recap-badges'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < winterBadges.length; i++) ...[
                      if (i > 0) const SizedBox(width: 5),
                      winterBadges[i],
                    ],
                  ],
                ),
              ),
            );
          } else {
            winterBadgeSection = Wrap(
              key: const ValueKey('winter-recap-badges'),
              spacing: 6,
              runSpacing: 4,
              children: winterBadges,
            );
          }

          return Container(
            key: const ValueKey('hike-recap-card-surface'),
            padding: EdgeInsets.all(pad),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[pal.bgTop, pal.bgBottom],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: pal.cardBorder, width: 1.2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: isTightHeight ? 3 : 4,
                        ),
                        decoration: BoxDecoration(
                          color: pal.accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          massif != null
                              ? '$massif · ${_formatDate(data.date)}'
                              : _formatDate(data.date),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: pal.accent,
                            fontSize: isTightHeight ? 10 : 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      data.isWinterActivity
                          ? Icons.downhill_skiing_rounded
                          : Icons.terrain_rounded,
                      size: 18,
                      color: pal.accent,
                    ),
                  ],
                ),
                SizedBox(height: topGap),
                Text(
                  title,
                  maxLines: isTightHeight ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: pal.inkPrimary,
                    fontSize: isStory ? 20 : (isTightHeight ? 15 : 17),
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                SizedBox(height: trackTopGap),
                Expanded(
                  flex: isStory ? 6 : 4,
                  child: CustomPaint(
                    key: const ValueKey('hike-recap-track-paint'),
                    painter: _RecapTrackPainter(
                      points: simplified,
                      lineColor: pal.accent,
                      gridColor: pal.inkSecondary.withValues(alpha: 0.16),
                      speedsKmh: simplifiedSpeeds,
                    ),
                  ),
                ),
                SizedBox(height: profileTopGap),
                SizedBox(
                  height: profileHeight,
                  child: CustomPaint(
                    painter: _RecapMiniProfilePainter(
                      points: simplified,
                      accentColor: pal.accent,
                    ),
                  ),
                ),
                SizedBox(height: metricsTopGap),
                Row(
                  children: [
                    Expanded(
                      child: _RecapMetricCell(
                        value: '${_formatDistanceKm(data.distanceM)} km',
                        label: 'DIST',
                        inkPrimary: pal.inkPrimary,
                        inkSecondary: pal.inkSecondary,
                        compact: !isStory,
                      ),
                    ),
                    Expanded(
                      child: _RecapMetricCell(
                        value: '+${formatElevation(data.elevationGainM)}',
                        label: 'D+',
                        inkPrimary: pal.inkPrimary,
                        inkSecondary: pal.inkSecondary,
                        compact: !isStory,
                      ),
                    ),
                    Expanded(
                      child: _RecapMetricCell(
                        value: _formatDuration(data.duration),
                        label: 'TIMP',
                        inkPrimary: pal.inkPrimary,
                        inkSecondary: pal.inkSecondary,
                        compact: !isStory,
                      ),
                    ),
                  ],
                ),
                if (hasWinterBadges) ...[
                  SizedBox(height: badgesTopGap),
                  winterBadgeSection,
                ],
                SizedBox(height: footerTopGap),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'hiiko · Carpați',
                    style: TextStyle(
                      color: pal.inkSecondary.withValues(alpha: 0.8),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _WinterRecapBadge extends StatelessWidget {
  const _WinterRecapBadge({
    required this.badgeKey,
    required this.icon,
    required this.label,
    required this.accent,
    required this.inkPrimary,
    required this.compact,
  });

  final Key badgeKey;
  final IconData icon;
  final String label;
  final Color accent;
  final Color inkPrimary;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: badgeKey,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.32), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: compact ? 11 : 12, color: accent),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tabularMetricStyle(
                TextStyle(
                  color: inkPrimary,
                  fontSize: compact ? 9.5 : 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecapMetricCell extends StatelessWidget {
  const _RecapMetricCell({
    required this.value,
    required this.label,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.compact,
  });

  final String value;
  final String label;
  final Color inkPrimary;
  final Color inkSecondary;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: tabularMetricStyle(
              TextStyle(
                color: inkPrimary,
                fontSize: compact ? 15 : 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: inkSecondary,
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
      ],
    );
  }
}

class _RecapTrackPainter extends CustomPainter {
  const _RecapTrackPainter({
    required this.points,
    required this.lineColor,
    required this.gridColor,
    this.speedsKmh,
  });

  final List<(double lat, double lon, double? ele)> points;
  final Color lineColor;
  final Color gridColor;
  final List<double>? speedsKmh;

  @override
  void paint(Canvas canvas, Size size) {
    final borderRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(14),
    );
    canvas.drawRRect(
      borderRect,
      Paint()
        ..color = gridColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    if (points.length < 2) return;

    var minLat = double.infinity;
    var maxLat = double.negativeInfinity;
    var minLon = double.infinity;
    var maxLon = double.negativeInfinity;
    for (final p in points) {
      if (p.$1 < minLat) minLat = p.$1;
      if (p.$1 > maxLat) maxLat = p.$1;
      if (p.$2 < minLon) minLon = p.$2;
      if (p.$2 > maxLon) maxLon = p.$2;
    }

    final midLatRad = ((minLat + maxLat) * 0.5) * math.pi / 180.0;
    final cosLat = math.max(0.2, math.cos(midLatRad));
    final spanX = math.max(1e-5, (maxLon - minLon) * cosLat);
    final spanY = math.max(1e-5, maxLat - minLat);

    const pad = 16.0;
    final availW = math.max(8.0, size.width - pad * 2);
    final availH = math.max(8.0, size.height - pad * 2);
    final scale = math.min(availW / spanX, availH / spanY);
    final offsetX = (size.width - spanX * scale) * 0.5;
    final offsetY = (size.height - spanY * scale) * 0.5;

    Offset project((double lat, double lon, double? ele) p) {
      final x = offsetX + ((p.$2 - minLon) * cosLat) * scale;
      final y = size.height - (offsetY + (p.$1 - minLat) * scale);
      return Offset(x, y);
    }

    final speeds = speedsKmh;
    if (speeds != null && speeds.isNotEmpty) {
      final projected = <Offset>[for (final p in points) project(p)];
      final segColors = <Color>[];
      for (var i = 0; i < projected.length - 1; i++) {
        final s0 = i < speeds.length ? speeds[i] : speeds.last;
        final s1 = (i + 1) < speeds.length ? speeds[i + 1] : speeds.last;
        segColors.add(winterSpeedHeatmapColor((s0 + s1) * 0.5));
      }

      final glowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 7.0;
      for (var i = 0; i < segColors.length; i++) {
        glowPaint.color = segColors[i].withValues(alpha: 0.25);
        canvas.drawLine(projected[i], projected[i + 1], glowPaint);
      }

      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.0;
      for (var i = 0; i < segColors.length; i++) {
        strokePaint.color = segColors[i];
        canvas.drawLine(projected[i], projected[i + 1], strokePaint);
      }

      canvas.drawCircle(projected.first, 4.0, Paint()..color = Colors.white);
      canvas.drawCircle(
        projected.last,
        4.5,
        Paint()..color = winterSpeedHeatmapColor(speeds.last),
      );
      return;
    }

    final path = Path();
    final first = project(points.first);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < points.length; i++) {
      final pt = project(points[i]);
      path.lineTo(pt.dx, pt.dy);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 7.0,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 3.0,
    );

    final last = project(points.last);
    canvas.drawCircle(first, 4.0, Paint()..color = Colors.white);
    canvas.drawCircle(last, 4.5, Paint()..color = lineColor);
  }

  @override
  bool shouldRepaint(covariant _RecapTrackPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.speedsKmh != speedsKmh;
}

class _RecapMiniProfilePainter extends CustomPainter {
  const _RecapMiniProfilePainter({
    required this.points,
    required this.accentColor,
  });

  final List<(double lat, double lon, double? ele)> points;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final eles = <double>[
      for (final p in points)
        if (p.$3 != null && p.$3!.isFinite) p.$3!,
    ];
    if (eles.length < 2) return;

    var minE = eles.first;
    var maxE = eles.first;
    for (final e in eles) {
      if (e < minE) minE = e;
      if (e > maxE) maxE = e;
    }
    final range = math.max(20.0, maxE - minE);

    final line = Path();
    final fill = Path()..moveTo(0, size.height);
    for (var i = 0; i < eles.length; i++) {
      final x = (i / (eles.length - 1)) * size.width;
      final norm = (eles[i] - minE) / range;
      final y = size.height - 4.0 - norm * (size.height - 8.0);
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
      fill.lineTo(x, y);
    }
    fill
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          <Color>[
            accentColor.withValues(alpha: 0.32),
            accentColor.withValues(alpha: 0.02),
          ],
        ),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RecapMiniProfilePainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.accentColor != accentColor;
}

/// Interactive preview & export bottom sheet for [HikeRecapCard] (`I4-3`).
class HikeRecapSheet extends StatefulWidget {
  const HikeRecapSheet({
    super.key,
    required this.data,
    this.onShareRecap,
  });

  final HikeRecapData data;
  final Future<void> Function(Uint8List pngBytes, String fileName)?
  onShareRecap;

  static Future<void> show(
    BuildContext context, {
    required HikeRecapData data,
    Future<void> Function(Uint8List pngBytes, String fileName)? onShareRecap,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => HikeRecapSheet(
        data: data,
        onShareRecap: onShareRecap,
      ),
    );
  }

  @override
  State<HikeRecapSheet> createState() => _HikeRecapSheetState();
}

class _HikeRecapSheetState extends State<HikeRecapSheet> {
  final GlobalKey _repaintKey = GlobalKey();
  HikeRecapAspectRatio _aspectRatio = HikeRecapAspectRatio.story9x16;
  HikeRecapStyle _style = HikeRecapStyle.slate;
  bool _sharing = false;

  Future<void> _exportAndShare() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final boundary =
          _repaintKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final img = await boundary.toImage(pixelRatio: 3.0);
      ByteData? byteData;
      try {
        byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        img.dispose();
      }
      if (byteData == null) return;
      final pngBytes = byteData.buffer.asUint8List();
      final ratioSlug = _aspectRatio == HikeRecapAspectRatio.story9x16
          ? '9x16'
          : '1x1';
      final fileName =
          'hiiko_recap_${ratioSlug}_${DateTime.now().millisecondsSinceEpoch}.png';

      if (widget.onShareRecap != null) {
        await widget.onShareRecap!(pngBytes, fileName);
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final outFile = File('${tempDir.path}/$fileName');
      await outFile.writeAsBytes(pngBytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(outFile.path, mimeType: 'image/png')],
          text: widget.data.trailName,
        ),
      );
    } catch (_) {
      // Degrade gracefully offline or in headless test environments.
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<HikeRecapAspectRatio>(
                  segments: const <ButtonSegment<HikeRecapAspectRatio>>[
                    ButtonSegment<HikeRecapAspectRatio>(
                      value: HikeRecapAspectRatio.story9x16,
                      label: Text('9:16 Stories'),
                    ),
                    ButtonSegment<HikeRecapAspectRatio>(
                      value: HikeRecapAspectRatio.square1x1,
                      label: Text('1:1 Square'),
                    ),
                  ],
                  selected: <HikeRecapAspectRatio>{_aspectRatio},
                  onSelectionChanged: (s) =>
                      setState(() => _aspectRatio = s.first),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Dark'),
                      selected: _style == HikeRecapStyle.dark,
                      onSelected: (_) =>
                          setState(() => _style = HikeRecapStyle.dark),
                    ),
                    ChoiceChip(
                      label: const Text('Slate'),
                      selected: _style == HikeRecapStyle.slate,
                      onSelected: (_) =>
                          setState(() => _style = HikeRecapStyle.slate),
                    ),
                    ChoiceChip(
                      label: const Text('Light'),
                      selected: _style == HikeRecapStyle.light,
                      onSelected: (_) =>
                          setState(() => _style = HikeRecapStyle.light),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: _aspectRatio == HikeRecapAspectRatio.story9x16
                      ? 250
                      : 300,
                ),
                child: RepaintBoundary(
                  key: _repaintKey,
                  child: HikeRecapCard(
                    data: widget.data,
                    aspectRatio: _aspectRatio,
                    style: _style,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('hike-recap-export-share-btn'),
              onPressed: _sharing ? null : _exportAndShare,
              icon: const Icon(Icons.ios_share_rounded, size: 18),
              label: Text(
                l10n.hikeRecapShareButton,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
