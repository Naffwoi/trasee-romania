import 'package:flutter/material.dart';
import 'package:hiiko/components/trail/highlight_category_ui.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Card displaying a single community trail highlight, tips, votes, and inline
/// tip composer.
class TrailHighlightCard extends StatelessWidget {
  const TrailHighlightCard({
    super.key,
    required this.highlight,
    required this.l10n,
    required this.tokens,
    required this.isComposing,
    required this.tipSeason,
    required this.submittingTip,
    required this.formKey,
    required this.tipController,
    required this.extraTips,
    required this.upvoted,
    required this.upvotedTipIds,
    required this.onToggleCompose,
    required this.onTipSeasonChanged,
    required this.onSubmitTip,
    required this.onUpvoteHighlight,
    required this.onUpvoteTip,
  });

  final TrailHighlight highlight;
  final AppLocalizations l10n;
  final OutdoorTokens tokens;
  final bool isComposing;
  final TrailSeasonFilter tipSeason;
  final bool submittingTip;
  final GlobalKey<FormState> formKey;
  final TextEditingController tipController;
  final List<TrailHighlightTip> extraTips;
  final bool upvoted;
  final Set<String> upvotedTipIds;
  final VoidCallback onToggleCompose;
  final ValueChanged<TrailSeasonFilter> onTipSeasonChanged;
  final VoidCallback onSubmitTip;
  final VoidCallback onUpvoteHighlight;
  final ValueChanged<TrailHighlightTip> onUpvoteTip;

  static String _seasonLabel(AppLocalizations l10n, TrailSeasonFilter season) {
    return switch (season) {
      TrailSeasonFilter.all => l10n.trailViewFilterSeasonAll,
      TrailSeasonFilter.spring => l10n.trailViewFilterSpring,
      TrailSeasonFilter.summer => l10n.trailViewFilterSummer,
      TrailSeasonFilter.autumn => l10n.trailViewFilterAutumn,
      TrailSeasonFilter.winter => l10n.trailViewFilterWinter,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode;
    final startKm = formatDecimal(
      highlight.alongTrackStartM / 1000.0,
      maxDecimals: 1,
      fixedDecimals: true,
      locale: localeCode,
    );
    final endKm = formatDecimal(
      highlight.alongTrackEndM / 1000.0,
      maxDecimals: 1,
      fixedDecimals: true,
      locale: localeCode,
    );
    final kmText = highlight.kind == TrailHighlightKind.segment
        ? 'km $startKm–$endKm'
        : 'km $startKm';
    final eleText = highlight.ele > 0
        ? ' · ${formatElevation(highlight.ele)}'
        : '';
    final displayUpvotes = highlight.upvotes + (upvoted ? 1 : 0);

    final allTips = <TrailHighlightTip>[
      ...extraTips,
      for (final t in highlight.tips)
        if (!extraTips.any((e) => e.id == t.id)) t,
    ];

    return Container(
      key: ValueKey('trail-highlight-card-${highlight.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                highlight.category.icon,
                size: 16,
                color: highlight.category == HighlightCategory.hazard
                    ? tokens.statusDanger
                    : tokens.actionPrimary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  highlight.title.isNotEmpty
                      ? highlight.title
                      : highlight.category.localizedLabel(l10n),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              if (highlight.isPendingSync)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    Icons.cloud_upload_outlined,
                    size: 14,
                    color: tokens.statusWarning,
                  ),
                ),
              Text(
                '$kmText$eleText',
                style: tabularMetricStyle(
                  theme.textTheme.labelSmall!.copyWith(
                    color: tokens.inkSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (highlight.gpsVerified || highlight.privateLandWarning) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (highlight.gpsVerified)
                  _StatusPill(
                    icon: Icons.verified_outlined,
                    label: l10n.trailHighlightGpsVerifiedLabel,
                    accent: tokens.statusSafe,
                    tokens: tokens,
                  ),
                if (highlight.privateLandWarning)
                  _StatusPill(
                    key: ValueKey('trail-highlight-private-land-${highlight.id}'),
                    icon: Icons.warning_amber_rounded,
                    label: l10n.trailHighlightPrivateLandWarning,
                    accent: tokens.statusWarning,
                    tokens: tokens,
                  ),
              ],
            ),
          ],
          if (highlight.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              highlight.description,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.inkSecondary,
              ),
            ),
          ],
          if (allTips.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final tip in allTips.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.chat_bubble_outline,
                        size: 13,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tip.tip,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => onUpvoteTip(tip),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          l10n.trailHighlightHelpfulCount(
                            tip.upvotes +
                                (upvotedTipIds.contains(tip.id) ? 1 : 0),
                          ),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: upvotedTipIds.contains(tip.id)
                                ? tokens.statusSafe
                                : tokens.inkSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              InkWell(
                key: ValueKey('trail-highlight-upvote-${highlight.id}'),
                borderRadius: BorderRadius.circular(8),
                onTap: onUpvoteHighlight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.thumb_up_alt_outlined,
                        size: 14,
                        color: upvoted ? tokens.statusSafe : tokens.inkSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        l10n.trailHighlightHelpfulCount(displayUpvotes),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: upvoted
                              ? tokens.statusSafe
                              : tokens.inkSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                key: ValueKey('trail-highlight-add-tip-btn-${highlight.id}'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: onToggleCompose,
                icon: Icon(
                  Icons.add_comment_outlined,
                  size: 14,
                  color: tokens.actionPrimary,
                ),
                label: Text(
                  l10n.trailHighlightsAddTipButton,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: tokens.actionPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (isComposing) ...[
            const SizedBox(height: 8),
            Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    key: ValueKey('trail-highlight-tip-input-${highlight.id}'),
                    controller: tipController,
                    maxLength: kMaxHighlightTipRunes,
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText: l10n.trailHighlightTipHint,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    validator: (val) {
                      if (!isValidHighlightTip(val ?? '')) {
                        return l10n.trailHighlightTipTooShort;
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final s in TrailSeasonFilter.values)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: ChoiceChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      _seasonLabel(l10n, s),
                                      style: theme.textTheme.labelSmall,
                                    ),
                                    selected: tipSeason == s,
                                    onSelected: (_) => onTipSeasonChanged(s),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        key: ValueKey(
                          'trail-highlight-tip-submit-${highlight.id}',
                        ),
                        onPressed: submittingTip ? null : onSubmitTip,
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.actionPrimary,
                          foregroundColor: tokens.onActionPrimary,
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(l10n.trailHighlightsAddTipButton),
                      ),
                    ],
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

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    super.key,
    required this.icon,
    required this.label,
    required this.accent,
    required this.tokens,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tokens.isSunMode ? tokens.canvas : accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tokens.isSunMode ? accent : accent.withValues(alpha: 0.45),
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: accent),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: tokens.isSunMode ? tokens.inkPrimary : accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
