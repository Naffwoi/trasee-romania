import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/live/trail_conditions.dart';

AppLocalizations _resolveConditionsL10n(BuildContext context) {
  final existing = AppLocalizations.of(context);
  if (existing != null) return existing;
  final locale = Localizations.maybeLocaleOf(context);
  if (locale != null && AppLocalizations.delegate.isSupported(locale)) {
    return lookupAppLocalizations(locale);
  }
  return lookupAppLocalizations(const Locale('ro'));
}

class TrailConditionsStrip extends StatelessWidget {
  const TrailConditionsStrip({
    super.key,
    required this.reports,
    required this.now,
    this.showHeader = true,
  });

  final List<TrailReportModel> reports;
  final DateTime now;
  final bool showHeader;

  bool _isEmbeddedInConditionsCard(BuildContext context) {
    var embedded = false;
    context.visitAncestorElements((element) {
      if (element.widget.key == const ValueKey('trail-conditions-today')) {
        embedded = true;
        return false;
      }
      return true;
    });
    return embedded;
  }

  @override
  Widget build(BuildContext context) {
    final summary = summarizeTrailConditions(reports, now);
    if (!summary.hasAny) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final l10n = _resolveConditionsL10n(context);
    final embedded = _isEmbeddedInConditionsCard(context);
    final renderHeader = showHeader && !embedded;

    final items = [
      _ConditionTileData(
        keyName: 'mud',
        icon: Icons.landslide_outlined,
        label: l10n.conditions_mud,
        count: summary.mudCount,
        accent: const Color(0xFF0284C7),
      ),
      _ConditionTileData(
        keyName: 'tree',
        icon: Icons.park_outlined,
        label: l10n.conditions_tree,
        count: summary.treeCount,
        accent: OutdoorTokens.of(context).statusWarning,
      ),
      _ConditionTileData(
        keyName: 'snow',
        icon: Icons.ac_unit,
        label: l10n.conditions_snow,
        count: summary.snowCount,
        accent: const Color(0xFF0369A1),
      ),
      _ConditionTileData(
        keyName: 'water',
        icon: Icons.water_drop_outlined,
        label: l10n.conditions_water,
        count: summary.waterCount,
        accent: const Color(0xFF0891B2),
      ),
    ];

    final stripRow = Row(
      key: const ValueKey('trail-conditions-strip'),
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _ConditionTile(
              data: items[i],
              showZeroLabel: !embedded,
            ),
          ),
        ],
      ],
    );

    if (!renderHeader) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: stripRow,
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.conditions_title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (summary.hikerCount > 0)
                Text(
                  l10n.conditions_from(summary.hikerCount),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          stripRow,
        ],
      ),
    );
  }
}

class _ConditionTileData {
  const _ConditionTileData({
    required this.keyName,
    required this.icon,
    required this.label,
    required this.count,
    required this.accent,
  });

  final String keyName;
  final IconData icon;
  final String label;
  final int count;
  final Color accent;
}

class _ConditionTile extends StatelessWidget {
  const _ConditionTile({required this.data, this.showZeroLabel = true});

  final _ConditionTileData data;
  final bool showZeroLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = data.count > 0;
    final mutedColor = theme.colorScheme.onSurface.withValues(alpha: 0.38);
    final fgColor = active ? data.accent : mutedColor;
    final labelColor = active ? theme.colorScheme.onSurface : mutedColor;
    final bgColor = active
        ? data.accent.withValues(alpha: 0.10)
        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4);

    return Semantics(
      label: '${data.label}: ${data.count}',
      child: Container(
        key: ValueKey('trail-condition-tile-${data.keyName}'),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(data.icon, size: 18, color: fgColor),
            const SizedBox(height: 4),
            Text(
              '${data.count}',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: active ? theme.colorScheme.onSurface : mutedColor,
              ),
            ),
            if (active || showZeroLabel)
              Text(
                data.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  color: labelColor,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
