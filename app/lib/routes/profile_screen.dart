import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:hiiko/components/async_loader.dart';
import 'package:hiiko/components/base/actor_avatar.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/base/hiiko_error.dart';
import 'package:hiiko/components/base/hiiko_offline_state.dart';
import 'package:hiiko/components/base/hiiko_photo.dart';
import 'package:hiiko/components/list/list_card.dart';
import 'package:hiiko/components/profile/feed_item_card.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/feed_item.dart';
import 'package:hiiko/models/list_summary.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/paged_load_more.dart';
import 'package:hiiko/provider/profile/follow_provider.dart';
import 'package:hiiko/provider/profile/profile_counts_provider.dart';
import 'package:hiiko/provider/profile/profile_feed_provider.dart';
import 'package:hiiko/provider/profile/profile_local_trail_count_provider.dart';
import 'package:hiiko/provider/profile/profile_lists_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/timeago_ro.dart';

/// Optional test seam for rendering profile grid photos without real network
/// image fetches inside FakeAsync widget tests.
@visibleForTesting
Widget Function(BuildContext context, String url)? debugProfilePhotoBuilder;

void _ensureProfileTimeagoLocales() => registerHiikoRoTimeago();

/// A single public photo entry extracted from a hiker's loaded profile items.
@immutable
class ProfilePhotoEntry {
  const ProfilePhotoEntry({
    required this.url,
    required this.trailId,
    required this.trailName,
  });

  final String url;
  final String trailId;
  final String trailName;
}

/// A trail review entry extracted from loaded profile feed items.
@immutable
class ProfileReviewEntry {
  const ProfileReviewEntry({
    required this.comment,
    required this.trailId,
    required this.trailName,
  });

  final Comment comment;
  final String trailId;
  final String trailName;
}

/// Combined review & list entries shown in the Profile `Recenzii` tab.
@immutable
class ProfileReviewsData {
  const ProfileReviewsData({
    required this.reviews,
    required this.lists,
  });

  final List<ProfileReviewEntry> reviews;
  final List<ListSummary> lists;

  bool get isEmpty => reviews.isEmpty && lists.isEmpty;
}

/// Collects deduplicated public photo URLs from loaded profile feed items
/// (public trails, their expanded summit logs, and trails inside public lists).
@visibleForTesting
List<ProfilePhotoEntry> collectProfilePublicPhotos(
  ProfileFeedState feedState, {
  required String serverUrl,
}) {
  final out = <ProfilePhotoEntry>[];
  final seenUrls = <String>{};

  void addUrl(String? url, String trailId, String trailName) {
    if (url == null || url.isEmpty || !seenUrls.add(url)) return;
    out.add(ProfilePhotoEntry(url: url, trailId: trailId, trailName: trailName));
  }

  for (final item in feedState.items) {
    switch (item) {
      case FeedItemTrail(:final trail):
        if (trail.public) {
          for (final photo in trail.photos) {
            if (isPlaceholderPhotoName(photo)) continue;
            addUrl(
              trail.getFileUrl(serverUrl, photo, thumb: '600x0'),
              trail.id,
              trail.name,
            );
          }
          for (final log in trail.expand?.summitLogsViaTrail ?? const []) {
            for (final photo in log.photos) {
              if (isPlaceholderPhotoName(photo)) continue;
              addUrl(
                log.getFileUrl(serverUrl, photo, thumb: '600x0'),
                trail.id,
                trail.name,
              );
            }
          }
        }
      case FeedItemList(:final list):
        if (list.public) {
          for (final trail in list.expand?.trails ?? const []) {
            if (!trail.public) continue;
            for (final photo in trail.photos) {
              if (isPlaceholderPhotoName(photo)) continue;
              addUrl(
                trail.getFileUrl(serverUrl, photo, thumb: '600x0'),
                trail.id,
                trail.name,
              );
            }
          }
        }
    }
  }

  return List<ProfilePhotoEntry>.unmodifiable(out);
}

