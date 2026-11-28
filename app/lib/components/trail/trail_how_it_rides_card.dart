import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/surface_verdict.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Terracotta accent for granular/transformed snow (hue ~21.6°, outside the
/// forbidden 35°–60° yellow/gold band).
const Color _kGranularTerracotta = Color(0xFFD98B5F);

/// Earth brown accent for mud surface conditions (hue ~20.9°).
const Color _kMudEarth = Color(0xFF7A4F38);

/// Ordered snow surface firmness categories rendered in the proportional bar
/// and quick-vote chip picker (`Powder -> Packed -> Granular -> Icy -> Wet`).
const List<SurfaceFirmness> kSnowSurfaceFirmnessOrder = <SurfaceFirmness>[
  SurfaceFirmness.powder,
  SurfaceFirmness.packed,
  SurfaceFirmness.granular,
  SurfaceFirmness.icy,
  SurfaceFirmness.wet,
];

/// Localized label for a [SurfaceFirmness] classification.
String surfaceFirmnessLabel(AppLocalizations l10n, SurfaceFirmness firmness) {
  switch (firmness) {
    case SurfaceFirmness.powder:
      return l10n.rideVerdictFirmnessPowder;
    case SurfaceFirmness.packed:
      return l10n.rideVerdictFirmnessPacked;
    case SurfaceFirmness.granular:
      return l10n.rideVerdictFirmnessGranular;
    case SurfaceFirmness.icy:
      return l10n.rideVerdictFirmnessIcy;
    case SurfaceFirmness.wet:
      return l10n.rideVerdictFirmnessWet;
    case SurfaceFirmness.mud:
      return l10n.trail_condition_noroi;
  }
}

/// Semantic segment color for a [SurfaceFirmness] value calibrated to the
/// hiiko palette (zero yellow/gold, zero SOS red).
Color surfaceFirmnessColor(SurfaceFirmness firmness) {
  switch (firmness) {
    case SurfaceFirmness.powder:
      return HiikoTokens.cabinet;
    case SurfaceFirmness.packed:
      return HiikoTokens.forest;
    case SurfaceFirmness.granular:
      return _kGranularTerracotta;
    case SurfaceFirmness.icy:
      return HiikoTokens.dangerText;
    case SurfaceFirmness.wet:
      return HiikoTokens.textMuted;
    case SurfaceFirmness.mud:
      return _kMudEarth;
  }
}

/// Fused community + weather trail snow surface verdict card (`K2-3`).
class TrailHowItRidesCard extends StatefulWidget {
  const TrailHowItRidesCard({
    super.key,
    required this.verdict,
    this.onVoteSelected,
    this.isSubmitting = false,
    this.selectedFirmness,
    this.initiallyExpandedPicker = false,
  });

  final TrailRideVerdict verdict;
  final ValueChanged<SurfaceFirmness>? onVoteSelected;
  final bool isSubmitting;
  final SurfaceFirmness? selectedFirmness;
  final bool initiallyExpandedPicker;

  @override
  State<TrailHowItRidesCard> createState() => _TrailHowItRidesCardState();
}

class _TrailHowItRidesCardState extends State<TrailHowItRidesCard> {
  late bool _pickerExpanded = widget.initiallyExpandedPicker;
  SurfaceFirmness? _localSelected;

  @override
  void didUpdateWidget(covariant TrailHowItRidesCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedFirmness != oldWidget.selectedFirmness &&
        widget.selectedFirmness != null) {
      _localSelected = widget.selectedFirmness;
    }
  }

  List<_FirmnessSegment> _buildSegments() {
    final scores = widget.verdict.firmnessScores;
    final positive = <_FirmnessSegment>[];
    for (final firmness in kSnowSurfaceFirmnessOrder) {
      final raw = scores[firmness];
      if (raw != null && raw.isFinite && raw > 0.0) {
        positive.add(
          _FirmnessSegment(
            firmness: firmness,
            weight: raw,
            color: surfaceFirmnessColor(firmness),
          ),
        );
      }
    }
    if (positive.isNotEmpty) return positive;

    final fallback = kSnowSurfaceFirmnessOrder.contains(widget.verdict.firmness)
        ? widget.verdict.firmness
        : SurfaceFirmness.packed;
    return <_FirmnessSegment>[
      _FirmnessSegment(
        firmness: fallback,
        weight: 1.0,
        color: surfaceFirmnessColor(fallback),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n = AppLocalizations.of(context)!;
    final isDark = theme.brightness == Brightness.dark && !tokens.isSunMode;

    final cardSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurface : HiikoTokens.surface);
    final chipSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage);
    final borderColor = tokens.isSunMode
        ? HiikoTokens.ink
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final inkPrimary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);
    final inkSecondary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textSecondary);
    final accentPrimary = tokens.isSunMode
        ? HiikoTokens.sunPrimary
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);
    final onAccentPrimary = tokens.isSunMode
        ? Colors.white
        : (isDark ? HiikoTokens.darkOnPrimary : Colors.white);
    final windHoldBg = tokens.isSunMode
        ? HiikoTokens.dangerBg
        : (isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg);
    final windHoldAccent = isDark
        ? HiikoTokens.darkDangerText
        : HiikoTokens.dangerText;

    final verdict = widget.verdict;
    final segments = _buildSegments();
    final dominantFirmness = verdict.firmness;
    final dominantColor = surfaceFirmnessColor(dominantFirmness);
    final showNotEnoughData =
        verdict.isWeatherEstimated || verdict.recentVotesCount < 2;
    final activeSelected = widget.selectedFirmness ?? _localSelected;

    return Container(
      key: const ValueKey('trail-how-it-rides-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardSurface,
        borderRadius: BorderRadius.circular(16),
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
              Icon(
                Icons.downhill_skiing_rounded,
                size: 16,
                color: accentPrimary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.rideVerdictTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w700,
                    color: inkPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: dominantColor.withValues(
                    alpha: tokens.isSunMode
                        ? 0.16
                        : (isDark ? 0.22 : 0.12),
                  ),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: dominantColor.withValues(
                      alpha: tokens.isSunMode ? 0.8 : 0.45,
                    ),
                    width: tokens.borderWidth,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dominantColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        surfaceFirmnessLabel(l10n, dominantFirmness),
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                showNotEnoughData
                    ? l10n.rideVerdictNotEnoughData
                    : l10n.rideVerdictVotesCount(verdict.recentVotesCount),
                style: HiikoTokens.numbers.merge(
                  (theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12))
                      .copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _FirmnessSegmentedBar(segments: segments),
          if (verdict.cramponsRecommended) ...[
            const SizedBox(height: 10),
            _AdvisoryBanner(
              key: const ValueKey('ride-verdict-crampons-advisory'),
              icon: Icons.warning_amber_rounded,
              iconColor: _kGranularTerracotta,
              backgroundColor: _kGranularTerracotta.withValues(
                alpha: tokens.isSunMode ? 0.14 : (isDark ? 0.16 : 0.12),
              ),
              borderColor: _kGranularTerracotta.withValues(
                alpha: tokens.isSunMode ? 0.8 : 0.45,
              ),
              borderWidth: tokens.borderWidth,
              textColor: inkPrimary,
              message: l10n.rideVerdictCramponsAdvisory,
              theme: theme,
            ),
          ],
          if (verdict.windHoldRisk) ...[
            const SizedBox(height: 8),
            _AdvisoryBanner(
              key: const ValueKey('ride-verdict-wind-hold-risk'),
              icon: Icons.air_rounded,
              iconColor: windHoldAccent,
              backgroundColor: windHoldBg,
              borderColor: windHoldAccent.withValues(
                alpha: tokens.isSunMode ? 0.8 : 0.35,
              ),
              borderWidth: tokens.borderWidth,
              textColor: inkPrimary,
              message: l10n.rideVerdictWindHoldRisk,
              theme: theme,
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey('trail-how-it-rides-vote-btn'),
              style: OutlinedButton.styleFrom(
                backgroundColor: chipSurface,
                foregroundColor: inkPrimary,
                minimumSize: const Size(0, 42),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                side: BorderSide(
                  color: borderColor,
                  width: tokens.borderWidth,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: widget.isSubmitting
                  ? null
                  : () => setState(() => _pickerExpanded = !_pickerExpanded),
              icon: Icon(
                _pickerExpanded
                    ? Icons.expand_less_rounded
                    : Icons.ac_unit_rounded,
                size: 16,
                color: accentPrimary,
              ),
              label: Text(
                l10n.rideVerdictVoteAction,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: inkPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (_pickerExpanded) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final firmness in kSnowSurfaceFirmnessOrder)
                  Builder(
                    builder: (context) {
                      final isSelected = activeSelected == firmness;
                      final dotColor = isSelected
                          ? onAccentPrimary
                          : surfaceFirmnessColor(firmness);
                      return ChoiceChip(
                        key: ValueKey(
                          'ride-verdict-chip-${firmness.wireValue}',
                        ),
                        showCheckmark: false,
                        selected: isSelected,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: chipSurface,
                        selectedColor: accentPrimary,
                        side: BorderSide(
                          color: isSelected ? accentPrimary : borderColor,
                          width: tokens.borderWidth,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        labelStyle:
                            (theme.textTheme.labelMedium ??
                                    const TextStyle(fontSize: 12))
                                .copyWith(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontWeight: FontWeight.w600,
                                  color: isSelected
                                      ? onAccentPrimary
                                      : inkPrimary,
                                ),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: dotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                surfaceFirmnessLabel(l10n, firmness),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        onSelected: widget.isSubmitting
                            ? null
                            : (_) {
                                setState(() {
                                  _localSelected = firmness;
                                  _pickerExpanded = false;
                                });
                                widget.onVoteSelected?.call(firmness);
                              },
                      );
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FirmnessSegment {
  const _FirmnessSegment({
    required this.firmness,
    required this.weight,
    required this.color,
  });

  final SurfaceFirmness firmness;
  final double weight;
  final Color color;
}

class _FirmnessSegmentedBar extends StatelessWidget {
  const _FirmnessSegmentedBar({required this.segments});

  final List<_FirmnessSegment> segments;

  @override
  Widget build(BuildContext context) {
    final total = segments.fold<double>(0.0, (sum, s) => sum + s.weight);
    if (total <= 0) return const SizedBox.shrink();

    return ClipRRect(
      key: const ValueKey('ride-verdict-firmness-bar'),
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 10,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 0.0;
            return Row(
              children: [
                for (final segment in segments)
                  SizedBox(
                    key: ValueKey(
                      'ride-verdict-segment-${segment.firmness.wireValue}',
                    ),
                    width: maxWidth * (segment.weight / total),
                    height: 10,
                    child: ColoredBox(color: segment.color),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AdvisoryBanner extends StatelessWidget {
  const _AdvisoryBanner({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.backgroundColor,
    required this.borderColor,
    required this.borderWidth,
    required this.textColor,
    required this.message,
    required this.theme,
  });

  final IconData icon;
  final Color iconColor;
  final Color backgroundColor;
  final Color borderColor;
  final double borderWidth;
  final Color textColor;
  final String message;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: borderColor,
          width: borderWidth,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 15, color: iconColor),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: textColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
