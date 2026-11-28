import 'dart:math' as math;

import 'package:flutter/material.dart' show TextTheme, FontWeight;
import 'package:flutter/painting.dart';

const double kNavSheetDefaultMinSize = 0.2;
const double kNavSheetMaxMinSize = 0.4;
const double kNavSheetStatsSize = 0.3;
const double kNavSheetStatsMinGap = 0.06;
const double kNavSheetElevationMinGap = 0.04;
const double kNavSheetRecordingElevationSize = 0.45;
const double kNavSheetNavigatingElevationSize = 0.52;
const double kNavSheetButtonRowHeight = 76.0; // 52 px buttons + vertical margins
const double kNavSheetPeekHeightNav = 148.0;
const double kNavSheetPeekHeightRecord = 104.0;

/// Fixed vertical padding + icon + gap budget inside the expanded 4-tool row.
const double kNavExpandedToolsRowChrome = 50.0;

/// Minimum fractional height of the navigation bottom sheet computed from real
/// pixel requirements.
double computeNavSheetMinSize({
  required double screenHeight,
  required double bottomInset,
  required bool isRecording,
  double textScaleFactor = 1.0,
}) {
  if (screenHeight <= 0 || !screenHeight.isFinite) {
    return kNavSheetDefaultMinSize;
  }
  final peekPx = isRecording
      ? kNavSheetPeekHeightRecord
      : kNavSheetPeekHeightNav;
  final effectiveScale = textScaleFactor.isFinite && textScaleFactor > 0
      ? textScaleFactor
      : 1.0;
  final requiredPx =
      (peekPx + kNavSheetButtonRowHeight + bottomInset) * effectiveScale;
  return (requiredPx / screenHeight).clamp(
    kNavSheetDefaultMinSize,
    kNavSheetMaxMinSize,
  );
}

/// Expanded stats-snap fractional height of the navigation bottom sheet.
double computeNavSheetStatsSize(double sheetMinSize) =>
    math.max(kNavSheetStatsSize, sheetMinSize + kNavSheetStatsMinGap);

/// Elevation-page fractional height of the navigation bottom sheet.
double computeNavSheetElevationSize({
  required bool isRecording,
  required double statsSize,
}) {
  final base = isRecording
      ? kNavSheetRecordingElevationSize
      : kNavSheetNavigatingElevationSize;
  final minimum = statsSize + kNavSheetElevationMinGap;
  return base > minimum ? base : minimum;
}

const double kNavSheetMaxMinSizeContent = 0.6;
const double kNavSheetMaxStatsSizeContent = 0.6;
const double kNavSheetMaxStatsSizeShortScreen = 0.8;
const double kNavSheetMaxElevationSize = 0.85;
const double kNavSheetShortScreenHeight = 500.0;

const double _kHandleHeight = 20.0;
const double _kElevationChartNavigating = 196.0;
const double _kElevationChartRecording = 216.0;
const double _kContentSafetyMargin = 4.0;

class NavSheetSnaps {
  const NavSheetSnaps({
    required this.min,
    required this.stats,
    required this.elevation,
    this.minNeed = 0,
    this.statsNeed = 0,
    this.elevationNeed = 0,
  });

  final double min;
  final double stats;
  final double elevation;
  final double minNeed;
  final double statsNeed;
  final double elevationNeed;
}

double navExpandedToolsLabelLineHeight(
  TextTheme textTheme,
  TextScaler scaler,
) => _lineHeight(textTheme.labelSmall, scaler);

