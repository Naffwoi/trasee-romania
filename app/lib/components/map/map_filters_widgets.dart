import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Bold section heading inside [MapFiltersSheet].
class MapFiltersSectionTitle extends StatelessWidget {
  const MapFiltersSectionTitle({
    super.key,
    required this.title,
    required this.color,
  });

  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    );
  }
}

/// Difficulty selector row (`Ușor`, `Mediu`, `Greu`) inside [MapFiltersSheet].
class MapFiltersDifficultyRow extends StatelessWidget {
  const MapFiltersDifficultyRow({
    super.key,
    required this.filter,
    required this.isDark,
    required this.l10n,
    required this.onToggle,
  });

  final TrailFilter filter;
  final bool isDark;
  final AppLocalizations l10n;
  final ValueChanged<int> onToggle;

  @override
  Widget build(BuildContext context) {
    final allSelected = filter.difficulty.length >= 3;
    final options = <(int, String, Color)>[
      (0, l10n.easy, isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest),
      (1, l10n.moderate, isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest),
      (
        2,
        l10n.difficult,
        isDark ? HiikoTokens.darkDangerText : HiikoTokens.sos,
      ),
    ];

    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        for (final (code, label, dotColor) in options)
          MapFilterPill(
            key: ValueKey('filters-difficulty-$code'),
            label: label,
            dotColor: (!allSelected && filter.difficulty.contains(code))
                ? Colors.white
                : dotColor,
            selected: !allSelected && filter.difficulty.contains(code),
            isDark: isDark,
            onTap: () => onToggle(code),
          ),
      ],
    );
  }
}

/// Stadium choice pill used by [MapFiltersSheet] for Difficulty and Tip groups.
class MapFilterPill extends StatelessWidget {
  const MapFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? HiikoTokens.forest
        : (isDark ? HiikoTokens.darkSurfaceElevated : Colors.white);
    final fg = selected
        ? Colors.white
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);
    final border = selected
        ? HiikoTokens.forest
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.borderStrong);

    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: border, width: 1)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dotColor != null) ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Single-value forest slider section with right-aligned summary value inside
/// [MapFiltersSheet].
class MapFiltersSliderSection extends StatelessWidget {
  const MapFiltersSliderSection({
    super.key,
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.forestColor,
    required this.inkColor,
    required this.inactiveColor,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final Color forestColor;
  final Color inkColor;
  final Color inactiveColor;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: inkColor,
                ),
              ),
            ),
            Text(
              valueText,
              style: HiikoTokens.numbers.copyWith(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: forestColor,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: forestColor,
            inactiveTrackColor: inactiveColor,
            trackHeight: 4,
            thumbColor: Colors.white,
            thumbShape: _RingSliderThumbShape(ringColor: forestColor),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
            tickMarkShape: SliderTickMarkShape.noTickMark,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _RingSliderThumbShape extends SliderComponentShape {
  const _RingSliderThumbShape({required this.ringColor});

  final Color ringColor;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(26, 26);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(
      center.translate(0, 1.5),
      12.5,
      Paint()..color = Colors.black.withValues(alpha: 0.14),
    );
    canvas.drawCircle(center, 12, Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      10.5,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }
}

/// Toggle row inside [MapFiltersSheet].
class MapFiltersSwitchRow extends StatelessWidget {
  const MapFiltersSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.inkColor,
    required this.onChanged,
  });

  final String title;
  final bool value;
  final Color inkColor;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: inkColor,
                ),
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
