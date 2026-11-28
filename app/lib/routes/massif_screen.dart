import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart'
    show stripRomanianDiacritics;
import 'package:hiiko/util/region/coverage.dart' show bboxesOverlap;

String _normalizeToken(String raw) => stripRomanianDiacritics(
  raw.trim(),
  asciiOnly: false,
).toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '_');

String _humanizeMassifId(String id) {
  final parts = id
      .trim()
      .split(RegExp(r'[_\-]+'))
      .where((p) => p.isNotEmpty)
      .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
      .toList(growable: false);
  return parts.isEmpty ? id : parts.join(' ');
}

/// Resolves a [Massif] by [massifId] from [catalog], falling back gracefully
/// to a synthetic entry with a humanized name if the id is unknown.
Massif resolveMassifById(String massifId, List<Massif> catalog) {
  final target = _normalizeToken(massifId);
  for (final m in catalog) {
    if (_normalizeToken(m.id) == target || _normalizeToken(m.name) == target) {
      return m;
    }
  }
  return Massif(
    id: massifId,
    name: _humanizeMassifId(massifId),
    anchors: const [],
  );
}

/// Filters [trails] to those belonging to [massif] using location/name/tag
/// matching and anchor proximity via [resolveMassifForTrail].
List<Trail> trailsForMassif(
  Massif massif,
  List<Trail> trails, {
  List<Massif> catalog = kDefaultRomanianMassifs,
}) {
  final targetId = _normalizeToken(massif.id);
  final targetName = _normalizeToken(massif.name);
  final effectiveCatalog = catalog.any((m) => _normalizeToken(m.id) == targetId)
      ? catalog
      : <Massif>[massif, ...catalog];

  final matched = <Trail>[];
  for (final trail in trails) {
    final resolved = resolveMassifForTrail(trail, massifs: effectiveCatalog);
    if (resolved != null && _normalizeToken(resolved.id) == targetId) {
      matched.add(trail);
      continue;
    }
    final loc = _normalizeToken(trail.location ?? '');
    if (loc.isNotEmpty &&
        (loc == targetId ||
            loc.contains(targetId) ||
            (targetName.isNotEmpty && loc.contains(targetName)))) {
      matched.add(trail);
    }
  }
  return matched;
}

/// Determines whether offline map coverage for [massif] is present on-device,
/// consulting [downloadedRegionPaths] (when supplied) and downloaded
/// [RegionEntity] rows overlapping [massifBounds].
bool isMassifOfflineDownloaded({
  required Massif massif,
  List<RegionEntity> regions = const <RegionEntity>[],
  Set<String>? downloadedRegionPaths,
}) {
  final targetId = _normalizeToken(massif.id);
  final targetName = _normalizeToken(massif.name);

  bool pathMatches(String raw) {
    final norm = _normalizeToken(raw);
    if (norm.isEmpty) return false;
    if (targetId.isNotEmpty && norm.contains(targetId)) return true;
    if (targetName.isNotEmpty && norm.contains(targetName)) return true;
    return false;
  }

  if (downloadedRegionPaths != null) {
    for (final path in downloadedRegionPaths) {
      if (pathMatches(path)) return true;
    }
  }

  final bounds = massifBounds(massif);
  for (final region in regions) {
    final covered =
        region.status == RegionStatus.downloaded ||
        region.status == RegionStatus.updateAvailable;
    if (!covered) continue;
    if (pathMatches(region.path) || pathMatches(region.name)) {
      return true;
    }
    if (bboxesOverlap(
      aMinLon: bounds.longitudeWest,
      aMinLat: bounds.latitudeSouth,
      aMaxLon: bounds.longitudeEast,
      aMaxLat: bounds.latitudeNorth,
      bMinLon: region.minLon,
      bMinLat: region.minLat,
      bMaxLon: region.maxLon,
      bMaxLat: region.maxLat,
    )) {
      return true;
    }
  }
  return false;
}

/// Massif hub screen (`/massif/:id`, Wave RD8-3 B8/B10): massif header & peak
/// anchor metadata, B10 no-signal offline readiness banner, offline region CTA,
/// and filtered massif trails list.
class MassifScreen extends ConsumerWidget {
  const MassifScreen({
    super.key,
    required this.massifId,
    this.massifsOverride,
    this.trailsOverride,
    this.downloadedRegionPaths,
    this.onOfflineCtaTap,
  });

  final String massifId;
  final List<Massif>? massifsOverride;
  final List<Trail>? trailsOverride;
  final Set<String>? downloadedRegionPaths;
  final VoidCallback? onOfflineCtaTap;

  List<Trail> _safeTrailLibrary(WidgetRef ref) {
    try {
      return ref.watch(trailLibraryProvider);
    } catch (_) {
      return const <Trail>[];
    }
  }

