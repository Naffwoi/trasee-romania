import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// User decision returned by [showNavExitSheet].
enum NavExitChoice { cont, saveTrack, exit }

/// Structured hike progress displayed on [showNavExitSheet].
class NavExitStats {
  final double distanceM;
  final Duration duration;
  final double elevationGainM;

  const NavExitStats({
    required this.distanceM,
    required this.duration,
    required this.elevationGainM,
  });
}

/// Bottom sheet confirming exit from active navigation or track recording (D08).
///
/// Never silently discards a 0 m / `< 100 m` recording: discarding always
/// requires an explicit confirmation step.
Future<NavExitChoice?> showNavExitSheet(
  BuildContext context, {
  required bool canSave,
  String summary = '',
  String? trailName,
  NavExitStats? stats,
  String? activityLabel,
  VoidCallback? onActivityTap,
}) {
  final tokens = OutdoorTokens.of(context);
  return showModalBottomSheet<NavExitChoice>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: tokens.surfaceCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _NavExitSheetBody(
      canSave: canSave,
      summary: summary,
      trailName: trailName,
      stats: stats,
      activityLabel: activityLabel,
      onActivityTap: onActivityTap,
    ),
  );
}

class _NavExitSheetBody extends StatefulWidget {
  const _NavExitSheetBody({
    required this.canSave,
    required this.summary,
    this.trailName,
    this.stats,
    this.activityLabel,
    this.onActivityTap,
  });

  final bool canSave;
  final String summary;
  final String? trailName;
  final NavExitStats? stats;
  final String? activityLabel;
  final VoidCallback? onActivityTap;

  @override
  State<_NavExitSheetBody> createState() => _NavExitSheetBodyState();
}

class _NavExitSheetBodyState extends State<_NavExitSheetBody> {
  bool _confirmingDiscard = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n = AppLocalizations.of(context)!;
    final isDark = theme.brightness == Brightness.dark;
    final currentStats = widget.stats;
    final trimmedTrail = widget.trailName?.trim() ?? '';
    final trimmedActivity = widget.activityLabel?.trim() ?? '';
    final distanceM = currentStats?.distanceM ?? 0.0;
    final isShortOrEmpty = !widget.canSave || distanceM < 100.0;

    final String? distanceText = currentStats != null
        ? formatDistance(currentStats.distanceM, locale: l10n.localeName)
        : null;
    final String? timeText = currentStats != null
        ? (currentStats.duration >= const Duration(minutes: 1)
              ? formatDuration(currentStats.duration)
              : formatNavElapsed(currentStats.duration))
        : null;
    final String? gainText = currentStats != null
        ? '↑ ${formatElevation(currentStats.elevationGainM)}'
        : null;

    final mintBg = isDark ? tokens.surfaceElevated : HiikoTokens.mint;
    final tonalBg = isDark ? tokens.surfaceElevated : HiikoTokens.sage;
    final primaryDarkBg = isDark ? tokens.inkPrimary : HiikoTokens.ink;
    final primaryDarkFg = isDark ? tokens.canvas : Colors.white;

    if (_confirmingDiscard) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: tokens.hairlineBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                l10n.nav_exit_give_up_title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.nav_exit_give_up_body,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.inkSecondary,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const ValueKey('nav-exit-discard-confirm'),
                style: FilledButton.styleFrom(
                  backgroundColor: primaryDarkBg,
                  foregroundColor: primaryDarkFg,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26),
                  ),
                ),
                onPressed: () =>
                    Navigator.of(context).pop(NavExitChoice.exit),
                child: Text(
                  l10n.nav_exit_give_up_confirm,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                key: const ValueKey('nav-exit-discard-cancel'),
                style: FilledButton.styleFrom(
                  backgroundColor: tonalBg,
                  foregroundColor: tokens.inkPrimary,
                  elevation: 0,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26),
                  ),
                ),
                onPressed: () => setState(() => _confirmingDiscard = false),
                child: Text(
                  l10n.nav_exit_back,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
        ),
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
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: tokens.hairlineBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Center(
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: mintBg, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Icon(
                  Icons.check_rounded,
                  size: 28,
                  color: tokens.actionPrimary,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.nav_exit_title,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: tokens.inkPrimary,
              ),
            ),
            if (trimmedTrail.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                trimmedTrail,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.inkSecondary,
                ),
              ),
            ] else if (currentStats == null &&
                widget.summary.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                widget.summary.trim(),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.inkSecondary,
                ),
              ),
            ],
            if (currentStats != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: mintBg,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _NavExitStatTile(
                        value: distanceText!,
                        label: l10n.stat_distance,
                      ),
                    ),
                    Expanded(
                      child: _NavExitStatTile(
                        value: gainText!,
                        label: l10n.stat_climb,
                      ),
                    ),
                    Expanded(
                      child: _NavExitStatTile(
                        value: timeText!,
                        label: l10n.stat_time,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (trimmedActivity.isNotEmpty) ...[
              const SizedBox(height: 12),
              Material(
                key: const ValueKey('nav-exit-activity-pill'),
                color: tokens.surfaceCard,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: widget.onActivityTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.hiking_outlined,
                          size: 20,
                          color: tokens.actionPrimary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n.nav_exit_activity_type,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: tokens.inkPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          trimmedActivity,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: tokens.actionPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: tokens.inkSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            if (widget.canSave) ...[
              FilledButton(
                key: const ValueKey('nav-exit-save'),
                style: FilledButton.styleFrom(
                  backgroundColor: primaryDarkBg,
                  foregroundColor: primaryDarkFg,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26),
                  ),
                ),
                onPressed: () =>
                    Navigator.of(context).pop(NavExitChoice.saveTrack),
                child: Text(
                  l10n.nav_exit_confirm_primary,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            FilledButton(
              key: const ValueKey('nav-exit-continue'),
              style: FilledButton.styleFrom(
                backgroundColor: tonalBg,
                foregroundColor: tokens.inkPrimary,
                elevation: 0,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
              onPressed: () => Navigator.of(context).pop(NavExitChoice.cont),
              child: Text(
                l10n.nav_exit_continue_short,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
            if (isShortOrEmpty || widget.canSave) ...[
              const SizedBox(height: 6),
              TextButton(
                key: const ValueKey('nav-exit-discard'),
                style: TextButton.styleFrom(
                  foregroundColor: tokens.inkSecondary,
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => setState(() => _confirmingDiscard = true),
                child: Text(
                  l10n.nav_exit_give_up,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NavExitStatTile extends StatelessWidget {
  const _NavExitStatTile({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            style: tabularMetricStyle(
              theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    color: tokens.inkPrimary,
                  ) ??
                  TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    color: tokens.inkPrimary,
                  ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: tokens.inkSecondary,
          ),
        ),
      ],
    );
  }
}
