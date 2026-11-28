import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/components/map/terrain_overlay_controls.dart'
    show SlopeUrlLauncher, kAnmNivologyBulletinUrl;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/route_avalanche_exposure_analyzer.dart';

/// Compact offline DEM steep slope-exposure summary banner (`CK-7`).
class AvalancheExposureSummaryBanner extends StatelessWidget {
  const AvalancheExposureSummaryBanner({
    super.key,
    required this.report,
    this.urlLauncher,
  });

  static const Color band27To29Color = Color(0xFFEAB308);
  static const Color band30To34Color = Color(0xFFF97316);
  static const Color band35To44Color = Color(0xFFDC2626);
  static const Color band45PlusColor = Color(0xFF9333EA);

  final RouteAvalancheExposureReport report;
  final SlopeUrlLauncher? urlLauncher;

  static AppLocalizations _resolveL10n(BuildContext context) {
    final existing = AppLocalizations.of(context);
    if (existing != null) return existing;
    final locale = Localizations.maybeLocaleOf(context);
    if (locale != null && AppLocalizations.delegate.isSupported(locale)) {
      return lookupAppLocalizations(locale);
    }
    return lookupAppLocalizations(const Locale('en'));
  }

  Color _accentColor(OutdoorTokens tokens) {
    if (!report.hasDemCoverage) return tokens.inkSecondary;
    if (report.meters45PlusDeg > 0) return band45PlusColor;
    if (report.meters35To44Deg > 0) return band35To44Color;
    if (report.meters30To34Deg > 0) return band30To34Color;
    if (report.meters27To29Deg > 0) return band27To29Color;
    return tokens.statusSafe;
  }

  IconData _leadingIcon() {
    if (!report.hasDemCoverage) return Icons.terrain_outlined;
    if (report.metersIn30PlusDeg > 0) return Icons.warning_amber_rounded;
    return Icons.verified_user_outlined;
  }

  List<_SlopeBandEntry> _nonZeroBands() {
    return <_SlopeBandEntry>[
      if (report.meters27To29Deg > 0)
        _SlopeBandEntry(
          label: '27–29°',
          meters: report.meters27To29Deg,
          color: band27To29Color,
        ),
      if (report.meters30To34Deg > 0)
        _SlopeBandEntry(
          label: '30–34°',
          meters: report.meters30To34Deg,
          color: band30To34Color,
        ),
      if (report.meters35To44Deg > 0)
        _SlopeBandEntry(
          label: '35–44°',
          meters: report.meters35To44Deg,
          color: band35To44Color,
        ),
      if (report.meters45PlusDeg > 0)
        _SlopeBandEntry(
          label: '45+°',
          meters: report.meters45PlusDeg,
          color: band45PlusColor,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n = _resolveL10n(context);
    final accent = _accentColor(tokens);
    final hasSteepExposure = report.hasDemCoverage && report.metersIn30PlusDeg > 0;
    final bands = report.hasDemCoverage ? _nonZeroBands() : const <_SlopeBandEntry>[];
    final borderColor = hasSteepExposure
        ? accent.withValues(alpha: tokens.isSunMode ? 0.9 : 0.45)
        : tokens.hairlineBorder;

    return Container(
      key: const ValueKey('avalanche-exposure-summary-banner'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(_leadingIcon(), size: 18, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.avalancheExposureTitle,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (!report.hasDemCoverage)
            Text(
              l10n.avalancheExposureOfflineHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.inkSecondary,
              ),
            )
          else ...[
            Text(
              hasSteepExposure
                  ? l10n.avalancheExposureSteepSummary(
                      report.metersIn30PlusDeg.round(),
                      report.maxSlopeDeg.round(),
                    )
                  : l10n.avalancheExposureSafeLowAngle(
                      report.maxSlopeDeg.round(),
                    ),
              style: tabularMetricStyle(
                (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                  color: tokens.inkPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (hasSteepExposure && report.dominantHighExposureAspect != null) ...[
              const SizedBox(height: 4),
              Text(
                l10n.avalancheExposureAspectLabel(
                  report.dominantHighExposureAspect!,
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.inkSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (bands.isNotEmpty) ...[
              const SizedBox(height: 8),
              _SlopeBandBar(bands: bands),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  for (final band in bands)
                    _SlopeBandChip(
                      band: band,
                      textStyle: tabularMetricStyle(
                        (theme.textTheme.labelSmall ?? const TextStyle())
                            .copyWith(
                              color: tokens.inkPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                l10n.slope_avalanche_disclaimer,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.inkSecondary,
                ),
              ),
              InkWell(
                key: const ValueKey('avalanche-banner-anm-link'),
                onTap: () => (urlLauncher ?? launchUrl)(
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
                          color: tokens.actionPrimary,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.open_in_new,
                      size: 12,
                      color: tokens.actionPrimary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SlopeBandEntry {
  const _SlopeBandEntry({
    required this.label,
    required this.meters,
    required this.color,
  });

  final String label;
  final double meters;
  final Color color;
}

class _SlopeBandBar extends StatelessWidget {
  const _SlopeBandBar({required this.bands});

  final List<_SlopeBandEntry> bands;

  @override
  Widget build(BuildContext context) {
    final total = bands.fold<double>(0.0, (sum, b) => sum + b.meters);
    if (total <= 0) return const SizedBox.shrink();

    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 8,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 0.0;
            return Row(
              children: [
                for (final band in bands)
                  SizedBox(
                    width: maxWidth * (band.meters / total),
                    height: 8,
                    child: ColoredBox(color: band.color),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SlopeBandChip extends StatelessWidget {
  const _SlopeBandChip({
    required this.band,
    required this.textStyle,
  });

  final _SlopeBandEntry band;
  final TextStyle textStyle;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: band.color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          '${band.label} · ${band.meters.round()} m',
          style: textStyle,
        ),
      ],
    );
  }
}
