import 'package:flutter/material.dart';
import 'package:hiiko/components/trail/active_hikers_badge.dart';
import 'package:hiiko/components/trail/page/trail_panel_data.dart'
    show extractTrailTrackCoords;
import 'package:hiiko/components/trail/page/trail_stats_row.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart' show Massif;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/conversion.dart'
    show hasUsablePosition, parseGpxElevation;
import 'package:hiiko/util/journal/massifs.dart' show massifFor, massifForTrack;

/// Top header block of `TrailPanel` containing difficulty chip, massif and
/// rating row, full-width 26 px bold title, live hikers badge, stats row, and
/// unmarked-trail notice.
class TrailPanelHeader extends StatelessWidget {
  const TrailPanelHeader({
    super.key,
    required this.trail,
    required this.availableOffline,
    required this.isSkeleton,
    required this.showsServerSections,
    this.massifs,
  });

  final Trail trail;
  final bool availableOffline;
  final bool isSkeleton;
  final bool showsServerSections;
  final List<Massif>? massifs;

  static ({Color bg, Color fg, Color? border}) _difficultyColors(
    TrailDifficulty difficulty,
    OutdoorTokens tokens,
    Brightness brightness,
  ) {
    if (tokens.isSunMode) {
      final fg = switch (difficulty) {
        TrailDifficulty.easy => tokens.statusSafe,
        TrailDifficulty.moderate => tokens.statusWarning,
        TrailDifficulty.difficult => tokens.statusDanger,
      };
      return (bg: tokens.surfaceElevated, fg: fg, border: fg);
    }
    if (brightness == Brightness.dark) {
      return switch (difficulty) {
        TrailDifficulty.easy => (
          bg: tokens.actionPrimary.withValues(alpha: 0.18),
          fg: tokens.actionPrimary,
          border: null,
        ),
        TrailDifficulty.moderate => (
          bg: tokens.statusWarning.withValues(alpha: 0.18),
          fg: tokens.statusWarning,
          border: null,
        ),
        TrailDifficulty.difficult => (
          bg: HiikoTokens.darkDangerBg,
          fg: HiikoTokens.darkDangerText,
          border: null,
        ),
      };
    }
    return switch (difficulty) {
      TrailDifficulty.easy => (
        bg: HiikoTokens.mint,
        fg: HiikoTokens.forest,
        border: null,
      ),
      TrailDifficulty.moderate => (
        bg: HiikoTokens.warning.withValues(alpha: 0.12),
        fg: HiikoTokens.warning,
        border: null,
      ),
      TrailDifficulty.difficult => (
        bg: HiikoTokens.dangerBg,
        fg: HiikoTokens.sos,
        border: null,
      ),
    };
  }

  static String _difficultyLabel(
    AppLocalizations l10n,
    TrailDifficulty difficulty,
  ) {
    return switch (difficulty) {
      TrailDifficulty.easy => l10n.easy,
      TrailDifficulty.moderate => l10n.moderate,
      TrailDifficulty.difficult => l10n.difficult,
    };
  }

  static String cleanMassifName(String? rawLocation) {
    final trimmed = rawLocation?.trim() ?? '';
    if (trimmed.isEmpty) return '';
    return trimmed
        .replaceFirst(RegExp(r'^Mun[țţt]ii\s+', caseSensitive: false), '')
        .trim();
  }

  /// Resolves the trail's Romanian mountain massif from `ro_massifs_v1.json`
  /// (using the GPX midpoint, trail start coordinates, or highest GPX point),
  /// falling back to [cleanMassifName] on [Trail.location] only when no massif
  /// matches.
  static String resolveTrailMassifName(Trail trail, {List<Massif>? massifs}) {
    final coords = extractTrailTrackCoords(trail.expand?.gpx);
    if (coords.isNotEmpty) {
      final mid = coords[coords.length ~/ 2];
      final byMidpoint = massifFor(mid.$1, mid.$2, massifs: massifs);
      if (byMidpoint != null) return byMidpoint.name;
    }

    final lat = trail.lat;
    final lon = trail.lon;
    if (lat != null &&
        lon != null &&
        lat.isFinite &&
        lon.isFinite &&
        (lat != 0.0 || lon != 0.0)) {
      final byStart = massifFor(lat, lon, massifs: massifs);
      if (byStart != null) return byStart.name;
    }

    final gpx = trail.expand?.gpx;
    if (gpx != null) {
      final trackPts = <(double, double, double?)>[
        for (final trk in gpx.trks)
          for (final seg in trk.trksegs)
            for (final pt in seg.trkpts)
              if (hasUsablePosition(pt))
                (pt.lat!, pt.lon!, parseGpxElevation(pt.ele)),
      ];
      final byTrack = massifForTrack(trackPts, massifs: massifs);
      if (byTrack != null) return byTrack.name;
    }

    return cleanMassifName(trail.location);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final localeStr = Localizations.localeOf(context).toString();
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);

