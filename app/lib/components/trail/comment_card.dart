import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:hiiko/components/base/actor_avatar.dart';
import 'package:hiiko/components/community/moderation_sheets.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/moderation_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/timeago_ro.dart';

void _ensureTimeagoLocales() => registerHiikoRoTimeago();

/// Formats an [Actor]'s display name and `@handle[@domain]` without repeating
/// `preferredUsername` on both sides of `@`.
String formatActorHandle(Actor actor) {
  final preferred = actor.preferredUsername.trim();
  final domain = actor.domain?.trim() ?? '';
  if (preferred.isEmpty) return '';
  if (domain.isNotEmpty) return '@$preferred@$domain';
  return '@$preferred';
}

String formatActorDisplayHeader(Actor? actor) {
  if (actor == null) return '';
  final name = actor.username.trim();
  final handle = formatActorHandle(actor);
  if (name.isEmpty) return handle;
  if (handle.isEmpty) return name;
  return '$name ($handle)';
}

String _authorFirstNameOrHandle(Actor? author) {
  if (author == null) return '';
  final name = author.username.trim();
  if (name.isNotEmpty) {
    return name.split(RegExp(r'\s+')).first;
  }
  final preferred = author.preferredUsername.trim();
  if (preferred.isNotEmpty) {
    return preferred.startsWith('@') ? preferred.substring(1) : preferred;
  }
  return '';
}

final RegExp _htmlMarkupPattern = RegExp(r'<[a-zA-Z][^>]*>');

/// Reusable green outdoor pill indicating GPS/ascent verification (`I3-2`).
class VerifiedBadgePill extends StatelessWidget {
  final String label;

