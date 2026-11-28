import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Pause state overlay (D04): map remains visible (NO blurred full-screen
/// modal), top center dark `HiikoTokens.ink` pill `"‖ Pauză · 0:12"`, and
/// bottom sheet with dimmed 3 stats (`timp`, `distanță`, `urcare`), live
/// location info box, tonal `"Termină"`, and forest `"Continuă"`.
class NavPauseOverlay extends StatelessWidget {
  const NavPauseOverlay({
    super.key,
    required this.pausedDuration,
    required this.onResume,
    required this.onFinish,
    this.elapsedDuration = Duration.zero,
    this.distanceMeters = 0,
    this.elevationGainMeters = 0,
    this.unit = 'metric',
  });

  final Duration pausedDuration;
  final VoidCallback onResume;
  final VoidCallback onFinish;
  final Duration elapsedDuration;
  final double distanceMeters;
  final double elevationGainMeters;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final elapsedPausedText = formatNavElapsed(pausedDuration);

    final timeValue = elapsedDuration >= const Duration(minutes: 1)
        ? formatDuration(elapsedDuration)
        : formatNavElapsed(elapsedDuration);
    final distValue = formatDistance(
      distanceMeters,
      unit: unit,
      locale: l10n.localeName,
    );
    final gainValue = '↑ ${formatElevation(elevationGainMeters, unit: unit)}';

    final pillBg = tokens.isSunMode ? Colors.black : HiikoTokens.ink;
    final tonalBg = isDark ? tokens.surfaceElevated : HiikoTokens.sage;

    return Stack(
      key: const ValueKey('nav-pause-overlay'),
      children: [
        // Top center dark pause pill — middle map remains completely visible
        // and interactive.
        Align(
          alignment: Alignment.topCenter,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                key: const ValueKey('nav-pause-top-pill'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.pause_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        l10n.nav_pause_title(elapsedPausedText),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tabularMetricStyle(
                          (theme.textTheme.titleSmall ?? const TextStyle())
                              .copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Semantics(
            container: true,
            liveRegion: true,
            child: Container(
              key: const ValueKey('nav-pause-sheet'),
              padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottomInset),
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                border: Border(
                  top: BorderSide(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.14),
                    blurRadius: 18,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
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
                  Opacity(
                    opacity: 0.58,
                    child: Row(
                      children: [
                        Expanded(
                          child: _DimmedPauseStat(
                            value: timeValue,
                            label: l10n.stat_time,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _DimmedPauseStat(
                            value: distValue,
                            label: l10n.stat_distance,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _DimmedPauseStat(
                            value: gainValue,
                            label: l10n.stat_climb,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    key: const ValueKey('nav-pause-info-box'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: tonalBg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.location_on_outlined,
                          size: 18,
                          color: tokens.actionPrimary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n.nav_pause_live_location_note,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: tokens.inkPrimary,
                              fontWeight: FontWeight.w500,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('nav-pause-finish-btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: tonalBg,
                            foregroundColor: tokens.inkPrimary,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(26),
                            ),
                          ),
                          onPressed: onFinish,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              l10n.nav_pause_finish,
                              maxLines: 1,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('nav-pause-resume-btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: tokens.actionPrimary,
                            foregroundColor: tokens.onActionPrimary,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(26),
                            ),
                          ),
                          onPressed: onResume,
                          icon: const Icon(Icons.play_arrow_rounded, size: 20),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              l10n.nav_pause_resume,
                              maxLines: 1,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DimmedPauseStat extends StatelessWidget {
  const _DimmedPauseStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: tabularMetricStyle(
              TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: tokens.inkPrimary,
                height: 1.15,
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
            fontSize: 12.5,
          ),
        ),
      ],
    );
  }
}
