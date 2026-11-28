import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:gpx/gpx.dart' show Wpt;
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/components/route_planner/settings_tab.dart'
    show fitnessPaceProvider;
import 'package:hiiko/components/trail/page/trail_stats_row.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/conversion.dart'
    show hasUsablePosition, haversineMeters;
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show FitnessPaceLevel;

const int kDropPinDefaultRadiusKm = 5;
const int kDropPinExpandedRadiusKm = 15;
const double kDropPinTrainMaxDistanceM = 3000.0;

/// A trail matched within radius of a dropped map pin, enriched with its
/// trailhead distance, CFR train accessibility, and pace-adjusted duration.
class DropPinNearbyTrailMatch {
  const DropPinNearbyTrailMatch({
    required this.trail,
    required this.distanceToStartMeters,
    required this.hasTrainAccess,
    required this.scaledDurationSeconds,
  });

  final Trail trail;
  final double distanceToStartMeters;
  final bool hasTrainAccess;
  final double? scaledDurationSeconds;
}

({double lat, double lon})? _resolveTrailStartPoint(Trail trail) {
  final lat = trail.lat;
  final lon = trail.lon;
  if (lat != null &&
      lon != null &&
      lat.isFinite &&
      lon.isFinite &&
      (lat != 0.0 || lon != 0.0 || trail.expand?.gpx == null)) {
    return (lat: lat, lon: lon);
  }

  final gpx = trail.expand?.gpx;
  if (gpx != null) {
    for (final trk in gpx.trks) {
      for (final seg in trk.trksegs) {
        for (final pt in seg.trkpts) {
          if (hasUsablePosition(pt)) {
            return (lat: pt.lat!, lon: pt.lon!);
          }
        }
      }
    }
    for (final rte in gpx.rtes) {
      for (final pt in rte.rtepts) {
        if (hasUsablePosition(pt)) {
          return (lat: pt.lat!, lon: pt.lon!);
        }
      }
    }
  }

  if (trail.minLat != 0.0 ||
      trail.maxLat != 0.0 ||
      trail.minLon != 0.0 ||
      trail.maxLon != 0.0) {
    return (
      lat: (trail.minLat + trail.maxLat) / 2.0,
      lon: (trail.minLon + trail.maxLon) / 2.0,
    );
  }

  return null;
}

bool _hasNearbyTrainAccess(
  Trail trail,
  ({double lat, double lon}) trailhead,
) {
  if (trail.trainAccessible) return true;
  if (trail.railStationDistanceM > 0 &&
      trail.railStationDistanceM <= kDropPinTrainMaxDistanceM) {
    return true;
  }
  final sLat = trail.railStationLat;
  final sLon = trail.railStationLon;
  if (sLat != null &&
      sLon != null &&
      sLat.isFinite &&
      sLon.isFinite &&
      (sLat != 0.0 || sLon != 0.0)) {
    final distM = haversineMeters(
      Wpt(lat: trailhead.lat, lon: trailhead.lon),
      Wpt(lat: sLat, lon: sLon),
    );
    return distM.isFinite && distM <= kDropPinTrainMaxDistanceM;
  }
  return false;
}

/// Filters [trails] whose trailhead lies within [maxRadiusMeters] of
/// ([pinLat], [pinLon]), sorted ascending by Haversine distance to trailhead.
List<DropPinNearbyTrailMatch> filterNearbyTrailsFromPin({
  required double pinLat,
  required double pinLon,
  required Iterable<Trail> trails,
  required double maxRadiusMeters,
  FitnessPaceLevel paceLevel = FitnessPaceLevel.moderate,
}) {
  final pinWpt = Wpt(lat: pinLat, lon: pinLon);
  final matches = <DropPinNearbyTrailMatch>[];

  for (final trail in trails) {
    final start = _resolveTrailStartPoint(trail);
    if (start == null) continue;
    final distM = haversineMeters(
      pinWpt,
      Wpt(lat: start.lat, lon: start.lon),
    );
    if (!distM.isFinite || distM > maxRadiusMeters) continue;

    final baseDuration = trailDisplayDuration(trail);
    final scaledDuration = (baseDuration != null && baseDuration > 0)
        ? baseDuration * paceLevel.durationMultiplier
        : null;

    matches.add(
      DropPinNearbyTrailMatch(
        trail: trail,
        distanceToStartMeters: distM,
        hasTrainAccess: _hasNearbyTrainAccess(trail, start),
        scaledDurationSeconds: scaledDuration,
      ),
    );
  }

  matches.sort(
    (a, b) => a.distanceToStartMeters.compareTo(b.distanceToStartMeters),
  );
  return matches;
}

