import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:hiiko/components/base/actor_avatar.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/components/base/hiiko_photo.dart';
import 'package:hiiko/components/community/moderation_sheets.dart';
import 'package:hiiko/components/community/reel_overlay_widgets.dart';
import 'package:hiiko/components/community/reel_route_sheet.dart';
import 'package:hiiko/components/navigation/activity_type_sheet.dart'
    show activityTypeIcon, activityTypeLabel;
import 'package:hiiko/components/trail/trail_photo_placeholder.dart'
    show isPlaceholderPhotoName;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/community_reel_item.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/format.dart';

bool _reelTimeagoRoRegistered = false;

void _ensureReelTimeagoLocales() {
  if (_reelTimeagoRoRegistered) return;
  timeago.setLocaleMessages('ro', timeago.RoMessages());
  _reelTimeagoRoRegistered = true;
}

/// Full-bleed vertical community Reel slide (`E7`).
///
/// Renders full-bleed photo (or forest gradient + trail silhouette fallback),
/// high-contrast bottom scrim, author & caption metadata, white `"Vezi traseul"`
/// CTA pill with trail name & duration, and right-hand vertical action rail
/// (like + share) with `>= 48x48` tap targets.
class ReelPage extends ConsumerWidget {
  const ReelPage({
    super.key,
    required this.item,
    this.photoBuilder,
    this.onLikeTap,
    this.onShareTap,
    this.onSeeTrail,
    this.onStartTrail,
    this.onOpenTrailPage,
    this.onAuthorTap,
    this.onReported,
    this.onBlockedAuthor,
  });

  final CommunityReelItem item;

  /// Optional custom photo widget builder (used by tests to avoid network I/O).
  final Widget Function(BuildContext context, String url)? photoBuilder;

  final VoidCallback? onLikeTap;
  final VoidCallback? onShareTap;
  final VoidCallback? onSeeTrail;
  final VoidCallback? onStartTrail;
  final VoidCallback? onOpenTrailPage;
  final VoidCallback? onAuthorTap;
  final VoidCallback? onReported;
  final VoidCallback? onBlockedAuthor;

  void _openModerationMenu(
    BuildContext context,
    WidgetRef ref,
    String authorDisplayLabel,
  ) {
    showModerationActionsSheet(
      context: context,
      ref: ref,
      targetType: item.moderationTargetType,
      targetId: item.moderationTargetId,
      authorId: item.authorId,
      authorLabel: authorDisplayLabel,
      onReported: onReported,
      onBlockedAuthor: onBlockedAuthor,
    );
  }

  void _handleShare() {
    if (onShareTap != null) {
      onShareTap!();
      return;
    }
    final trailId = item.trailId;
    final urlPart = (trailId != null && trailId.isNotEmpty)
        ? '\n$kDefaultServerUrl/trail/$trailId'
        : '';
    final title = item.trailName.trim().isNotEmpty
        ? item.trailName.trim()
        : item.authorName.trim();
    SharePlus.instance.share(ShareParams(text: '$title$urlPart'));
  }

  void _handleSeeTrail(BuildContext context) {
    if (onSeeTrail != null) {
      onSeeTrail!();
      return;
    }
    showReelRouteSheet(
      context: context,
      item: item,
      onStartTrail: onStartTrail,
      onOpenTrailPage: onOpenTrailPage,
    );
  }

  void _handleAuthorTap(BuildContext context) {
    if (onAuthorTap != null) {
      onAuthorTap!();
      return;
    }
    final handle = item.authorHandle?.trim();
    if (handle != null && handle.isNotEmpty) {
      GoRouter.maybeOf(context)?.push('/profile/$handle');
    }
  }

