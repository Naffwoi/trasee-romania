import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/app_locale.dart';
import 'package:hiiko/util/emergency/gsm_viewshed.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

class TrailSalvamontCard extends ConsumerStatefulWidget {
  const TrailSalvamontCard({
    super.key,
    required this.trail,
    this.gpx,
    this.demGrid,
    this.spatialIndex,
    this.hasFullGsmSignalOverride,
    this.deviceLocale,
  });

  final Trail trail;
  final Gpx? gpx;
  final DemTileGrid? demGrid;
  final EmergencySpatialIndex? spatialIndex;
  final bool? hasFullGsmSignalOverride;

  /// Test seam for the phone's language; defaults to the platform's.
  final Locale Function()? deviceLocale;

  @override
  ConsumerState<TrailSalvamontCard> createState() => _TrailSalvamontCardState();
}

/// Trail-wide GSM signal verdict. [unknown] means a DEM grid exists but we lack
/// the terrain data to judge (empty DEM samples, no towers, or a trail with
/// fewer than two points) and must not be presented as either good or poor.
/// [hidden] means no DEM grid is loaded at all (the trail page before any
/// navigation): the signal line is omitted and only the distance is shown.
enum _TrailSignalStatus { good, partialOrPoor, unknown, hidden }

class _TrailSalvamontCardState extends ConsumerState<TrailSalvamontCard> {
  bool _showLocalDispatches = false;
  late _TrailSignalStatus _signalStatus;

  @override
  void initState() {
    super.initState();
    _signalStatus = widget.demGrid == null
        ? _TrailSignalStatus.hidden
        : _TrailSignalStatus.partialOrPoor;
    if (widget.hasFullGsmSignalOverride == null) {
      _evaluateTrailSignal();
    }
  }