/// Opens [DropPinNearbyTrailsSheet] in a modal bottom sheet for [pin].
Future<void> showDropPinNearbyTrailsSheet(
  BuildContext context, {
  required Geographic pin,
  List<Trail>? trails,
  List<Trail> extraTrails = const [],
  ValueChanged<Trail>? onTrailTap,
  VoidCallback? onPlanRoute,
}) {
  final parentContext = context;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      return DropPinNearbyTrailsSheet(
        pin: pin,
        trails: trails,
        extraTrails: extraTrails,
        onTrailTap: (trail) {
          Navigator.of(sheetContext).pop();
          if (onTrailTap != null) {
            onTrailTap(trail);
          } else {
            _navigateToTrailDetail(parentContext, trail);
          }
        },
        onPlanRoute: onPlanRoute == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onPlanRoute();
              },
      );
    },
  );
}

void _navigateToTrailDetail(BuildContext context, Trail trail) {
  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  if (trail.id.isNotEmpty) {
    router.push('/trail/${trail.id}');
    return;
  }
  final localId = trail.localId;
  if (localId != null && localId.isNotEmpty) {
    router.push('/trail/local/$localId');
  }
}

/// Bottom-sheet content listing saved/cached trails whose trailhead starts near
/// a dropped map [pin] (`5 km` default, 1-tap toggle to `15 km`) with
/// pace-adjusted durations and CFR train access badges (`J4-4`).
class DropPinNearbyTrailsSheet extends ConsumerStatefulWidget {
  const DropPinNearbyTrailsSheet({
    super.key,
    required this.pin,
    this.trails,
    this.extraTrails = const [],
    this.initialRadiusKm = kDropPinDefaultRadiusKm,
    this.onTrailTap,
    this.onPlanRoute,
  });

  final Geographic pin;
  final List<Trail>? trails;
  final List<Trail> extraTrails;
  final int initialRadiusKm;
  final ValueChanged<Trail>? onTrailTap;
  final VoidCallback? onPlanRoute;

  @override
  ConsumerState<DropPinNearbyTrailsSheet> createState() =>
      _DropPinNearbyTrailsSheetState();
}

