import 'dart:math' show max;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:hiiko/components/navigation/route_switch_banner.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/alternate_route_detector.dart';
import 'package:hiiko/util/navigation/backtrack_route.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/off_trail_side.dart';

enum OffTrailReturnChoice { backtrack, shortest, minClimb }

class OffTrailOptionsSnapshot {
  const OffTrailOptionsSnapshot({
    this.backtrack,
    this.shortest,
    this.minClimb,
    this.crossTrackMeters = 0.0,
    this.side = OffTrailSide.unknown,
  });

  final BacktrackRoute? backtrack;
  final OffTrailRerouteResult? shortest;
  final OffTrailRerouteResult? minClimb;
  final double crossTrackMeters;
  final OffTrailSide side;
}

class OffTrailSheetResult {
  const OffTrailSheetResult.route(this.choice)
    : snoozed = false,
      acceptedAlternate = false;
  const OffTrailSheetResult.snooze()
    : choice = null,
      snoozed = true,
      acceptedAlternate = false;
  const OffTrailSheetResult.alternate()
    : choice = null,
      snoozed = false,
      acceptedAlternate = true;

  final OffTrailReturnChoice? choice;
  final bool snoozed;
  final bool acceptedAlternate;
}

enum OffTrailCheckInAction { ok, needHelp }

Future<OffTrailSheetResult?> showOffTrailSheet(
  BuildContext context, {
  required ValueListenable<OffTrailOptionsSnapshot> optionsListenable,
  String unit = 'metric',
  OffTrailReturnChoice? initialChoice,
  ValueChanged<OffTrailReturnChoice>? onPreviewChoice,
  ValueListenable<RouteSwitchOffer?>? routeSwitchOffer,
  VoidCallback? onDeclineRouteSwitch,
  VoidCallback? onSosPressed,
}) {
  final tokens = OutdoorTokens.of(context);
  return showModalBottomSheet<OffTrailSheetResult>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: tokens.surfaceCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetCtx) => OffTrailSheet(
      optionsListenable: optionsListenable,
      unit: unit,
      initialChoice: initialChoice,
      onPreviewChoice: onPreviewChoice,
      onConfirmRoute: (choice) =>
          Navigator.of(sheetCtx).pop(OffTrailSheetResult.route(choice)),
      onSnooze: () =>
          Navigator.of(sheetCtx).pop(const OffTrailSheetResult.snooze()),
      routeSwitchOffer: routeSwitchOffer,
      onAcceptRouteSwitch: () =>
          Navigator.of(sheetCtx).pop(const OffTrailSheetResult.alternate()),
      onDeclineRouteSwitch: onDeclineRouteSwitch,
      onSosPressed: onSosPressed == null
          ? null
          : () {
              Navigator.of(sheetCtx).pop();
              onSosPressed();
            },
    ),
  );
}

Future<OffTrailCheckInAction?> showOffTrailCheckInDialog(
  BuildContext context, {
  required double crossTrackMeters,
  required OffTrailSide side,
}) {
  final l10n = AppLocalizations.of(context)!;
  final tokens = OutdoorTokens.of(context);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final onDanger = isDark ? HiikoTokens.darkOnSos : Colors.white;
  return showDialog<OffTrailCheckInAction>(
    context: context,
    useRootNavigator: true,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: tokens.surfaceCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text(
        l10n.off_trail_checkin_title,
        style: TextStyle(fontWeight: FontWeight.w800, color: tokens.inkPrimary),
      ),
      content: Text(
        l10n.off_trail_body_side(crossTrackMeters.round(), side.name),
        style: TextStyle(color: tokens.inkSecondary),
      ),
      actions: [
        TextButton(
          key: const ValueKey('offtrail-checkin-ok-btn'),
          style: TextButton.styleFrom(
            foregroundColor: tokens.inkPrimary,
            minimumSize: const Size(48, 48),
          ),
          onPressed: () =>
              Navigator.of(dialogCtx).pop(OffTrailCheckInAction.ok),
          child: Text(l10n.off_trail_checkin_ok),
        ),
        FilledButton(
          key: const ValueKey('offtrail-checkin-help-btn'),
          style: FilledButton.styleFrom(
            backgroundColor: tokens.statusDanger,
            foregroundColor: onDanger,
            minimumSize: const Size(48, 48),
          ),
          onPressed: () =>
              Navigator.of(dialogCtx).pop(OffTrailCheckInAction.needHelp),
          child: Text(l10n.off_trail_checkin_help),
        ),
      ],
    ),
  );
}

