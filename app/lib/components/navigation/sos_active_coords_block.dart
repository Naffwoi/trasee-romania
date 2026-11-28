import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hiiko/components/navigation/rescue_coordinates_and_signal_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/app_locale.dart';
import 'package:hiiko/util/emergency/gsm_viewshed.dart'
    show EmergencySpatialIndex;
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';
import 'package:hiiko/util/format.dart' show formatDistance, formatElevation;

/// The texts the SOS widgets read: the contextual [AppLocalizations] first;
/// else an explicit [ro] (`true` -> Romanian, `false` -> English); else the
/// shared [resolveAppLocale] rule over the contextual locale and the phone's
/// language (English when unsupported). Never a hardcoded Romanian default.
AppLocalizations sosL10nOf(BuildContext context, bool? ro) =>
    AppLocalizations.of(context) ??
    (ro != null
        ? lookupAppLocalizations(Locale(ro ? 'ro' : 'en'))
        : lookupAppLocalizations(
            resolveAppLocale(
              Localizations.maybeLocaleOf(context),
              currentDeviceLocale(),
            ),
          ));

String sosReasonLabel(AppLocalizations l10n, SosReason reason) =>
    switch (reason) {
      SosReason.lost => l10n.sos_reason_lost,
      SosReason.injury => l10n.sos_reason_injury,
      SosReason.exhaustion => l10n.sos_reason_exhaustion,
      SosReason.other => l10n.sos_reason_other,
    };

const int kSosLocationAgeWarnAfterSec = 120;

bool isSosLocationAgeWarning(int? ageSec) =>
    ageSec != null && ageSec > kSosLocationAgeWarnAfterSec;

String formatSosLocationAge(AppLocalizations l10n, int ageSec) {
  final clamped = ageSec < 0 ? 0 : ageSec;
  if (clamped < 60) return l10n.sos_location_age_seconds(clamped);
  if (clamped < 3600) return l10n.sos_location_age_minutes(clamped ~/ 60);
  return l10n.sos_location_age_hours(clamped ~/ 3600);
}

class SosLocationAgeBadge extends StatelessWidget {
  const SosLocationAgeBadge({
    super.key,
    required this.ageSec,
    required this.l10n,
  });

  final int ageSec;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final text = formatSosLocationAge(l10n, ageSec);
    final warn = isSosLocationAgeWarning(ageSec);
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: warn ? HiikoTokens.dangerText : Colors.white.withValues(alpha: 0.9),
      fontWeight: warn ? FontWeight.w900 : FontWeight.w600,
    );
    if (!warn) {
      return Text(
        text,
        key: const ValueKey('sos-location-age'),
        style: style,
      );
    }
    return Container(
      key: const ValueKey('sos-location-age-warning'),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 14,
            color: HiikoTokens.dangerText,
          ),
          const SizedBox(width: 4),
          Text(text, key: const ValueKey('sos-location-age'), style: style),
        ],
      ),
    );
  }
}

/// Compact "You are here" coordinates, altitude, copy button, and nearest
/// Salvamont base line shown inside active, sending, and failed SOS cards.
class SosActiveCoordsBlock extends StatefulWidget {
  const SosActiveCoordsBlock({
    super.key,
    required this.lat,
    required this.lon,
    this.ele,
    this.salvamont,
    this.isRo,
    this.l10n,
    this.dialer,
    this.accuracyM,
    this.locationAgeSec,
    this.spatialIndex,
  });

  final double lat;
  final double lon;
  final double? ele;

  /// GPS accuracy in metres, when known (goes into the copied text).
  final double? accuracyM;

  /// Age in seconds of the GPS fix when sent/captured.
  final int? locationAgeSec;

  /// Test seam; defaults to the bundled landmark index.
  final EmergencySpatialIndex? spatialIndex;
  final NearestSalvamontResolution? salvamont;
  final bool? isRo;
  final AppLocalizations? l10n;
  final Future<void> Function(String number)? dialer;

