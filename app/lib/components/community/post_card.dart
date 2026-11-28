import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:hiiko/components/base/actor_avatar.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/components/base/hiiko_photo.dart';
import 'package:hiiko/components/community/bravo_pill.dart';
import 'package:hiiko/components/community/moderation_sheets.dart';
import 'package:hiiko/components/community/track_inset_painter.dart';
import 'package:hiiko/components/saved/save_trail_sheet.dart';
import 'package:hiiko/components/trail/page/trail_stats_row.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/community_feed_providers.dart';
import 'package:hiiko/provider/community/moderation_provider.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';

bool _timeagoRoRegistered = false;

void _ensureTimeagoLocales() {
  if (_timeagoRoRegistered) return;
  timeago.setLocaleMessages('ro', timeago.RoMessages());
  _timeagoRoRegistered = true;
}

/// Community feed card for a trail, summit log, or list post.
class PostCard extends ConsumerStatefulWidget {
  const PostCard({
    super.key,
    required this.post,
    this.massifName,
    this.photoBuilder,
    this.onBravoChanged,
    this.onReported,
    this.onBlockedAuthor,
  });

  final CommunityPost post;

  /// Optional massif override; if omitted, falls back to
  /// [communityMassifNameProvider] and then `post.location`.
  final String? massifName;

  /// Optional custom photo widget builder (used by tests to avoid network I/O).
  final Widget Function(BuildContext context, String url)? photoBuilder;

