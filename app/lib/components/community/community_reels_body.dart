import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/base/hiiko_offline_state.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/components/community/community_feed_placeholders.dart';
import 'package:hiiko/components/community/reel_page.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/community_reel_item.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/community_feed_providers.dart';
import 'package:hiiko/provider/community/moderation_provider.dart';
import 'package:hiiko/provider/notifications/notification_providers.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/image_cache.dart';
import 'package:hiiko/util/route_placeholder.dart';

/// Strict vertical Reel image preload radius (`index - 1` and `index + 1`).
const int kReelPreloadRadius = 1;

/// Returns the non-empty raster photo URLs strictly within `+-radius` around
/// [currentIndex] (excluding [currentIndex] itself).
List<String> reelPreloadUrlsForIndex(
  List<CommunityReelItem> items,
  int currentIndex, {
  int radius = kReelPreloadRadius,
}) {
  if (items.isEmpty || radius <= 0) return const [];
  final urls = <String>[];
  for (var offset = -radius; offset <= radius; offset++) {
    if (offset == 0) continue;
    final idx = currentIndex + offset;
    if (idx < 0 || idx >= items.length) continue;
    final url = items[idx].photoUrl?.trim();
    if (url == null || url.isEmpty || isSvgPhoto(url)) continue;
    if (!urls.contains(url)) urls.add(url);
  }
  return urls;
}

/// Vertical full-bleed Reels feed body for a [CommunityTab].
class CommunityReelsBody extends ConsumerWidget {
  const CommunityReelsBody({
    super.key,
    required this.tab,
    required this.followingCount,
    required this.onSwitchToNearby,
    required this.onSwitchToCountry,
    this.photoBuilder,
    this.imagePreloader,
  });

  final CommunityTab tab;
  final int followingCount;
  final VoidCallback onSwitchToNearby;
  final VoidCallback onSwitchToCountry;
  final Widget Function(BuildContext context, String url)? photoBuilder;
  final void Function(BuildContext context, String url)? imagePreloader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final iconBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final iconFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final user = ref.watch(authProvider).value;

    Future<void> refreshAll() async {
      unawaited(ref.read(unreadNotificationCountProvider.notifier).refresh());
      await ref.read(communityReelsProvider(tab).notifier).refresh();
    }

    if (tab == CommunityTab.friends && user == null) {
      return const CommunityFriendsGuestCard();
    }

    final reelsAsync = ref.watch(communityReelsProvider(tab));
    final moderation = ref.watch(moderationProvider);