    final massif = resolveTrailMassifName(trail, massifs: massifs);
    final hasRating = trail.ratingCount > 0 && trail.ratingAvg > 0;
    final ratingText = hasRating
        ? '★ ${formatDecimal(trail.ratingAvg, maxDecimals: 1, fixedDecimals: true, locale: localeStr)} (${trail.ratingCount})'
        : null;

    final hasTopMetaRow =
        trail.difficulty != null ||
        massif.isNotEmpty ||
        ratingText != null ||
        availableOffline;

    final isUnmarkedTrail =
        !isSkeleton &&
        (trail.expand?.category?.name ?? '').trim().toLowerCase() == 'nemarcat';

    final metaStyle = (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
      fontFamily: HiikoTokens.fontFamily,
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: tokens.inkSecondary,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasTopMetaRow) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (trail.difficulty != null)
                  Builder(
                    builder: (_) {
                      final colors = _difficultyColors(
                        trail.difficulty!,
                        tokens,
                        theme.brightness,
                      );
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: colors.bg,
                          borderRadius: BorderRadius.circular(999),
                          border: colors.border != null
                              ? Border.all(
                                  color: colors.border!,
                                  width: tokens.borderWidth,
                                )
                              : null,
                        ),
                        child: Text(
                          _difficultyLabel(l10n, trail.difficulty!),
                          style: TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            color: colors.fg,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      );
                    },
                  ),
                if (massif.isNotEmpty || ratingText != null)
                  Text.rich(
                    TextSpan(
                      style: tabularMetricStyle(metaStyle),
                      children: [
                        if (massif.isNotEmpty) TextSpan(text: massif),
                        if (massif.isNotEmpty && ratingText != null)
                          const TextSpan(text: ' · '),
                        if (ratingText != null) TextSpan(text: ratingText),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (availableOffline)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.isSunMode
                          ? tokens.surfaceElevated
                          : tokens.statusSafe.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: tokens.statusSafe.withValues(
                          alpha: tokens.isSunMode ? 1.0 : 0.45,
                        ),
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_done,
                          size: 11,
                          color: tokens.statusSafe,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          l10n.available_offline,
                          style: TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: tokens.isSunMode
                                ? tokens.inkPrimary
                                : tokens.statusSafe,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Text(
            trail.name,
            style: (theme.textTheme.headlineSmall ?? const TextStyle()).copyWith(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 26,
              fontWeight: FontWeight.w800,
              height: 1.15,
              letterSpacing: -0.4,
              color: tokens.inkPrimary,
            ),
          ),
          if (showsServerSections &&
              isLiveSummaryTrailId(trail.id) &&
              !isSkeleton)
            ActiveHikersBadge(
              trailId: trail.id,
              lat: trail.lat,
              lon: trail.lon,
              showWhenZero: false,
              poll: true,
              topPadding: 10,
            ),
          const SizedBox(height: 14),
          TrailStatsRow(
            key: const ValueKey('trail-stats'),
            trail: trail,
            gpx: trail.expand?.gpx,
            showDualDifficultyPill: false,
            showLoopChip: false,
          ),
          if (isUnmarkedTrail) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('trail-unmarked-notice'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.isSunMode
                    ? tokens.surfaceElevated
                    : HiikoTokens.cabinet.withValues(
                        alpha: theme.brightness == Brightness.dark
                            ? 0.16
                            : 0.10,
                      ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: tokens.isSunMode
                      ? tokens.hairlineBorder
                      : HiikoTokens.cabinet.withValues(
                          alpha: theme.brightness == Brightness.dark
                              ? 0.55
                              : 0.35,
                        ),
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.explore_off_outlined,
                      size: 16,
                      color: theme.brightness == Brightness.dark
                          ? HiikoTokens.darkPrimary
                          : HiikoTokens.forest,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.unmarked_trail_notice,
                      style:
                          (theme.textTheme.bodySmall ?? const TextStyle())
                              .copyWith(
                                fontFamily: HiikoTokens.fontFamily,
                                color: tokens.inkPrimary,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                              ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