  final void Function(bool liked, int count)? onBravoChanged;
  final VoidCallback? onReported;
  final VoidCallback? onBlockedAuthor;

  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<PostCard> {
  int _photoIndex = 0;

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id) {
      _photoIndex = 0;
    }
  }

  String _safeUnit() {
    try {
      return ref.watch(unitProvider);
    } catch (_) {
      return 'metric';
    }
  }

  List<String> get _displayPhotos {
    if (widget.post.photos.isNotEmpty) return widget.post.photos;
    final thumb = widget.post.thumbnail;
    if (thumb != null && thumb.isNotEmpty) return [thumb];
    return const [];
  }

  void _openPostTarget(BuildContext context) {
    final post = widget.post;
    if (post.kind == CommunityPostKind.list) {
      context.push('/list/${post.id}');
      return;
    }
    final trailId = post.trailId;
    if (trailId != null && trailId.isNotEmpty) {
      context.push('/trail/$trailId');
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureTimeagoLocales();

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final surfaceColor = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final post = widget.post;
    final unit = _safeUnit();

    final polyline = post.polyline ?? '';
    final isRealHike =
        post.completed || post.kind == CommunityPostKind.summitLog;
    final peak =
        (post.kind != CommunityPostKind.list &&
            isRealHike &&
            polyline.isNotEmpty)
        ? ref.watch(trailPeakHeadlineProvider(polyline)).asData?.value
        : null;

    final String headline;
    if (post.kind == CommunityPostKind.list) {
      headline = l10n.community_post_list(post.authorName, post.title);
    } else if (peak != null && peak.name.isNotEmpty) {
      headline = l10n.community_post_summit(post.authorName, peak.name);
    } else if (isRealHike) {
      headline = l10n.community_post_hiked(post.authorName, post.title);
    } else {
      headline = l10n.community_post_added(post.authorName, post.title);
    }

    final localeCode = Localizations.localeOf(context).languageCode;
    final relativeTime = timeago.format(post.created, locale: localeCode);
    final resolvedMassif =
        widget.massifName ??
        (polyline.isNotEmpty
            ? ref.watch(communityMassifNameProvider(polyline)).asData?.value
            : null) ??
        post.location;
    final subline =
        (resolvedMassif != null && resolvedMassif.trim().isNotEmpty)
        ? '$relativeTime · ${resolvedMassif.trim()}'
        : relativeTime;

    final photos = _displayPhotos;
    final decodedTrack = decodeTrackPolylineSafely(post.polyline);
    final hasStats =
        (post.distanceM != null && post.distanceM! > 0) ||
        (post.gainM != null && post.gainM! > 0) ||
        (post.durationS != null && post.durationS! > 0);
    final trailId = post.trailId;
    final hasTrailActions = trailId != null && trailId.isNotEmpty;
    final commentCount = hasTrailActions
        ? (ref.watch(commentCountProvider(trailId)).asData?.value ?? 0)
        : 0;
    final currentUser = ref.watch(authProvider).value;
    final isOwnPost =
        currentUser != null &&
        post.authorId != null &&
        post.authorId == currentUser.actorId;
    final authorDisplayLabel =
        (post.authorHandle != null && post.authorHandle!.trim().isNotEmpty)
        ? '@${post.authorHandle!.trim()}'
        : post.authorName.trim();

    void openModerationMenu() {
      showModerationActionsSheet(
        context: context,
        ref: ref,
        targetType: ContentReportTargetType.fromPostKind(post.kind),
        targetId: post.id,
        authorId: post.authorId,
        authorLabel: authorDisplayLabel,
        onReported: widget.onReported,
        onBlockedAuthor: widget.onBlockedAuthor,
      );
    }

    return GestureDetector(
      onLongPress: isOwnPost ? null : openModerationMenu,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderColor),
        ),
        child: SoftCard(
          onTap: () => _openPostTarget(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: 42 px avatar + headline + subline + moderation menu
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  GestureDetector(
                    key: ValueKey('post-author-avatar-${post.id}'),
                    onTap:
                        (post.authorHandle != null &&
                            post.authorHandle!.isNotEmpty)
                        ? () => context.push('/profile/${post.authorHandle}')
                        : null,
                    child: ActorAvatar(
                      actorId: post.authorId,
                      imageUrl: post.authorAvatar,
                      nameSeed: post.authorHandle ?? post.authorName,
                      radius: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headline,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            fontWeight: FontWeight.w700,
                            color: inkColor,
                            height: 1.25,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subline,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            color: secondaryColor,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (!isOwnPost)
                    IconButton(
                      key: ValueKey('post-more-btn-${post.id}'),
                      icon: Icon(Icons.more_horiz, color: secondaryColor),
                      tooltip: l10n.moderation_more_actions,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: openModerationMenu,
                    ),
                ],
              ),

          // Photo block: 230 px height, radius 18, swipeable carousel + track inset
          if (photos.isNotEmpty) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                height: 230,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (photos.length == 1)
                      _buildPhoto(context, photos.first)
                    else
                      PageView.builder(
                        itemCount: photos.length,
                        onPageChanged: (index) {
                          if (_photoIndex != index) {
                            setState(() => _photoIndex = index);
                          }
                        },
                        itemBuilder: (context, index) =>
                            _buildPhoto(context, photos[index]),
                      ),
                    if (photos.length > 1)
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.62),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${_photoIndex + 1} / ${photos.length}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    if (decodedTrack.length >= 2)
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: TrackInset(points: decodedTrack),
                      ),
                  ],
                ),
              ),
            ),
          ],

          // Stats row (Cross-wave Rule 5: community_stat_distance/ascent/time)
          if (hasStats) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _StatColumn(
                    label: l10n.community_stat_distance,
                    value: formatDistance(post.distanceM, unit: unit),
                  ),
                ),
                Expanded(
                  child: _StatColumn(
                    label: l10n.community_stat_ascent,
                    value: formatElevation(post.gainM, unit: unit),
                  ),
                ),
                Expanded(
                  child: _StatColumn(
                    label: l10n.community_stat_time,
                    value: TrailStatsRow.formatEstimatedDuration(
                      post.durationS,
                    ),
                  ),
                ),
              ],
            ),
          ],

          // Description / note text (up to 4 lines)
          if (post.text != null && post.text!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              post.text!.trim(),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: inkColor,
                height: 1.35,
              ),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ],

          // Action row
          if (hasTrailActions) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (post.kind == CommunityPostKind.trail)
                  BravoPill(
                    post: post,
                    onChanged: widget.onBravoChanged,
                  ),
                _ActionChipButton(
                  icon: Icons.chat_bubble_outline,
                  label: l10n.community_comments(commentCount),
                  onTap: () =>
                      context.push('/trail/$trailId?section=comments'),
                ),
                _ActionChipButton(
                  icon: Icons.bookmark_add_outlined,
                  label: l10n.community_want_too,
                  onTap: () => showSaveTrailSheet(
                    context,
                    ref,
                    trailId: trailId,
                    trailName: post.title,
                    preselectDownload: true,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      ),
      ),
    );
  }

  Widget _buildPhoto(BuildContext context, String url) {
    final customBuilder = widget.photoBuilder;
    if (customBuilder != null) {
      return customBuilder(context, url);
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return HiikoPhoto.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (context) => Container(
        color: isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage,
        alignment: Alignment.center,
        child: Icon(
          Icons.terrain_outlined,
          size: 36,
          color: isDark
              ? HiikoTokens.darkTextSecondary
              : HiikoTokens.textSecondary,
        ),
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            fontFamily: HiikoTokens.fontFamily,
            color: isDark
                ? HiikoTokens.darkTextSecondary
                : HiikoTokens.textSecondary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: HiikoTokens.numbers.merge(
            theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: isDark ? HiikoTokens.darkInk : HiikoTokens.ink,
            ),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _ActionChipButton extends StatelessWidget {
  const _ActionChipButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage;
    final fg = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
