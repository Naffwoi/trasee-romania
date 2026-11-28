import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Pure upgrade guard deciding whether first-launch onboarding should run.
bool shouldShowOnboarding({
  required bool welcomeSeen,
  required bool hasExistingSession,
  required bool onboardingDone,
}) => !(welcomeSeen || hasExistingSession || onboardingDone);

/// Resolves the closest Romanian massif from [massifs] to `(lat, lon)`, or
/// falls back to Bucegi when no valid coordinates are available.
Massif resolveNearestOnboardingMassif({
  double? lat,
  double? lon,
  List<Massif> massifs = kDefaultRomanianMassifs,
}) {
  final catalog = massifs.isNotEmpty ? massifs : kDefaultRomanianMassifs;
  if (lat != null && lon != null && lat.isFinite && lon.isFinite) {
    final origin = SphericalGreatCircle(Geographic(lat: lat, lon: lon));
    Massif? closest;
    double bestDistanceM = double.infinity;
    for (final massif in catalog) {
      for (final anchor in massif.anchors) {
        final distM = origin.distanceTo(
          Geographic(lat: anchor.lat, lon: anchor.lon),
        );
        if (distM.isFinite && distM < bestDistanceM) {
          bestDistanceM = distM;
          closest = massif;
        }
      }
    }
    if (closest != null) return closest;
  }

  for (final massif in catalog) {
    if (massif.id == 'bucegi') return massif;
  }
  return catalog.first;
}

/// Logical steps in the VF4-1 onboarding sequence (A10 -> A02..A09, A11).
enum OnboardingStep {
  consent, // A10
  welcome, // A02
  account, // A03
  pace, // A05
  location, // A06
  notifications, // A11
  emergency, // A07
  offline, // A08
  done, // A09
}

class OnboardingPalette {
  const OnboardingPalette._({
    required this.background,
    required this.surface,
    required this.surfaceSubtle,
    required this.border,
    required this.primary,
    required this.onPrimary,
    required this.ink,
    required this.textSecondary,
    required this.textMuted,
    required this.safe,
    required this.sos,
    required this.dangerBg,
  });

  factory OnboardingPalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return const OnboardingPalette._(
        background: HiikoTokens.darkBackground,
        surface: HiikoTokens.darkSurface,
        surfaceSubtle: HiikoTokens.darkSurfaceElevated,
        border: HiikoTokens.darkBorder,
        primary: HiikoTokens.darkPrimary,
        onPrimary: HiikoTokens.darkOnPrimary,
        ink: HiikoTokens.darkInk,
        textSecondary: HiikoTokens.darkTextSecondary,
        textMuted: HiikoTokens.darkTextSecondary,
        safe: HiikoTokens.darkSafe,
        sos: HiikoTokens.darkSos,
        dangerBg: HiikoTokens.darkDangerBg,
      );
    }
    return const OnboardingPalette._(
      background: Colors.white,
      surface: HiikoTokens.surface,
      surfaceSubtle: HiikoTokens.mint,
      border: HiikoTokens.border,
      primary: HiikoTokens.forest,
      onPrimary: Colors.white,
      ink: HiikoTokens.ink,
      textSecondary: HiikoTokens.textSecondary,
      textMuted: HiikoTokens.textMuted,
      safe: HiikoTokens.safe,
      sos: HiikoTokens.sos,
      dangerBg: HiikoTokens.dangerBg,
    );
  }

  final Color background;
  final Color surface;
  final Color surfaceSubtle;
  final Color border;
  final Color primary;
  final Color onPrimary;
  final Color ink;
  final Color textSecondary;
  final Color textMuted;
  final Color safe;
  final Color sos;
  final Color dangerBg;
}

class StepProgressBar extends StatelessWidget {
  const StepProgressBar({
    super.key,
    required this.currentSegment,
    required this.totalSegments,
    required this.palette,
  });

  final int currentSegment;
  final int totalSegments;
  final OnboardingPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (int i = 0; i < totalSegments; i++) ...[
          Expanded(
            child: Container(
              height: 4,
              decoration: BoxDecoration(
                color: i < currentSegment ? palette.primary : palette.border,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          if (i < totalSegments - 1) const SizedBox(width: 6),
        ],
      ],
    );
  }
}

class StepIconBadge extends StatelessWidget {
  const StepIconBadge({
    super.key,
    required this.icon,
    required this.palette,
    this.size = 56,
  });

  final IconData icon;
  final OnboardingPalette palette;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: palette.surfaceSubtle,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: palette.primary, size: size * 0.46),
    );
  }
}

class HighlightRow extends StatelessWidget {
  const HighlightRow({
    super.key,
    required this.icon,
    required this.text,
    required this.palette,
  });

  final IconData icon;
  final String text;
  final OnboardingPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: palette.surfaceSubtle,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 20, color: palette.primary),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            ),
          ),
        ),
      ],
    );
  }
}
