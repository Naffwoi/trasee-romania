import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/junction_alternatives.dart';

/// Compact offline junction alternative pills (`RD4-2`, max 2 pills) plus
/// inline preview bar with `"Schimbă"` and `"Închide"`.
///
/// Pure offline UI driven solely by [JunctionAlternative] entries from
/// `junction_alternatives.dart`, with zero network routing calls and no map
/// glass blur.
class NavJunctionPills extends StatelessWidget {
  const NavJunctionPills({
    super.key,
    required this.alternatives,
    this.selectedAlternative,
    required this.onSelectAlternative,
    required this.onSwitchAlternative,
  });

  final List<JunctionAlternative> alternatives;
  final JunctionAlternative? selectedAlternative;
  final ValueChanged<JunctionAlternative?> onSelectAlternative;
  final ValueChanged<JunctionAlternative> onSwitchAlternative;

  /// Hex color string for the dotted MapLibre preview line derived from
  /// [HiikoTokens.cabinet].
  static String get cabinetLineColorHex =>
      '#${(HiikoTokens.cabinet.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  /// Formats the relative time delta for a junction alternative using
  /// `l10n.path_change_delta_*`.
  static String formatDelta(AppLocalizations l10n, int extraMinutes) {
    if (extraMinutes > 0) {
      return l10n.path_change_delta_plus(extraMinutes);
    }
    if (extraMinutes < 0) {
      return l10n.path_change_delta_minus(extraMinutes.abs());
    }
    return l10n.path_change_delta_same;
  }

  /// Serializes [alternative]'s preview geometry as RFC 7946 GeoJSON for the
  /// dotted MapLibre preview source (empty FeatureCollection when null).
  static String previewGeoJson(JunctionAlternative? alternative) {
    final pts = alternative?.previewPoints;
    if (pts == null || pts.length < 2) {
      return jsonEncode(const <String, Object?>{
        'type': 'FeatureCollection',
        'features': <Object?>[],
      });
    }
    final coords = <List<double>>[
      for (final p in pts)
        if (p.lat.isFinite && p.lon.isFinite) <double>[p.lon, p.lat],
    ];
    if (coords.length < 2) {
      return jsonEncode(const <String, Object?>{
        'type': 'FeatureCollection',
        'features': <Object?>[],
      });
    }
    return jsonEncode(<String, Object?>{
      'type': 'FeatureCollection',
      'features': <Object?>[
        <String, Object?>{
          'type': 'Feature',
          'properties': <String, Object?>{
            'trailId': alternative!.trail.id,
          },
          'geometry': <String, Object?>{
            'type': 'LineString',
            'coordinates': coords,
          },
        },
      ],
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible = alternatives.take(2).toList(growable: false);
    final selected = selectedAlternative;
    if (visible.isEmpty && selected == null) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (visible.isNotEmpty)
            Row(
              children: [
                for (var i = 0; i < visible.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Flexible(
                    child: _JunctionPillButton(
                      alternative: visible[i],
                      isSelected: selected?.trail.id == visible[i].trail.id,
                      label:
                          '${visible[i].trail.name.trim()} · ${formatDelta(l10n, visible[i].extraMinutes)}',
                      onTap: () {
                        final alreadySelected =
                            selected?.trail.id == visible[i].trail.id;
                        onSelectAlternative(
                          alreadySelected ? null : visible[i],
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          if (selected != null) ...[
            if (visible.isNotEmpty) const SizedBox(height: 6),
            _JunctionPreviewBar(
              alternative: selected,
              l10n: l10n,
              theme: theme,
              tokens: tokens,
              isDark: isDark,
              onClose: () => onSelectAlternative(null),
              onSwitch: () => onSwitchAlternative(selected),
            ),
          ],
        ],
      ),
    );
  }
}

class _JunctionPillButton extends StatelessWidget {
  const _JunctionPillButton({
    required this.alternative,
    required this.isSelected,
    required this.label,
    required this.onTap,
  });

  final JunctionAlternative alternative;
  final bool isSelected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final selectedBg = HiikoTokens.cabinet;
    final selectedFg = isDark ? HiikoTokens.darkBackground : Colors.white;
    final bg = isSelected
        ? selectedBg
        : tokens.surfaceCard.withValues(alpha: tokens.isSunMode ? 1.0 : 0.96);
    final borderColor = isSelected
        ? selectedBg
        : HiikoTokens.cabinet.withValues(alpha: tokens.isSunMode ? 1.0 : 0.6);

    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('nav-junction-pill-${alternative.trail.id}'),
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1.0,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: borderColor,
                    width: tokens.borderWidth,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.3 : 0.1,
                      ),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.fork_right_rounded,
                      size: 16,
                      color: isSelected ? selectedFg : HiikoTokens.cabinet,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tabularMetricStyle(
                          (theme.textTheme.labelMedium ?? const TextStyle())
                              .copyWith(
                                color: isSelected
                                    ? selectedFg
                                    : tokens.inkPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _JunctionPreviewBar extends StatelessWidget {
  const _JunctionPreviewBar({
    required this.alternative,
    required this.l10n,
    required this.theme,
    required this.tokens,
    required this.isDark,
    required this.onClose,
    required this.onSwitch,
  });

  final JunctionAlternative alternative;
  final AppLocalizations l10n;
  final ThemeData theme;
  final OutdoorTokens tokens;
  final bool isDark;
  final VoidCallback onClose;
  final VoidCallback onSwitch;

  @override
  Widget build(BuildContext context) {
    final delta = NavJunctionPills.formatDelta(l10n, alternative.extraMinutes);
    final headline = '${alternative.trail.name.trim()} · $delta';

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const ValueKey('nav-junction-preview-bar'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: HiikoTokens.cabinet.withValues(
              alpha: tokens.isSunMode ? 1.0 : 0.65,
            ),
            width: tokens.borderWidth,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.12),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: HiikoTokens.cabinet.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.alt_route_rounded,
                    size: 18,
                    color: HiikoTokens.cabinet,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    headline,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tabularMetricStyle(
                      (theme.textTheme.titleSmall ?? const TextStyle())
                          .copyWith(
                            color: tokens.inkPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const ValueKey('nav-junction-preview-close'),
                  onPressed: onClose,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.inkPrimary,
                    side: BorderSide(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    l10n.nav_alt_preview_close,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                FilledButton(
                  key: const ValueKey('nav-junction-preview-switch'),
                  onPressed: onSwitch,
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.actionPrimary,
                    foregroundColor: tokens.onActionPrimary,
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    l10n.nav_alt_preview_switch,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