  List<RegionEntity> _safeRegions(WidgetRef ref) {
    try {
      return ref.watch(regionListNotifierProvider);
    } catch (_) {
      return const <RegionEntity>[];
    }
  }

  String _safeUnit(WidgetRef ref) {
    try {
      return ref.watch(unitProvider);
    } catch (_) {
      return 'metric';
    }
  }

  void _handleBack(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      router?.go('/map');
    }
  }

  void _openOfflineRegions(BuildContext context) {
    if (onOfflineCtaTap != null) {
      onOfflineCtaTap!();
      return;
    }
    GoRouter.maybeOf(context)?.push('/settings/regions');
  }

  void _openTrail(BuildContext context, Trail trail) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    if (trail.id.isNotEmpty) {
      router.push('/trail/${trail.id}');
    } else if (trail.localId != null && trail.localId!.isNotEmpty) {
      router.push('/trail/local/${trail.localId}');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final unit = _safeUnit(ref);

    final catalog =
        massifsOverride ??
        ref.watch(massifCatalogProvider).value ??
        kDefaultRomanianMassifs;
    final massif = resolveMassifById(massifId, catalog);

    final allTrails = trailsOverride ?? _safeTrailLibrary(ref);
    final massifTrails = trailsForMassif(massif, allTrails, catalog: catalog);

    final isOnline = ref.watch(onlineStatusProvider);
    final regions = downloadedRegionPaths != null
        ? const <RegionEntity>[]
        : _safeRegions(ref);
    final isDownloaded = isMassifOfflineDownloaded(
      massif: massif,
      regions: regions,
      downloadedRegionPaths: downloadedRegionPaths,
    );

    final highestAnchor = _highestAnchor(massif);

    return Scaffold(
      key: const ValueKey('massif-screen'),
      backgroundColor: tokens.canvas,
      appBar: HiikoPageHeader(
        backgroundColor: tokens.canvas,
        leading: HiikoHeaderIconButton(
          key: const ValueKey('massif-back-button'),
          tooltip: l10n.trail_action_back,
          icon: Icons.arrow_back_rounded,
          onPressed: () => _handleBack(context),
        ),
        titleText: massif.name,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            _MassifHeaderCard(
              massif: massif,
              highestAnchor: highestAnchor,
              trailsCountLabel: l10n.massif_trails_count(massifTrails.length),
              unit: unit,
              tokens: tokens,
              isDark: isDark,
            ),
            if (!isOnline) ...[
              const SizedBox(height: 12),
              _NoSignalBanner(
                isDownloaded: isDownloaded,
                text: isDownloaded
                    ? l10n.massif_no_signal_downloaded
                    : l10n.massif_no_signal_missing,
                tokens: tokens,
                isDark: isDark,
              ),
            ],
            const SizedBox(height: 12),
            _OfflineRegionCtaCard(
              isDownloaded: isDownloaded,
              label: isDownloaded
                  ? l10n.massif_offline_ready
                  : l10n.massif_offline_download,
              tokens: tokens,
              isDark: isDark,
              onTap: () => _openOfflineRegions(context),
            ),
            const SizedBox(height: 18),
            if (massifTrails.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.terrain_outlined,
                      size: 32,
                      color: tokens.inkSecondary,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.no_trails_found,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ],
                ),
              )
            else
              for (var i = 0; i < massifTrails.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _MassifTrailCard(
                  trail: massifTrails[i],
                  unit: unit,
                  l10n: l10n,
                  tokens: tokens,
                  isDark: isDark,
                  onTap: () => _openTrail(context, massifTrails[i]),
                ),
              ],
          ],
        ),
      ),
    );
  }

  static MassifAnchor? _highestAnchor(Massif massif) {
    if (massif.anchors.isEmpty) return null;
    MassifAnchor best = massif.anchors.first;
    for (final anchor in massif.anchors.skip(1)) {
      if ((anchor.ele ?? -1) > (best.ele ?? -1)) {
        best = anchor;
      }
    }
    return best;
  }
}

class _MassifHeaderCard extends StatelessWidget {
  const _MassifHeaderCard({
    required this.massif,
    required this.highestAnchor,
    required this.trailsCountLabel,
    required this.unit,
    required this.tokens,
    required this.isDark,
  });

