import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/live/report_category_icon.dart';
import 'package:hiiko/components/navigation/waze_report_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';

export 'package:hiiko/components/navigation/waze_report_sheet.dart'
    show categoryAccentColor, categoryIcon;

AppLocalizations _resolveNearbyL10n(
  BuildContext context, {
  required bool preferRo,
}) {
  final existing = AppLocalizations.of(context);
  if (existing != null) return existing;
  if (!preferRo) return lookupAppLocalizations(const Locale('en'));
  return lookupAppLocalizations(const Locale('ro'));
}

String _formatRelativeAgo(
  TrailReportModel report,
  DateTime now,
  AppLocalizations l10n,
) {
  final mins = report.minutesSinceLastConfirmation(now);
  if (mins == null || mins < 1) return l10n.waze_ago_now;
  if (mins < 60) return l10n.waze_ago_minutes(mins);
  final hours = mins ~/ 60;
  if (hours < 24) return l10n.waze_ago_hours(hours);
  return l10n.waze_ago_days(hours ~/ 24);
}

/// Returns concise, actionable trail-safety advice for temporary hazard
/// categories (`RD11-2`), or `null` for non-hazard/landmark categories.
String? reportCategoryAdvice(
  AppLocalizations l10n,
  TrailReportCategory category,
) => switch (category) {
  TrailReportCategory.bear => l10n.report_advice_bear,
  TrailReportCategory.shepherdDogs => l10n.report_advice_dogs,
  TrailReportCategory.iceMud => l10n.report_advice_ice_mud,
  TrailReportCategory.fallenTreeTerrain => l10n.report_advice_fallen_tree,
  TrailReportCategory.snow => l10n.report_advice_snow,
  TrailReportCategory.deer ||
  TrailReportCategory.spring ||
  TrailReportCategory.viewpoint ||
  TrailReportCategory.shelter => null,
};

/// Opens the Salvamont / Romsilva bear encounter guidance sheet (`RD11-2`).
Future<void> showBearSafetyGuideSheet(
  BuildContext context, {
  bool isRo = true,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: isDark ? HiikoTokens.darkSurface : HiikoTokens.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _BearSafetyGuideSheet(isRo: isRo),
  );
}

class _BearSafetyGuideSheet extends StatelessWidget {
  const _BearSafetyGuideSheet({required this.isRo});

  final bool isRo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = _resolveNearbyL10n(context, preferRo: isRo);
    final palette = reportCategoryPalette(
      TrailReportCategory.bear,
      isDark: isDark,
    );
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final bullets = <String>[
      l10n.report_bear_guide_b1,
      l10n.report_bear_guide_b2,
      l10n.report_bear_guide_b3,
      l10n.report_bear_guide_b4,
      l10n.report_bear_guide_b5,
    ];