class _DropPinNearbyTrailsSheetState
    extends ConsumerState<DropPinNearbyTrailsSheet> {
  late int _radiusKm = widget.initialRadiusKm;

  List<Trail> _resolveTrails() {
    if (widget.trails != null) {
      return widget.trails!;
    }
    final libraryTrails = ref.watch(trailLibraryProvider);
    if (widget.extraTrails.isEmpty) {
      return libraryTrails;
    }
    final seenIds = <String>{};
    final merged = <Trail>[];
    for (final t in [...libraryTrails, ...widget.extraTrails]) {
      final key = t.id.isNotEmpty ? t.id : (t.localId ?? t.name);
      if (seenIds.add(key)) {
        merged.add(t);
      }
    }
    return merged;
  }

  String _resolveUnit() => ref.watch(unitProvider);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final paceLevel = ref.watch(fitnessPaceProvider);
    final unit = _resolveUnit();
    final trails = _resolveTrails();

    final matches = filterNearbyTrailsFromPin(
      pinLat: widget.pin.lat,
      pinLon: widget.pin.lon,
      trails: trails,
      maxRadiusMeters: _radiusKm * 1000.0,
      paceLevel: paceLevel,
    );

    final maxHeight = MediaQuery.sizeOf(context).height * 0.65;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.mapDropPinNearbySheetTitle('$_radiusKm'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    key: const ValueKey('drop-pin-radius-5km'),
                    label: const Text('5 km'),
                    visualDensity: VisualDensity.compact,
                    selected: _radiusKm == kDropPinDefaultRadiusKm,
                    onSelected: (_) =>
                        setState(() => _radiusKm = kDropPinDefaultRadiusKm),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    key: const ValueKey('drop-pin-radius-15km'),
                    label: const Text('15 km'),
                    visualDensity: VisualDensity.compact,
                    selected: _radiusKm == kDropPinExpandedRadiusKm,
                    onSelected: (_) =>
                        setState(() => _radiusKm = kDropPinExpandedRadiusKm),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (matches.isEmpty)
                Flexible(
                  child: SingleChildScrollView(
                    child: _EmptyNearbyState(
                      l10n: l10n,
                      theme: theme,
                      tokens: tokens,
                      canExpandTo15Km: _radiusKm < kDropPinExpandedRadiusKm,
                      onExpandTo15Km: () =>
                          setState(() => _radiusKm = kDropPinExpandedRadiusKm),
                      onPlanRoute: widget.onPlanRoute,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: matches.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      color: tokens.hairlineBorder.withValues(alpha: 0.45),
                    ),
                    itemBuilder: (context, index) {
                      final match = matches[index];
                      return _DropPinTrailRow(
                        match: match,
                        unit: unit,
                        l10n: l10n,
                        tokens: tokens,
                        onTap: () {
                          if (widget.onTrailTap != null) {
                            widget.onTrailTap!(match.trail);
                          } else {
                            _navigateToTrailDetail(context, match.trail);
                          }
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyNearbyState extends StatelessWidget {
  const _EmptyNearbyState({
    required this.l10n,
    required this.theme,
    required this.tokens,
    required this.canExpandTo15Km,
    required this.onExpandTo15Km,
    this.onPlanRoute,
  });

  final AppLocalizations l10n;
  final ThemeData theme;
  final OutdoorTokens tokens;
  final bool canExpandTo15Km;
  final VoidCallback onExpandTo15Km;
  final VoidCallback? onPlanRoute;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.explore_off_outlined,
                size: 20,
                color: tokens.inkSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.mapDropPinEmpty,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (canExpandTo15Km || onPlanRoute != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (canExpandTo15Km)
                  FilledButton.tonalIcon(
                    key: const ValueKey('drop-pin-expand-15km-btn'),
                    onPressed: onExpandTo15Km,
                    icon: const Icon(Icons.zoom_out_map_rounded, size: 18),
                    label: Text(l10n.mapDropPinNearbySheetTitle('15')),
                  ),
                if (onPlanRoute != null)
                  OutlinedButton.icon(
                    key: const ValueKey('drop-pin-empty-plan-btn'),
                    onPressed: onPlanRoute,
                    icon: const FaIcon(FontAwesomeIcons.route, size: 14),
                    label: Text(l10n.plan_route_from_here),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DropPinTrailRow extends StatelessWidget {
  const _DropPinTrailRow({
    required this.match,
    required this.unit,
    required this.l10n,
    required this.tokens,
    required this.onTap,
  });

  final DropPinNearbyTrailMatch match;
  final String unit;
  final AppLocalizations l10n;
  final OutdoorTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode;
    final trail = match.trail;
    final startDistStr = formatDistance(
      match.distanceToStartMeters,
      unit: unit,
      fractionDigits: 1,
      locale: localeCode,
    );
    final gainStr = '↑ ${formatElevation(trail.elevationGain, unit: unit)}';
    final durationStr =
        match.scaledDurationSeconds != null && match.scaledDurationSeconds! > 0
        ? TrailStatsRow.formatEstimatedDuration(match.scaledDurationSeconds)
        : null;
    final trailLenStr = trail.distance > 0
        ? formatDistance(
            trail.distance,
            unit: unit,
            fractionDigits: 1,
            locale: localeCode,
          )
        : null;

    final statsParts = <String>[
      ?trailLenStr,
      gainStr,
      ?durationStr,
    ];

    final isDark = theme.brightness == Brightness.dark;
    final trainBg = tokens.isSunMode
        ? tokens.surfaceElevated
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint);
    final trainFg = tokens.isSunMode
        ? tokens.inkPrimary
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);
    final trainBorder = tokens.isSunMode
        ? tokens.hairlineBorder
        : trainFg.withValues(alpha: 0.35);

    return InkWell(
      key: ValueKey(
        'drop-pin-trail-${trail.id.isNotEmpty ? trail.id : (trail.localId ?? trail.name)}',
      ),
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    trail.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.near_me_outlined,
                            size: 13,
                            color: tokens.actionPrimary,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            startDistStr,
                            style: tabularMetricStyle(
                              theme.textTheme.labelMedium!.copyWith(
                                color: tokens.actionPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        statsParts.join(' · '),
                        style: tabularMetricStyle(
                          theme.textTheme.bodySmall!.copyWith(
                            color: tokens.inkSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (match.hasTrainAccess) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: trainBg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: trainBorder,
                          width: tokens.borderWidth,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.train_outlined,
                            size: 12,
                            color: trainFg,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            l10n.mapDropPinTrainBadge,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: trainFg,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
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
    );
  }
}
