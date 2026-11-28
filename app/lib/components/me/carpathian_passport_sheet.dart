import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/services/journal/activity_heatmap_aggregator.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Bottom sheet displaying the 32 Carpathian mountain massifs (`x / 32`) and
/// the hiker's completed hikes in each massif offline (`I4-3`).
class CarpathianPassportSheet extends StatefulWidget {
  const CarpathianPassportSheet({
    super.key,
    required this.passport,
    this.initialMassifId,
  });

  final CarpathianPassport passport;
  final String? initialMassifId;

  static Future<void> show(
    BuildContext context, {
    required CarpathianPassport passport,
    String? initialMassifId,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.84,
        child: CarpathianPassportSheet(
          passport: passport,
          initialMassifId: initialMassifId,
        ),
      ),
    );
  }

  @override
  State<CarpathianPassportSheet> createState() =>
      _CarpathianPassportSheetState();
}

class _CarpathianPassportSheetState extends State<CarpathianPassportSheet> {
  String? _selectedMassifId;

  @override
  void initState() {
    super.initState();
    _selectedMassifId =
        widget.initialMassifId ??
        widget.passport.entries
            .where((e) => e.isCompleted)
            .map((e) => e.massif.id)
            .firstOrNull ??
        widget.passport.entries.firstOrNull?.massif.id;
  }

  static String _formatDate(DateTime dt) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    return '$dd.$mm.${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final passport = widget.passport;
    final done = passport.completedCount;
    final total = passport.totalMassifs > 0 ? passport.totalMassifs : 32;
    final selectedEntry = _selectedMassifId != null
        ? passport.entryFor(_selectedMassifId!)
        : null;

    // Sort completed massifs first while keeping stable catalog order within groups.
    final sortedEntries = <CarpathianPassportEntry>[
      for (final e in passport.entries)
        if (e.isCompleted) e,
      for (final e in passport.entries)
        if (!e.isCompleted) e,
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.workspace_premium_rounded, color: tokens.statusSafe),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.carpathianPassportTitle(done),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              Text(
                '${((done / total) * 100).round()}%',
                style: tabularMetricStyle(
                  theme.textTheme.titleSmall!.copyWith(
                    fontWeight: FontWeight.w800,
                    color: tokens.statusSafe,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (done / total).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: tokens.hairlineBorder.withValues(alpha: 0.35),
              valueColor: AlwaysStoppedAnimation<Color>(tokens.statusSafe),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            flex: 6,
            child: GridView.builder(
              key: const ValueKey('carpathian-passport-grid'),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.25,
              ),
              itemCount: sortedEntries.length,
              itemBuilder: (ctx, index) {
                final entry = sortedEntries[index];
                final isSelected = entry.massif.id == _selectedMassifId;
                final isDone = entry.isCompleted;
                final bg = isDone
                    ? tokens.statusSafe.withValues(alpha: 0.14)
                    : tokens.surfaceCard;
                final fg = isDone ? tokens.statusSafe : tokens.inkSecondary;

                return Material(
                  color: bg,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    key: ValueKey('passport-massif-${entry.massif.id}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () =>
                        setState(() => _selectedMassifId = entry.massif.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected
                              ? tokens.actionPrimary
                              : (isDone
                                    ? tokens.statusSafe.withValues(alpha: 0.45)
                                    : tokens.hairlineBorder.withValues(
                                        alpha: 0.5,
                                      )),
                          width: isSelected ? 2.0 : tokens.borderWidth,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isDone
                                ? Icons.check_circle_rounded
                                : Icons.terrain_outlined,
                            size: 16,
                            color: fg,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            entry.massif.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: isDone ? tokens.inkPrimary : fg,
                              fontWeight: isDone
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (selectedEntry != null) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: tokens.hairlineBorder),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    selectedEntry.massif.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ),
                Text(
                  selectedEntry.isCompleted
                      ? '${selectedEntry.hikeCount} · ${formatDecimal(selectedEntry.totalKm, maxDecimals: 1, fixedDecimals: true, locale: Localizations.maybeLocaleOf(context)?.languageCode)} km'
                      : '0 km',
                  style: tabularMetricStyle(
                    theme.textTheme.labelMedium!.copyWith(
                      color: tokens.inkSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              flex: 4,
              child: selectedEntry.hikes.isEmpty
                  ? Center(
                      child: Text(
                        '—',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.inkSecondary,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: selectedEntry.hikes.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: tokens.hairlineBorder.withValues(alpha: 0.4),
                      ),
                      itemBuilder: (ctx, i) {
                        final HikeSummary hike = selectedEntry.hikes[i];
                        final km = formatDecimal(
                          hike.distanceM / 1000.0,
                          maxDecimals: 1,
                          fixedDecimals: true,
                          locale: Localizations.maybeLocaleOf(ctx)?.languageCode,
                        );
                        final gain = formatGroupedInt(
                          hike.elevationGainM.round(),
                        );
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.route_rounded,
                            size: 18,
                            color: tokens.actionPrimary,
                          ),
                          title: Text(
                            hike.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                          subtitle: Text(
                            '${_formatDate(hike.date)} · $km km · +$gain m',
                            style: tabularMetricStyle(
                              theme.textTheme.bodySmall!.copyWith(
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
