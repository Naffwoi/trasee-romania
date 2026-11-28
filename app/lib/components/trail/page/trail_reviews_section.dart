import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/trail/comment_card.dart';
import 'package:hiiko/components/trail/page/review_composer_sheet.dart';
import 'package:hiiko/components/trail/page/review_summary_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/routes/trail_reviews_screen.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/account_gate.dart';

/// Shared helper to gate account, open [ReviewComposerSheet], show outcome
/// toast, and refresh [commentProvider].
Future<void> openReviewComposer(
  BuildContext context,
  WidgetRef ref,
  Trail trail,
) async {
  final gate = ref.read(accountGateProvider);
  final ok = await gate(context, ref, AccountReason.publish);
  if (!ok || !context.mounted) return;

  final outcome = await showModalBottomSheet<PublishOutcome>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => ReviewComposerSheet(trail: trail),
  );
  if (outcome == null || !context.mounted) return;

  final l10n =
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('ro'));
  if (outcome == PublishOutcome.sent) {
    ref.read(toastProvider.notifier).add(
      ToastMessage(
        type: ToastType.success,
        icon: FontAwesomeIcons.check,
        text: l10n.review_thanks,
      ),
    );
    await ref.read(commentProvider(trail.id).notifier).refresh();
  } else if (outcome == PublishOutcome.queued) {
    ref.read(toastProvider.notifier).add(
      ToastMessage(
        type: ToastType.info,
        icon: FontAwesomeIcons.clock,
        text: l10n.review_queued,
      ),
    );
    await ref.read(commentProvider(trail.id).notifier).refresh();
  }
}

class TrailReviewsSection extends ConsumerWidget {
  final Trail trail;

  const TrailReviewsSection({super.key, required this.trail});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final commentsAsync = ref.watch(commentProvider(trail.id));

    final comments = commentsAsync.value ?? const <Comment>[];
    final newestThree = List<Comment>.from(comments)
      ..sort((a, b) => b.created.compareTo(a.created));
    final preview = newestThree.take(3).toList(growable: false);
    final hasZeroReviews = trail.ratingCount == 0 && comments.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.reviews_title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: tokens.inkPrimary,
          ),
        ),
        const SizedBox(height: 12),
        if (hasZeroReviews)
          InkWell(
            key: const ValueKey('trail-reviews-be-first-row'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => openReviewComposer(context, ref, trail),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.edit_outlined,
                    size: 18,
                    color: tokens.actionPrimary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.trail_reviews_be_first,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: tokens.actionPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: tokens.inkSecondary,
                  ),
                ],
              ),
            ),
          )
        else ...[
          ReviewSummaryCard(
            key: const ValueKey('trail-reviews-summary-card'),
            trail: trail,
            comments: comments,
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: tokens.actionPrimary,
                side: BorderSide(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () => openReviewComposer(context, ref, trail),
              child: Text(
                l10n.reviews_write,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
        if (preview.isNotEmpty) ...[
          const SizedBox(height: 16),
          for (var i = 0; i < preview.length; i++) ...[
            if (i > 0) const Divider(height: 20),
            CommentCard(comment: preview[i]),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TrailReviewsScreen(trail: trail),
                  ),
                );
              },
              child: Text(l10n.reviews_see_all),
            ),
          ),
        ],
      ],
    );
  }
}
