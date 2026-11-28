import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/actions/guard_online.dart';
import 'package:hiiko/components/saved/save_trail_sheet.dart';
import 'package:hiiko/components/trail/trail_thumbnail.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/geo/polyline.dart';

/// Resolves localized label and semantic color for trail difficulty without any
/// yellow/gold hues.
({String label, Color color}) trailDifficultyStyle(
  BuildContext context,
  int difficulty,
) {
  final l10n = AppLocalizations.of(context)!;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return switch (difficulty) {
    0 => (
      label: l10n.easy,
      color: isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest,
    ),
    1 => (
      label: l10n.moderate,
      color: isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest,
    ),
    _ => (
      label: l10n.difficult,
      color: isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText,
    ),
  };
}

/// Compact pale-sage miniature preview of an encoded GPX/polyline route.
class TrailPolylineThumb extends StatelessWidget {
  const TrailPolylineThumb({
    super.key,
    required this.polyline,
    this.width = 56,
    this.height = 46,
    this.borderRadius = 12,
    this.lineWidth = 2.2,
    this.backgroundColor,
    this.showBorder = true,
  });

  final String? polyline;
  final double width;
  final double height;
  final double borderRadius;
  final double lineWidth;
  final Color? backgroundColor;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg =
        backgroundColor ??
        (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage);
    final strokeColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    List<ml.Geographic>? points;
    if (polyline != null && polyline!.isNotEmpty) {
      try {
        points = PolylineUtil.decode(polyline!);
      } catch (_) {}
    }

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: showBorder
            ? Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.22)
                    : Colors.white,
                width: 2,
              )
            : null,
        boxShadow: showBorder
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(math.max(4, borderRadius - 2)),
        child: points != null && points.length >= 2
            ? CustomPaint(
                painter: _TrailPolylinePainter(
                  points: points,
                  color: strokeColor,
                  lineWidth: lineWidth,
                ),
              )
            : Center(
                child: FaIcon(
                  FontAwesomeIcons.route,
                  size: width * 0.42,
                  color: strokeColor,
                ),
              ),
      ),
    );
  }
}

class _TrailPolylinePainter extends CustomPainter {
  const _TrailPolylinePainter({
    required this.points,
    required this.color,
    required this.lineWidth,
  });

  final List<ml.Geographic> points;
  final Color color;
  final double lineWidth;

  @override
  void paint(Canvas canvas, Size size) {
    double minLat = double.infinity, maxLat = -double.infinity;
    double minLng = double.infinity, maxLng = -double.infinity;

    for (final p in points) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLng) minLng = p.lon;
      if (p.lon > maxLng) maxLng = p.lon;
    }

    final latRange = maxLat - minLat;
    final lngRange = maxLng - minLng;
    if (latRange == 0 && lngRange == 0) return;

    const padding = 6.0;
    final w = size.width - padding * 2;
    final h = size.height - padding * 2;
    if (w <= 0 || h <= 0) return;

    final scale = latRange == 0
        ? w / lngRange
        : lngRange == 0
        ? h / latRange
        : math.min(w / lngRange, h / latRange);

    final dx = padding + (w - lngRange * scale) / 2;
    final dy = padding + (h - latRange * scale) / 2;

    final path = Path();
    for (int i = 0; i < points.length; i++) {
      final x = dx + (points[i].lon - minLng) * scale;
      final y = dy + (maxLat - points[i].lat) * scale;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.72)
        ..strokeWidth = lineWidth + 1.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = lineWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TrailPolylinePainter old) =>
      old.points != points ||
      old.color != color ||
      old.lineWidth != lineWidth;
}

String _formatCardStats(
  TrailSearchResult trail, {
  required String unit,
  required String locale,
  bool includeLocation = false,
}) {
  final durSec = (trailDisplayDuration(trail) ?? 0).round();
  final parts = <String>[
    formatDistance(trail.distance, unit: unit, locale: locale),
    '↑${formatElevation(trail.elevationGain, unit: unit)}',
    if (durSec > 0) formatDurationSeconds(durSec),
    if (includeLocation && trail.location.trim().isNotEmpty)
      trail.location.trim(),
  ];
  return parts.join(' · ');
}

/// Horizontal peeking trail photo card used in [MapTrailsSheet] (`AppHarta`).
class TrailPeekCard extends ConsumerWidget {
  const TrailPeekCard({
    super.key,
    required this.trail,
    required this.onTap,
  });

  final TrailSearchResult trail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final unit = ref.watch(unitProvider);
    final locale = Localizations.localeOf(context).toString();
    final diff = trailDifficultyStyle(context, trail.difficulty);
    final statsLine = _formatCardStats(trail, unit: unit, locale: locale);
    final badgeBg = isDark ? HiikoTokens.darkSurface : Colors.white;
    final titleColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final subColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;

