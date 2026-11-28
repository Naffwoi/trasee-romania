import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/base/hiiko_offline_state.dart';
import 'package:hiiko/components/community/community_feed_body.dart';
import 'package:hiiko/components/community/community_reels_body.dart';
import 'package:hiiko/components/notifications/notification_bell.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/community_feed_providers.dart';
import 'package:hiiko/provider/community/moderation_provider.dart';
import 'package:hiiko/provider/notifications/notification_providers.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

export 'package:hiiko/components/community/community_reels_body.dart'
    show kReelPreloadRadius, reelPreloadUrlsForIndex;

/// Comunitate tab screen (`Prieteni · Lângă mine · Recente`).
///
/// Defaults to the vertical full-bleed Reels feed (`E7`) with floating white
/// tabs over a 40% top black gradient, `+-1` image preloading, and an optional
/// toggle to the classic card list view.
class CommunityScreen extends ConsumerStatefulWidget {
  const CommunityScreen({
    super.key,
    this.photoBuilder,
    this.imagePreloader,
  });

  /// Optional custom photo widget builder (used by tests to avoid network I/O).
  final Widget Function(BuildContext context, String url)? photoBuilder;

  /// Optional test hook overriding `precacheImage` for `+-1` preload assertions.
  final void Function(BuildContext context, String url)? imagePreloader;

