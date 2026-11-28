import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/emergency/gsm_viewshed.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

/// Formats [lat] and [lon] using invariant dot decimal separator and 5
/// decimal places (`45.41800, 25.53100`) regardless of UI locale.
String formatSosCoordPair(
  double lat,
  double lon, {
  required String localeName,
}) {
  return formatCoordinates(lat, lon);
}

/// Pinned "Ești aici" card for the Calm SOS screen (DD-3.1).
/// Shows locale-formatted 4-decimal coordinates, nearest peak/landmark with
/// altitude, one-tap copy (`clipboardFullCardRo` + `sos_copied` snackbar), and
/// a collapsible "Alte formate" section holding DMS/UTM/Plus Code, SMS actions,
/// and the 113 note.
class SosHereCard extends StatefulWidget {
  const SosHereCard({
    super.key = const ValueKey('rescue-coordinates-card'),
    this.lat,
    this.lon,
    this.elevationM,
    this.accuracyM,
    this.reasonRo = 'Urgență',
    this.demGrid,
    this.spatialIndex,
    this.isApproximate = false,
    this.locatingText,
    this.approximateText,
    this.initiallyExpandedFormats = false,
  });

  final double? lat;
  final double? lon;
  final double? elevationM;
  final double? accuracyM;
  final String reasonRo;
  final DemTileGrid? demGrid;
  final EmergencySpatialIndex? spatialIndex;
  final bool isApproximate;
  final String? locatingText;
  final String? approximateText;
  final bool initiallyExpandedFormats;

  @override
  State<SosHereCard> createState() => _SosHereCardState();
}

class _SosHereCardState extends State<SosHereCard> {
  EmergencySpatialIndex? _loadedIndex;
  late bool _formatsExpanded;
  bool _copied = false;
  Timer? _copiedResetTimer;

  @override
  void initState() {
    super.initState();
    _formatsExpanded = widget.initiallyExpandedFormats;
    if (widget.spatialIndex == null) {
      EmergencySpatialIndex.loadFromAsset().then((idx) {
        if (mounted) setState(() => _loadedIndex = idx);
      });
    }
  }

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _launchSms(String recipient, String asciiBody) async {
    final isIOS = !kIsWeb && Platform.isIOS;
    final uri = buildEmergencySmsUri(
      recipient: recipient,
      asciiBody: asciiBody,
      isIOS: isIOS,
    );
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  String _formatCoordPair(double lat, double lon, String localeName) =>
      formatSosCoordPair(lat, lon, localeName: localeName);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n =
        AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('ro'));
    final lat = widget.lat;
    final lon = widget.lon;

    if (lat == null || lon == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: theme.colorScheme.outline.withValues(alpha: 0.55),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.gps_not_fixed,
              size: 18,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.locatingText ?? l10n.sos_locating,
                key: const ValueKey('sos-coords-locating'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final activeIndex = widget.spatialIndex ?? _loadedIndex;
    final lm = activeIndex?.findNearestLandmark(lat, lon);
    final sampledEle =
        widget.elevationM ?? widget.demGrid?.sampleElevation(lat, lon);
    final bundle = formatRescueCoordinates(
      lat: lat,
      lon: lon,
      elevationM: sampledEle,
      accuracyM: widget.accuracyM,
      reasonRo: widget.reasonRo,
      landmark: lm != null
          ? (name: lm.name, lat: lm.lat, lon: lm.lon, eleM: lm.eleM)
          : null,
    );
    final displayEle = bundle.elevationM ?? lm?.eleM;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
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
              Expanded(
                child: Text(
                  l10n.sos_you_are_here,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('rescue-copy-coords-btn'),
                tooltip: l10n.sos_copy_coords,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                visualDensity: VisualDensity.compact,
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: bundle.clipboardFullCardRo),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(l10n.sos_copied),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  setState(() => _copied = true);
                  _copiedResetTimer?.cancel();
                  _copiedResetTimer = Timer(const Duration(seconds: 2), () {
                    if (mounted) setState(() => _copied = false);
                  });
                },
                icon: Icon(
                  _copied ? Icons.check_rounded : Icons.copy_rounded,
                  size: 19,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _formatCoordPair(lat, lon, l10n.localeName),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (lm != null && displayEle != null) ...[
            const SizedBox(height: 3),
            Text(
              l10n.sos_near_place_alt(lm.name, formatGroupedInt(displayEle)),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ] else if (displayEle != null) ...[
            const SizedBox(height: 3),
            Text(
              formatElevation(displayEle.toDouble()),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (widget.isApproximate) ...[
            const SizedBox(height: 4),
            Row(
              key: const ValueKey('sos-approximate-location-note'),
              children: [
                Icon(
                  Icons.info_outline,
                  size: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    widget.approximateText ?? l10n.sos_location_approximate,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          InkWell(
            key: const ValueKey('sos-more-formats-btn'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _formatsExpanded = !_formatsExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.sos_more_formats,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  Icon(
                    _formatsExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (_formatsExpanded) ...[
            const SizedBox(height: 6),
            SelectableText(
              [
                'WGS84: ${bundle.wgs84Decimal}',
                'DMS:   ${bundle.wgs84Dms}',
                'UTM:   ${bundle.utm.formatted}',
                'Plus:  ${bundle.plusCode}',
              ].join('\n'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                fontSize: 11.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('sos-sms-coords-btn'),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                    onPressed: () =>
                        _launchSms(kSalvamontNationalPhone, bundle.sms113AsciiBody),
                    icon: const Icon(Icons.sms_outlined, size: 15),
                    label: Text(
                      l10n.sos_sms_coords_btn,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('sos-sms-113-btn'),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                    onPressed: () => _launchSms('113', bundle.sms113AsciiBody),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        l10n.sos_sms_113_btn,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              l10n.sos_footer,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Backward-compatible alias wrapper delegating to [SosHereCard].
class RescueCoordinatesAndSignalCard extends StatelessWidget {
  const RescueCoordinatesAndSignalCard({
    super.key = const ValueKey('rescue-coordinates-card'),
    this.lat,
    this.lon,
    this.elevationM,
    this.accuracyM,
    this.reasonRo = 'Urgență',
    this.demGrid,
    this.trailPoints = const <Geographic>[],
    this.isApproximate = false,
    this.locatingText,
    this.approximateText,
    this.initiallyExpandedFormats = false,
  });

  final double? lat;
  final double? lon;
  final double? elevationM;
  final double? accuracyM;
  final String reasonRo;
  final DemTileGrid? demGrid;
  final List<Geographic> trailPoints;
  final bool isApproximate;
  final String? locatingText;
  final String? approximateText;
  final bool initiallyExpandedFormats;

  @override
  Widget build(BuildContext context) {
    return SosHereCard(
      key: key,
      lat: lat,
      lon: lon,
      elevationM: elevationM,
      accuracyM: accuracyM,
      reasonRo: reasonRo,
      demGrid: demGrid,
      isApproximate: isApproximate,
      locatingText: locatingText,
      approximateText: approximateText,
      initiallyExpandedFormats: initiallyExpandedFormats,
    );
  }
}
