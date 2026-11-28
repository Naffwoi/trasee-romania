import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/sun_calc.dart';

const String kAnmNivologyBulletinUrl =
    'https://www.meteoromania.ro/avertizari/buletin-nivometeorologic/';

/// Warm terracotta sun accent (hue ~21.6°, safely outside 35°–60° yellow band).
const Color _kSolarTerracotta = Color(0xFFD98B5F);

typedef SlopeUrlLauncher = Future<bool> Function(Uri uri, {LaunchMode mode});

class SlopeLegendPill extends StatefulWidget {
  const SlopeLegendPill({
    super.key,
    @Deprecated('Locale comes from AppLocalizations.of(context)')
    this.isRo = true,
    this.urlLauncher,
  });

  @Deprecated('Locale comes from AppLocalizations.of(context)')
  final bool isRo;
  final SlopeUrlLauncher? urlLauncher;

  @override
  State<SlopeLegendPill> createState() => _SlopeLegendPillState();
}

class _SlopeLegendPillState extends State<SlopeLegendPill> {
  bool _showNote = false;

  Widget _band(String label, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      label,
      style: HiikoTokens.numbers.copyWith(
        color: fg,
        fontSize: 10,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final maxWidth = math.min(296.0, MediaQuery.sizeOf(context).width - 24.0);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Card(
        key: const ValueKey('slope-legend-pill'),
        color: tokens.surfaceCard.withValues(
          alpha: tokens.isSunMode ? 1.0 : 0.96,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      l10n.slope_legend_title,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w800,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message: l10n.slope_legend_note,
                    child: InkWell(
                      onTap: () => setState(() => _showNote = !_showNote),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.info_outline,
                          size: 14,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  _band('27–29°', const Color(0xFFEAB308), Colors.black),
                  _band('30–34°', const Color(0xFFF97316), Colors.white),
                  _band('35–44°', const Color(0xFFDC2626), Colors.white),
                  _band('45–49°', const Color(0xFF9333EA), Colors.white),
                  _band('50°+', const Color(0xFF1D4ED8), Colors.white),
                ],
              ),
              const SizedBox(height: 5),
              Wrap(
                spacing: 6,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    l10n.slope_avalanche_disclaimer,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 10,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  InkWell(
                    key: const ValueKey('slope-anm-bulletin-link'),
                    onTap: () => (widget.urlLauncher ?? launchUrl)(
                      Uri.parse(kAnmNivologyBulletinUrl),
                      mode: LaunchMode.externalApplication,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            l10n.anm_nivology_bulletin_link,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: HiikoTokens.fontFamily,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: tokens.actionPrimary,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.open_in_new,
                          size: 11,
                          color: tokens.actionPrimary,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_showNote) ...[
                const SizedBox(height: 5),
                Text(
                  l10n.slope_legend_note,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 10.5,
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SolarTimeScrubberCard extends StatelessWidget {
  const SolarTimeScrubberCard({
    super.key,
    required this.lat,
    required this.lon,
    required this.simulatedTime,
    required this.onChanged,
  });

  final double lat;
  final double lon;
  final DateTime simulatedTime;
  final ValueChanged<DateTime> onChanged;

  static String _hhMm(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final local = simulatedTime.toLocal();
    final mins = (local.hour * 60 + local.minute).clamp(300, 1320);
    final sun = getSunPosition(simulatedTime, lat, lon);
    final sunTimes = getSunTimes(simulatedTime, lat, lon);
    final sunset = sunTimes.sunset;
    final timeStr = _hhMm(local);
    final cardWidth = math.min(280.0, MediaQuery.sizeOf(context).width - 24.0);

    return Card(
      key: const ValueKey('solar-time-scrubber'),
      color: tokens.surfaceCard.withValues(
        alpha: tokens.isSunMode ? 1.0 : 0.96,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: SizedBox(
        width: cardWidth,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 2,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    l10n.solar_shadows_time(timeStr),
                    style: HiikoTokens.numbers.merge(
                      theme.textTheme.labelSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w800,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                  Text(
                    l10n.solar_alt_az(
                      sun.altitudeDeg.round(),
                      sun.azimuthDeg.round(),
                    ),
                    style: HiikoTokens.numbers.merge(
                      theme.textTheme.labelSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: tokens.inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (sunset != null) ...[
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.wb_twilight_rounded,
                      size: 13,
                      color: _kSolarTerracotta,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        l10n.sun_scrubber_sunset(_hhMm(sunset)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HiikoTokens.numbers.merge(
                          theme.textTheme.labelSmall?.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            color: tokens.inkSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: _kSolarTerracotta,
                  inactiveTrackColor: tokens.hairlineBorder,
                  thumbColor: tokens.actionPrimary,
                  overlayColor: tokens.actionPrimary.withValues(alpha: 0.14),
                  trackHeight: 3.5,
                ),
                child: Slider(
                  min: 300,
                  max: 1320,
                  value: mins.toDouble(),
                  onChanged: (v) {
                    final m = v.round();
                    onChanged(
                      DateTime(
                        local.year,
                        local.month,
                        local.day,
                        m ~/ 60,
                        m % 60,
                      ),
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