    return SizedBox(
      width: 236,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  width: 236,
                  height: 122,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TrailThumbnail(trail: trail, thumb: '600x0'),
                      Positioned(
                        top: 10,
                        left: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            diff.label,
                            style: TextStyle(
                              color: diff.color,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                trail.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  color: titleColor,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                statsLine,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: HiikoTokens.numbers.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: subColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-width editorial trail photo card used in [MapTrailsSheet] expanded
/// list (`B03`).
class TrailListPhotoCard extends ConsumerWidget {
  const TrailListPhotoCard({
    super.key,
    required this.trail,
    required this.onTap,
  });

  final TrailSearchResult trail;
  final VoidCallback onTap;

  static bool _safeIsDownloaded(WidgetRef ref, String trailId) {
    try {
      return ref.watch(downloadedTrailIdsProvider).contains(trailId);
    } catch (_) {
      return false;
    }
  }

  Future<void> _downloadTrail(WidgetRef ref) async {
    try {
      final fullTrail = await ref.read(trailProvider(trail.id).future);
      await ref.read(downloadingTrailIdsProvider.notifier).download(fullTrail);
    } catch (e) {
      debugPrint('trail_photo_card: download failed — $e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final unit = ref.watch(unitProvider);
    final locale = Localizations.localeOf(context).toString();
    final isOnline = ref.watch(onlineStatusProvider);
    final isDownloading = ref
        .watch(downloadingTrailIdsProvider)
        .contains(trail.id);
    final isDownloaded = _safeIsDownloaded(ref, trail.id);

    final diff = trailDifficultyStyle(context, trail.difficulty);
    final titleColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final subColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final accent = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final circleBg = isDark
        ? HiikoTokens.darkSurface.withValues(alpha: 0.92)
        : Colors.white.withValues(alpha: 0.94);

    final downloadTooltip = (!isOnline && !isDownloaded)
        ? l10n.offline_action_unavailable
        : (isDownloaded
              ? l10n.trailStickyDownloaded
              : l10n.trail_action_offline);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                  height: 176,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TrailThumbnail(trail: trail, thumb: '600x0'),
                      if (trail.polyline != null &&
                          trail.polyline!.trim().isNotEmpty)
                        Positioned(
                          left: 10,
                          bottom: 10,
                          child: TrailPolylineThumb(
                            polyline: trail.polyline,
                            width: 56,
                            height: 46,
                          ),
                        ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _OverlayCircleAction(
                              key: ValueKey('trail-card-download-${trail.id}'),
                              tooltip: downloadTooltip,
                              backgroundColor: circleBg,
                              onPressed: (isDownloading || isDownloaded)
                                  ? null
                                  : () {
                                      if (!guardOnline(ref, l10n)) return;
                                      unawaited(_downloadTrail(ref));
                                    },
                              child: isDownloading
                                  ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: accent,
                                      ),
                                    )
                                  : Icon(
                                      isDownloaded
                                          ? Icons.download_done_rounded
                                          : Icons.download_outlined,
                                      size: 19,
                                      color: isDownloaded
                                          ? accent
                                          : (!isOnline
                                                ? subColor.withValues(alpha: 0.5)
                                                : titleColor),
                                    ),
                            ),
                            const SizedBox(width: 4),
                            _OverlayCircleAction(
                              key: ValueKey('trail-card-save-${trail.id}'),
                              tooltip: l10n.save_a11y,
                              backgroundColor: circleBg,
                              onPressed: () => unawaited(
                                showSaveTrailSheet(
                                  context,
                                  ref,
                                  trailId: trail.id,
                                  trailName: trail.name,
                                ),
                              ),
                              child: Icon(
                                Icons.bookmark_border_rounded,
                                size: 19,
                                color: titleColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    diff.label,
                    style: TextStyle(
                      color: diff.color,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (trail.ratingAvg > 0) ...[
                    Text(
                      ' · ★ ${formatDecimal(trail.ratingAvg, maxDecimals: 1, locale: locale)}',
                      style: HiikoTokens.numbers.copyWith(
                        color: titleColor,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (trail.ratingCount > 0)
                      Text(
                        ' (${trail.ratingCount})',
                        style: HiikoTokens.numbers.copyWith(
                          color: subColor,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                trail.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: titleColor,
                  fontSize: 17.5,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _formatCardStats(
                  trail,
                  unit: unit,
                  locale: locale,
                  includeLocation: true,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: HiikoTokens.numbers.copyWith(
                  color: subColor,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverlayCircleAction extends StatelessWidget {
  const _OverlayCircleAction({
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
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: backgroundColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Center(child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
