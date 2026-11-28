import 'package:flutter/material.dart';

import 'hiiko_tokens.dart';

export 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show SunModeNotifier, smartOutdoorPrefsStoreProvider, sunModeProvider;

/// Calibrated outdoor semantic design tokens (Contract CI-8) across
/// [OutdoorTokens.light], [OutdoorTokens.dark], and high-glare
/// [OutdoorTokens.sun] modes.
@immutable
class OutdoorTokens extends ThemeExtension<OutdoorTokens> {
  const OutdoorTokens({
    required this.canvas,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.actionPrimary,
    required this.onActionPrimary,
    required this.statusSafe,
    required this.statusWarning,
    required this.statusDanger,
    required this.statusInfo,
    required this.hairlineBorder,
    required this.isSunMode,
  });

  const OutdoorTokens.light()
    : canvas = HiikoTokens.sage,
      surfaceCard = HiikoTokens.surface,
      surfaceElevated = HiikoTokens.surface,
      inkPrimary = HiikoTokens.ink,
      inkSecondary = HiikoTokens.textSecondary,
      actionPrimary = HiikoTokens.forest,
      onActionPrimary = Colors.white,
      statusSafe = HiikoTokens.safe,
      statusWarning = HiikoTokens.warning,
      statusDanger = HiikoTokens.sos,
      statusInfo = HiikoTokens.info,
      hairlineBorder = HiikoTokens.border,
      isSunMode = false;

  const OutdoorTokens.dark()
    : canvas = HiikoTokens.darkBackground,
      surfaceCard = HiikoTokens.darkSurface,
      surfaceElevated = HiikoTokens.darkSurfaceElevated,
      inkPrimary = HiikoTokens.darkInk,
      inkSecondary = HiikoTokens.darkTextSecondary,
      actionPrimary = HiikoTokens.darkPrimary,
      onActionPrimary = HiikoTokens.darkOnPrimary,
      statusSafe = HiikoTokens.darkSafe,
      statusWarning = HiikoTokens.darkWarning,
      statusDanger = HiikoTokens.darkSos,
      statusInfo = HiikoTokens.darkInfo,
      hairlineBorder = HiikoTokens.darkBorder,
      isSunMode = false;

  const OutdoorTokens.sun()
    : canvas = HiikoTokens.surface,
      surfaceCard = HiikoTokens.surface,
      surfaceElevated = HiikoTokens.surface,
      inkPrimary = Colors.black,
      inkSecondary = Colors.black,
      actionPrimary = HiikoTokens.sunPrimary,
      onActionPrimary = Colors.white,
      statusSafe = HiikoTokens.sunSafe,
      statusWarning = HiikoTokens.sunWarning,
      statusDanger = HiikoTokens.sunDanger,
      statusInfo = HiikoTokens.sunInfo,
      hairlineBorder = HiikoTokens.ink,
      isSunMode = true;

  factory OutdoorTokens.sunMode() => const OutdoorTokens.sun();

  static OutdoorTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<OutdoorTokens>() ??
        (theme.brightness == Brightness.dark
            ? const OutdoorTokens.dark()
            : const OutdoorTokens.light());
  }

  final Color canvas;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color actionPrimary;
  final Color onActionPrimary;
  final Color statusSafe;
  final Color statusWarning;
  final Color statusDanger;
  final Color statusInfo;
  final Color hairlineBorder;
  final bool isSunMode;

  /// Border stroke thickness: `1.5` px in Sun Mode for glare legibility, `1.0` otherwise.
  double get borderWidth => isSunMode ? 1.5 : 1.0;

  @override
  OutdoorTokens copyWith({
    Color? canvas,
    Color? surfaceCard,
    Color? surfaceElevated,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? actionPrimary,
    Color? onActionPrimary,
    Color? statusSafe,
    Color? statusWarning,
    Color? statusDanger,
    Color? statusInfo,
    Color? hairlineBorder,
    bool? isSunMode,
  }) {
    return OutdoorTokens(
      canvas: canvas ?? this.canvas,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      actionPrimary: actionPrimary ?? this.actionPrimary,
      onActionPrimary: onActionPrimary ?? this.onActionPrimary,
      statusSafe: statusSafe ?? this.statusSafe,
      statusWarning: statusWarning ?? this.statusWarning,
      statusDanger: statusDanger ?? this.statusDanger,
      statusInfo: statusInfo ?? this.statusInfo,
      hairlineBorder: hairlineBorder ?? this.hairlineBorder,
      isSunMode: isSunMode ?? this.isSunMode,
    );
  }

  @override
  OutdoorTokens lerp(ThemeExtension<OutdoorTokens>? other, double t) {
    if (other is! OutdoorTokens) return this;
    return OutdoorTokens(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      actionPrimary: Color.lerp(actionPrimary, other.actionPrimary, t)!,
      onActionPrimary: Color.lerp(onActionPrimary, other.onActionPrimary, t)!,
      statusSafe: Color.lerp(statusSafe, other.statusSafe, t)!,
      statusWarning: Color.lerp(statusWarning, other.statusWarning, t)!,
      statusDanger: Color.lerp(statusDanger, other.statusDanger, t)!,
      statusInfo: Color.lerp(statusInfo, other.statusInfo, t)!,
      hairlineBorder: Color.lerp(hairlineBorder, other.hairlineBorder, t)!,
      isSunMode: t < 0.5 ? isSunMode : other.isSunMode,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OutdoorTokens &&
        other.canvas == canvas &&
        other.surfaceCard == surfaceCard &&
        other.surfaceElevated == surfaceElevated &&
        other.inkPrimary == inkPrimary &&
        other.inkSecondary == inkSecondary &&
        other.actionPrimary == actionPrimary &&
        other.onActionPrimary == onActionPrimary &&
        other.statusSafe == statusSafe &&
        other.statusWarning == statusWarning &&
        other.statusDanger == statusDanger &&
        other.statusInfo == statusInfo &&
        other.hairlineBorder == hairlineBorder &&
        other.isSunMode == isSunMode;
  }

  @override
  int get hashCode => Object.hash(
    canvas,
    surfaceCard,
    surfaceElevated,
    inkPrimary,
    inkSecondary,
    actionPrimary,
    onActionPrimary,
    statusSafe,
    statusWarning,
    statusDanger,
    statusInfo,
    hairlineBorder,
    isSunMode,
  );
}

/// Applies tabular figures (`tnum`) so live telemetry digits never jitter
/// horizontally as values change.
TextStyle tabularMetricStyle(TextStyle base) =>
    base.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

/// Evaluates DI-10 non-forced Sun Mode suggestion condition:
/// active navigation during peak daylight hours (10:00..16:59 local time)
/// or high ambient illuminance (`ambientLux >= 10000`), when Sun Mode is off.
bool shouldSuggestSunMode({
  required DateTime localTime,
  required bool isNavigationActive,
  required bool sunModeEnabled,
  double? ambientLux,
}) {
  if (sunModeEnabled || !isNavigationActive) return false;
  if (ambientLux != null) {
    return ambientLux >= 10000.0;
  }
  final hour = localTime.hour;
  return hour >= 10 && hour <= 16;
}