  const VerifiedBadgePill({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.statusSafe.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tokens.statusSafe.withValues(alpha: 0.45),
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified_rounded, size: 13, color: tokens.statusSafe),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: tokens.statusSafe,
                fontWeight: FontWeight.w700,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class CommentCard extends ConsumerWidget {
  final Comment comment;
  final VoidCallback? onViewVerifiedHike;

  const CommentCard({
    super.key,
    required this.comment,
    this.onViewVerifiedHike,
  });

  void _openVerifiedHikeSheet(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: tokens.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _VerifiedHikeSheet(comment: comment),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final moderation = ref.watch(moderationProvider);
    if (moderation.isAuthorBlocked(comment.author) ||
        moderation.isTargetHidden(
          ContentReportTargetType.comment,
          comment.id,
        )) {
      return const SizedBox.shrink();
    }

    _ensureTimeagoLocales();
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    final author = comment.expand?.author;
    final headerText = formatActorDisplayHeader(author);
    final currentUser = ref.watch(authProvider).value;
    final isOwnComment =
        currentUser != null && comment.author == currentUser.actorId;
    final authorDisplayLabel = author != null
        ? (formatActorHandle(author).isNotEmpty
              ? formatActorHandle(author)
              : author.username.trim())
        : '';

    void openModerationMenu() {
      showModerationActionsSheet(
        context: context,
        ref: ref,
        targetType: ContentReportTargetType.comment,
        targetId: comment.id,
        authorId: comment.author,
        authorLabel: authorDisplayLabel,
      );
    }

    final timeText =
        timeago.format(comment.created, locale: localeCode) +
        (comment.created != comment.updated ? ' (${l10n.edited})' : '');

    final parsedConditions = comment.conditions
        .map(TrailCondition.fromWire)
        .whereType<TrailCondition>()
        .toList(growable: false);

    final trimmedText = comment.text.trim();
    final isFederatedHtml =
        trimmedText.isNotEmpty && _htmlMarkupPattern.hasMatch(trimmedText);
    final hasRatio =
        comment.coverageRatio != null && comment.coverageRatio! > 0;
    final verifiedBadgeLabel = hasRatio
        ? l10n.verifiedReviewBadge(
            (comment.coverageRatio!.clamp(0.0, 1.0) * 100).round(),
          )
        : l10n.verifiedCompletionBadge;
    final hasVerifiedSummitLog =
        comment.verifiedSummitLogId != null &&
        comment.verifiedSummitLogId!.trim().isNotEmpty;
    final firstNameOrHandle = _authorFirstNameOrHandle(author);
    final viewHikeLabel = firstNameOrHandle.isNotEmpty
        ? l10n.review_view_author_hike(firstNameOrHandle)
        : l10n.review_verified_hike_title;

    return GestureDetector(
      onLongPress: isOwnComment ? null : openModerationMenu,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ActorAvatar.fromActor(actor: author, radius: 16),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (headerText.isNotEmpty)
                            Text(
                              headerText,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          Text(
                            timeText,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!isOwnComment)
                      IconButton(
                        key: ValueKey('comment-more-btn-${comment.id}'),
                        icon: Icon(
                          Icons.more_horiz,
                          size: 20,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        tooltip: l10n.moderation_more_actions,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: openModerationMenu,
                      ),
                  ],
                ),
                if ((comment.rating != null && comment.rating! > 0) ||
                    comment.gpsVerified) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (comment.rating != null && comment.rating! > 0)
                        Semantics(
                          label: l10n.reviews_stars_semantics(
                            '${comment.rating}',
                          ),
                          child: ExcludeSemantics(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 1; i <= 5; i++)
                                  Icon(
                                    i <= comment.rating!
                                        ? Icons.star_rounded
                                        : Icons.star_outline_rounded,
                                    size: 16,
                                    color: i <= comment.rating!
                                        ? tokens.actionPrimary
                                        : theme.colorScheme.outlineVariant,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      if (comment.gpsVerified)
                        VerifiedBadgePill(
                          key: const ValueKey('comment-verified-badge'),
                          label: verifiedBadgeLabel,
                        ),
                    ],
                  ),
                ],
                if (parsedConditions.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in parsedConditions)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            trailConditionLabel(l10n, c),
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                    ],
                  ),
                ],
                if (trimmedText.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  if (isFederatedHtml)
                    Html(
                      data: comment.text,
                      style: {
                        'body': Style(
                          padding: HtmlPaddings.zero,
                          margin: Margins.zero,
                        ),
                      },
                    )
                  else
                    Text(trimmedText, style: theme.textTheme.bodyMedium),
                ],
                if (hasVerifiedSummitLog) ...[
                  const SizedBox(height: 4),
                  TextButton(
                    key: ValueKey('comment-view-hike-${comment.id}'),
                    style: TextButton.styleFrom(
                      foregroundColor: tokens.actionPrimary,
                      minimumSize: const Size(48, 48),
                      tapTargetSize: MaterialTapTargetSize.padded,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                      alignment: AlignmentDirectional.centerStart,
                    ),
                    onPressed:
                        onViewVerifiedHike ??
                        () => _openVerifiedHikeSheet(context),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.route_rounded,
                          size: 16,
                          color: tokens.actionPrimary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            viewHikeLabel,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: tokens.actionPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VerifiedHikeSheet extends ConsumerWidget {
  const _VerifiedHikeSheet({required this.comment});

  final Comment comment;

  String _safeUnit(WidgetRef ref) {
    try {
      return ref.read(unitProvider);
    } catch (_) {
      return 'metric';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _ensureTimeagoLocales();
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'ro';
    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ro';

    final targetLogId = comment.verifiedSummitLogId?.trim() ?? '';
    final logs = ref.watch(summitLogListProvider(comment.trail)).value;
    SummitLog? matchedLog;
    if (logs != null && targetLogId.isNotEmpty) {
      for (final log in logs) {
        if (log.id == targetLogId) {
          matchedLog = log;
          break;
        }
      }
    }

    final displayAuthor = matchedLog?.expand?.author ?? comment.expand?.author;
    final authorHeader = formatActorDisplayHeader(displayAuthor);

    String dateLabel;
    final rawLogDate = matchedLog?.date.trim() ?? '';
    if (rawLogDate.isNotEmpty) {
      final parsedDate = DateTime.tryParse(rawLogDate);
      dateLabel = parsedDate != null
          ? dateFormatYMMMd(locale).format(parsedDate)
          : rawLogDate;
    } else {
      dateLabel = timeago.format(comment.created, locale: localeCode);
    }

    final coverageRatio = matchedLog?.coverageRatio ?? comment.coverageRatio;
    final hasCoverage = coverageRatio != null && coverageRatio > 0;
    final coveragePct = hasCoverage
        ? (coverageRatio.clamp(0.0, 1.0) * 100).round()
        : null;

    final unit = _safeUnit(ref);
    final metricPills = <String>[
      if (matchedLog?.distance != null && matchedLog!.distance! > 0)
        formatDistance(
          matchedLog.distance,
          unit: unit,
          fractionDigits: 1,
          locale: locale,
        ),
      if (matchedLog?.elevationGain != null && matchedLog!.elevationGain! > 0)
        '↑ ${formatElevation(matchedLog.elevationGain, unit: unit)}',
      if (matchedLog?.duration != null && matchedLog!.duration! > 0)
        formatElapsed(Duration(seconds: matchedLog.duration!.round())),
    ];

    final logNote = matchedLog?.text.trim() ?? '';

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.review_verified_hike_title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('verified-hike-sheet-close-btn'),
                  icon: Icon(Icons.close_rounded, color: tokens.inkSecondary),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                ActorAvatar.fromActor(actor: displayAuthor, radius: 18),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (authorHeader.isNotEmpty)
                        Text(
                          authorHeader,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      Text(
                        dateLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (coveragePct != null) ...[
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: VerifiedBadgePill(
                  key: const ValueKey('verified-hike-sheet-coverage'),
                  label: l10n.review_verified_hike_coverage(coveragePct),
                ),
              ),
            ],
            if (metricPills.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final metric in metricPills)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.hairlineBorder,
                          width: tokens.borderWidth,
                        ),
                      ),
                      child: Text(
                        metric,
                        style: tabularMetricStyle(
                          (theme.textTheme.labelMedium ?? const TextStyle())
                              .copyWith(
                                color: tokens.inkPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (logNote.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                logNote,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.inkPrimary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
