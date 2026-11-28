import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/map/heading_math.dart'
    show normalizeHeading, shortestAngleDelta;
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show bearingDegrees, cardinalDirection;

/// Angular tolerance (`<= 8°`) within which the compass counts as aligned with
/// the selected peak.
const double kCompassAlignedToleranceDeg = 8.0;

/// Selected peak target passed to [CompassSheet] for bearing guidance.
@immutable
class CompassPeakTarget {
  const CompassPeakTarget({
    required this.name,
    required this.lat,
    required this.lon,
    this.elevationM,
  });

  final String name;
  final double lat;
  final double lon;
  final int? elevationM;
}

/// Pure bearing and alignment computation from the user to a peak target.
@immutable
class PeakBearingInfo {
  const PeakBearingInfo({
    required this.bearingDeg,
    required this.cardinal,
    required this.distanceM,
    required this.signedDeltaDeg,
    required this.isAligned,
  });

  /// True bearing in `[0, 360)` clockwise from north.
  final double bearingDeg;

  /// Localized 8-wind cardinal direction (e.g. `N`, `NE`, `SV` / `SW`).
  final String cardinal;

  /// Great-circle distance in meters.
  final double distanceM;

  /// Shortest signed turn delta in `(-180, 180]` from current heading to peak:
  /// positive = turn right (clockwise), negative = turn left (CCW), `null` when
  /// compass heading is unavailable.
  final double? signedDeltaDeg;

  /// True when `signedDeltaDeg != null && signedDeltaDeg.abs() <= 8°`.
  final bool isAligned;
}

/// Computes true bearing, cardinal direction, distance, and signed turn delta
/// toward a target peak (`RD8-2`).
PeakBearingInfo computePeakBearingInfo({
  required double userLat,
  required double userLon,
  required double peakLat,
  required double peakLon,
  double? headingDeg,
  String localeCode = 'ro',
}) {
  final bearing = bearingDegrees(userLat, userLon, peakLat, peakLon);
  final cardinal = cardinalDirection(bearing, localeCode: localeCode);
  final rawDist = SphericalGreatCircle(
    Geographic(lat: userLat, lon: userLon),
  ).distanceTo(Geographic(lat: peakLat, lon: peakLon));
  final distanceM = rawDist.isFinite && rawDist >= 0 ? rawDist : 0.0;

  final double? delta = (headingDeg != null && headingDeg.isFinite)
      ? shortestAngleDelta(normalizeHeading(headingDeg), bearing)
      : null;
  final aligned =
      delta != null && delta.abs() <= kCompassAlignedToleranceDeg;

  return PeakBearingInfo(
    bearingDeg: bearing,
    cardinal: cardinal,
    distanceM: distanceM,
    signedDeltaDeg: delta,
    isAligned: aligned,
  );
}

/// Opens the compass & peak-bearing bottom sheet (`RD8-2`).
Future<void> showCompassSheet(
  BuildContext context, {
  CompassPeakTarget? selectedPeak,
  double? userLat,
  double? userLon,
  double? headingOverride,
  double? accuracyOverride,
  bool sensorUnavailable = false,
}) {
  final tokens = OutdoorTokens.of(context);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: tokens.surfaceCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => CompassSheet(
      selectedPeak: selectedPeak,
      userLat: userLat,
      userLon: userLon,
      headingOverride: headingOverride,
      accuracyOverride: accuracyOverride,
      sensorUnavailable: sensorUnavailable,
    ),
  );
}

/// Compass bottom sheet displaying a rotating compass rose, tabular heading
/// readout, and optional peak bearing + turn guidance (`RD8-2`).
class CompassSheet extends ConsumerStatefulWidget {
  const CompassSheet({
    super.key,
    this.selectedPeak,
    this.userLat,
    this.userLon,
    this.headingOverride,
    this.accuracyOverride,
    this.sensorUnavailable = false,
  });

  final CompassPeakTarget? selectedPeak;
  final double? userLat;
  final double? userLon;
  final double? headingOverride;
  final double? accuracyOverride;
  final bool sensorUnavailable;

