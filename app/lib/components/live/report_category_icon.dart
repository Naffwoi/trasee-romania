import 'package:flutter/material.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Maps every [TrailReportCategory] to a crisp Material line/rounded icon.
///
/// Emoji glyphs on [TrailReportCategory] are reserved strictly for
/// lock-screen / OS notification fallback text and must never be rendered in
/// the app UI.
IconData reportCategoryIconData(TrailReportCategory category) =>
    switch (category) {
      TrailReportCategory.bear => Icons.warning_amber_rounded,
      TrailReportCategory.deer => Icons.cruelty_free_outlined,
      TrailReportCategory.shepherdDogs => Icons.pets_outlined,
      TrailReportCategory.iceMud => Icons.landslide_outlined,
      TrailReportCategory.fallenTreeTerrain => Icons.park_outlined,
      TrailReportCategory.snow => Icons.ac_unit_rounded,
      TrailReportCategory.spring => Icons.water_drop_outlined,
      TrailReportCategory.viewpoint => Icons.landscape_outlined,
      TrailReportCategory.shelter => Icons.cabin_outlined,
    };

/// Returns whether [category] uses the non-SOS hazard tint palette.
bool isReportCategoryHazard(TrailReportCategory category) => switch (category) {
  TrailReportCategory.bear ||
  TrailReportCategory.shepherdDogs ||
  TrailReportCategory.iceMud ||
  TrailReportCategory.fallenTreeTerrain ||
  TrailReportCategory.snow => true,
  TrailReportCategory.deer ||
  TrailReportCategory.spring ||
  TrailReportCategory.viewpoint ||
  TrailReportCategory.shelter => false,
};

/// Semantic foreground/background palette for [category] in light or dark mode.
///
/// Hazards intentionally use [HiikoTokens.dangerBg] / [HiikoTokens.dangerText]
/// (and dark equivalents) — never the SOS emergency red token.
({Color bg, Color fg}) reportCategoryPalette(
  TrailReportCategory category, {
  required bool isDark,
}) {
  if (isReportCategoryHazard(category)) {
    return isDark
        ? (bg: HiikoTokens.darkDangerBg, fg: HiikoTokens.darkDangerText)
        : (bg: HiikoTokens.dangerBg, fg: HiikoTokens.dangerText);
  }
  return isDark
      ? (bg: HiikoTokens.darkSurfaceElevated, fg: HiikoTokens.darkPrimary)
      : (bg: HiikoTokens.mint, fg: HiikoTokens.forest);
}

/// Primary accent color for [category] (e.g. marker borders, selected outlines).
Color reportCategoryAccentColor(
  TrailReportCategory category, {
  bool isDark = false,
}) => reportCategoryPalette(category, isDark: isDark).fg;

/// Renders a [TrailReportCategory] icon using the hiiko non-SOS-red palette,
/// either inside a circular tinted well ([withWell] = true) or as a plain icon.
class ReportCategoryIcon extends StatelessWidget {
  const ReportCategoryIcon({
    super.key,
    required this.category,
    this.size = 20,
    this.withWell = true,
    this.padding = const EdgeInsets.all(6),
    this.wellSize,
    this.backgroundColor,
    this.iconColor,
    this.semanticLabel,
    this.isDark,
  });

  final TrailReportCategory category;
  final double size;
  final bool withWell;
  final EdgeInsetsGeometry padding;
  final double? wellSize;
  final Color? backgroundColor;
  final Color? iconColor;
  final String? semanticLabel;
  final bool? isDark;

  @override
  Widget build(BuildContext context) {
    final dark = isDark ?? Theme.of(context).brightness == Brightness.dark;
    final palette = reportCategoryPalette(category, isDark: dark);
    final fg = iconColor ?? palette.fg;
    final icon = Icon(
      reportCategoryIconData(category),
      size: size,
      color: fg,
      semanticLabel: semanticLabel,
    );
    if (!withWell) return icon;

    final bg = backgroundColor ?? palette.bg;
    return Container(
      width: wellSize,
      height: wellSize,
      padding: wellSize == null ? padding : null,
      alignment: wellSize == null ? null : Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
      ),
      child: icon,
    );
  }
}
