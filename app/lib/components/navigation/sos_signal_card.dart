import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart'
    show SosSignalTarget;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/emergency/gsm_viewshed.dart';
import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

String sosCardinalLabel(AppLocalizations l10n, CardinalDirection dir) =>
    switch (dir) {
      CardinalDirection.n => l10n.compass_n,
      CardinalDirection.ne => l10n.compass_ne,
      CardinalDirection.e => l10n.compass_e,
      CardinalDirection.se => l10n.compass_se,
      CardinalDirection.s => l10n.compass_s,
      CardinalDirection.sw => l10n.compass_sw,
      CardinalDirection.w => l10n.compass_w,
      CardinalDirection.nw => l10n.compass_nw,
    };

double _signalHaversineM(double lat1, double lon1, double lat2, double lon2) =>
    haversineMeters(lat1, lon1, lat2, lon2);

/// Offline-only GSM viewshed recommendation card (DD-3.2, H13).
/// Computes once after the first frame and again only after moving > 50 m.
class SosSignalCard extends StatefulWidget {
  const SosSignalCard({
    super.key,
    required this.lat,
    required this.lon,
    this.demGrid,
    this.trailPoints = const <Geographic>[],
    this.spatialIndex,
    this.recommendationOverride,
    this.onGoToSignal,
  });

  final double lat;
  final double lon;
  final DemTileGrid? demGrid;
  final List<Geographic> trailPoints;
  final EmergencySpatialIndex? spatialIndex;
  final GsmSignalRecommendation? recommendationOverride;
  final ValueChanged<SosSignalTarget>? onGoToSignal;

  @override
  State<SosSignalCard> createState() => _SosSignalCardState();
}

class _SosSignalCardState extends State<SosSignalCard> {
  static const double _recomputeThresholdM = 50.0;

  EmergencySpatialIndex? _loadedIndex;
  GsmSignalRecommendation? _recommendation;
  double? _lastComputedLat;
  double? _lastComputedLon;
  bool _computing = false;

  @override
  void initState() {
    super.initState();
    if (widget.recommendationOverride != null) {
      _recommendation = widget.recommendationOverride;
      _lastComputedLat = widget.lat;
      _lastComputedLon = widget.lon;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_recompute());
        }
      });
    }
  }

  @override
  void didUpdateWidget(SosSignalCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recommendationOverride != null) {
      _recommendation = widget.recommendationOverride;
      _lastComputedLat = widget.lat;
      _lastComputedLon = widget.lon;
      return;
    }
    final prevLat = _lastComputedLat;
    final prevLon = _lastComputedLon;
    if (prevLat == null || prevLon == null) {
      if (!_computing) {
        unawaited(_recompute());
      }
      return;
    }
    final movedM = _signalHaversineM(prevLat, prevLon, widget.lat, widget.lon);
    if (movedM > _recomputeThresholdM && !_computing) {
      unawaited(_recompute());
    }
  }

  Future<void> _recompute() async {
    _computing = true;
    final snapLat = widget.lat;
    final snapLon = widget.lon;
    try {
      final idx =
          widget.spatialIndex ??
          _loadedIndex ??
          await EmergencySpatialIndex.loadFromAsset();
      if (!mounted) return;
      _loadedIndex = idx;
      // No real terrain data: a flat guess would make every tower look
      // visible, so do not compute (and do not claim) anything.
      final dem = widget.demGrid;
      if (dem == null) {
        setState(() {
          _recommendation = null;
          _lastComputedLat = snapLat;
          _lastComputedLon = snapLon;
        });
        return;
      }
      final rec = findBestGsm112SignalSpot(
        lat: snapLat,
        lon: snapLon,
        dem: dem,
        index: idx,
        trailPoints: widget.trailPoints,
      );
      if (!mounted) return;
      setState(() {
        _recommendation = rec;
        _lastComputedLat = snapLat;
        _lastComputedLon = snapLon;
      });
    } finally {
      _computing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n =
        AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('ro'));
    final rec = _recommendation;
    // Without terrain data there is no honest verdict: hide the card rather
    // than tell someone without signal that they should have it.
    if (widget.demGrid == null && widget.recommendationOverride == null) {
      return const SizedBox.shrink(key: ValueKey('sos-signal-card-hidden'));
    }
    if (rec != null && rec.terrainUnknown) {
      return const SizedBox.shrink(key: ValueKey('sos-signal-card-hidden'));
    }

    return Container(
      key: const ValueKey('sos-signal-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outline.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.cell_tower_rounded,
                size: 18,
                color: theme.colorScheme.onSurface,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.sos_signal_title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (rec != null) ...[
            const SizedBox(height: 8),
            if (rec.status == GsmSignalStatus.alreadyLos) ...[
              Text(
                l10n.sos_signal_here,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (rec.reachableTowerCount > 0) ...[
                const SizedBox(height: 3),
                Text(
                  l10n.sos_signal_towers(rec.reachableTowerCount),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ] else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1, right: 8),
                    child: Transform.rotate(
                      angle: rec.bearingDeg * math.pi / 180.0,
                      child: Icon(
                        Icons.navigation_rounded,
                        size: 20,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _buildHeadline(l10n, rec),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (_buildDetailLine(l10n, rec) case final detail?) ...[
                          const SizedBox(height: 3),
                          Text(
                            detail,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (widget.onGoToSignal != null &&
                  rec.status == GsmSignalStatus.climbRecommended) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const ValueKey('sos-signal-go-btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: HiikoTokens.forest,
                    side: const BorderSide(color: HiikoTokens.forest),
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => widget.onGoToSignal!(
                    SosSignalTarget(
                      lat: rec.targetLat,
                      lon: rec.targetLon,
                      eleM: rec.targetEleM,
                    ),
                  ),
                  icon: const Icon(Icons.route_rounded, size: 18),
                  label: Text(
                    l10n.sos_signal_go,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }

  String _buildHeadline(AppLocalizations l10n, GsmSignalRecommendation rec) {
    final dir = sosCardinalLabel(l10n, rec.cardinal);
    final meters = rec.walkDistanceM > 0 ? rec.walkDistanceM : 400;
    if (rec.status == GsmSignalStatus.noLosWithin400m || rec.ascentM > 20) {
      return l10n.sos_signal_climb(meters, dir);
    }
    return l10n.sos_signal_walk(meters, dir);
  }

  String? _buildDetailLine(
    AppLocalizations l10n,
    GsmSignalRecommendation rec,
  ) {
    final parts = <String>[];
    if (rec.walkDistanceM > 0 && rec.estimatedWalkMinutes > 0) {
      parts.add(
        l10n.sos_signal_detail(
          '${rec.walkDistanceM} m',
          rec.estimatedWalkMinutes,
        ),
      );
    }
    if (rec.onTrail && rec.walkDistanceM > 0) {
      parts.add(l10n.sos_signal_on_trail);
    }
    if (rec.reachableTowerCount > 0) {
      parts.add(l10n.sos_signal_towers(rec.reachableTowerCount));
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }
}
