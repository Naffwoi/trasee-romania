import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/actions/guard_online.dart';
import 'package:hiiko/components/base/hiiko_photo.dart';
import 'package:hiiko/components/map/train_access_sheet.dart';
import 'package:hiiko/components/saved/save_trail_sheet.dart';
import 'package:hiiko/components/trail/active_hikers_badge.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/format.dart';

typedef SaveTrailSheetCallback =
    Future<void> Function(
      BuildContext context,
      WidgetRef ref, {
      required String trailId,
      required String trailName,
    });

typedef DownloadTrailCallback =
    Future<void> Function(
      BuildContext context,
      WidgetRef ref, {
      required TrailSearchResult trail,
    });

typedef TrainAccessSheetCallback =
    Future<void> Function(
      BuildContext context, {
      required String station,
      required double distanceM,
      required double stationLat,
      required double stationLon,
    });

class SelectedTrailMapCard extends ConsumerWidget {
  final TrailSearchResult trail;
  final VoidCallback onOpenDetail;
  final VoidCallback onDismiss;
  final SaveTrailSheetCallback? onSaveTap;
  final DownloadTrailCallback? onDownloadTap;
  final TrainAccessSheetCallback? onTrainTap;
  final int trailIndex;
  final int trailCount;
  final ValueChanged<int>? onSelectTrailIndex;

  const SelectedTrailMapCard({
    super.key,
    required this.trail,
    required this.onOpenDetail,
    required this.onDismiss,
    this.onSaveTap,
    this.onDownloadTap,
    this.onTrainTap,
    this.trailIndex = 0,
    this.trailCount = 1,
    this.onSelectTrailIndex,
  });

  static ({Color bg, Color fg}) _difficultyColors(
    int difficulty, {
    required bool isDark,
  }) {
    if (isDark) {
      return switch (difficulty) {
        0 => (bg: HiikoTokens.darkSurfaceElevated, fg: HiikoTokens.darkInk),
        1 => (bg: HiikoTokens.darkSurfaceElevated, fg: HiikoTokens.darkPrimary),
        _ => (bg: HiikoTokens.darkDangerBg, fg: HiikoTokens.darkDangerText),
      };
    }
    return switch (difficulty) {
      0 => (bg: HiikoTokens.sage, fg: HiikoTokens.ink),
      1 => (bg: HiikoTokens.mint, fg: HiikoTokens.forest),
      _ => (bg: HiikoTokens.dangerBg, fg: HiikoTokens.dangerText),
    };
  }

  static String _formatStatsLine(
    TrailSearchResult trail, {
    required AppLocalizations l10n,
    required String diffLabel,
    required String unit,
    required String locale,
  }) {
    final durSec = trailDisplayDuration(trail);
    final parts = <String>[
      if (trail.ratingAvg > 0)
        '★ ${formatDecimal(trail.ratingAvg, maxDecimals: 1, locale: locale)}',
      diffLabel,
      formatDistance(trail.distance, unit: unit, locale: locale),
      if (durSec != null && durSec > 0) formatDurationSeconds(durSec),
    ];
    return parts.join(' · ');
  }

  static bool _safeIsDownloaded(WidgetRef ref, String trailId) {
    try {
      return ref.watch(downloadedTrailIdsProvider).contains(trailId);
    } catch (_) {
      return false;
    }
  }

