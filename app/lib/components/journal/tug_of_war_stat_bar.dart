import 'package:flutter/material.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/journal/activity_compare_engine.dart'
    show ActivityCompareEngine;

/// Reusable bidirectional tug-of-war metric comparison bar (`CK-9`).
///
/// Displays [metricLabel], an optional [deltaBadge] highlighting the leading
/// margin, formatted [valueALabel] / [valueBLabel] readouts with tabular
/// figures, and a proportional split bar calibrated to [OutdoorTokens].
///
/// Designed for both side-by-side activity comparison (`K3-3`) and season-over-
/// season comparison (`K4-3`) without overflowing down to `320 px` width.
class TugOfWarStatBar extends StatelessWidget {
  const TugOfWarStatBar({
    super.key,
    required this.metricLabel,
    required this.valueALabel,
    required this.valueBLabel,
    required this.valueA,
    required this.valueB,
    this.deltaBadge,
    this.colorA,
    this.colorB,
    this.semanticsLabel,
  });

  final String metricLabel;
  final String valueALabel;
  final String valueBLabel;
  final double valueA;
  final double valueB;
  final String? deltaBadge;
  final Color? colorA;
  final Color? colorB;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);

    final effectiveColorA = colorA ?? tokens.actionPrimary;
    final effectiveColorB = colorB ?? tokens.statusWarning;

    final safeA = valueA.isFinite && valueA > 0.0 ? valueA : 0.0;
    final safeB = valueB.isFinite && valueB > 0.0 ? valueB : 0.0;
    final bothZero = safeA == 0.0 && safeB == 0.0;
    final ratios = ActivityCompareEngine.tugOfWarRatios(safeA, safeB);

    final badge = deltaBadge?.trim();
    final hasBadge = badge != null && badge.isNotEmpty;
    final aLeads = safeA > safeB;
    final bLeads = safeB > safeA;
    final leadColor = aLeads
        ? effectiveColorA
        : (bLeads ? effectiveColorB : tokens.inkSecondary);

    final valueStyleBase =
        theme.textTheme.bodyMedium ?? const TextStyle(fontSize: 14);
    final valueStyle = tabularMetricStyle(
      valueStyleBase.copyWith(
        fontWeight: FontWeight.w700,
        color: tokens.inkPrimary,
      ),
    );

    return Semantics(
      label:
          semanticsLabel ??
          '$metricLabel: $valueALabel vs $valueBLabel${hasBadge ? ', $badge' : ''}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  metricLabel,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: tokens.inkSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (hasBadge)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: leadColor.withValues(
                        alpha: tokens.isSunMode ? 0.14 : 0.12,
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: leadColor.withValues(alpha: 0.45),
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Text(
                      badge,
                      style: tabularMetricStyle(
                        (theme.textTheme.labelSmall ??
                                const TextStyle(fontSize: 11))
                            .copyWith(
                              color: tokens.inkPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _ColorDot(color: effectiveColorA),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  valueALabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: valueStyle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  valueBLabel,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: valueStyle,
                ),
              ),
              const SizedBox(width: 6),
              _ColorDot(color: effectiveColorB),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              if (!width.isFinite || width <= 0) {
                return const SizedBox(height: 10);
              }
              return _BidirectionalBarTrack(
                width: width,
                ratioA: ratios.ratioA,
                ratioB: ratios.ratioB,
                bothZero: bothZero,
                colorA: effectiveColorA,
                colorB: effectiveColorB,
                tokens: tokens,
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _BidirectionalBarTrack extends StatelessWidget {
  const _BidirectionalBarTrack({
    required this.width,
    required this.ratioA,
    required this.ratioB,
    required this.bothZero,
    required this.colorA,
    required this.colorB,
    required this.tokens,
  });

  final double width;
  final double ratioA;
  final double ratioB;
  final bool bothZero;
  final Color colorA;
  final Color colorB;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    const height = 10.0;
    const gap = 2.0;

    if (bothZero) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: tokens.hairlineBorder.withValues(alpha: 0.4),
                ),
              ),
              Positioned(
                left: (width * 0.5) - 1.0,
                top: 0,
                bottom: 0,
                width: 2.0,
                child: ColoredBox(color: tokens.canvas.withValues(alpha: 0.9)),
              ),
            ],
          ),
        ),
      );
    }

    final hasBoth = ratioA > 0.0 && ratioB > 0.0 && width > gap * 2;
    final usableWidth = hasBoth ? width - gap : width;
    final widthA = (usableWidth * ratioA).clamp(0.0, usableWidth);
    final widthB = (usableWidth * ratioB).clamp(0.0, usableWidth);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: tokens.hairlineBorder.withValues(alpha: 0.25),
              ),
            ),
            if (widthA > 0)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: widthA,
                child: ColoredBox(color: colorA),
              ),
            if (widthB > 0)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: widthB,
                child: ColoredBox(color: colorB),
              ),
            Positioned(
              left: (width * 0.5) - 1.0,
              top: 0,
              bottom: 0,
              width: 2.0,
              child: ColoredBox(color: tokens.canvas.withValues(alpha: 0.85)),
            ),
          ],
        ),
      ),
    );
  }
}