    return reelsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) {
        if (err is DioException && isConnectionFailure(err)) {
          return HiikoOfflineState(
            title: l10n.offline_title,
            body: l10n.offline_action_unavailable,
            retryLabel: l10n.offline_try_again,
            onRetry: () =>
                ref.read(communityReelsProvider(tab).notifier).refresh(),
          );
        }
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: SoftCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.something_went_wrong,
                    style: theme.textTheme.bodyLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => ref
                        .read(communityReelsProvider(tab).notifier)
                        .refresh(),
                    child: Text(l10n.offline_try_again),
                  ),
                ],
              ),
            ),
          ),
        );
      },
      data: (reels) {
        if (reels.isOffline) {
          return HiikoOfflineState(
            title: l10n.offline_title,
            body: l10n.offline_action_unavailable,
            retryLabel: l10n.offline_try_again,
            onRetry: () =>
                ref.read(communityReelsProvider(tab).notifier).refresh(),
          );
        }

        if (reels.isGuest) {
          return const CommunityFriendsGuestCard();
        }

        final visibleItems = reels.items
            .where(
              (item) =>
                  !moderation.isAuthorBlocked(item.authorId) &&
                  !moderation.isTargetHidden(
                    item.moderationTargetType,
                    item.moderationTargetId,
                  ),
            )
            .toList(growable: false);

        if (visibleItems.isEmpty) {
          return RefreshIndicator(
            onRefresh: refreshAll,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 40).clamp(
                      0.0,
                      double.infinity,
                    ),
                  ),
                  child: Center(
                    child: _buildEmptyCard(
                      context: context,
                      l10n: l10n,
                      theme: theme,
                      inkColor: inkColor,
                      secondaryColor: secondaryColor,
                      iconBg: iconBg,
                      iconFg: iconFg,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        final showFallback =
            tab == CommunityTab.nearby && reels.usedMapFallback;

        return Stack(
          fit: StackFit.expand,
          children: [
            ReelsVerticalPager(
              key: ValueKey('community-reels-pager-${tab.name}'),
              tab: tab,
              items: visibleItems,
              hasMore: reels.hasMore,
              isLoadingMore: reels.isLoadingMore,
              onRefresh: refreshAll,
              photoBuilder: photoBuilder,
              imagePreloader: imagePreloader,
            ),
            if (showFallback)
              Positioned(
                top: MediaQuery.paddingOf(context).top + 54,
                left: 16,
                right: 16,
                child: IgnorePointer(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: HiikoTokens.darkBackground.withValues(
                          alpha: 0.65,
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.map_outlined,
                            size: 14,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              l10n.community_nearby_map_fallback,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: HiikoTokens.fontFamily,
                                color: Colors.white,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildEmptyCard({
    required BuildContext context,
    required AppLocalizations l10n,
    required ThemeData theme,
    required Color inkColor,
    required Color secondaryColor,
    required Color iconBg,
    required Color iconFg,
  }) {
    if (tab == CommunityTab.friends && followingCount == 0) {
      return SoftCard(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.community_friends_empty,
              style: theme.textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            HiikoButton(
              primary: true,
              onPressed: onSwitchToNearby,
              child: Text(l10n.community_friends_empty_action),
            ),
          ],
        ),
      );
    }

    if (tab == CommunityTab.nearby) {
      return SoftCard(
        key: const Key('community-nearby-empty-card'),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: iconBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.explore_outlined, size: 26, color: iconFg),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.community_reel_empty_nearby_title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w700,
                color: inkColor,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            HiikoButton(
              key: const Key('community-see-whole-country-btn'),
              primary: true,
              onPressed: onSwitchToCountry,
              child: Text(l10n.community_reel_see_whole_country),
            ),
          ],
        ),
      );
    }

    return SoftCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
            child: Icon(Icons.terrain_outlined, size: 26, color: iconFg),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.community_reel_empty,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontFamily: HiikoTokens.fontFamily,
              color: secondaryColor,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// Vertical `PageView` hosting [ReelPage] slides with `+-1` image preloading.
class ReelsVerticalPager extends ConsumerStatefulWidget {
  const ReelsVerticalPager({
    super.key,
    required this.tab,
    required this.items,
    required this.hasMore,
    required this.isLoadingMore,
    required this.onRefresh,
    this.photoBuilder,
    this.imagePreloader,
  });

  final CommunityTab tab;
  final List<CommunityReelItem> items;
  final bool hasMore;
  final bool isLoadingMore;
  final Future<void> Function() onRefresh;
  final Widget Function(BuildContext context, String url)? photoBuilder;
  final void Function(BuildContext context, String url)? imagePreloader;

  @override
  ConsumerState<ReelsVerticalPager> createState() =>
      _ReelsVerticalPagerState();
}

class _ReelsVerticalPagerState extends ConsumerState<ReelsVerticalPager> {
  late final PageController _pageController = PageController();
  int _currentPage = 0;
  String? _lastPreloadSignature;

  @override
  void initState() {
    super.initState();
    _schedulePreloadForCurrent();
  }

  @override
  void didUpdateWidget(covariant ReelsVerticalPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_currentPage >= widget.items.length && widget.items.isNotEmpty) {
      _currentPage = widget.items.length - 1;
    }
    if (oldWidget.items != widget.items) {
      _schedulePreloadForCurrent();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _schedulePreloadForCurrent() {
    final index = _currentPage.clamp(0, widget.items.length - 1);
    final urls = reelPreloadUrlsForIndex(widget.items, index);
    final signature = '$index:${urls.join('|')}';
    if (_lastPreloadSignature == signature) return;
    _lastPreloadSignature = signature;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _runPreload(urls);
    });
  }

  void _runPreload(List<String> urls) {
    final customPreloader = widget.imagePreloader;
    for (final url in urls) {
      if (customPreloader != null) {
        customPreloader(context, url);
      } else {
        unawaited(
          precacheImage(hiikoImageProvider(url), context).catchError((_) {}),
        );
      }
    }
  }

  void _onPageChanged(int index) {
    _currentPage = index;
    final urls = reelPreloadUrlsForIndex(widget.items, index);
    _lastPreloadSignature = '$index:${urls.join('|')}';
    _runPreload(urls);

    if (index >= widget.items.length - 3 &&
        widget.hasMore &&
        !widget.isLoadingMore) {
      unawaited(
        ref.read(communityReelsProvider(widget.tab).notifier).loadMore(),
      );
    }
  }

  Future<void> _handleLike(CommunityReelItem item) async {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    var actorId = ref.read(authProvider).value?.actorId;
    final needsGate =
        actorId == null || ref.read(pendingConsentsProvider).isNotEmpty;

    if (needsGate) {
      final allowed = await ref.read(accountGateProvider)(
        context,
        ref,
        AccountReason.like,
      );
      if (!allowed || !mounted) return;
      actorId = ref.read(authProvider).value?.actorId;
      if (actorId == null || actorId.isEmpty) return;
    }

    final ok = await ref
        .read(communityReelsProvider(widget.tab).notifier)
        .toggleLike(item);
    if (!ok && mounted) {
      ref.read(toastProvider.notifier).add(
        ToastMessage(
          type: ToastType.error,
          icon: FontAwesomeIcons.circleExclamation,
          text: l10n.something_went_wrong,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: PageView.builder(
        key: const Key('community-reels-pageview'),
        controller: _pageController,
        scrollDirection: Axis.vertical,
        allowImplicitScrolling: false,
        itemCount: widget.items.length,
        onPageChanged: _onPageChanged,
        itemBuilder: (context, index) {
          final item = widget.items[index];
          return ReelPage(
            key: ValueKey('reel-page-${item.id}'),
            item: item,
            photoBuilder: widget.photoBuilder,
            onLikeTap: () => _handleLike(item),
            onReported: () {
              ref
                  .read(communityReelsProvider(widget.tab).notifier)
                  .hidePost(item.moderationTargetId);
            },
            onBlockedAuthor: () {
              final authorId = item.authorId;
              if (authorId != null && authorId.isNotEmpty) {
                ref
                    .read(communityReelsProvider(widget.tab).notifier)
                    .hideAuthor(authorId);
              }
            },
          );
        },
      ),
    );
  }
}