  Future<void> _defaultDownloadTrail(
    WidgetRef ref,
    TrailSearchResult searchTrail,
  ) async {
    try {
      final fullTrail = await ref.read(trailProvider(searchTrail.id).future);
      await ref.read(downloadingTrailIdsProvider.notifier).download(fullTrail);
    } catch (e) {
      debugPrint('selected_trail_map_card: download failed — $e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context)!;
    final user = ref.watch(authProvider).value;
    final isOnline = ref.watch(onlineStatusProvider);
    final isDownloading = ref
        .watch(downloadingTrailIdsProvider)
        .contains(trail.id);
    final isDownloaded = _safeIsDownloaded(ref, trail.id);
    final unit = ref.watch(unitProvider);
    final locale = Localizations.localeOf(context).toString();
    final liveKey = isLiveSummaryTrailId(trail.id)
        ? TrailLiveKey(trail.id, lat: trail.geo.lat, lon: trail.geo.lng)
        : null;
    final liveSummary = liveKey == null
        ? null
        : ref.watch(trailLiveSummaryProvider(liveKey)).value;
    final now = ref.watch(trailLiveClockProvider)();
    final activeAlertCount = liveSummary == null
        ? 0
        : liveSummary
              .visibleReports(now: now)
              .where((r) => !r.isPermanent)
              .length;

    final String? localPath = trail.localPhotos.isNotEmpty
        ? trail.localPhotos.first
        : null;
    final String? localFile =
        trail.isLocal && localPath != null && File(localPath).existsSync()
        ? localPath
        : null;
    final serverUrl = user?.serverUrl ?? kDefaultServerUrl;
    final String? networkUrl =
        (localFile == null && !isPlaceholderPhotoName(trail.summaryThumbnail))
        ? trail.getFileUrl(serverUrl, trail.summaryThumbnail, thumb: '600x0')
        : null;

    final diffLabel = trail.difficulty == 0
        ? l10n.easy
        : trail.difficulty == 1
        ? l10n.moderate
        : l10n.difficult;
    final diffColors = _difficultyColors(trail.difficulty, isDark: isDark);

    // Without real station coordinates the "take me to the station" action
    // would route to the trailhead, so the chip is hidden entirely.
    final showTrainChip =
        trail.trainAccessible &&
        trail.railStationName.isNotEmpty &&
        trail.railStationLat != null &&
        trail.railStationLon != null;
    final statsLine = _formatStatsLine(
      trail,
      l10n: l10n,
      diffLabel: diffLabel,
      unit: unit,
      locale: locale,
    );

    final showPager = trailCount > 1 && onSelectTrailIndex != null;
    final cardSurface = isDark ? HiikoTokens.darkSurface : Colors.white;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final actionFill = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.sage;
    final actionFg = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryFg = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final trainAccent = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final trainBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;

    final downloadTooltip = (!isOnline && !isDownloaded)
        ? l10n.offline_action_unavailable
        : (isDownloaded
              ? l10n.trailStickyDownloaded
              : l10n.trail_action_offline);

    return Material(
      key: const ValueKey('selected-trail-map-card'),
      color: cardSurface,
      elevation: 6,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          color: cardSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: InkWell(
          onTap: onOpenDetail,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 76,
                        height: 76,
                        child: localFile != null
                            ? HiikoPhoto.file(localFile)
                            : networkUrl != null
                            ? HiikoPhoto.network(networkUrl)
                            : const TrailPhotoPlaceholder(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                key: const ValueKey(
                                  'selected-trail-difficulty-badge',
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: diffColors.bg,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  diffLabel,
                                  style: TextStyle(
                                    color: diffColors.fg,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (trail.id.isNotEmpty)
                                ActiveHikersBadge(
                                  trailId: trail.id,
                                  lat: trail.geo.lat,
                                  lon: trail.geo.lng,
                                  compact: true,
                                  showWhenZero: false,
                                  poll: true,
                                ),
                              if (activeAlertCount > 0)
                                Container(
                                  key: const ValueKey(
                                    'selected-trail-alerts-badge',
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? HiikoTokens.darkDangerBg
                                        : HiikoTokens.dangerBg,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color:
                                          (isDark
                                                  ? HiikoTokens.darkDangerText
                                                  : HiikoTokens.dangerText)
                                              .withValues(alpha: 0.3),
                                      width: 1,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.warning_amber_rounded,
                                        size: 13,
                                        color: isDark
                                            ? HiikoTokens.darkDangerText
                                            : HiikoTokens.dangerText,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          l10n.selected_trail_alerts_count(
                                            activeAlertCount,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: HiikoTokens.numbers.copyWith(
                                            color: isDark
                                                ? HiikoTokens.darkDangerText
                                                : HiikoTokens.dangerText,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            trail.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            statsLine,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: HiikoTokens.numbers.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: secondaryFg,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _RoundCardIconButton(
                      key: const ValueKey('selected-trail-dismiss-btn'),
                      tooltip: l10n.close,
                      backgroundColor: Colors.transparent,
                      onPressed: onDismiss,
                      child: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: secondaryFg,
                      ),
                    ),
                  ],
                ),
                if (showTrainChip) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Material(
                      color: trainBg,
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: trainAccent.withValues(alpha: 0.35),
                          width: 1,
                        ),
                      ),
                      child: InkWell(
                        key: const ValueKey('selected-trail-train-chip'),
                        customBorder: const StadiumBorder(),
                        onTap: () {
                          final openTrain = onTrainTap ?? showTrainAccessSheet;
                          openTrain(
                            context,
                            station: trail.railStationName,
                            distanceM: trail.railStationDistanceM,
                            stationLat: trail.railStationLat!,
                            stationLon: trail.railStationLon!,
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.train_outlined,
                                size: 15,
                                color: trainAccent,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  l10n.train_chip(
                                    formatTrainWalkDistance(
                                      trail.railStationDistanceM,
                                      locale,
                                    ),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: trainAccent,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (showPager)
                      Expanded(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _RoundCardIconButton(
                              key: const ValueKey('selected-trail-pager-prev'),
                              tooltip: l10n.selected_trail_prev,
                              backgroundColor: Colors.transparent,
                              onPressed: trailIndex > 0
                                  ? () => onSelectTrailIndex!(trailIndex - 1)
                                  : null,
                              child: Icon(
                                Icons.chevron_left_rounded,
                                size: 22,
                                color: trailIndex > 0
                                    ? actionFg
                                    : secondaryFg.withValues(alpha: 0.4),
                              ),
                            ),
                            Flexible(
                              child: Text(
                                l10n.selected_trail_pager(
                                  trailIndex + 1,
                                  trailCount,
                                ),
                                key: const ValueKey(
                                  'selected-trail-pager-label',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: HiikoTokens.numbers.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: actionFg,
                                ),
                              ),
                            ),
                            _RoundCardIconButton(
                              key: const ValueKey('selected-trail-pager-next'),
                              tooltip: l10n.selected_trail_next,
                              backgroundColor: Colors.transparent,
                              onPressed: trailIndex < trailCount - 1
                                  ? () => onSelectTrailIndex!(trailIndex + 1)
                                  : null,
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: 22,
                                color: trailIndex < trailCount - 1
                                    ? actionFg
                                    : secondaryFg.withValues(alpha: 0.4),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      const Spacer(),
                    _RoundCardIconButton(
                      key: const ValueKey('selected-trail-save-btn'),
                      tooltip: l10n.save_a11y,
                      backgroundColor: actionFill,
                      onPressed: () {
                        final openSave = onSaveTap ?? showSaveTrailSheet;
                        openSave(
                          context,
                          ref,
                          trailId: trail.id,
                          trailName: trail.name,
                        );
                      },
                      child: Icon(
                        Icons.bookmark_border_rounded,
                        size: 20,
                        color: actionFg,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _RoundCardIconButton(
                      key: const ValueKey('selected-trail-download-btn'),
                      tooltip: downloadTooltip,
                      backgroundColor: isDownloaded
                          ? (isDark
                                ? HiikoTokens.darkSurfaceElevated
                                : HiikoTokens.mint)
                          : actionFill,
                      onPressed: (isDownloading || isDownloaded)
                          ? null
                          : () {
                              if (!guardOnline(ref, l10n)) return;
                              if (onDownloadTap != null) {
                                unawaited(
                                  onDownloadTap!(context, ref, trail: trail),
                                );
                              } else {
                                unawaited(_defaultDownloadTrail(ref, trail));
                              }
                            },
                      child: isDownloading
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: trainAccent,
                              ),
                            )
                          : Icon(
                              isDownloaded
                                  ? Icons.download_done_rounded
                                  : Icons.download_rounded,
                              size: 20,
                              color: isDownloaded
                                  ? trainAccent
                                  : (!isOnline
                                        ? secondaryFg.withValues(alpha: 0.5)
                                        : actionFg),
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundCardIconButton extends StatelessWidget {
  const _RoundCardIconButton({
    super.key,
    required this.tooltip,
    required this.backgroundColor,
    required this.onPressed,
    required this.child,
  });

  final String tooltip;
  final Color backgroundColor;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        label: tooltip,
        excludeSemantics: true,
        child: Material(
          color: backgroundColor,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
