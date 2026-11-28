import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/planner_poi_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';

/// Compact horizontal `FilterChip` bar for toggling planner POI layers.
class PlannerPoiFilterBar extends StatelessWidget {
  const PlannerPoiFilterBar({
    super.key,
    required this.selectedCategories,
    required this.onCategoriesChanged,
  });

  final Set<PlannerPoiCategory> selectedCategories;
  final ValueChanged<Set<PlannerPoiCategory>> onCategoriesChanged;

  static const List<PlannerPoiCategory> _filterOrder = [
    PlannerPoiCategory.hutRefuge,
    PlannerPoiCategory.water,
    PlannerPoiCategory.trainBus,
    PlannerPoiCategory.parking,
    PlannerPoiCategory.salvamont,
  ];

  void _toggleCategory(PlannerPoiCategory category) {
    final next = Set<PlannerPoiCategory>.from(selectedCategories);
    if (!next.add(category)) {
      next.remove(category);
    }
    onCategoriesChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final isAllSelected = selectedCategories.isEmpty;

    return SingleChildScrollView(
      key: const ValueKey('planner-poi-filter-bar'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildChip(
            context: context,
            tokens: tokens,
            chipKey: const ValueKey('planner-poi-chip-all'),
            label: l10n.plannerPoiFilterAll,
            icon: Icons.layers_outlined,
            selected: isAllSelected,
            onSelected: (_) => onCategoriesChanged(const {}),
          ),
          for (final category in _filterOrder) ...[
            const SizedBox(width: 6),
            _buildChip(
              context: context,
              tokens: tokens,
              chipKey: ValueKey('planner-poi-chip-${category.name}'),
              label: _categoryLabel(l10n, category),
              icon: _categoryIcon(category),
              selected: selectedCategories.contains(category),
              onSelected: (_) => _toggleCategory(category),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildChip({
    required BuildContext context,
    required OutdoorTokens tokens,
    required Key chipKey,
    required String label,
    required IconData icon,
    required bool selected,
    required ValueChanged<bool> onSelected,
  }) {
    final theme = Theme.of(context);
    return FilterChip(
      key: chipKey,
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: tokens.surfaceElevated.withValues(alpha: 0.96),
      selectedColor: tokens.actionPrimary,
      side: BorderSide(
        color: selected ? tokens.actionPrimary : tokens.hairlineBorder,
        width: tokens.borderWidth,
      ),
      avatar: Icon(
        icon,
        size: 16,
        color: selected ? tokens.onActionPrimary : tokens.inkSecondary,
      ),
      label: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: selected ? tokens.onActionPrimary : tokens.inkPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
      onSelected: onSelected,
    );
  }
}

/// Bottom floating mini-card inspecting a selected mountain POI and offering
/// 1-tap optimal-detour insertion onto the planned route.
class PlannerPoiMiniCard extends StatelessWidget {
  const PlannerPoiMiniCard({
    super.key,
    required this.poi,
    this.onInclude,
    this.onClose,
    this.onCallPhone,
  });

  final PlannerPoiItem poi;
  final VoidCallback? onInclude;
  final VoidCallback? onClose;
  final Future<bool> Function(String phone)? onCallPhone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final phone = poi.phone?.trim();
    final hasPhone = phone != null && phone.isNotEmpty;
    final openNow = poi.openNow;

    return Material(
      key: const ValueKey('planner-poi-mini-card'),
      color: tokens.surfaceElevated.withValues(alpha: 0.98),
      elevation: 4,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: _categoryAccent(
                      tokens,
                      poi.category,
                    ).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    _categoryIcon(poi.category),
                    size: 18,
                    color: _categoryAccent(tokens, poi.category),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _categoryLabel(l10n, poi.category),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: tokens.inkSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        poi.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onClose != null)
                  IconButton(
                    key: const ValueKey('planner-poi-close-button'),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    onPressed: onClose,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: tokens.inkSecondary,
                    ),
                  ),
              ],
            ),
            if (poi.elevationM != null || openNow != null || hasPhone) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (poi.elevationM != null)
                    _MetaPill(
                      icon: Icons.terrain_rounded,
                      label: '${poi.elevationM!.round()} m',
                      textColor: tokens.inkPrimary,
                      backgroundColor: tokens.surfaceCard,
                      borderColor: tokens.hairlineBorder,
                      borderWidth: tokens.borderWidth,
                      tabular: true,
                    ),
                  if (openNow != null)
                    _OpenStatusBadge(
                      isOpen: openNow,
                      label: openNow
                          ? l10n.trail_cabin_open
                          : l10n.trail_cabin_closed,
                      tokens: tokens,
                    ),
                  if (hasPhone)
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => (onCallPhone ?? dialPhone)(phone),
                      child: _MetaPill(
                        icon: Icons.phone_outlined,
                        label: phone,
                        textColor: tokens.statusInfo,
                        backgroundColor: tokens.statusInfo.withValues(
                          alpha: 0.10,
                        ),
                        borderColor: tokens.statusInfo.withValues(alpha: 0.35),
                        borderWidth: tokens.borderWidth,
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('planner-poi-include-button'),
              style: FilledButton.styleFrom(
                backgroundColor: tokens.actionPrimary,
                foregroundColor: tokens.onActionPrimary,
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: onInclude,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.add_location_alt_outlined, size: 18),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      l10n.plannerPoiIncludeOnRoute,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.icon,
    required this.label,
    required this.textColor,
    required this.backgroundColor,
    required this.borderColor,
    required this.borderWidth,
    this.tabular = false,
  });

  final IconData icon;
  final String label;
  final Color textColor;
  final Color backgroundColor;
  final Color borderColor;
  final double borderWidth;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final baseStyle =
        Theme.of(context).textTheme.labelSmall?.copyWith(
          color: textColor,
          fontWeight: FontWeight.w700,
        ) ??
        TextStyle(color: textColor, fontSize: 11, fontWeight: FontWeight.w700);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: textColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: tabular ? tabularMetricStyle(baseStyle) : baseStyle,
          ),
        ],
      ),
    );
  }
}

