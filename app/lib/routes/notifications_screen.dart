import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:hiiko/components/base/actor_avatar.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/app_notification.dart';
import 'package:hiiko/provider/notifications/notification_providers.dart';
import 'package:hiiko/provider/paged_load_more.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/timeago_ro.dart';

void _ensureTimeagoLocales() => registerHiikoRoTimeago();

/// Time-range buckets used to group activity notifications on [NotificationsScreen].
enum NotificationDateBucket { today, thisWeek, earlier }

/// A single non-empty grouped section of [AppNotification] rows.
@immutable
class NotificationDateSection {
  const NotificationDateSection({
    required this.bucket,
    required this.items,
  });

  final NotificationDateBucket bucket;
  final List<AppNotification> items;
}

/// Classifies [created] into `Astăzi` ([NotificationDateBucket.today]),
/// `Săptămâna aceasta` ([NotificationDateBucket.thisWeek] — 1..6 days ago),
/// or `Mai devreme` ([NotificationDateBucket.earlier] — 7+ days ago) relative
/// to local midnight of [now].
NotificationDateBucket classifyNotificationDate(
  DateTime created, {
  DateTime? now,
}) {
  final refLocal = (now ?? DateTime.now()).toLocal();
  final createdLocal = created.toLocal();
  final startOfToday = DateTime(refLocal.year, refLocal.month, refLocal.day);
  if (!createdLocal.isBefore(startOfToday)) {
    return NotificationDateBucket.today;
  }
  final startOfWeek = startOfToday.subtract(const Duration(days: 6));
  if (!createdLocal.isBefore(startOfWeek)) {
    return NotificationDateBucket.thisWeek;
  }
  return NotificationDateBucket.earlier;
}

/// Groups [items] into ordered non-empty date sections (`today`, `thisWeek`,
/// `earlier`) preserving original relative order within each section.
List<NotificationDateSection> groupNotificationsByDate(
  List<AppNotification> items, {
  DateTime? now,
}) {
  final today = <AppNotification>[];
  final thisWeek = <AppNotification>[];
  final earlier = <AppNotification>[];

  for (final item in items) {
    switch (classifyNotificationDate(item.created, now: now)) {
      case NotificationDateBucket.today:
        today.add(item);
      case NotificationDateBucket.thisWeek:
        thisWeek.add(item);
      case NotificationDateBucket.earlier:
        earlier.add(item);
    }
  }

  return <NotificationDateSection>[
    if (today.isNotEmpty)
      NotificationDateSection(
        bucket: NotificationDateBucket.today,
        items: List<AppNotification>.unmodifiable(today),
      ),
    if (thisWeek.isNotEmpty)
      NotificationDateSection(
        bucket: NotificationDateBucket.thisWeek,
        items: List<AppNotification>.unmodifiable(thisWeek),
      ),
    if (earlier.isNotEmpty)
      NotificationDateSection(
        bucket: NotificationDateBucket.earlier,
        items: List<AppNotification>.unmodifiable(earlier),
      ),
  ];
}

class _NotificationsPalette {
  const _NotificationsPalette._({
    required this.canvas,
    required this.surface,
    required this.unreadSurface,
    required this.border,
    required this.primary,
    required this.ink,
    required this.textSecondary,
    required this.textMuted,
  });

  factory _NotificationsPalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return const _NotificationsPalette._(
        canvas: HiikoTokens.darkBackground,
        surface: HiikoTokens.darkSurface,
        unreadSurface: HiikoTokens.darkSurfaceElevated,
        border: HiikoTokens.darkBorder,
        primary: HiikoTokens.darkPrimary,
        ink: HiikoTokens.darkInk,
        textSecondary: HiikoTokens.darkTextSecondary,
        textMuted: HiikoTokens.darkTextSecondary,
      );
    }
    return _NotificationsPalette._(
      canvas: HiikoTokens.sage,
      surface: HiikoTokens.surface,
      unreadSurface: HiikoTokens.mint.withValues(alpha: 0.45),
      border: HiikoTokens.border,
      primary: HiikoTokens.forest,
      ink: HiikoTokens.ink,
      textSecondary: HiikoTokens.textSecondary,
      textMuted: HiikoTokens.textMuted,
    );
  }

  final Color canvas;
  final Color surface;
  final Color unreadSurface;
  final Color border;
  final Color primary;
  final Color ink;
  final Color textSecondary;
  final Color textMuted;
}