class OffTrailSheet extends StatefulWidget {
  const OffTrailSheet({
    super.key,
    required this.optionsListenable,
    this.unit = 'metric',
    this.initialChoice,
    this.onPreviewChoice,
    this.onConfirmRoute,
    this.onSnooze,
    this.routeSwitchOffer,
    this.onAcceptRouteSwitch,
    this.onDeclineRouteSwitch,
    this.onSosPressed,
  });

  final ValueListenable<OffTrailOptionsSnapshot> optionsListenable;
  final String unit;
  final OffTrailReturnChoice? initialChoice;
  final ValueChanged<OffTrailReturnChoice>? onPreviewChoice;
  final ValueChanged<OffTrailReturnChoice>? onConfirmRoute;
  final VoidCallback? onSnooze;
  final ValueListenable<RouteSwitchOffer?>? routeSwitchOffer;
  final VoidCallback? onAcceptRouteSwitch;
  final VoidCallback? onDeclineRouteSwitch;
  final VoidCallback? onSosPressed;

  @override
  State<OffTrailSheet> createState() => _OffTrailSheetState();
}

class _OffTrailSheetState extends State<OffTrailSheet> {
  OffTrailReturnChoice? _userChoice;

  OffTrailReturnChoice _effectiveChoice(OffTrailOptionsSnapshot snap) {
    final chosen = _userChoice ?? widget.initialChoice;
    if (chosen != null) {
      if (chosen == OffTrailReturnChoice.backtrack && snap.backtrack == null) {
        return OffTrailReturnChoice.shortest;
      }
      return chosen;
    }
    return snap.backtrack != null
        ? OffTrailReturnChoice.backtrack
        : OffTrailReturnChoice.shortest;
  }

  void _select(OffTrailReturnChoice choice) {
    setState(() => _userChoice = choice);
    widget.onPreviewChoice?.call(choice);
  }

  String _localizedDirection(AppLocalizations l10n, OffTrailSide side) {
    final isRo = l10n.localeName.toLowerCase().startsWith('ro');
    return switch (side) {
      OffTrailSide.left => isRo ? 'stânga' : 'left',
      OffTrailSide.right => isRo ? 'dreapta' : 'right',
      OffTrailSide.unknown => isRo ? 'înapoi' : 'back',
    };
  }