/// Collects reviews and lists for [actorId] from already-loaded profile
/// providers without issuing extra network requests.
@visibleForTesting
ProfileReviewsData collectProfileReviews({
  required ProfileFeedState? feedState,
  required ProfileListsState? listsState,
  required String actorId,
}) {
  final reviews = <ProfileReviewEntry>[];
  final seenReviewIds = <String>{};
  final lists = <ListSummary>[];
  final seenListIds = <String>{};

  for (final list in listsState?.lists ?? const <ListSummary>[]) {
    if (list.id.isNotEmpty && seenListIds.add(list.id)) {
      lists.add(list);
    }
  }

  for (final item in feedState?.items ?? const <FeedItem>[]) {
    switch (item) {
      case FeedItemTrail(:final trail):
        for (final comment
            in trail.expand?.commentsViaTrail ?? const <Comment>[]) {
          final authoredByActor =
              comment.author.isEmpty ||
              comment.author == actorId ||
              comment.expand?.author.id == actorId;
          if (!authoredByActor) continue;
          if (comment.id.isNotEmpty && !seenReviewIds.add(comment.id)) continue;
          reviews.add(
            ProfileReviewEntry(
              comment: comment,
              trailId: trail.id,
              trailName: trail.name,
            ),
          );
        }
      case FeedItemList(:final list):
        if (list.id.isNotEmpty && seenListIds.add(list.id)) {
          lists.add(list);
        }
    }
  }

  return ProfileReviewsData(
    reviews: List<ProfileReviewEntry>.unmodifiable(reviews),
    lists: List<ListSummary>.unmodifiable(lists),
  );
}

class _ProfilePalette {
  const _ProfilePalette._({
    required this.canvas,
    required this.surface,
    required this.elevated,
    required this.border,
    required this.primary,
    required this.ink,
    required this.textSecondary,
    required this.textMuted,
  });

  factory _ProfilePalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return const _ProfilePalette._(
        canvas: HiikoTokens.darkBackground,
        surface: HiikoTokens.darkSurface,
        elevated: HiikoTokens.darkSurfaceElevated,
        border: HiikoTokens.darkBorder,
        primary: HiikoTokens.darkPrimary,
        ink: HiikoTokens.darkInk,
        textSecondary: HiikoTokens.darkTextSecondary,
        textMuted: HiikoTokens.darkTextSecondary,
      );
    }
    return const _ProfilePalette._(
      canvas: HiikoTokens.sage,
      surface: HiikoTokens.surface,
      elevated: HiikoTokens.mint,
      border: HiikoTokens.border,
      primary: HiikoTokens.forest,
      ink: HiikoTokens.ink,
      textSecondary: HiikoTokens.textSecondary,
      textMuted: HiikoTokens.textMuted,
    );
  }

  final Color canvas;
  final Color surface;
  final Color elevated;
  final Color border;
  final Color primary;
  final Color ink;
  final Color textSecondary;
  final Color textMuted;
}

