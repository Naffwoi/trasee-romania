import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/services/navigation/nav_lock_screen_presenter.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart'
    show RouteReplaceReason;
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/nav_right_controls_layout.dart';
import 'package:hiiko/util/navigation/nav_turn_steps.dart';
import 'package:hiiko/util/trail/trail_marking.dart';

/// Replaces generic start/continue instructions with D2's localized trail
/// marking follow prompt (e.g. `"Ține banda galbenă"`) when [trail] carries a
/// marking tag (Cross-wave Rule 7).
List<NavigateManeuver> applyTrailMarkingToManeuvers(
  List<NavigateManeuver> maneuvers,
  AppLocalizations l10n,
  Trail? trail,
) {
  if (maneuvers.isEmpty || trail == null) return maneuvers;
  final candidates = <String>[
    ...?trail.summaryTags,
    ...trail.tags,
  ].where((t) => t.trim().isNotEmpty).toList(growable: false);
  if (candidates.isEmpty) return maneuvers;

  final marking = trailMarkingFromTags(candidates);
  if (marking == null) return maneuvers;
  final follow = markingFollow(l10n, marking);
  if (follow.isEmpty) return maneuvers;

  bool isSpecialCallout(String instr) {
    return instr.contains('Vârf') ||
        instr.contains('Summit') ||
        instr.contains('Punct de reper') ||
        instr.contains('Waypoint') ||
        instr.contains('Urcare') ||
        instr.contains('Coborâre') ||
        instr.contains('Steep');
  }

  return <NavigateManeuver>[
    for (final m in maneuvers)
      if (m.type == 4 || m.type == 5 || m.type == 6)
        m
      else if (m.type == 0 ||
          m.type == 1 ||
          m.type == 2 ||
          m.type == 3 ||
          m.type == 7 ||
          m.type == 17 ||
          m.type == 22)
        m.copyWith(instruction: follow)
      else if (m.type == 8)
        (isSpecialCallout(m.instruction)
            ? m.copyWith(instruction: '${m.instruction} · $follow')
            : m.copyWith(instruction: follow))
      else
        m,
  ];
}

/// Turn-by-turn steps apply on the initial GPX route, right after a G6.4 trail
/// switch, or when `RD4-1` has synthesized turn steps for an `alternatePath`
/// replacement. Any unsynthesized `alternatePath` („Schimbă ruta”) drops steps
/// (preserving G3.2 backwards compatibility).
List<NavigateManeuver> effectiveNavManeuvers({
  required List<NavigateManeuver> activeManeuvers,
  required RouteReplaceReason? lastReplaceReason,
  bool hasSynthesizedAlternateManeuvers = false,
}) {
  if (lastReplaceReason == null ||
      lastReplaceReason == RouteReplaceReason.switchTrail ||
      (lastReplaceReason == RouteReplaceReason.alternatePath &&
          hasSynthesizedAlternateManeuvers)) {
    return buildNavInstructionSteps(activeManeuvers);
  }
  return const <NavigateManeuver>[];
}

/// Computes right-hand navigation controls placement so controls stay strictly
/// between `bannerBottom + kNavBannerClearance` and `sheetTop - kNavSheetClearance`
/// across compact (`375x667`) and tall viewports without overlapping banners or
/// the bottom stats sheet.
({
  bool showMinimise,
  bool showCompass,
  bool showRecenter,
  bool showVoiceToggle,
  double top,
}) computeNavRightColumnPlacement({
  required double bannerBottom,
  required double sheetTop,
  required bool isRotated,
}) {
  final minTop = bannerBottom + kNavBannerClearance;
  final idealBottom = sheetTop - kNavSheetClearance;
  final available = idealBottom - minTop;
  // G6: +1 core button (map / minimise) above 3D + SOS = 3 core buttons.
  final showVoiceToggle = available >= navControlsColumnHeight(5);
  final showCompass = isRotated && available >= navControlsColumnHeight(5);
  final showRecenter = available >= navControlsColumnHeight(4);
  final showMinimise = available >= navControlsColumnHeight(3);
  final fullButtonCount =
      3 + (showRecenter ? 1 : 0) + (showVoiceToggle ? 1 : 0);
  final buttonCount = showMinimise ? fullButtonCount : 2;
  final desiredTop = idealBottom - navControlsColumnHeight(buttonCount);
  final clampedTop = desiredTop < minTop ? minTop : desiredTop;
  return (
    showMinimise: showMinimise,
    showCompass: showCompass,
    showRecenter: showRecenter,
    showVoiceToggle: showVoiceToggle,
    top: clampedTop,
  );
}

/// Builds the lock-screen notification snapshot using the G3.2 / RD4-1 maneuver rule.
NavLockSnapshot buildNavLockSnapshot({
  required List<NavigateManeuver> activeManeuvers,
  required RouteReplaceReason? lastReplaceReason,
  bool hasSynthesizedAlternateManeuvers = false,
  required int currentIndex,
  required String unit,
  required EtaSnapshot? eta,
  required String sunsetHhMm,
  required bool isOffTrail,
  required int offTrailMeters,
  double? completedDistanceM,
  double? totalTrailDistanceM,
  double? remainingAscentM,
}) {
  final maneuvers = effectiveNavManeuvers(
    activeManeuvers: activeManeuvers,
    lastReplaceReason: lastReplaceReason,
    hasSynthesizedAlternateManeuvers: hasSynthesizedAlternateManeuvers,
  );
  final idx = maneuvers.isEmpty
      ? -1
      : currentIndex.clamp(0, maneuvers.length - 1);
  final maneuver = idx >= 0 ? maneuvers[idx] : null;
  return NavLockSnapshot(
    instruction: maneuver?.instruction ?? '',
    distanceLabel: maneuver == null
        ? ''
        : formatDistance(maneuver.length * 1000.0, unit: unit),
    remainingLabel: eta == null
        ? ''
        : formatDistance(eta.remainingDistanceM, unit: unit),
    etaLabel: eta?.arrivalTimeFormatted ?? '',
    sunsetLabel: sunsetHhMm,
    isOffTrail: isOffTrail,
    offTrailMeters: offTrailMeters,
    completedDistanceM: completedDistanceM,
    totalTrailDistanceM: totalTrailDistanceM,
    remainingAscentM: remainingAscentM,
  );
}