class _OpenStatusBadge extends StatelessWidget {
  const _OpenStatusBadge({
    required this.isOpen,
    required this.label,
    required this.tokens,
  });

  final bool isOpen;
  final String label;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    final fg = isOpen ? tokens.statusSafe : tokens.statusDanger;
    final bg = fg.withValues(alpha: 0.12);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: fg.withValues(alpha: 0.35),
          width: tokens.borderWidth,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

String _categoryLabel(AppLocalizations l10n, PlannerPoiCategory category) =>
    switch (category) {
      PlannerPoiCategory.hutRefuge => l10n.plannerPoiHutRefuge,
      PlannerPoiCategory.water => l10n.plannerPoiWater,
      PlannerPoiCategory.trainBus => l10n.plannerPoiTrainBus,
      PlannerPoiCategory.parking => l10n.plannerPoiParking,
      PlannerPoiCategory.salvamont => l10n.plannerPoiSalvamont,
      PlannerPoiCategory.peakPass =>
        l10n.localeName.startsWith('ro') ? 'Vârf / Șa' : 'Peak / Pass',
    };

IconData _categoryIcon(PlannerPoiCategory category) => switch (category) {
  PlannerPoiCategory.hutRefuge => Icons.cabin_outlined,
  PlannerPoiCategory.water => Icons.water_drop_outlined,
  PlannerPoiCategory.trainBus => Icons.directions_transit_outlined,
  PlannerPoiCategory.parking => Icons.local_parking_outlined,
  PlannerPoiCategory.salvamont => Icons.health_and_safety_outlined,
  PlannerPoiCategory.peakPass => Icons.landscape_outlined,
};

Color _categoryAccent(OutdoorTokens tokens, PlannerPoiCategory category) =>
    switch (category) {
      PlannerPoiCategory.hutRefuge => tokens.statusWarning,
      PlannerPoiCategory.water => tokens.statusInfo,
      PlannerPoiCategory.trainBus => tokens.actionPrimary,
      PlannerPoiCategory.parking => tokens.inkSecondary,
      PlannerPoiCategory.salvamont => tokens.statusDanger,
      PlannerPoiCategory.peakPass => tokens.inkPrimary,
    };
