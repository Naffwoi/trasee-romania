import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/weather/day_period_weather_aggregator.dart';

/// Compact 4-block day-period mountain weather breakdown card (`K2-2`).
class TrailDayPeriodsCard extends StatelessWidget {
  const TrailDayPeriodsCard({super.key, required this.periods});

  final List<DayPeriodWeatherSummary> periods;

  static String _periodLabel(AppLocalizations l10n, MountainDayPeriod period) {
    switch (period) {
      case MountainDayPeriod.overnight:
        return l10n.dayPeriodOvernight;
      case MountainDayPeriod.morning:
        return l10n.dayPeriodMorning;
      case MountainDayPeriod.midday:
        return l10n.dayPeriodMidday;
      case MountainDayPeriod.afternoon:
        return l10n.dayPeriodAfternoon;
    }
  }

  static String _formatTempRange(double minC, double maxC) {
    final minRounded = minC.round();
    final maxRounded = maxC.round();
    if (minRounded == maxRounded) {
      return '$maxRounded°C';
    }
    return '$minRounded° / $maxRounded°C';
  }

  static String _formatPrecip(double mm, {String? locale}) {
    if (mm <= 0.0) return '';
    return '${formatDecimal(mm, maxDecimals: 1, fixedDecimals: true, locale: locale)} mm';
  }

  @override
  Widget build(BuildContext context) {
    if (periods.isEmpty || periods.every((p) => !p.hasData)) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n = AppLocalizations.of(context)!;

    final hasFreezeAlert = periods.any((p) => p.overnightFreezeWarning);
    final hasWindHoldAlert = periods.any((p) => p.windHoldWarning);

    return Container(
      key: const ValueKey('trail-day-periods-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder.withValues(alpha: 0.45),
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.schedule_outlined,
                size: 16,
                color: tokens.inkSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.dayPeriodTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (hasFreezeAlert) ...[
            const SizedBox(height: 10),
            _AlertBanner(
              key: const ValueKey('trail-day-periods-freeze-alert'),
              icon: Icons.ac_unit_rounded,
              color: tokens.actionPrimary,
              message: l10n.rideVerdictOvernightFreezeAlert,
              tokens: tokens,
              theme: theme,
            ),
          ],
          if (hasWindHoldAlert) ...[
            const SizedBox(height: 8),
            _AlertBanner(
              key: const ValueKey('trail-day-periods-wind-alert'),
              icon: Icons.air_rounded,
              color: tokens.statusDanger,
              message: l10n.rideVerdictWindHoldRisk,
              tokens: tokens,
              theme: theme,
            ),
          ],
          const SizedBox(height: 10),
          for (var i = 0; i < periods.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            () {
              final p = periods[i];
              final isSnow =
                  p.hasData &&
                  p.tempMinC <= 0.0 &&
                  (p.precipMm > 0 || p.precipProbabilityPct > 0);
              final formattedMm = _formatPrecip(
                p.precipMm,
                locale: l10n.localeName,
              );
              final String precipText;
              if (!p.hasData) {
                precipText = '--';
              } else if (p.precipMm <= 0.0 && p.precipProbabilityPct <= 0) {
                precipText = '';
              } else if (formattedMm.isEmpty) {
                precipText = '${p.precipProbabilityPct}%';
              } else {
                precipText = isSnow
                    ? l10n.dayPeriodSnowPrecip(
                        p.precipProbabilityPct,
                        formattedMm,
                      )
                    : '${p.precipProbabilityPct}% · $formattedMm';
              }
              return _DayPeriodRow(
                summary: p,
                label: _periodLabel(l10n, p.period),
                tempText: p.hasData
                    ? _formatTempRange(p.tempMinC, p.tempMaxC)
                    : '--',
                precipText: precipText,
                isSnowPrecip: isSnow,
                tokens: tokens,
                theme: theme,
              );
            }(),
          ],
        ],
      ),
    );
  }
}

class _AlertBanner extends StatelessWidget {
  const _AlertBanner({
    super.key,
    required this.icon,
    required this.color,
    required this.message,
    required this.tokens,
    required this.theme,
  });

  final IconData icon;
  final Color color;
  final String message;
  final OutdoorTokens tokens;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: tokens.isSunMode ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: color.withValues(alpha: tokens.isSunMode ? 0.65 : 0.35),
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.inkPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayPeriodRow extends StatelessWidget {
  const _DayPeriodRow({
    required this.summary,
    required this.label,
    required this.tempText,
    required this.precipText,
    required this.isSnowPrecip,
    required this.tokens,
    required this.theme,
  });

  final DayPeriodWeatherSummary summary;
  final String label;
  final String tempText;
  final String precipText;
  final bool isSnowPrecip;
  final OutdoorTokens tokens;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final hasDanger = summary.windHoldWarning;
    final hasFreeze = summary.overnightFreezeWarning;

    final borderColor = hasDanger
        ? tokens.statusDanger.withValues(alpha: 0.6)
        : hasFreeze
        ? tokens.actionPrimary.withValues(alpha: 0.45)
        : tokens.hairlineBorder.withValues(alpha: 0.45);

    final bgColor = hasDanger
        ? tokens.statusDanger.withValues(alpha: tokens.isSunMode ? 0.10 : 0.06)
        : tokens.surfaceElevated;

    return Container(
      key: ValueKey('trail-day-period-${summary.period.name}'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: borderColor,
          width: (hasDanger || hasFreeze) ? 1.25 : tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              if (hasFreeze) ...[
                const SizedBox(width: 6),
                Icon(Icons.ac_unit_rounded, size: 15, color: tokens.inkSecondary),
              ],
              if (hasDanger) ...[
                const SizedBox(width: 6),
                Icon(Icons.air_rounded, size: 15, color: tokens.statusDanger),
              ],
              const SizedBox(width: 8),
              Text(
                tempText,
                style: tabularMetricStyle(
                  theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ) ??
                      TextStyle(
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _MetricItem(
                icon: Icons.air_rounded,
                iconColor: hasDanger ? tokens.statusDanger : tokens.inkSecondary,
                text: summary.hasData
                    ? '${summary.maxWindGustKmh.round()} km/h'
                    : '--',
                textColor: hasDanger ? tokens.statusDanger : tokens.inkSecondary,
                fontWeight: hasDanger ? FontWeight.w700 : FontWeight.w500,
                theme: theme,
              ),
              if (precipText.isNotEmpty)
                _MetricItem(
                  icon: isSnowPrecip
                      ? Icons.ac_unit_rounded
                      : Icons.water_drop_outlined,
                  iconColor: tokens.inkSecondary,
                  text: precipText,
                  textColor: tokens.inkSecondary,
                  fontWeight: FontWeight.w500,
                  theme: theme,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricItem extends StatelessWidget {
  const _MetricItem({
    required this.icon,
    required this.iconColor,
    required this.text,
    required this.textColor,
    required this.fontWeight,
    required this.theme,
  });

  final IconData icon;
  final Color iconColor;
  final String text;
  final Color textColor;
  final FontWeight fontWeight;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: iconColor),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: tabularMetricStyle(
              theme.textTheme.bodySmall?.copyWith(
                    color: textColor,
                    fontWeight: fontWeight,
                  ) ??
                  TextStyle(color: textColor, fontWeight: fontWeight),
            ),
          ),
        ),
      ],
    );
  }
}