class ProfileScreen extends ConsumerStatefulWidget {
  final String? handle;
  const ProfileScreen({super.key, this.handle});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen>
    with SingleTickerProviderStateMixin {
  late final ScrollController _scrollController;
  late final TabController _tabController;

  bool get isOwn => widget.handle == null;

  /// Resolves the handle to use for data providers.
  /// For own profile, reads from authProvider; for remote, uses widget.handle.
  String? get _handle {
    if (widget.handle != null) return widget.handle;
    final username = ref.read(authProvider).value?.preferredUsername;
    if (username == null || username.isEmpty) return null;
    return '@$username';
  }

  @override
  void initState() {
    super.initState();
    _ensureProfileTimeagoLocales();
    _scrollController = ScrollController()..addListener(_onScroll);
    _tabController = TabController(length: 3, vsync: this)
      ..addListener(_onTabChanged);
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_onTabChanged)
      ..dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onScroll() {
    final pos = _scrollController.position;
    if (!pos.hasContentDimensions) return;
    if (pos.maxScrollExtent <= 0) return;
    if (pos.extentAfter < kPagedPrefetchExtent) {
      final h = _handle;
      if (h == null) return;
      final feed = ref.read(profileFeedProvider(h));
      if (feed.value?.hasMore == true && !feed.isLoading) {
        ref.read(profileFeedProvider(h).notifier).loadNextPage();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = _ProfilePalette.of(context);

    if (isOwn) {
      final authAsync = ref.watch(authProvider);
      if (authAsync.isLoading && !authAsync.hasValue) {
        return Scaffold(
          backgroundColor: palette.canvas,
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      if (authAsync.value == null) {
        return _buildGuestProfile(context);
      }
    }

    final actorAsync = widget.handle != null
        ? ref.watch(profileProvider(widget.handle!))
        : ref.watch(ownProfileProvider);

    // Own-profile offline resilience lives in `ownProfileProvider`, which
    // falls back to the actor cached on UserEntity — so the data branch below
    // renders the real profile layout offline and only the network-bound
    // sections (counts, lists, feed) degrade. The error branch is reached
    // solely when there is no cached actor at all (a pre-upgrade install that
    // has not completed an auth refresh yet); offline, that still needs to
    // keep the settings gear reachable.
    return Scaffold(
      backgroundColor: palette.canvas,
      body: actorAsync.when(
        data: (actor) => _buildProfile(actor),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: isOwn ? _buildOwnProfileError : _buildRemoteProfileError,
      ),
    );
  }

  /// Shown on the Profile tab when browsing as a guest (no account).
  /// Keeps the settings gear in the AppBar so device settings and offline
  /// regions remain reachable without signing in.
  Widget _buildGuestProfile(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final palette = _ProfilePalette.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final signupDisabled = ref.watch(
      authMethodsProvider.select((m) => m.value?.signupDisabled ?? false),
    );

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: HiikoPageHeader(
        backgroundColor: palette.canvas,
        automaticallyImplyLeading: false,
        actions: [
          HiikoHeaderIconButton(
            key: const Key('profile-guest-settings-btn'),
            tooltip: l10n.settings,
            icon: Icons.settings_outlined,
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 16, 24, bottomInset + 24),
          child: Card(
            color: palette.surface,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: palette.border),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: CircleAvatar(
                      radius: 32,
                      backgroundColor: palette.elevated,
                      child: FaIcon(
                        FontAwesomeIcons.user,
                        size: 24,
                        color: palette.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.account_needed_title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.account_needed_profile,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      color: palette.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  if (!signupDisabled) ...[
                    HiikoButton(
                      primary: true,
                      onPressed: () =>
                          context.push('${AccountRoutes.register}?gate=1'),
                      child: Flexible(
                        child: Text(
                          l10n.welcome_create_account,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  HiikoButton(
                    primary: signupDisabled,
                    secondary: !signupDisabled,
                    onPressed: () =>
                        context.push('${AccountRoutes.login}?gate=1'),
                    child: Flexible(
                      child: Text(
                        l10n.welcome_sign_in,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Own-profile error fallback for the no-cached-actor case. Offline it shows
  /// the shared offline state under an app bar that still carries the settings
  /// gear, so settings never become unreachable; online it is a plain error.
  Widget _buildOwnProfileError(Object err, StackTrace? stack) {
    if (ref.watch(onlineStatusProvider)) {
      return HiikoError(err: err, stack: stack);
    }

    final l10n = AppLocalizations.of(context)!;
    final palette = _ProfilePalette.of(context);
    return Column(
      children: [
        HiikoPageHeader(
          backgroundColor: palette.canvas,
          automaticallyImplyLeading: false,
          actions: [
            HiikoHeaderIconButton(
              key: const Key('profile-error-settings-btn'),
              tooltip: l10n.settings,
              icon: Icons.settings_outlined,
              onPressed: () => context.push('/settings'),
            ),
          ],
        ),
        Expanded(
          child: HiikoOfflineState(
            title: l10n.offline_title,
            body: l10n.offline_profile_body,
            retryLabel: l10n.offline_try_again,
            onRetry: () async {
              final online = await ref
                  .read(onlineStatusProvider.notifier)
                  .refresh();
              if (online) ref.invalidate(ownProfileProvider);
            },
          ),
        ),
      ],
    );
  }

  /// The remote-profile (another user's) fetch-error fallback — there is no
  /// cached identity to fall back to for someone else's profile, so this
  /// stays a plain [HiikoError], unlike the own-profile path above.
  Widget _buildRemoteProfileError(Object err, StackTrace? stack) =>
      HiikoError(err: err, stack: stack);

  Widget _buildProfile(Actor actor) {
    final h = _handle;
    final l10n = AppLocalizations.of(context)!;
    final palette = _ProfilePalette.of(context);
    final handleDisplay =
        '@${actor.preferredUsername}${(actor.domain?.isNotEmpty == true) ? '@${actor.domain}' : ''}';

    return Column(
      children: [
        HiikoPageHeader(
          backgroundColor: palette.surface,
          showBorder: true,
          automaticallyImplyLeading: widget.handle != null,
          title: Row(
            children: [
              ActorAvatar.fromActor(actor: actor, radius: 15),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  handleDisplay,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
              ),
            ],
          ),
          actions: _actionButtons(actor, l10n, palette),
        ),
        Expanded(
          child: RefreshIndicator(
            color: palette.primary,
            onRefresh: () async {
              if (widget.handle != null) {
                ref.invalidate(profileProvider(widget.handle!));
              } else {
                ref.invalidate(ownProfileProvider);
              }
              if (h != null) {
                ref.invalidate(profileFeedProvider(h));
                ref.invalidate(profileListsProvider(h));
                // Recomputed from the store rather than fetched, so nothing else
                // pushes it: a capture saved since this screen was built only shows
                // up on an explicit refresh.
                ref.invalidate(profileLocalTrailCountProvider(h));
              }
            },
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                // Hero card: avatar, name, handle, joined date, follow button, bio
                SliverToBoxAdapter(
                  child: _ProfileHeroCard(
                    actor: actor,
                    isOwn: isOwn,
                    handleDisplay: handleDisplay,
                  ),
                ),

                // Stats row — follower/following counts
                SliverToBoxAdapter(
                  child: _StatsRow(actor: actor, handle: h),
                ),

                // Trail / list count cards
                if (h != null)
                  SliverToBoxAdapter(
                    child: _CountsRow(handle: h, actorId: actor.id),
                  ),

                // E10 3-tab bar: Ture · Poze · Recenzii
                if (h != null)
                  SliverToBoxAdapter(
                    child: _ProfileTabBar(
                      controller: _tabController,
                      l10n: l10n,
                    ),
                  ),

                // Active tab body
                if (h != null && _tabController.index == 0) ...[
                  SliverToBoxAdapter(child: _ListsPreview(handle: h)),
                  SliverToBoxAdapter(
                    child: _FeedSection(handle: h, actor: actor, isOwn: isOwn),
                  ),
                ] else if (h != null && _tabController.index == 1) ...[
                  SliverToBoxAdapter(child: _ProfilePhotosTab(handle: h)),
                ] else if (h != null && _tabController.index == 2) ...[
                  SliverToBoxAdapter(
                    child: _ProfileReviewsTab(handle: h, actor: actor),
                  ),
                ],

                // Bottom padding -- inside the shell's `extendBody` Scaffold the
                // bottom inset is the nav bar's full height, which overlaps the page.
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: MediaQuery.paddingOf(context).bottom + 24,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _actionButtons(
    Actor actor,
    AppLocalizations l10n,
    _ProfilePalette palette,
  ) {
    if (isOwn) {
      return [
        HiikoHeaderIconButton(
          key: const Key('profile-settings-btn'),
          tooltip: l10n.settings,
          icon: Icons.settings_outlined,
          iconColor: palette.ink,
          backgroundColor: palette.elevated,
          onPressed: () => context.push('/settings'),
        ),
        HiikoHeaderIconButton(
          key: const Key('profile-share-btn'),
          tooltip: l10n.share_profile,
          icon: Icons.share_outlined,
          iconColor: palette.ink,
          backgroundColor: palette.elevated,
          onPressed: () => context.push('/profile/share'),
        ),
      ];
    }
    return const <Widget>[];
  }
}

// ---------------------------------------------------------------------------
// Hero card — avatar, name, handle, joined date, follow CTA, bio
// ---------------------------------------------------------------------------

class _ProfileHeroCard extends StatelessWidget {
  const _ProfileHeroCard({
    required this.actor,
    required this.isOwn,
    required this.handleDisplay,
  });

  final Actor actor;
  final bool isOwn;
  final String handleDisplay;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final palette = _ProfilePalette.of(context);
    final locale = Localizations.localeOf(context).toString();
    final joinedDate = DateFormat.yMMMM(locale).format(actor.created);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: palette.primary, width: 2),
              ),
              child: ActorAvatar.fromActor(actor: actor, radius: 34),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            actor.username,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            handleDisplay,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 13,
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: palette.elevated,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${l10n.joined} $joinedDate',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: HiikoTokens.fontFamily,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.primary,
                ),
              ),
            ),
          ),
          if (!isOwn) ...[
            const SizedBox(height: 14),
            _FollowButton(profileActorId: actor.id),
          ],
          const SizedBox(height: 12),
          Divider(height: 1, color: palette.border),
          _BioSection(summary: actor.summary, isOwn: isOwn),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// E10 TabBar — Ture · Poze · Recenzii
// ---------------------------------------------------------------------------

class _ProfileTabBar extends StatelessWidget {
  const _ProfileTabBar({
    required this.controller,
    required this.l10n,
  });

  final TabController controller;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final palette = _ProfilePalette.of(context);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: TabBar(
          key: const Key('profile-tabs'),
          controller: controller,
          indicatorColor: palette.primary,
          indicatorWeight: 2.5,
          dividerColor: Colors.transparent,
          labelColor: palette.primary,
          unselectedLabelColor: palette.textSecondary,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          labelStyle: const TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
          unselectedLabelStyle: const TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          tabs: [
            Tab(
              key: const Key('profile-tab-hikes'),
              child: Text(
                l10n.profile_tab_hikes,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
              ),
            ),
            Tab(
              key: const Key('profile-tab-photos'),
              child: Text(
                l10n.profile_tab_photos,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
              ),
            ),
            Tab(
              key: const Key('profile-tab-reviews'),
              child: Text(
                l10n.profile_tab_reviews,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tab 1 (Poze) — responsive 3-column grid of public photos
// ---------------------------------------------------------------------------

class _ProfilePhotosTab extends ConsumerWidget {
  const _ProfilePhotosTab({required this.handle});

  final String handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final palette = _ProfilePalette.of(context);
    final feedAsync = ref.watch(profileFeedProvider(handle));
    final serverUrl =
        ref.watch(authProvider).value?.serverUrl ?? kDefaultServerUrl;

    if (feedAsync.hasError && !ref.watch(onlineStatusProvider)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Text(
          l10n.offline_profile_body,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontFamily: HiikoTokens.fontFamily,
            color: palette.textSecondary,
          ),
        ),
      );
    }

    if (feedAsync.isLoading && !feedAsync.hasValue) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Skeletonizer(
          enabled: true,
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 6,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
            ),
            itemBuilder: (_, _) => Container(
              decoration: BoxDecoration(
                color: palette.elevated,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
      );
    }

    final feedState = feedAsync.value;
    final photos = feedState == null
        ? const <ProfilePhotoEntry>[]
        : collectProfilePublicPhotos(feedState, serverUrl: serverUrl);

    if (photos.isEmpty) {
      return _ProfileTabEmptyCard(
        cardKey: const Key('profile-photos-empty'),
        icon: Icons.photo_library_outlined,
        message: l10n.profile_photos_empty,
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: GridView.builder(
        key: const Key('profile-photos-grid'),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: photos.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 6,
          mainAxisSpacing: 6,
          childAspectRatio: 1.0,
        ),
        itemBuilder: (context, index) {
          final entry = photos[index];
          return ClipRRect(
            key: Key('profile-photo-tile-$index'),
            borderRadius: BorderRadius.circular(10),
            child: Material(
              color: palette.elevated,
              child: InkWell(
                onTap: entry.trailId.isEmpty
                    ? null
                    : () => context.push('/trail/${entry.trailId}'),
                child: debugProfilePhotoBuilder != null
                    ? debugProfilePhotoBuilder!(context, entry.url)
                    : HiikoPhoto.network(
                        entry.url,
                        fit: BoxFit.cover,
                        errorBuilder: (_) => Container(
                          color: palette.elevated,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.landscape_outlined,
                            color: palette.primary,
                            size: 24,
                          ),
                        ),
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tab 2 (Recenzii) — reviews & lists derived from loaded profile data
// ---------------------------------------------------------------------------

class _ProfileReviewsTab extends ConsumerWidget {
  const _ProfileReviewsTab({required this.handle, required this.actor});

  final String handle;
  final Actor actor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final palette = _ProfilePalette.of(context);
    final feedAsync = ref.watch(profileFeedProvider(handle));
    final listsAsync = ref.watch(profileListsProvider(handle));

    if ((feedAsync.hasError || listsAsync.hasError) &&
        !ref.watch(onlineStatusProvider) &&
        !feedAsync.hasValue &&
        !listsAsync.hasValue) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Text(
          l10n.offline_profile_body,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontFamily: HiikoTokens.fontFamily,
            color: palette.textSecondary,
          ),
        ),
      );
    }

    final isInitialLoading =
        (feedAsync.isLoading && !feedAsync.hasValue) ||
        (listsAsync.isLoading && !listsAsync.hasValue);
    if (isInitialLoading) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Skeletonizer(
          enabled: true,
          child: Column(
            children: List.generate(
              2,
              (_) => Container(
                height: 84,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.border),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final data = collectProfileReviews(
      feedState: feedAsync.value,
      listsState: listsAsync.value,
      actorId: actor.id,
    );

    if (data.isEmpty) {
      return _ProfileTabEmptyCard(
        cardKey: const Key('profile-reviews-empty'),
        icon: Icons.rate_review_outlined,
        message: l10n.profile_reviews_empty,
      );
    }

    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < data.reviews.length; i++) ...[
            _ProfileReviewCard(
              cardKey: Key('profile-review-card-$i'),
              entry: data.reviews[i],
              localeCode: localeCode,
            ),
            const SizedBox(height: 10),
          ],
          if (data.lists.isNotEmpty) ...[
            if (data.reviews.isNotEmpty) const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                l10n.list(2),
                style: TextStyle(
                  fontFamily: HiikoTokens.fontFamily,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
            ),
            for (var i = 0; i < data.lists.length; i++) ...[
              Container(
                key: Key('profile-review-list-$i'),
                margin: const EdgeInsets.only(bottom: 10),
                child: SizedBox(
                  height: 170,
                  child: ListCard(
                    list: data.lists[i],
                    mini: false,
                    onListSelect: () =>
                        context.push('/list/${data.lists[i].id}'),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ProfileReviewCard extends StatelessWidget {
  const _ProfileReviewCard({
    required this.cardKey,
    required this.entry,
    required this.localeCode,
  });

  final Key cardKey;
  final ProfileReviewEntry entry;
  final String localeCode;

  @override
  Widget build(BuildContext context) {
    final palette = _ProfilePalette.of(context);
    final rating = entry.comment.rating;

    return Material(
      key: cardKey,
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: entry.trailId.isEmpty
            ? null
            : () => context.push('/trail/${entry.trailId}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      entry.trailName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    timeago.format(entry.comment.created, locale: localeCode),
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 12,
                      color: palette.textMuted,
                    ),
                  ),
                ],
              ),
              if (rating != null && rating > 0) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var s = 1; s <= 5; s++)
                      Icon(
                        s <= rating
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        size: 16,
                        color: s <= rating ? palette.primary : palette.border,
                      ),
                    const SizedBox(width: 6),
                    Text(
                      '$rating/5',
                      style: HiikoTokens.numbers.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.primary,
                      ),
                    ),
                  ],
                ),
              ],
              if (entry.comment.text.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  entry.comment.text.trim(),
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 14,
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileTabEmptyCard extends StatelessWidget {
  const _ProfileTabEmptyCard({
    required this.cardKey,
    required this.icon,
    required this.message,
  });

  final Key cardKey;
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = _ProfilePalette.of(context);
    return Container(
      key: cardKey,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: palette.primary),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 14,
              color: palette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bio section — show more / show less expand/collapse
// ---------------------------------------------------------------------------

class _BioSection extends StatefulWidget {
  final String? summary;
  final bool isOwn;

  const _BioSection({required this.summary, required this.isOwn});

  @override
  State<_BioSection> createState() => _BioSectionState();
}

class _BioSectionState extends State<_BioSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = _ProfilePalette.of(context);
    final summary = widget.summary;
    if (summary == null || summary.isEmpty) {
      final l10n = AppLocalizations.of(context)!;
      // Styled like _FeedEmptyState; your own profile gets a way to fill it.
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.no_bio_yet,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: palette.textMuted,
              ),
            ),
            if (widget.isOwn) ...[
              const SizedBox(height: 10),
              HiikoButton(
                primary: false,
                onPressed: () => context.push('/settings/account'),
                child: Flexible(
                  child: Text(
                    l10n.add_bio,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    const bioMaxLength = 150;
    final preview = formatHtmlAsTextPreview(summary, bioMaxLength);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (preview.truncated && !_expanded)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '${preview.text}…',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: palette.ink,
                ),
              ),
            )
          else
            Html(data: summary),
          if (preview.truncated)
            TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(
                _expanded
                    ? AppLocalizations.of(context)!.show_less
                    : AppLocalizations.of(context)!.show_more,
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Lists preview — horizontal scroll of ListCards
// ---------------------------------------------------------------------------

class _ListsPreview extends ConsumerWidget {
  final String handle;

  const _ListsPreview({required this.handle});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listsAsync = ref.watch(profileListsProvider(handle));
    final palette = _ProfilePalette.of(context);

    // Lists are network-only and already hide themselves when empty, so
    // offline they hide too rather than surfacing a raw error block.
    if (listsAsync.hasError && !ref.watch(onlineStatusProvider)) {
      return const SizedBox.shrink();
    }

    return AsyncLoader<ProfileListsState>(
      asyncValue: listsAsync,
      mockData: ProfileListsState.mock(),
      builder: (state) {
        final lists = state.lists;
        if (lists.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppLocalizations.of(context)!.list(2),
                style: TextStyle(
                  fontFamily: HiikoTokens.fontFamily,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 170,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: lists.length,
                  separatorBuilder: (context, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) => ListCard(
                    list: lists[index],
                    mini: true,
                    onListSelect: () =>
                        context.push('/list/${lists[index].id}'),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Feed section — skeleton on initial load, list of FeedItemCards when ready
// ---------------------------------------------------------------------------

class _FeedSection extends ConsumerWidget {
  final String handle;
  final Actor actor;
  final bool isOwn;

  const _FeedSection({
    required this.handle,
    required this.actor,
    required this.isOwn,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feedAsync = ref.watch(profileFeedProvider(handle));
    final palette = _ProfilePalette.of(context);

    // The feed is network-only. Offline, keep the heading and say why it's
    // missing — silently dropping it makes the profile look empty rather than
    // degraded — but never surface the raw error block.
    if (feedAsync.hasError && !ref.watch(onlineStatusProvider)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _FeedHeading(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(
              AppLocalizations.of(context)!.offline_profile_body,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: palette.textSecondary,
              ),
            ),
          ),
        ],
      );
    }

    return AsyncLoader<ProfileFeedState>(
      asyncValue: feedAsync,
      mockData: ProfileFeedState.mock(),
      builder: (state) {
        final loading = feedAsync.isLoading;
        if (state.items.isEmpty && !loading) {
          return _FeedEmptyState(
            isOwn: isOwn,
            username: actor.preferredUsername,
          );
        }
        // An already-empty feed being pull-to-refreshed hands us its previous
        // (empty) value while loading; show the skeleton items instead, so a
        // refresh looks like the first load and never flashes the empty state.
        final items = state.items.isEmpty
            ? ProfileFeedState.mock().items
            : state.items;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _FeedHeading(),
            ...items.map(
              (item) => FeedItemCard(item: item, profileActor: actor),
            ),
            // Gated on the fetch actually being in flight, never on `hasMore`
            // alone -- the spinner's ticker schedules a frame every vsync for
            // as long as it is mounted, and this sliver builds eagerly, so a
            // `hasMore` gate kept an idle screen rendering forever.
            //
            // Not `feedAsync.isLoading` either: `loadNextPage` deliberately
            // stays in AsyncData for the whole fetch, so that flag is false
            // throughout and the spinner would never appear at all.
            if (state.isLoadingMore)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        );
      },
    );
  }
}

class _FeedHeading extends StatelessWidget {
  const _FeedHeading();

  @override
  Widget build(BuildContext context) {
    final palette = _ProfilePalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Text(
        AppLocalizations.of(context)!.feed,
        style: TextStyle(
          fontFamily: HiikoTokens.fontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
      ),
    );
  }
}

/// Shown under the Feed heading once the feed has loaded with zero items.
///
/// Mirrors the web profile (profile/[handle]/+page.svelte): another user's
/// profile says they have no activity yet, while your own profile gets a
/// New Trail call to action, since that is the one thing that fills it. The
/// button goes where the bottom-bar FAB goes, so both behave identically.
class _FeedEmptyState extends StatelessWidget {
  final bool isOwn;
  final String username;

  const _FeedEmptyState({required this.isOwn, required this.username});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final palette = _ProfilePalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _FeedHeading(),
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isOwn
                    ? l10n.profile_feed_empty_own
                    : l10n.profile_feed_empty_other(username),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: palette.textSecondary,
                ),
              ),
              if (isOwn) ...[
                const SizedBox(height: 12),
                HiikoButton(
                  primary: false,
                  onPressed: () => context.pushReplacement('/trail/create'),
                  child: Flexible(
                    child: Text(
                      l10n.new_trail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Stats row — follower/following counts
// ---------------------------------------------------------------------------

class _StatsRow extends StatelessWidget {
  final Actor actor;
  final String? handle;
  const _StatsRow({required this.actor, required this.handle});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: _CountCard(
              icon: FontAwesomeIcons.userGroup,
              label: l.followers,
              count: actor.followerCount,
              onTap: handle != null
                  ? () => context.push('/profile/$handle/followers')
                  : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _CountCard(
              icon: FontAwesomeIcons.userCheck,
              label: l.following,
              count: actor.followingCount,
              onTap: handle != null
                  ? () => context.push('/profile/$handle/following')
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Counts row — trail count card + list count card
// ---------------------------------------------------------------------------

class _CountsRow extends ConsumerWidget {
  final String actorId;
  final String handle;
  const _CountsRow({required this.handle, required this.actorId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final counts = ref.watch(profileCountsProvider(actorId)).value;
    // Counts are network-only. Offline they never resolve, so surface a dash
    // instead of a skeleton that would shimmer indefinitely.
    final unavailable = !ref.watch(onlineStatusProvider) && counts == null;

    // The trail card is the one count this device can still answer while
    // offline: unsynced captures plus downloaded trails, i.e. exactly what
    // `/profile/<handle>/trails` renders offline. Null for another hiker's
    // handle, which keeps the dash. Labelled so the number is not mistaken
    // for the (larger) server-side total.
    final localTrailCount = unavailable
        ? ref.watch(profileLocalTrailCountProvider(handle))
        : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: _CountCard(
              icon: FontAwesomeIcons.route,
              label: localTrailCount != null
                  ? l10n.trails_on_device
                  : l10n.trail(2),
              count: localTrailCount ?? counts?.trailCount,
              unavailable: unavailable && localTrailCount == null,
              onTap: () => context.push('/profile/$handle/trails'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _CountCard(
              icon: FontAwesomeIcons.layerGroup,
              label: l10n.list(2),
              count: counts?.listCount,
              unavailable: unavailable,
              onTap: () => context.push('/profile/$handle/lists'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CountCard extends StatelessWidget {
  final FaIconData icon;
  final String label;
  final int? count;
  final VoidCallback? onTap;

  /// When true the count is known to be unobtainable (offline) rather than
  /// merely in flight, so render a placeholder instead of a skeleton.
  final bool unavailable;

  const _CountCard({
    required this.icon,
    required this.label,
    required this.count,
    required this.onTap,
    this.unavailable = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _ProfilePalette.of(context);
    return Card(
      color: palette.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: palette.elevated,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: FaIcon(icon, size: 14, color: palette.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                    Skeletonizer(
                      enabled: count == null && !unavailable,
                      child: Text(
                        count == null && unavailable ? '—' : '${count ?? 0}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HiikoTokens.numbers.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: palette.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Follow button — drives followProvider for remote profiles
// ---------------------------------------------------------------------------

class _FollowButton extends ConsumerWidget {
  final String profileActorId;

  const _FollowButton({required this.profileActorId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSignedIn = ref.watch(authProvider).value != null;
    if (!isSignedIn) {
      return HiikoButton(
        primary: true,
        onPressed: () async {
          final signedIn = await ref.read(accountGateProvider)(
            context,
            ref,
            AccountReason.follow,
          );
          if (!signedIn || !context.mounted) return;
          await ref.read(followProvider(profileActorId).notifier).toggle();
        },
        child: Flexible(
          child: Text(
            AppLocalizations.of(context)!.follow,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }

    final followAsync = ref.watch(followProvider(profileActorId));

    return followAsync.when(
      data: (followState) {
        return HiikoButton(
          primary: !followState.isFollowing,
          secondary: followState.isFollowing,
          loading: followState.isLoading,
          onPressed: followState.isLoading
              ? () {}
              : () async {
                  if (ref.read(pendingConsentsProvider).isNotEmpty) {
                    final allowed = await ref.read(accountGateProvider)(
                      context,
                      ref,
                      AccountReason.follow,
                    );
                    if (!allowed || !context.mounted) return;
                  }
                  await ref
                      .read(followProvider(profileActorId).notifier)
                      .toggle();
                },
          child: Flexible(
            child: Text(
              followState.isFollowing
                  ? AppLocalizations.of(context)!.following
                  : AppLocalizations.of(context)!.follow,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
      },
      loading: () =>
          HiikoButton(primary: true, disabled: true, loading: true),
      error: (err, _) => const SizedBox.shrink(),
    );
  }
}
