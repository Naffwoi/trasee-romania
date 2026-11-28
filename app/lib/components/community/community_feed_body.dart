import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/components/base/hiiko_offline_state.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/components/community/community_feed_placeholders.dart';
import 'package:hiiko/components/community/post_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/community_feed_providers.dart';
import 'package:hiiko/provider/community/moderation_provider.dart';
import 'package:hiiko/provider/notifications/notification_providers.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Classic scrollable card feed body for Comunitate list view mode.
class CommunityFeedBody extends ConsumerWidget {
  const CommunityFeedBody({
    super.key,
    required this.tab,
    required this.followingCount,
    required this.onSwitchToNearby,
    this.photoBuilder,
  });

  final CommunityTab tab;
  final int followingCount;
  final VoidCallback onSwitchToNearby;
  final Widget Function(BuildContext context, String url)? photoBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final secondaryColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final user = ref.watch(authProvider).value;

    Future<void> refreshAll() async {
      unawaited(ref.read(unreadNotificationCountProvider.notifier).refresh());
      await ref.read(communityFeedProvider(tab).notifier).refresh();
    }

    if (tab == CommunityTab.friends && user == null) {
      return const CommunityFriendsGuestCard();
    }

    final feedAsync = ref.watch(communityFeedProvider(tab));
    final moderation = ref.watch(moderationProvider);

    return feedAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) {
        if (err is DioException && isConnectionFailure(err)) {
          return HiikoOfflineState(
            title: l10n.offline_title,
            body: l10n.offline_action_unavailable,
            retryLabel: l10n.offline_try_again,
            onRetry: () =>
                ref.read(communityFeedProvider(tab).notifier).refresh(),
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
                    onPressed: () =>
                        ref.read(communityFeedProvider(tab).notifier).refresh(),
                    child: Text(l10n.offline_try_again),
                  ),
                ],
              ),
            ),
          ),
        );
      },
      data: (feed) {
        if (feed.isOffline) {
          return HiikoOfflineState(
            title: l10n.offline_title,
            body: l10n.offline_action_unavailable,
            retryLabel: l10n.offline_try_again,
            onRetry: () =>
                ref.read(communityFeedProvider(tab).notifier).refresh(),
          );
        }

        if (feed.isGuest) {
          return const CommunityFriendsGuestCard();
        }

        final visibleItems = feed.items
            .where(
              (p) =>
                  !moderation.isAuthorBlocked(p.authorId) &&
                  !moderation.isTargetHidden(
                    ContentReportTargetType.fromPostKind(p.kind),
                    p.id,
                  ),
            )
            .toList(growable: false);

        if (visibleItems.isEmpty) {
          return RefreshIndicator(
            onRefresh: refreshAll,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                if (tab == CommunityTab.nearby && feed.usedMapFallback) ...[
                  CommunityMapFallbackHint(
                    text: l10n.community_nearby_map_fallback,
                  ),
                  const SizedBox(height: 12),
                ],
                if (tab == CommunityTab.friends && followingCount == 0)
                  SoftCard(
                    child: Column(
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
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Text(
                      l10n.community_empty,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: secondaryColor,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ),
          );
        }

        final showFallback =
            tab == CommunityTab.nearby && feed.usedMapFallback;
        final headerCount = showFallback ? 1 : 0;
        final footerCount = feed.isLoadingMore ? 1 : 0;

        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.metrics.pixels >=
                    notification.metrics.maxScrollExtent - 300 &&
                feed.hasMore &&
                !feed.isLoadingMore) {
              ref.read(communityFeedProvider(tab).notifier).loadMore();
            }
            return false;
          },
          child: RefreshIndicator(
            onRefresh: refreshAll,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16,
                14,
                16,
                navClearance(context) + 12,
              ),
              itemCount: headerCount + visibleItems.length + footerCount,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                if (showFallback && index == 0) {
                  return CommunityMapFallbackHint(
                    text: l10n.community_nearby_map_fallback,
                  );
                }
                final postIndex = index - headerCount;
                if (postIndex >= visibleItems.length) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                    ),
                  );
                }
                final post = visibleItems[postIndex];
                return PostCard(
                  post: post,
                  photoBuilder: photoBuilder,
                  onBravoChanged: (liked, count) {
                    final tid = post.trailId;
                    if (tid != null && tid.isNotEmpty) {
                      ref
                          .read(communityFeedProvider(tab).notifier)
                          .updatePostLike(
                            trailId: tid,
                            likedByMe: liked,
                            likeCount: count,
                          );
                    }
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }
}