  Widget _buildBackground(BuildContext context) {
    final url = item.photoUrl?.trim();
    if (url != null && url.isNotEmpty && !isPlaceholderPhotoName(url)) {
      final custom = photoBuilder;
      if (custom != null) {
        return custom(context, url);
      }
      return HiikoPhoto.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_) => ReelFallbackBackdrop(polyline: item.polyline),
      );
    }
    return ReelFallbackBackdrop(polyline: item.polyline);
  }

  String _trailSummaryLabel() {
    final name = item.trailName.trim();
    final duration = (item.durationS != null && item.durationS! > 0)
        ? formatDurationSeconds(item.durationS)
        : '';
    if (name.isNotEmpty && duration.isNotEmpty) {
      return '$name · $duration';
    }
    if (name.isNotEmpty) return name;
    return duration;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _ensureReelTimeagoLocales();
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final topInset = MediaQuery.paddingOf(context).top;

    final currentUser = ref.watch(authProvider).value;
    final isOwnPost =
        currentUser != null &&
        item.authorId != null &&
        item.authorId == currentUser.actorId;

    final trimmedHandle = item.authorHandle?.trim() ?? '';
    final trimmedName = item.authorName.trim();
    final authorDisplayLabel = trimmedHandle.isNotEmpty
        ? '@$trimmedHandle'
        : trimmedName;

    final localeCode = Localizations.localeOf(context).languageCode;
    final relativeTime = timeago.format(item.created, locale: localeCode);
    final canTapAuthor = onAuthorTap != null || trimmedHandle.isNotEmpty;
    final normalizedActivityType = item.activityType.trim().toLowerCase();
    final showActivityPill =
        normalizedActivityType == 'ski_touring' ||
        normalizedActivityType == 'resort_ski' ||
        normalizedActivityType == 'snowshoe';
    final trailSummary = _trailSummaryLabel();

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: isOwnPost
          ? null
          : () => _openModerationMenu(context, ref, authorDisplayLabel),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Full-bleed photo or gradient + trail silhouette fallback
          Positioned.fill(child: _buildBackground(context)),

          // Top black gradient for floating tabs & status bar legibility
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 132,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.48),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Bottom dark scrim for AAA legibility over bright mountain photos
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 320,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.35, 1.0],
                    colors: [
                      Colors.transparent,
                      HiikoTokens.darkBackground.withValues(alpha: 0.50),
                      HiikoTokens.darkBackground.withValues(alpha: 0.88),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Photo slide badge when a summit log has multiple photos
          if (item.photoCount > 1)
            Positioned(
              top: topInset + 56,
              right: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: HiikoTokens.darkBackground.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                ),
                child: Text(
                  '${item.photoIndex + 1} / ${item.photoCount}',
                  style: HiikoTokens.numbers.merge(
                    theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),

          // Bottom metadata + CTA + right-hand action column (cleared above nav pill)
          Positioned(
            left: 16,
            right: 8,
            bottom: navClearance(context) + 4,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Left metadata & primary CTA
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Author avatar + author · relative time
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: ValueKey('reel-author-${item.id}'),
                            onTap: canTapAuthor
                                ? () => _handleAuthorTap(context)
                                : null,
                            borderRadius: BorderRadius.circular(24),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(1.5),
                                    decoration: const BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                    ),
                                    child: ActorAvatar(
                                      actorId: item.authorId,
                                      imageUrl: item.authorAvatar,
                                      nameSeed:
                                          item.authorHandle ?? item.authorName,
                                      radius: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    flex: 2,
                                    child: Text(
                                      authorDisplayLabel,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontFamily: HiikoTokens.fontFamily,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      '· $relativeTime',
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        fontFamily: HiikoTokens.fontFamily,
                                        color: Colors.white.withValues(
                                          alpha: 0.80,
                                        ),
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

                        // Subtle hiiko activity pill for non-hike reels
                        if (showActivityPill) ...[
                          const SizedBox(height: 2),
                          Container(
                            key: const Key('reel-activity-pill'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: HiikoTokens.mint,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: HiikoTokens.forest.withValues(
                                  alpha: 0.25,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  activityTypeIcon(normalizedActivityType),
                                  size: 14,
                                  color: HiikoTokens.forest,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    activityTypeLabel(
                                      l10n,
                                      normalizedActivityType,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontWeight: FontWeight.w700,
                                      color: HiikoTokens.forest,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        // Short caption (15 px white)
                        if (item.text != null &&
                            item.text!.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            item.text!.trim(),
                            style: const TextStyle(
                              fontFamily: HiikoTokens.fontFamily,
                              fontSize: 15,
                              color: Colors.white,
                              height: 1.35,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],

                        const SizedBox(height: 12),

                        // White "Vezi traseul" pill + trail name & duration in white 13
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final seeTrailBtn = FilledButton(
                              key: const Key('reel-see-trail-btn'),
                              style: FilledButton.styleFrom(
                                backgroundColor: HiikoTokens.surface,
                                foregroundColor: HiikoTokens.ink,
                                minimumSize: const Size(48, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                shape: const StadiumBorder(),
                              ),
                              onPressed: () => _handleSeeTrail(context),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.trending_up,
                                    size: 18,
                                    color: HiikoTokens.ink,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      l10n.community_reel_see_trail,
                                      style: const TextStyle(
                                        fontFamily: HiikoTokens.fontFamily,
                                        fontWeight: FontWeight.w700,
                                        color: HiikoTokens.ink,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            );
                            if (trailSummary.isEmpty) {
                              return seeTrailBtn;
                            }
                            final summaryText = Text(
                              trailSummary,
                              key: const Key('reel-trail-summary'),
                              style: HiikoTokens.numbers.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withValues(alpha: 0.92),
                                shadows: const [
                                  Shadow(
                                    color: Colors.black54,
                                    blurRadius: 4,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            );
                            if (constraints.maxWidth < 240) {
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  seeTrailBtn,
                                  const SizedBox(height: 6),
                                  summaryText,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Flexible(child: seeTrailBtn),
                                const SizedBox(width: 10),
                                Expanded(child: summaryText),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // Right-hand vertical action rail: ONLY Like + Send
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ReelActionButton(
                      buttonKey: const Key('reel-like-btn'),
                      tooltip: l10n.community_reel_like_tooltip,
                      icon: item.likedByMe
                          ? Icons.favorite
                          : Icons.favorite_border,
                      iconColor: item.likedByMe
                          ? HiikoTokens.record
                          : Colors.white,
                      countLabel: '${item.likeCount}',
                      animateIcon: !disableAnimations,
                      onPressed: onLikeTap,
                    ),
                    const SizedBox(height: 8),
                    ReelActionButton(
                      buttonKey: const Key('reel-share-btn'),
                      tooltip: l10n.community_reel_share,
                      icon: Icons.send_outlined,
                      iconColor: Colors.white,
                      countLabel: l10n.community_reel_send_label,
                      onPressed: _handleShare,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
