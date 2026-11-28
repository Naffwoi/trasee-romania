import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

class ReviewFields extends StatelessWidget {
  final int? rating;
  final Set<TrailCondition> conditions;
  final ValueChanged<int> onRating;
  final ValueChanged<Set<TrailCondition>> onConditions;
  final TextEditingController tipController;
  final bool showRating;

  const ReviewFields({
    super.key,
    required this.rating,
    required this.conditions,
    required this.onRating,
    required this.onConditions,
    required this.tipController,
    this.showRating = true,
  });

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showRating) ...[
          Text(
            l10n.review_composer_rating_q,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.review_composer_rating_hint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: OutdoorTokens.of(context).inkSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var star = 1; star <= 5; star++)
                Semantics(
                  button: true,
                  selected: rating == star,
                  label: l10n.reviews_stars_semantics('$star'),
                  child: IconButton(
                    key: ValueKey('review-star-$star'),
                    tooltip: l10n.reviews_stars_semantics('$star'),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    iconSize: 40,
                    padding: EdgeInsets.zero,
                    onPressed: () => onRating(star),
                    icon: Icon(
                      star <= (rating ?? 0)
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: star <= (rating ?? 0)
                          ? OutdoorTokens.of(context).actionPrimary
                          : theme.colorScheme.outline,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Text(
          l10n.review_composer_conditions_q,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final condition in TrailCondition.values)
              _ConditionPill(
                label: trailConditionLabel(l10n, condition),
                selected: conditions.contains(condition),
                onTap: () {
                  final next = Set<TrailCondition>.from(conditions);
                  if (next.contains(condition)) {
                    next.remove(condition);
                  } else {
                    next.add(condition);
                  }
                  onConditions(next);
                },
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: tipController,
          maxLength: 500,
          minLines: 3,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          buildCounter: (
            context, {
            required currentLength,
            required isFocused,
            maxLength,
          }) {
            if (currentLength <= 400) return null;
            return Text(
              '$currentLength/$maxLength',
              style: theme.textTheme.bodySmall,
            );
          },
          decoration: InputDecoration(
            hintText: l10n.review_composer_tip_hint,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(
                color: OutdoorTokens.of(context).hairlineBorder,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(
                color: OutdoorTokens.of(context).hairlineBorder,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ConditionPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ConditionPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? tokens.actionPrimary : tokens.surfaceCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? tokens.actionPrimary : tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check, size: 14, color: tokens.onActionPrimary),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? tokens.onActionPrimary : tokens.inkPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