  @override
  void didUpdateWidget(covariant TrailSalvamontCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hasFullGsmSignalOverride == null &&
        (oldWidget.trail.id != widget.trail.id ||
            oldWidget.gpx != widget.gpx ||
            oldWidget.demGrid != widget.demGrid ||
            oldWidget.spatialIndex != widget.spatialIndex)) {
      _evaluateTrailSignal();
    }
  }

  List<({double lat, double lon, double? ele})> _extractPoints() {
    final pts = <({double lat, double lon, double? ele})>[];
    if (widget.gpx != null) {
      for (final trk in widget.gpx!.trks) {
        for (final seg in trk.trksegs) {
          for (final wpt in seg.trkpts) {
            if (wpt.lat != null && wpt.lon != null) {
              pts.add((lat: wpt.lat!, lon: wpt.lon!, ele: wpt.ele));
            }
          }
        }
      }
    }
    if (pts.isEmpty && widget.trail.lat != null && widget.trail.lon != null) {
      pts.add((lat: widget.trail.lat!, lon: widget.trail.lon!, ele: null));
    }
    return pts;
  }

  void _setSignalStatus(_TrailSignalStatus status) {
    if (mounted && _signalStatus != status) {
      setState(() => _signalStatus = status);
    }
  }

  Future<void> _evaluateTrailSignal() async {
    // No real terrain data: a flat guess would make every tower look visible,
    // so never claim full GSM signal when no DEM grid is loaded; and with no
    // DEM at all there is nothing to report, so hide the signal line.
    final dem = widget.demGrid;
    if (dem == null) {
      _setSignalStatus(_TrailSignalStatus.hidden);
      return;
    }
    final pts = _extractPoints();
    if (pts.length < 2) {
      _setSignalStatus(_TrailSignalStatus.unknown);
      return;
    }
    try {
      final idx =
          widget.spatialIndex ?? await EmergencySpatialIndex.loadFromAsset();
      if (!mounted) return;
      if (idx.towers.isEmpty) {
        _setSignalStatus(_TrailSignalStatus.unknown);
        return;
      }

      final anchors = <({double lat, double lon, double? ele})>[
        pts.first,
        pts[pts.length ~/ 3],
        pts[(pts.length * 2) ~/ 3],
        pts.last,
      ];
      var anyUnknown = false;
      var allCovered = true;
      for (final a in anchors) {
        final rec = findBestGsm112SignalSpot(
          lat: a.lat,
          lon: a.lon,
          dem: dem,
          index: idx,
        );
        if (rec.terrainUnknown) {
          anyUnknown = true;
          break;
        }
        if (rec.status != GsmSignalStatus.alreadyLos) allCovered = false;
      }
      _setSignalStatus(
        anyUnknown
            ? _TrailSignalStatus.unknown
            : allCovered
            ? _TrailSignalStatus.good
            : _TrailSignalStatus.partialOrPoor,
      );
    } catch (_) {
      _setSignalStatus(_TrailSignalStatus.unknown);
    }
  }

  Locale _resolveLocale(BuildContext context) {
    final contextual = AppLocalizations.of(context);
    Locale? chosen;
    if (contextual != null) {
      chosen = Localizations.localeOf(context);
    } else {
      try {
        chosen = ref.watch(localeProvider);
      } catch (_) {}
      chosen ??= Localizations.maybeLocaleOf(context);
    }
    return resolveAppLocale(
      chosen,
      (widget.deviceLocale ?? currentDeviceLocale)(),
    );
  }

  Object? _cachedSummaryDs;
  Gpx? _cachedSummaryGpx;
  double? _cachedSummaryLat;
  double? _cachedSummaryLon;
  String? _cachedSummaryLocale;
  TrailSalvamontSummary? _cachedSummary;

  @override
  Widget build(BuildContext context) {
    final ds = ref.watch(salvamontDatasetProvider).value;
    if (ds == null) return const SizedBox.shrink();

    final effectiveLocale = _resolveLocale(context);
    final gpx = widget.trail.expand?.gpx;
    final lat = widget.trail.lat;
    final lon = widget.trail.lon;
    final localeCode = effectiveLocale.languageCode;
    if (!identical(_cachedSummaryDs, ds) ||
        !identical(_cachedSummaryGpx, gpx) ||
        _cachedSummaryLat != lat ||
        _cachedSummaryLon != lon ||
        _cachedSummaryLocale != localeCode) {
      final pts = _extractPoints();
      _cachedSummary = resolveTrailSalvamontSummary(
        ds,
        pts,
        localeCode: localeCode,
      );
      _cachedSummaryDs = ds;
      _cachedSummaryGpx = gpx;
      _cachedSummaryLat = lat;
      _cachedSummaryLon = lon;
      _cachedSummaryLocale = localeCode;
    }
    final summary = _cachedSummary;
    if (summary == null) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n =
        AppLocalizations.of(context) ?? lookupAppLocalizations(effectiveLocale);
    final base = summary.nearestBase;
    final baseLabel = _salvamontBaseLabel(base.point.name, base.point.massif);
    final distStr = formatDistance(
      base.distanceM,
      fractionDigits: 1,
      locale: effectiveLocale.languageCode,
    );

    final override = widget.hasFullGsmSignalOverride;
    final status = override == null
        ? _signalStatus
        : (override
              ? _TrailSignalStatus.good
              : _TrailSignalStatus.partialOrPoor);
    final distanceOnly = l10n.salvamont_distance_only(distStr);
    final distanceAndSignal = switch (status) {
      _TrailSignalStatus.good =>
        '$distanceOnly · ${l10n.salvamont_signal_good}',
      _TrailSignalStatus.unknown =>
        '$distanceOnly · ${l10n.salvamont_signal_unknown}',
      _TrailSignalStatus.partialOrPoor ||
      _TrailSignalStatus.hidden => distanceOnly,
    };

    return Container(
      key: const ValueKey('trail-salvamont-card'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: HiikoTokens.ink,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: Colors.white,
                  size: 17,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.salvamont_base_title(baseLabel),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              if (summary.crossesCountyBorder)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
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
                    summary.countyCodes.join(' / '),
                    style: TextStyle(
                      color: tokens.inkSecondary,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            distanceAndSignal,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: tokens.inkSecondary,
            ),
          ),
          if (summary.nearestRefuge != null) ...[
            const SizedBox(height: 3),
            Text(
              '⛺ ${summary.nearestRefuge!.point.name}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.inkSecondary,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey('salvamont-call-national'),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.actionPrimary,
                  foregroundColor: tokens.onActionPrimary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                icon: Icon(
                  Icons.phone_in_talk_rounded,
                  size: 16,
                  color: tokens.onActionPrimary,
                ),
                label: Text(
                  l10n.salvamont_call_short,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
                onPressed: () => dialPhone(ds.nationalDispatchPhone),
              ),
              OutlinedButton.icon(
                key: const ValueKey('salvamont-call-112'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: tokens.statusDanger,
                  side: BorderSide(
                    color: tokens.statusDanger,
                    width: tokens.borderWidth,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                icon: Icon(
                  Icons.emergency_outlined,
                  size: 16,
                  color: tokens.statusDanger,
                ),
                label: const Text(
                  '112',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
                onPressed: () => dialPhone(kEmergency112Phone),
              ),
            ],
          ),
          if (summary.services.isNotEmpty) ...[
            const SizedBox(height: 6),
            InkWell(
              key: const ValueKey('salvamont-local-toggle'),
              borderRadius: BorderRadius.circular(6),
              onTap: () =>
                  setState(() => _showLocalDispatches = !_showLocalDispatches),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  '${l10n.salvamont_more_numbers(summary.services.length)} ${_showLocalDispatches ? "▴" : "▾"}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
          if (_showLocalDispatches && summary.services.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final svcEntry in summary.services)
                  ActionChip(
                    key: ValueKey('salvamont-local-${svcEntry.service.id}'),
                    avatar: Icon(
                      Icons.call_outlined,
                      size: 14,
                      color: theme.colorScheme.onSurface,
                    ),
                    labelStyle: TextStyle(
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                    ),
                    label: Text(
                      '${svcEntry.service.shortName}: ${formatRoPhoneDisplay(svcEntry.service.primaryPhone)}',
                    ),
                    onPressed: () => dialPhone(svcEntry.service.primaryPhone),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Strips redundant "Baza / Post / Punct Salvamont" prefixes from dataset names
/// so `salvamont_base_title` ("Salvamont {name}") never repeats the word
/// "Salvamont" twice on one line.
String _salvamontBaseLabel(String rawName, String fallbackMassif) {
  var cleaned = rawName
      .trim()
      .replaceFirst(
        RegExp(
          r'^(?:(?:Baza|Post|Punct|Stația|Refugiul|Dispeceratul\s+Național)\s+)?Salvamont(?:\s*-\s*Salvaspeo)?\s*[:–—-]?\s*',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  if (cleaned.startsWith('(') &&
      cleaned.endsWith(')') &&
      !cleaned.substring(1, cleaned.length - 1).contains('(')) {
    cleaned = cleaned.substring(1, cleaned.length - 1).trim();
  }
  cleaned = cleaned
      .replaceAll(RegExp(r'\bSalvamont\b', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  if (cleaned.isNotEmpty) return cleaned;
  final massif = fallbackMassif.trim();
  return massif.isNotEmpty ? massif : rawName.trim();
}