/// Notifications inbox screen showing activity notifications grouped by
/// date (`Astăzi` / `Săptămâna aceasta` / `Mai devreme`), marking page 1
/// seen after the first frame loads items.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key, @visibleForTesting this.now});

  final DateTime Function()? now;

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  late final ScrollController _scrollController;
  bool _didScheduleMarkSeen = false;

  @override
  void initState() {
    super.initState();
    _ensureTimeagoLocales();
    _scrollController = ScrollController()..addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent - pos.pixels <= kPagedPrefetchExtent) {
      ref.read(notificationsProvider.notifier).loadMore();
    }
  }

  Future<void> _onRefresh() async {
    _didScheduleMarkSeen = false;
    await ref.read(notificationsProvider.notifier).refresh();
    if (!mounted) return;
    final current = ref.read(notificationsProvider).value;
    if (current != null && current.items.isNotEmpty) {
      _didScheduleMarkSeen = true;
      await ref.read(notificationsProvider.notifier).markFirstPageSeen();
    }
  }

  void _maybeScheduleMarkFirstPageSeen(NotificationsState data) {
    if (_didScheduleMarkSeen || data.items.isEmpty) return;
    _didScheduleMarkSeen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(notificationsProvider.notifier).markFirstPageSeen();
    });
  }

  String _sectionLabel(AppLocalizations l10n, NotificationDateBucket bucket) =>
      switch (bucket) {
        NotificationDateBucket.today => l10n.notifications_group_today,
        NotificationDateBucket.thisWeek => l10n.notifications_group_week,
        NotificationDateBucket.earlier => l10n.notifications_group_earlier,
      };

  Key _sectionKey(NotificationDateBucket bucket) => switch (bucket) {
    NotificationDateBucket.today => const Key('notifications-group-today'),
    NotificationDateBucket.thisWeek => const Key('notifications-group-week'),
    NotificationDateBucket.earlier => const Key('notifications-group-earlier'),
  };

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final palette = _NotificationsPalette.of(context);
    final notificationsAsync = ref.watch(notificationsProvider);
    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';

    final loaded = notificationsAsync.value;
    if (loaded != null) {
      _maybeScheduleMarkFirstPageSeen(loaded);
    }

    final headerHeight = math.max(
      40.0,
      MediaQuery.textScalerOf(context).scale(13.0) * 1.5 + 20.0,
    );

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: HiikoPageHeader(
        backgroundColor: palette.canvas,
        leading: HiikoHeaderIconButton(
          key: const Key('notifications-back-btn'),
          tooltip: l10n.trail_action_back,
          icon: Icons.arrow_back_rounded,
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            }
          },
        ),
        titleText: l10n.notifications_title,
      ),
      body: notificationsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => RefreshIndicator(
          color: palette.primary,
          onRefresh: _onRefresh,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.something_went_wrong,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: _onRefresh,
                          child: Text(l10n.offline_try_again),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        data: (data) {
          if (data.items.isEmpty) {
            return RefreshIndicator(
              color: palette.primary,
              onRefresh: _onRefresh,
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: constraints.maxWidth,
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 28,
                          ),
                          decoration: BoxDecoration(
                            color: palette.surface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: palette.border),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.notifications_none,
                                size: 44,
                                color: palette.primary,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                l10n.notifications_empty,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontFamily: HiikoTokens.fontFamily,
                                  color: palette.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          final sections = groupNotificationsByDate(
            data.items,
            now: widget.now?.call(),
          );
          final showLoadingMore = data.isLoadingMore;

          return RefreshIndicator(
            color: palette.primary,
            onRefresh: _onRefresh,
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                for (final section in sections)
                  SliverMainAxisGroup(
                    slivers: [
                      SliverPersistentHeader(
                        pinned: true,
                        delegate: _SectionHeaderDelegate(
                          height: headerHeight,
                          headerKey: _sectionKey(section.bucket),
                          title: _sectionLabel(l10n, section.bucket),
                          palette: palette,
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        sliver: SliverList.separated(
                          itemCount: section.items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (context, index) => _NotificationRow(
                            notification: section.items[index],
                            l10n: l10n,
                            localeCode: localeCode,
                            palette: palette,
                          ),
                        ),
                      ),
                    ],
                  ),
                if (showLoadingMore)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: MediaQuery.paddingOf(context).bottom + 16,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SectionHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _SectionHeaderDelegate({
    required this.height,
    required this.headerKey,
    required this.title,
    required this.palette,
  });

  final double height;
  final Key headerKey;
  final String title;
  final _NotificationsPalette palette;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      key: headerKey,
      color: palette.canvas,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
      alignment: Alignment.centerLeft,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: HiikoTokens.fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          color: palette.textSecondary,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _SectionHeaderDelegate oldDelegate) =>
      oldDelegate.height != height ||
      oldDelegate.title != title ||
      oldDelegate.palette.canvas != palette.canvas ||
      oldDelegate.palette.textSecondary != palette.textSecondary;
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({
    required this.notification,
    required this.l10n,
    required this.localeCode,
    required this.palette,
  });

  final AppNotification notification;
  final AppLocalizations l10n;
  final String localeCode;
  final _NotificationsPalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = notificationTarget(notification);
    final nameSeed = notification.authorHandle.isNotEmpty
        ? notification.authorHandle
        : notification.authorName;

    return Material(
      color: notification.seen ? palette.surface : palette.unreadSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: ActorAvatar(
          actorId: notification.authorId,
          imageUrl: notification.authorAvatar,
          nameSeed: nameSeed.isNotEmpty ? nameSeed : null,
          radius: 20,
        ),
        title: Text(
          notificationText(l10n, notification),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontFamily: HiikoTokens.fontFamily,
            fontWeight: notification.seen ? FontWeight.normal : FontWeight.bold,
            color: palette.ink,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            timeago.format(notification.created, locale: localeCode),
            style: theme.textTheme.labelSmall?.copyWith(
              fontFamily: HiikoTokens.fontFamily,
              color: palette.textMuted,
            ),
          ),
        ),
        trailing: notification.seen
            ? null
            : Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: palette.primary,
                  shape: BoxShape.circle,
                ),
              ),
        onTap: target == null ? null : () => context.push(target),
      ),
    );
  }
}