  Widget _offerOrRedBanner({required Widget redBanner}) {
    final offers = widget.routeSwitchOffer;
    if (offers == null) return redBanner;
    return ValueListenableBuilder<RouteSwitchOffer?>(
      valueListenable: offers,
      child: redBanner,
      builder: (context, offer, red) => offer == null
          ? red!
          : RouteSwitchBanner(
              offer: offer,
              onAccept: widget.onAcceptRouteSwitch ?? () {},
              onKeep: widget.onDeclineRouteSwitch ?? () {},
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final onDanger = isDark ? HiikoTokens.darkOnSos : Colors.white;

    return ValueListenableBuilder<OffTrailOptionsSnapshot>(
      valueListenable: widget.optionsListenable,
      builder: (context, snap, _) {
        final selected = _effectiveChoice(snap);
        final back = snap.backtrack;
        final shortest = snap.shortest;
        final flat = snap.minClimb;
        final directionLabel = _localizedDirection(l10n, snap.side);

        String terrainDetail(OffTrailRerouteResult? r) {
          if (r == null) return '…';
          final dist = formatDistance(r.distanceM, unit: widget.unit);
          final mins = max(1, (r.estimatedSeconds / 60.0).round());
          return l10n.off_trail_terrain_desc(
            dist,
            mins,
            r.ascentM.round(),
            r.maxSlopeDeg.round(),
          );
        }

        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: tokens.hairlineBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                // Danger hero banner (RD4-5 D5): "Ai ieșit de pe traseu" + D5 hero copy.
                _offerOrRedBanner(
                  redBanner: Container(
                    key: const ValueKey('offtrail-sheet-banner'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.statusDanger,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_rounded,
                          color: onDanger,
                          size: 24,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                l10n.off_trail_title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: onDanger,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                l10n.nav_offtrail_hero(
                                  snap.crossTrackMeters.round(),
                                  directionLabel,
                                ),
                                style: tabularMetricStyle(
                                  theme.textTheme.bodyMedium?.copyWith(
                                        color: onDanger,
                                        fontWeight: FontWeight.w700,
                                      ) ??
                                      TextStyle(
                                        color: onDanger,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 18),
                Text(
                  l10n.off_trail_how_back,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),

                if (back != null) ...[
                  _OffTrailOptionTile(
                    key: const ValueKey('offtrail-opt-back'),
                    dotColor: tokens.statusSafe,
                    title: l10n.off_trail_opt_back,
                    badge: l10n.off_trail_safest,
                    detail: l10n.off_trail_back_desc(
                      formatDistance(back.distanceM, unit: widget.unit),
                      max(1, (back.estimatedSeconds / 60.0).round()),
                    ),
                    selected: selected == OffTrailReturnChoice.backtrack,
                    onTap: () => _select(OffTrailReturnChoice.backtrack),
                  ),
                  const SizedBox(height: 8),
                ],

                _OffTrailOptionTile(
                  key: const ValueKey('offtrail-opt-short'),
                  dotColor: tokens.statusWarning,
                  title: l10n.off_trail_opt_short,
                  detail: terrainDetail(shortest),
                  selected: selected == OffTrailReturnChoice.shortest,
                  onTap: () => _select(OffTrailReturnChoice.shortest),
                ),
                const SizedBox(height: 8),

                _OffTrailOptionTile(
                  key: const ValueKey('offtrail-opt-flat'),
                  dotColor: tokens.statusInfo,
                  title: l10n.off_trail_opt_flat,
                  detail: terrainDetail(flat),
                  selected: selected == OffTrailReturnChoice.minClimb,
                  onTap: () => _select(OffTrailReturnChoice.minClimb),
                ),

                const SizedBox(height: 18),
                FilledButton(
                  key: const ValueKey('offtrail-show-route-btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.actionPrimary,
                    foregroundColor: tokens.onActionPrimary,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => widget.onConfirmRoute?.call(selected),
                  child: Text(
                    l10n.nav_offtrail_take_back,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),

                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey('offtrail-sheet-snooze-btn'),
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.inkPrimary,
                    minimumSize: const Size.fromHeight(48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onPressed: widget.onSnooze,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.nav_offtrail_know_way,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        l10n.off_trail_snooze_sub,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),

                if (widget.onSosPressed != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('offtrail-sos-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: tokens.statusDanger,
                      side: BorderSide(
                        color: tokens.statusDanger.withValues(
                          alpha: tokens.isSunMode ? 1.0 : 0.55,
                        ),
                        width: tokens.borderWidth,
                      ),
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: widget.onSosPressed,
                    icon: const Icon(Icons.sos_rounded, size: 20),
                    label: Text(
                      l10n.off_trail_checkin_help,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OffTrailOptionTile extends StatelessWidget {
  const _OffTrailOptionTile({
    super.key,
    required this.dotColor,
    required this.title,
    required this.detail,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final Color dotColor;
  final String title;
  final String? badge;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final borderColor = selected
        ? tokens.actionPrimary
        : tokens.hairlineBorder;
    final bgColor = selected
        ? tokens.actionPrimary.withValues(alpha: 0.08)
        : tokens.surfaceCard;

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: borderColor,
            width: selected ? 2.0 : tokens.borderWidth,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              title,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: tokens.inkPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (badge != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.statusSafe.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  badge!,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: tokens.statusSafe,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          detail,
                          style: tabularMetricStyle(
                            theme.textTheme.bodySmall?.copyWith(
                                  color: tokens.inkSecondary,
                                ) ??
                                TextStyle(color: tokens.inkSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: selected
                        ? tokens.actionPrimary
                        : tokens.inkSecondary.withValues(alpha: 0.6),
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