    return Padding(
      key: const Key('bear-safety-guide-sheet'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ReportCategoryIcon(
                  category: TrailReportCategory.bear,
                  size: 20,
                  wellSize: 38,
                  isDark: isDark,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.report_bear_guide_title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.report_bear_guide_source,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.close,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, size: 20, color: ink),
                ),
              ],
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < bullets.length; i++) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: palette.bg,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: HiikoTokens.numbers.merge(
                        theme.textTheme.labelSmall?.copyWith(
                          color: palette.fg,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      bullets[i],
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: ink,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
              if (i < bullets.length - 1) const SizedBox(height: 10),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: isDark
                      ? HiikoTokens.darkPrimary
                      : HiikoTokens.forest,
                  foregroundColor: isDark
                      ? HiikoTokens.darkOnPrimary
                      : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  l10n.nav_ridge_wind_ack,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Non-blocking hazard-ahead / report confirmation card shown when the hiker
/// approaches an active hazard within `<= 500 m` along the route (or taps a
/// report marker on the navigation map).
class WazeNearbyPrompt extends StatefulWidget {
  const WazeNearbyPrompt({
    super.key,
    required this.report,
    this.distanceMeters,
    required this.onVote,
    required this.onClose,
    this.isSubmitting = false,
    this.isRo = true,
    this.serverBaseUrl,
  });

  static const Duration autoCloseDuration = Duration(seconds: 20);

  final TrailReportModel report;
  final double? distanceMeters;
  final ValueChanged<TrailReportVoteType> onVote;
  final VoidCallback onClose;
  final bool isSubmitting;
  final bool isRo;
  final String? serverBaseUrl;

  @override
  State<WazeNearbyPrompt> createState() => _WazeNearbyPromptState();
}

class _WazeNearbyPromptState extends State<WazeNearbyPrompt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _countdown;
  Timer? _autoCloseTimer;
  bool _closed = false;
  bool _votedLocally = false;
  bool _disableAnimations = false;

  @override
  void initState() {
    super.initState();
    _countdown = AnimationController(
      vsync: this,
      duration: WazeNearbyPrompt.autoCloseDuration,
    );
    _startAutoClose(animateCountdown: false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextDisable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _disableAnimations = nextDisable;
    if (_disableAnimations) {
      if (_countdown.isAnimating) {
        _countdown.stop();
      }
      _countdown.value = 0.0;
    } else if (!_closed && !_countdown.isAnimating && _countdown.value == 0.0) {
      _countdown.forward(from: 0.0);
    }
  }

  void _startAutoClose({bool? animateCountdown}) {
    _autoCloseTimer?.cancel();
    _autoCloseTimer = Timer(WazeNearbyPrompt.autoCloseDuration, () {
      if (mounted) _handleClose();
    });
    final shouldAnimate = animateCountdown ?? !_disableAnimations;
    if (shouldAnimate) {
      _countdown.forward(from: 0);
    } else {
      _countdown.stop();
      _countdown.value = 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant WazeNearbyPrompt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report.id != widget.report.id) {
      _closed = false;
      _votedLocally = false;
      _startAutoClose();
    }
  }

  @override
  void dispose() {
    _autoCloseTimer?.cancel();
    _countdown.dispose();
    super.dispose();
  }

  void _handleClose() {
    if (_closed) return;
    _closed = true;
    widget.onClose();
  }

  void _handleVote(TrailReportVoteType vote) {
    if (widget.isSubmitting) return;
    if (!_votedLocally) {
      setState(() => _votedLocally = true);
    }
    widget.onVote(vote);
  }

  Future<void> _openBearGuide() async {
    _autoCloseTimer?.cancel();
    _countdown.stop();
    await showBearSafetyGuideSheet(context, isRo: widget.isRo);
    if (mounted && !_closed) {
      _startAutoClose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = _resolveNearbyL10n(context, preferRo: widget.isRo);
    final report = widget.report;
    final palette = reportCategoryPalette(report.category, isDark: isDark);
    final accent = palette.fg;
    final now = DateTime.now();

    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final borderColor = accent.withValues(alpha: isDark ? 0.45 : 0.35);
    final positiveBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final positiveFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final outlineBorder = isDark ? HiikoTokens.darkBorder : HiikoTokens.borderStrong;

    String? effectiveBase = widget.serverBaseUrl;
    if (effectiveBase == null || effectiveBase.isEmpty) {
      try {
        final base = ProviderScope.containerOf(
          context,
          listen: false,
        ).read(apiProvider).options.baseUrl;
        if (base.isNotEmpty) {
          effectiveBase = base;
        }
      } catch (_) {}
    }
    final resolvedPhotoUrl = resolveLivePhotoUrl(
      report.photoThumbUrl ?? report.photoUrl,
      serverBaseUrl: effectiveBase,
    );

    final distLabel =
        (widget.distanceMeters != null && widget.distanceMeters!.isFinite)
        ? formatDistance(
            widget.distanceMeters,
            fractionDigits: 1,
            locale: Localizations.maybeLocaleOf(context)?.languageCode,
          )
        : '0 m';
    final agoLabel = _formatRelativeAgo(report, now, l10n);
    final confirms = math.max(1, report.confirmCount);
    final kindLabel = reportCategoryLabel(l10n, report.category);
    final advice = reportCategoryAdvice(l10n, report.category);

    final isSpring = report.category == TrailReportCategory.spring;
    final confirmLabel = isSpring
        ? l10n.report_spring_flowing
        : l10n.report_still_there;
    final dismissLabel = isSpring ? l10n.report_spring_dry : l10n.report_gone;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return Card(
      key: const ValueKey('waze-nearby-prompt'),
      margin: EdgeInsets.zero,
      elevation: 4,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor, width: 1.4),
      ),
      color: surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ReportCategoryIcon(
                      category: report.category,
                      size: 18,
                      wellSize: 34,
                      isDark: isDark,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.report_ahead_title(kindLabel),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: ink,
                              fontWeight: FontWeight.w800,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.report_ahead_meta(
                              distLabel,
                              agoLabel,
                              confirms,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: HiikoTokens.numbers.merge(
                              theme.textTheme.labelSmall?.copyWith(
                                color: textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.close,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      onPressed: _handleClose,
                      icon: Icon(Icons.close_rounded, size: 18, color: ink),
                    ),
                  ],
                ),
                if (advice != null) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: palette.bg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      advice,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.fg,
                        fontWeight: FontWeight.w600,
                        height: 1.22,
                      ),
                    ),
                  ),
                ],
                if (report.category == TrailReportCategory.bear) ...[
                  const SizedBox(height: 4),
                  InkWell(
                    key: const Key('waze-bear-guide-link'),
                    onTap: _openBearGuide,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.menu_book_outlined,
                            size: 15,
                            color: accent,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              l10n.report_bear_guide_link,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: accent,
                                fontWeight: FontWeight.w700,
                                decoration: TextDecoration.underline,
                                decorationColor: accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (report.isDryOrClosed) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 13,
                        color: isDark
                            ? HiikoTokens.darkDangerText
                            : HiikoTokens.dangerText,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          dismissLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: isDark
                                ? HiikoTokens.darkDangerText
                                : HiikoTokens.dangerText,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (report.note.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '„${report.note.trim()}”',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
                if (report.photoVerified) ...[
                  const SizedBox(height: 4),
                  Container(
                    key: const ValueKey('report-photo-verified-badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: positiveBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_outlined,
                          size: 13,
                          color: positiveFg,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            l10n.waze_photo_verified,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: positiveFg,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (resolvedPhotoUrl != null) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      resolvedPhotoUrl,
                      height: 88,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                if (!report.isPermanent)
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonal(
                          key: const ValueKey('waze-vote-confirm'),
                          onPressed: widget.isSubmitting
                              ? null
                              : () => _handleVote(TrailReportVoteType.confirm),
                          style: FilledButton.styleFrom(
                            backgroundColor: positiveBg,
                            foregroundColor: positiveFg,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          child: Text(
                            confirmLabel,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey('waze-vote-dismiss'),
                          onPressed: widget.isSubmitting
                              ? null
                              : () => _handleVote(TrailReportVoteType.dismiss),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: ink,
                            side: BorderSide(color: outlineBorder),
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          child: Text(
                            dismissLabel,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonal(
                          key: const ValueKey('waze-vote-seasonal-ok'),
                          onPressed: widget.isSubmitting
                              ? null
                              : () => _handleVote(
                                  TrailReportVoteType.seasonalOk,
                                ),
                          style: FilledButton.styleFrom(
                            backgroundColor: positiveBg,
                            foregroundColor: positiveFg,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          child: Text(
                            confirmLabel,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey('waze-vote-seasonal-dry'),
                          onPressed: widget.isSubmitting
                              ? null
                              : () => _handleVote(
                                  TrailReportVoteType.seasonalDry,
                                ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: ink,
                            side: BorderSide(color: outlineBorder),
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          child: Text(
                            dismissLabel,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        key: const ValueKey('waze-vote-spam'),
                        tooltip: l10n.moderation_reason_spam,
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.isSubmitting
                            ? null
                            : () => _handleVote(TrailReportVoteType.spam),
                        icon: Icon(
                          Icons.flag_outlined,
                          size: 18,
                          color: textSecondary,
                        ),
                      ),
                    ],
                  ),
                if (_votedLocally) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 15,
                        color: positiveFg,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n.report_vote_thanks,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: positiveFg,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (disableAnimations)
            LinearProgressIndicator(
              key: const ValueKey('waze-nearby-countdown'),
              value: 1.0,
              minHeight: 3,
              backgroundColor: palette.bg,
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            )
          else
            AnimatedBuilder(
              animation: _countdown,
              builder: (context, _) {
                return LinearProgressIndicator(
                  key: const ValueKey('waze-nearby-countdown'),
                  value: 1.0 - _countdown.value,
                  minHeight: 3,
                  backgroundColor: palette.bg,
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                );
              },
            ),
        ],
      ),
    );
  }
}
