import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/trail/comment_list.dart';
import 'package:hiiko/components/trail/page/review_summary_card.dart';
import 'package:hiiko/components/trail/page/trail_reviews_section.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

class TrailReviewsScreen extends ConsumerStatefulWidget {
  final Trail trail;

  const TrailReviewsScreen({super.key, required this.trail});

  @override
  ConsumerState<TrailReviewsScreen> createState() => _TrailReviewsScreenState();
}

enum _ReviewSort { newest, helpful }

class _TrailReviewsScreenState extends ConsumerState<TrailReviewsScreen> {
  _ReviewSort _sort = _ReviewSort.newest;

  void _openSortSheet(AppLocalizations l10n) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.schedule),
                title: Text(l10n.reviews_sort_newest),
                trailing: _sort == _ReviewSort.newest
                    ? const Icon(Icons.check)
                    : null,
                onTap: () {
                  setState(() => _sort = _ReviewSort.newest);
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(Icons.thumb_up_outlined),
                title: Text(l10n.reviews_sort_helpful),
                trailing: _sort == _ReviewSort.helpful
                    ? const Icon(Icons.check)
                    : null,
                onTap: () {
                  setState(() => _sort = _ReviewSort.helpful);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final commentsAsync = ref.watch(commentProvider(widget.trail.id));
    final notifier = ref.watch(commentProvider(widget.trail.id).notifier);
    final comments = commentsAsync.value ?? const <Comment>[];

    return Scaffold(
      appBar: HiikoPageHeader(
        titleText: l10n.reviews_title,
        backTooltip: l10n.trail_action_back,
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(commentProvider(widget.trail.id).notifier).refresh(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (comments.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: ReviewSummaryCard(
                    key: const ValueKey('trail-reviews-screen-summary-card'),
                    trail: widget.trail,
                    comments: comments,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        l10n.reviews_all_title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      key: const ValueKey('trail-reviews-sort-pill'),
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => _openSortSheet(l10n),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.surfaceElevated,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _sort == _ReviewSort.newest
                                  ? l10n.reviews_sort_newest
                                  : l10n.reviews_sort_helpful,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.keyboard_arrow_down,
                              size: 16,
                              color: tokens.inkPrimary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              CommentList(trail: widget.trail),
              if (commentsAsync.hasValue)
                ValueListenableBuilder<CommentPaginationState>(
                  valueListenable: notifier.paginationListenable,
                  builder: (context, paging, _) {
                    if (!paging.hasMore) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      child: Center(
                        child: OutlinedButton(
                          key: const ValueKey('trail-reviews-load-more-btn'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            tapTargetSize: MaterialTapTargetSize.padded,
                          ),
                          onPressed: paging.isLoadingMore
                              ? null
                              : () => notifier.loadMore(),
                          child: paging.isLoadingMore
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(l10n.reviews_load_more),
                        ),
                      ),
                    );
                  },
                ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          border: Border(
            top: BorderSide(
              color: tokens.hairlineBorder,
              width: tokens.borderWidth,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: FilledButton.icon(
              key: const ValueKey('trail-reviews-sticky-write-btn'),
              style: FilledButton.styleFrom(
                backgroundColor: tokens.actionPrimary,
                foregroundColor: tokens.onActionPrimary,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
              onPressed: () => openReviewComposer(context, ref, widget.trail),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: Text(l10n.reviews_write),
            ),
          ),
        ),
      ),
    );
  }
}