  final Massif massif;
  final MassifAnchor? highestAnchor;
  final String trailsCountLabel;
  final String unit;
  final OutdoorTokens tokens;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pillBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final pillFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.terrain_rounded, size: 22, color: pillFg),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      massif.name,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w800,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    if (highestAnchor != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        highestAnchor!.ele != null
                            ? '${highestAnchor!.peak} · ${formatElevation(highestAnchor!.ele!.toDouble(), unit: unit)}'
                            : highestAnchor!.peak,
                        style: HiikoTokens.numbers.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  trailsCountLabel,
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: pillFg,
                  ),
                ),
              ),
              if (massif.anchors.length > 1)
                for (final extra in massif.anchors.where(
                  (a) => a != highestAnchor,
                ))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: tokens.hairlineBorder,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Text(
                      extra.ele != null
                          ? '${extra.peak} · ${formatElevation(extra.ele!.toDouble(), unit: unit)}'
                          : extra.peak,
                      style: HiikoTokens.numbers.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NoSignalBanner extends StatelessWidget {
  const _NoSignalBanner({
    required this.isDownloaded,
    required this.text,
    required this.tokens,
    required this.isDark,
  });

  final bool isDownloaded;
  final String text;
  final OutdoorTokens tokens;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = isDownloaded
        ? (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint)
        : (isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg);
    final borderColor = isDownloaded
        ? tokens.statusSafe
        : (isDark ? HiikoTokens.darkWarning : HiikoTokens.warning);
    final iconColor = isDownloaded
        ? tokens.statusSafe
        : (isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText);
    final fg = isDownloaded
        ? tokens.inkPrimary
        : (isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText);

    return Container(
      key: const ValueKey('massif-no-signal-banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor.withValues(alpha: tokens.isSunMode ? 1.0 : 0.45),
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              isDownloaded
                  ? Icons.cloud_done_outlined
                  : Icons.signal_wifi_off_rounded,
              size: 18,
              color: iconColor,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OfflineRegionCtaCard extends StatelessWidget {
  const _OfflineRegionCtaCard({
    required this.isDownloaded,
    required this.label,
    required this.tokens,
    required this.isDark,
    required this.onTap,
  });

  final bool isDownloaded;
  final String label;
  final OutdoorTokens tokens;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = isDownloaded ? tokens.statusSafe : tokens.actionPrimary;
    final radius = BorderRadius.circular(16);

    return Material(
      key: const ValueKey('massif-offline-cta'),
      color: tokens.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  isDownloaded
                      ? Icons.offline_pin_rounded
                      : Icons.download_for_offline_outlined,
                  size: 22,
                  color: accent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: tokens.inkSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MassifTrailCard extends StatelessWidget {
  const _MassifTrailCard({
    required this.trail,
    required this.unit,
    required this.l10n,
    required this.tokens,
    required this.isDark,
    required this.onTap,
  });

  final Trail trail;
  final String unit;
  final AppLocalizations l10n;
  final OutdoorTokens tokens;
  final bool isDark;
  final VoidCallback onTap;

  String _difficultyLabel(TrailDifficulty diff) => switch (diff) {
    TrailDifficulty.easy => l10n.easy,
    TrailDifficulty.moderate => l10n.moderate,
    TrailDifficulty.difficult => l10n.difficult,
  };

  ({Color bg, Color fg}) _difficultyStyle(TrailDifficulty diff) =>
      switch (diff) {
        TrailDifficulty.easy => (
          bg: isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint,
          fg: isDark ? HiikoTokens.darkSafe : HiikoTokens.safe,
        ),
        TrailDifficulty.moderate => (
          bg: isDark
              ? HiikoTokens.darkSurfaceElevated
              : HiikoTokens.warning.withValues(alpha: 0.12),
          fg: isDark ? HiikoTokens.darkWarning : HiikoTokens.warning,
        ),
        TrailDifficulty.difficult => (
          bg: isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg,
          fg: isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText,
        ),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(16);
    final durationSec = trailDisplayDuration(trail);

    return Material(
      key: ValueKey('massif-trail-card-${trail.id}'),
      color: tokens.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      trail.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                  if (trail.difficulty != null) ...[
                    const SizedBox(width: 8),
                    Builder(
                      builder: (_) {
                        final style = _difficultyStyle(trail.difficulty!);
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: style.bg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _difficultyLabel(trail.difficulty!),
                            style: TextStyle(
                              fontFamily: HiikoTokens.fontFamily,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: style.fg,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (trail.distance > 0)
                    Text(
                      formatDistance(
                        trail.distance,
                        unit: unit,
                        fractionDigits: 1,
                      ),
                      style: HiikoTokens.numbers.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  if (trail.elevationGain > 0)
                    Text(
                      '+${formatElevation(trail.elevationGain, unit: unit)}',
                      style: HiikoTokens.numbers.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  if (durationSec != null && durationSec > 0)
                    Text(
                      formatElapsed(Duration(seconds: durationSec.round())),
                      style: HiikoTokens.numbers.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkSecondary,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