  @override
  ConsumerState<CompassSheet> createState() => _CompassSheetState();
}

class _CompassSheetState extends ConsumerState<CompassSheet> {
  double? _continuousHeadingDeg;

  double _unwrapHeading(double targetDeg) {
    final prev = _continuousHeadingDeg;
    if (prev == null) {
      _continuousHeadingDeg = targetDeg;
      return targetDeg;
    }
    final step = shortestAngleDelta(normalizeHeading(prev), targetDeg);
    final next = prev + step;
    _continuousHeadingDeg = next;
    return next;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.headingOverride != null || widget.sensorUnavailable) {
      final heading = widget.sensorUnavailable ? null : widget.headingOverride;
      return _buildSheet(
        context,
        headingDeg: heading,
        accuracyDeg: widget.accuracyOverride,
      );
    }

    final stream = ref.watch(liveCompassProvider);
    return StreamBuilder<CompassHeadingReading?>(
      stream: stream,
      builder: (context, snapshot) {
        final reading = snapshot.data;
        return _buildSheet(
          context,
          headingDeg: reading?.heading,
          accuracyDeg: reading?.accuracy,
        );
      },
    );
  }

  Widget _buildSheet(
    BuildContext context, {
    required double? headingDeg,
    required double? accuracyDeg,
  }) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ro';
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final double? normalizedHeading =
        (headingDeg != null && headingDeg.isFinite)
        ? normalizeHeading(headingDeg)
        : null;
    final int? displayDeg = normalizedHeading != null
        ? (normalizedHeading.round() % 360)
        : null;
    final String? displayCardinal = normalizedHeading != null
        ? cardinalDirection(normalizedHeading, localeCode: localeCode)
        : null;

    final PeakBearingInfo? peakInfo =
        (widget.selectedPeak != null &&
            widget.userLat != null &&
            widget.userLon != null)
        ? computePeakBearingInfo(
            userLat: widget.userLat!,
            userLon: widget.userLon!,
            peakLat: widget.selectedPeak!.lat,
            peakLon: widget.selectedPeak!.lon,
            headingDeg: normalizedHeading,
            localeCode: localeCode,
          )
        : null;

    final badAccuracy =
        normalizedHeading != null &&
        accuracyDeg != null &&
        accuracyDeg > kCompassBadAccuracyDeg;

    final screenWidth = MediaQuery.sizeOf(context).width;
    final dialSize = screenWidth < 360 ? 172.0 : 204.0;

    Widget buildDial(double rawHeadingDeg) {
      final continuous = _unwrapHeading(rawHeadingDeg);
      Widget rotatedDial(double angleDeg) => Transform.rotate(
        angle: -angleDeg * math.pi / 180.0,
        child: CustomPaint(
          size: Size.square(dialSize),
          painter: _CompassDialPainter(
            isDark: isDark,
            ringColor: tokens.hairlineBorder,
            tickColor: tokens.inkSecondary,
            cardinalColor: tokens.inkPrimary,
            northColor: tokens.statusDanger,
            peakColor: tokens.actionPrimary,
            peakBearingDeg: peakInfo?.bearingDeg,
            westLabel: localeCode.startsWith('ro') ? 'V' : 'W',
          ),
        ),
      );

      final Widget rose = disableAnimations
          ? rotatedDial(rawHeadingDeg)
          : TweenAnimationBuilder<double>(
              tween: Tween<double>(end: continuous),
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              builder: (_, value, _) => rotatedDial(value),
            );

      return SizedBox(
        width: dialSize,
        height: dialSize + 14,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Positioned(
              top: 0,
              child: CustomPaint(
                size: const Size(16, 12),
                painter: _LubberMarkerPainter(color: tokens.actionPrimary),
              ),
            ),
            SizedBox.square(
              dimension: dialSize,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  rose,
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: tokens.actionPrimary,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: tokens.surfaceCard,
                        width: 2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const ValueKey('compass-sheet'),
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
                  child: Icon(
                    Icons.explore_outlined,
                    color: tokens.actionPrimary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.compass_sheet_title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w800,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('compass-sheet-close-btn'),
                  tooltip: l10n.close,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.close_rounded, color: tokens.inkSecondary),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (normalizedHeading != null &&
                displayDeg != null &&
                displayCardinal != null) ...[
              Center(child: buildDial(normalizedHeading)),
              const SizedBox(height: 12),
              Center(
                child: Text(
                  l10n.compass_heading_label(displayDeg, displayCardinal),
                  key: const ValueKey('compass-heading-readout'),
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                    height: 1.1,
                  ),
                ),
              ),
            ] else ...[
              Container(
                key: const ValueKey('compass-no-sensor'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 20,
                ),
                decoration: BoxDecoration(
                  color: isDark ? HiikoTokens.darkBackground : HiikoTokens.sage,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.explore_off_outlined,
                      size: 32,
                      color: tokens.inkSecondary,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.compass_no_sensor,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: tokens.inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (badAccuracy) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? HiikoTokens.darkDangerBg
                      : HiikoTokens.dangerBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.explore_off_outlined,
                      size: 16,
                      color: tokens.statusDanger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.compass_calibrate_hint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: isDark
                              ? HiikoTokens.darkDangerText
                              : HiikoTokens.dangerText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (peakInfo != null && widget.selectedPeak != null) ...[
              const SizedBox(height: 14),
              _PeakBearingBanner(
                peak: widget.selectedPeak!,
                info: peakInfo,
                l10n: l10n,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PeakBearingBanner extends StatelessWidget {
  const _PeakBearingBanner({
    required this.peak,
    required this.info,
    required this.l10n,
  });

  final CompassPeakTarget peak;
  final PeakBearingInfo info;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final delta = info.signedDeltaDeg;

    final String? turnCue;
    final IconData? turnIcon;
    final Color cueColor;
    if (delta == null) {
      turnCue = null;
      turnIcon = null;
      cueColor = tokens.actionPrimary;
    } else if (info.isAligned) {
      turnCue = l10n.compass_aligned;
      turnIcon = Icons.check_circle_rounded;
      cueColor = tokens.statusSafe;
    } else if (delta > 0) {
      turnCue = l10n.compass_turn_right(delta.round().abs());
      turnIcon = Icons.turn_right_rounded;
      cueColor = tokens.actionPrimary;
    } else {
      turnCue = l10n.compass_turn_left(delta.round().abs());
      turnIcon = Icons.turn_left_rounded;
      cueColor = tokens.actionPrimary;
    }

    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode;
    final distLabel = formatDistance(
      info.distanceM,
      fractionDigits: 1,
      locale: localeCode,
    );
    final meta = peak.elevationM != null
        ? '${formatElevation(peak.elevationM!.toDouble())} · $distLabel'
        : distLabel;

    return Container(
      key: const ValueKey('compass-peak-banner'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: info.isAligned ? tokens.statusSafe : tokens.hairlineBorder,
          width: info.isAligned ? 1.5 : tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.compass_bearing_to_peak(
              peak.name,
              info.bearingDeg.round() % 360,
              info.cardinal,
            ),
            style: HiikoTokens.numbers.merge(
              theme.textTheme.titleSmall?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w800,
                color: tokens.inkPrimary,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            meta,
            style: HiikoTokens.numbers.copyWith(
              fontSize: 12.5,
              color: tokens.inkSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (turnCue != null && turnIcon != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: cueColor.withValues(alpha: isDark ? 0.18 : 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(turnIcon, size: 17, color: cueColor),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      turnCue,
                      style: HiikoTokens.numbers.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: cueColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LubberMarkerPainter extends CustomPainter {
  const _LubberMarkerPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width / 2, size.height)
      ..lineTo(0, 0)
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _LubberMarkerPainter old) => old.color != color;
}

class _CompassDialPainter extends CustomPainter {
  const _CompassDialPainter({
    required this.isDark,
    required this.ringColor,
    required this.tickColor,
    required this.cardinalColor,
    required this.northColor,
    required this.peakColor,
    required this.peakBearingDeg,
    required this.westLabel,
  });

  final bool isDark;
  final Color ringColor;
  final Color tickColor;
  final Color cardinalColor;
  final Color northColor;
  final Color peakColor;
  final double? peakBearingDeg;
  final String westLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 4;

    // Dial face fill + border.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage,
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // 72 graduation ticks (every 5°), major every 30°, cardinal every 90°.
    for (var deg = 0; deg < 360; deg += 5) {
      final rad = (deg - 90) * math.pi / 180.0;
      final isCardinal = deg % 90 == 0;
      final isMajor = deg % 30 == 0;
      final len = isCardinal ? 11.0 : (isMajor ? 8.0 : 4.5);
      final p1 = Offset(
        center.dx + (radius - len) * math.cos(rad),
        center.dy + (radius - len) * math.sin(rad),
      );
      final p2 = Offset(
        center.dx + (radius - 1.5) * math.cos(rad),
        center.dy + (radius - 1.5) * math.sin(rad),
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = deg == 0
              ? northColor
              : tickColor.withValues(alpha: isMajor ? 0.8 : 0.35)
          ..strokeWidth = isCardinal ? 2.2 : (isMajor ? 1.5 : 1.0)
          ..strokeCap = StrokeCap.round,
      );
    }

    // Subtle crosshair.
    final crossPaint = Paint()
      ..color = ringColor.withValues(alpha: 0.7)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(center.dx - radius * 0.25, center.dy),
      Offset(center.dx + radius * 0.25, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - radius * 0.25),
      Offset(center.dx, center.dy + radius * 0.25),
      crossPaint,
    );

    // North needle wedge pointing to 0°.
    final needleTip = Offset(center.dx, center.dy - radius * 0.44);
    final needleLeft = Offset(center.dx - 5.5, center.dy);
    final needleRight = Offset(center.dx + 5.5, center.dy);
    final northPath = Path()
      ..moveTo(needleTip.dx, needleTip.dy)
      ..lineTo(needleLeft.dx, needleLeft.dy)
      ..lineTo(needleRight.dx, needleRight.dy)
      ..close();
    canvas.drawPath(northPath, Paint()..color = northColor);

    final southTip = Offset(center.dx, center.dy + radius * 0.36);
    final southPath = Path()
      ..moveTo(southTip.dx, southTip.dy)
      ..lineTo(needleLeft.dx, needleLeft.dy)
      ..lineTo(needleRight.dx, needleRight.dy)
      ..close();
    canvas.drawPath(
      southPath,
      Paint()..color = tickColor.withValues(alpha: 0.35),
    );

    // Cardinal labels (N, E, S, V/W).
    final labelRadius = radius - 24;
    final cardinals = <(int, String, Color)>[
      (0, 'N', northColor),
      (90, 'E', cardinalColor),
      (180, 'S', cardinalColor),
      (270, westLabel, cardinalColor),
    ];
    for (final (deg, label, color) in cardinals) {
      final rad = (deg - 90) * math.pi / 180.0;
      final pos = Offset(
        center.dx + labelRadius * math.cos(rad),
        center.dy + labelRadius * math.sin(rad),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: deg == 0 ? 15 : 13,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2));
    }

    // Optional peak target marker dot on the outer ring.
    if (peakBearingDeg != null && peakBearingDeg!.isFinite) {
      final rad = (peakBearingDeg! - 90) * math.pi / 180.0;
      final markerCenter = Offset(
        center.dx + (radius - 2) * math.cos(rad),
        center.dy + (radius - 2) * math.sin(rad),
      );
      canvas.drawCircle(markerCenter, 5.5, Paint()..color = peakColor);
      canvas.drawCircle(
        markerCenter,
        5.5,
        Paint()
          ..color = isDark ? HiikoTokens.darkSurface : Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CompassDialPainter old) =>
      old.isDark != isDark ||
      old.peakBearingDeg != peakBearingDeg ||
      old.westLabel != westLabel;
}