  static bool hasValidCoordinates(double? lat, double? lon) =>
      lat != null &&
      lon != null &&
      lat.isFinite &&
      lon.isFinite &&
      !(lat == 0 && lon == 0);

  @override
  State<SosActiveCoordsBlock> createState() => _SosActiveCoordsBlockState();
}

class _SosActiveCoordsBlockState extends State<SosActiveCoordsBlock> {
  EmergencySpatialIndex? _loadedIndex;

  @override
  void initState() {
    super.initState();
    if (widget.spatialIndex == null) {
      EmergencySpatialIndex.loadFromAsset().then((idx) {
        if (mounted) setState(() => _loadedIndex = idx);
      });
    }
  }

  /// The text the form copies for the same position, landmark and accuracy.
  String _clipboardText(double? eleM, String fallback) {
    try {
      final lm = (widget.spatialIndex ?? _loadedIndex)?.findNearestLandmark(
        widget.lat,
        widget.lon,
      );
      return formatRescueCoordinates(
        lat: widget.lat,
        lon: widget.lon,
        elevationM: eleM,
        accuracyM: widget.accuracyM,
        landmark: lm != null
            ? (name: lm.name, lat: lm.lat, lon: lm.lon, eleM: lm.eleM)
            : null,
      ).clipboardFullCardRo;
    } catch (_) {
      return fallback;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lat = widget.lat;
    final lon = widget.lon;
    final ele = widget.ele;
    final salvamont = widget.salvamont;
    if (!SosActiveCoordsBlock.hasValidCoordinates(lat, lon)) {
      return const SizedBox.shrink();
    }
    final l10n = widget.l10n ?? sosL10nOf(context, widget.isRo);
    final theme = Theme.of(context);
    final pair = formatSosCoordPair(lat, lon, localeName: l10n.localeName);
    final dial = widget.dialer ?? dialPhone;
    final eleM = (ele != null && ele.isFinite && ele > 0) ? ele : null;
    final base = salvamont?.nearestBases.firstOrNull;
    final basePhone = base?.effectivePhone.trim();
    final hasBase = base != null && basePhone != null && basePhone.isNotEmpty;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.sos_active_here,
            style: theme.textTheme.labelSmall?.copyWith(
              color: Colors.white.withValues(alpha: 0.88),
              fontWeight: FontWeight.w700,
            ),
          ),
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    pair,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('sos-active-copy-coords'),
                tooltip: l10n.sos_copy_coords,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: EdgeInsets.zero,
                onPressed: () async {
                  final copyText = _clipboardText(eleM, pair);
                  await Clipboard.setData(ClipboardData(text: copyText));
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(l10n.sos_copied),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                },
                icon: const Icon(
                  Icons.copy_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          if (eleM != null)
            Text(
              formatElevation(eleM),
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.white.withValues(alpha: 0.92),
                fontWeight: FontWeight.w600,
              ),
            ),
          if (widget.locationAgeSec != null) ...[
            const SizedBox(height: 3),
            SosLocationAgeBadge(ageSec: widget.locationAgeSec!, l10n: l10n),
          ],
          if (hasBase) ...[
            const SizedBox(height: 4),
            InkWell(
              key: const ValueKey('sos-active-nearest-base'),
              borderRadius: BorderRadius.circular(6),
              onTap: () => dial(basePhone),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    const Icon(Icons.call, size: 13, color: Colors.white),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        l10n.sos_active_nearest_base(
                          base.point.name,
                          formatRoPhoneDisplay(basePhone),
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                          decorationColor: Colors.white.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Two phone buttons side by side when they fit, one under the other when the
/// card is narrow (Explore at 320 dp is 228 px wide), so the Salvamont number
/// is never shrunk to an unreadable size.
class SosPhoneButtonsLayout extends StatelessWidget {
  const SosPhoneButtonsLayout({
    super.key,
    required this.first,
    required this.second,
  });

  /// Below this width the two buttons are stacked.
  static const double stackBelowWidth = 320;

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < stackBelowWidth) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 8), second],
          );
        }
        return Row(
          children: [
            first,
            const SizedBox(width: 8),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

/// Row with the direct "112" and "Salvamont 0725 826 668" call buttons used on
/// the active, expired, and sending SOS cards.
class SosEmergencyPhoneButtonsRow extends StatelessWidget {
  const SosEmergencyPhoneButtonsRow({super.key, this.isRo, this.dialer});

  final bool? isRo;
  final Future<void> Function(String number)? dialer;

  @override
  Widget build(BuildContext context) {
    final l10n = sosL10nOf(context, isRo);
    final dial = dialer ?? dialPhone;
    final style = OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: BorderSide(color: Colors.white.withValues(alpha: 0.6)),
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    );
    return SosPhoneButtonsLayout(
      first: OutlinedButton.icon(
        key: const ValueKey('sos-active-112-btn'),
        style: style,
        onPressed: () => dial(kEmergency112Phone),
        icon: const Icon(Icons.phone, size: 15),
        label: const Text('112'),
      ),
      second: OutlinedButton.icon(
        key: const ValueKey('sos-active-salvamont-btn'),
        style: style,
        onPressed: () => dial(kSalvamontNationalPhone),
        icon: const Icon(Icons.phone, size: 15),
        label: Text(
          l10n.sos_active_salvamont_national(kSalvamontNationalDisplay),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelLarge
              ?.copyWith(color: Colors.white),
        ),
      ),
    );
  }
}

class SosNearestSalvamontCard extends StatelessWidget {
  const SosNearestSalvamontCard({
    super.key,
    required this.resolution,
    this.isRo,
    this.l10n,
    this.onRouteToSalvamont,
  });

  final NearestSalvamontResolution resolution;
  final bool? isRo;
  final AppLocalizations? l10n;
  final ValueChanged<SalvamontPoint>? onRouteToSalvamont;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = this.l10n ?? sosL10nOf(context, isRo);
    final localeCode = l10n.localeName;
    final primary = resolution.nearestBases.first;
    final distStr = formatDistance(
      primary.distanceM,
      fractionDigits: 1,
      locale: localeCode,
    );

    return Container(
      key: const ValueKey('sos-salvamont-nearest-card'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${primary.point.name} ($distStr ${primary.cardinal})',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (resolution.isRidgeBorderZone)
                Container(
                  key: const ValueKey('sos-ridge-border-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? HiikoTokens.darkDangerBg
                        : HiikoTokens.dangerBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: tokens.statusWarning.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    l10n.sos_salvamont_ridge(
                      resolution.borderCountyCodes.join(' / '),
                    ),
                    style: TextStyle(
                      color: tokens.statusWarning,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          if (resolution.nearestRefuge != null &&
              resolution.nearestRefuge!.distanceM < primary.distanceM) ...[
            const SizedBox(height: 3),
            Row(
              children: [
                Icon(
                  Icons.cabin_rounded,
                  size: 13,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${resolution.nearestRefuge!.point.name} (${formatDistance(resolution.nearestRefuge!.distanceM, fractionDigits: 1, locale: localeCode)})',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final svcEntry in resolution.activeServices)
                OutlinedButton.icon(
                  key: ValueKey('sos-call-local-${svcEntry.service.id}'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                  onPressed: () => dialPhone(svcEntry.service.primaryPhone),
                  icon: const Icon(Icons.call, size: 13),
                  label: Text(
                    '${svcEntry.service.shortName}: ${formatRoPhoneDisplay(svcEntry.service.primaryPhone)}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          if (onRouteToSalvamont != null) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey('sos-route-to-salvamont-btn'),
              style: FilledButton.styleFrom(
                backgroundColor: HiikoTokens.forest,
                foregroundColor: Colors.white,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => onRouteToSalvamont!(primary.point),
              icon: const Icon(Icons.route, size: 15),
              label: Text(
                l10n.sos_terrain_route_to(primary.point.name),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