  @override
  ConsumerState<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends ConsumerState<CommunityScreen> {
  CommunityTab? _userSelectedTab;
  bool _listMode = false;

  @override
  void initState() {
    super.initState();
    // DD-4.8: refresh the bell dot whenever Comunitate opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(unreadNotificationCountProvider.notifier).refresh();
    });
  }

  void _selectTab(CommunityTab tab) {
    if (_userSelectedTab != tab) {
      setState(() => _userSelectedTab = tab);
    }
  }

  void _switchToCountryAndRefresh() {
    _selectTab(CommunityTab.country);
    unawaited(
      ref.read(communityReelsProvider(CommunityTab.country).notifier).refresh(),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider, (prev, next) {
      if (prev?.value?.id != next.value?.id && _userSelectedTab != null) {
        setState(() => _userSelectedTab = null);
      }
    });

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bgColor = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;
    final headerBg = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;

    final user = ref.watch(authProvider).value;
    final isOnline = ref.watch(onlineStatusProvider);

    final followingCount = user != null
        ? (ref.watch(ownProfileProvider).asData?.value.followingCount ?? 0)
        : 0;
    final defaultTab = (user != null && followingCount > 0)
        ? CommunityTab.friends
        : CommunityTab.nearby;
    final activeTab = _userSelectedTab ?? defaultTab;

    final isFriendsGuest = activeTab == CommunityTab.friends && user == null;
    final reelsData = (!_listMode && isOnline && !isFriendsGuest)
        ? ref.watch(communityReelsProvider(activeTab)).asData?.value
        : null;
    final moderation = ref.watch(moderationProvider);
    final hasVisibleReels =
        reelsData != null &&
        !reelsData.isOffline &&
        !reelsData.isGuest &&
        reelsData.items.any(
          (item) =>
              !moderation.isAuthorBlocked(item.authorId) &&
              !moderation.isTargetHidden(
                item.moderationTargetType,
                item.moderationTargetId,
              ),
        );
    final showFloatingReelsHeader = !_listMode && isOnline && hasVisibleReels;

    Widget buildTabsRow({required bool onDarkOverlay}) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: onDarkOverlay ? 8 : 16),
        child: Row(
          children: [
            _TabItem(
              key: const ValueKey('community-tab-friends'),
              label: l10n.community_tab_friends,
              selected: activeTab == CommunityTab.friends,
              onDarkOverlay: onDarkOverlay,
              onTap: () => _selectTab(CommunityTab.friends),
            ),
            const SizedBox(width: 20),
            _TabItem(
              key: const ValueKey('community-tab-nearby'),
              label: l10n.community_tab_nearby,
              selected: activeTab == CommunityTab.nearby,
              onDarkOverlay: onDarkOverlay,
              onTap: () => _selectTab(CommunityTab.nearby),
            ),
            const SizedBox(width: 20),
            _TabItem(
              key: const ValueKey('community-tab-country'),
              label: l10n.community_tab_country,
              selected: activeTab == CommunityTab.country,
              onDarkOverlay: onDarkOverlay,
              onTap: () => _selectTab(CommunityTab.country),
            ),
          ],
        ),
      );
    }

    Widget buildViewModeToggle({required bool onDarkOverlay}) {
      return IconButton(
        key: const Key('community-view-mode-toggle'),
        tooltip: _listMode
            ? l10n.community_reel_view_reels_tooltip
            : l10n.community_reel_view_list_tooltip,
        constraints: BoxConstraints(
          minWidth: onDarkOverlay ? 42 : 48,
          minHeight: onDarkOverlay ? 42 : 48,
        ),
        padding: EdgeInsets.zero,
        icon: Icon(
          _listMode ? Icons.view_carousel_outlined : Icons.view_agenda_outlined,
          color: onDarkOverlay ? Colors.white : inkColor,
        ),
        onPressed: () => setState(() => _listMode = !_listMode),
      );
    }

    Widget buildFeedBody() {
      if (!isOnline) {
        return HiikoOfflineState(
          title: l10n.offline_title,
          body: l10n.offline_action_unavailable,
          retryLabel: l10n.offline_try_again,
          onRetry: () async {
            ref.invalidate(communityReelsProvider(activeTab));
            ref.invalidate(communityFeedProvider(activeTab));
          },
        );
      }
      if (_listMode) {
        return CommunityFeedBody(
          tab: activeTab,
          followingCount: followingCount,
          onSwitchToNearby: () => _selectTab(CommunityTab.nearby),
          photoBuilder: widget.photoBuilder,
        );
      }
      return CommunityReelsBody(
        tab: activeTab,
        followingCount: followingCount,
        onSwitchToNearby: () => _selectTab(CommunityTab.nearby),
        onSwitchToCountry: _switchToCountryAndRefresh,
        photoBuilder: widget.photoBuilder,
        imagePreloader: widget.imagePreloader,
      );
    }

    if (showFloatingReelsHeader) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: HiikoTokens.darkBackground,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: buildFeedBody()),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 8, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.center,
                            child: buildTabsRow(onDarkOverlay: true),
                          ),
                        ),
                        buildViewModeToggle(onDarkOverlay: true),
                        const SizedBox(width: 4),
                        const NotificationBell(onDarkOverlay: true),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header + tabs chrome for list view / empty / guest / offline states
            Material(
              color: headerBg,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 8, 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.community_title,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontFamily: HiikoTokens.fontFamily,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              color: inkColor,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        buildViewModeToggle(onDarkOverlay: false),
                        const NotificationBell(),
                      ],
                    ),
                  ),
                  buildTabsRow(onDarkOverlay: false),
                  Divider(height: 1, thickness: 1, color: borderColor),
                ],
              ),
            ),
            Expanded(child: buildFeedBody()),
          ],
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    super.key,
    required this.label,
    required this.selected,
    required this.onDarkOverlay,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool onDarkOverlay;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeText = onDarkOverlay
        ? Colors.white
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);
    final inactiveText = onDarkOverlay
        ? Colors.white.withValues(alpha: 0.78)
        : (isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textSecondary);
    final underlineColor = onDarkOverlay
        ? Colors.white
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);

    return InkWell(
      onTap: onTap,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: IntrinsicWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? activeText : inactiveText,
                    shadows: onDarkOverlay
                        ? const [
                            Shadow(
                              color: Colors.black38,
                              blurRadius: 4,
                              offset: Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
              Container(
                height: 2.5,
                decoration: BoxDecoration(
                  color: selected ? underlineColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