double _lineHeight(TextStyle? style, TextScaler scaler) {
  final painter = TextPainter(
    text: TextSpan(text: 'Ag', style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final h = painter.height;
  painter.dispose();
  return h;
}

double _textWidth(String text, TextStyle? style, TextScaler scaler) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final w = painter.width;
  painter.dispose();
  return w;
}

double computeNavElevationBoxHeight({
  required double screenWidth,
  required bool isRecording,
  required TextScaler textScaler,
  required TextTheme textTheme,
}) {
  final style = textTheme.labelLarge;
  final lineHeight = math.max(_lineHeight(style, textScaler), 16.0);
  final width = math.max(0.0, screenWidth - 64);
  var rows = 1;
  var used = 0.0;
  for (final sample in const ['3h 25m', '12.4 km', '+850 m', '-850 m']) {
    final w = 16 + 4 + _textWidth(sample, style, textScaler);
    if (used > 0 && used + 12 + w > width) {
      rows++;
      used = w;
    } else {
      used += (used > 0 ? 12 : 0) + w;
    }
  }
  final header = rows * lineHeight + (rows - 1) * 4;
  final computed = isRecording ? 32 + header + 150 : 12 + header + 140;
  return math.max(
    isRecording ? _kElevationChartRecording : _kElevationChartNavigating,
    computed,
  );
}

/// Sizes the navigation bottom sheet snaps from real measured content heights.
NavSheetSnaps computeNavSheetSnaps({
  required double screenHeight,
  required double screenWidth,
  required double bottomInset,
  required bool isRecording,
  required TextScaler textScaler,
  required TextTheme textTheme,
  bool hasSunset = true,
  bool hasActiveHikers = false,
  int statusStripRows = 1,
  double? statusStripHeight,
}) {
  final scaleFactor = textScaler.scale(1.0);
  final baseMin = computeNavSheetMinSize(
    screenHeight: screenHeight,
    bottomInset: bottomInset,
    isRecording: isRecording,
    textScaleFactor: scaleFactor,
  );
  if (screenHeight <= 0 || !screenHeight.isFinite) {
    final stats = computeNavSheetStatsSize(baseMin);
    return NavSheetSnaps(
      min: baseMin,
      stats: stats,
      elevation: computeNavSheetElevationSize(
        isRecording: isRecording,
        statsSize: stats,
      ),
    );
  }

  final body = textTheme.bodyMedium ?? const TextStyle();
  final label = _lineHeight(textTheme.bodySmall, textScaler);
  final value = _lineHeight(
    body.merge(const TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
    textScaler,
  );
  final smallBody = _lineHeight(textTheme.bodySmall, textScaler);

  final primary = 4 + value + 3 + label + 10;
  final headerChip = (statusStripHeight != null && statusStripHeight > 48.0)
      ? statusStripHeight + 6.0
      : 54.0;
  final sunset = hasSunset && !isRecording ? (smallBody * 2 + 22 + 12) : 0.0;
  final buttonsAndSpacer = kNavSheetButtonRowHeight + bottomInset;

  final minPx =
      _kHandleHeight +
      (isRecording ? 0.0 : headerChip) +
      primary +
      sunset +
      buttonsAndSpacer +
      _kContentSafetyMargin;

  final statsPx = minPx;
  final elevationPx =
      minPx +
      computeNavElevationBoxHeight(
        screenWidth: screenWidth,
        isRecording: isRecording,
        textScaler: textScaler,
        textTheme: textTheme,
      ) +
      16.0;

  final shortScreen = screenHeight < kNavSheetShortScreenHeight;
  final statsCeiling = shortScreen
      ? kNavSheetMaxStatsSizeShortScreen
      : kNavSheetMaxStatsSizeContent;
  final maxMinForStats = math.min(
    kNavSheetMaxMinSizeContent,
    statsCeiling - kNavSheetStatsMinGap,
  );
  final minNeed = minPx / screenHeight;
  final min = math.max(baseMin, math.min(minNeed, maxMinForStats));

  final statsNeed = statsPx / screenHeight;
  final stats = math.max(
    computeNavSheetStatsSize(min),
    math.min(statsNeed, statsCeiling),
  );

  final elevationNeed = elevationPx / screenHeight;
  final elevation = math.max(
    computeNavSheetElevationSize(isRecording: isRecording, statsSize: stats),
    math.min(elevationNeed, kNavSheetMaxElevationSize),
  );

  return NavSheetSnaps(
    min: min,
    stats: stats,
    elevation: elevation,
    minNeed: minNeed,
    statsNeed: statsNeed,
    elevationNeed: elevationNeed,
  );
}
