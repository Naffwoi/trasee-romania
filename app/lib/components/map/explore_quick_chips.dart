import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/map/map_filters_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/trail/nearby_sort.dart';

const double kExploreUnder4hSeconds = 14400;

class _ActiveFilterItem {
  const _ActiveFilterItem({
    required this.key,
    required this.label,
    required this.onDeleted,
  });

  final String key;
  final String label;
  final VoidCallback onDeleted;
}

class ExploreQuickChips extends ConsumerWidget {
  const ExploreQuickChips({
    super.key,
    this.filterId = 'map',
    this.onOpenFilters,
  });

  final String filterId;
  final VoidCallback? onOpenFilters;

  static String _difficultyName(BuildContext context, int difficulty) {
    final l10n = AppLocalizations.of(context)!;
    final isRo = Localizations.localeOf(context).languageCode == 'ro';
    switch (difficulty) {
      case 0:
        return isRo ? 'Ușoară' : l10n.easy;
      case 1:
        return isRo
            ? 'Medie'
            : (AppLocalizations.of(context)?.moderate ?? 'Moderate');
      case 2:
        return isRo
            ? 'Grea'
            : (AppLocalizations.of(context)?.difficult ?? 'Difficult');
      default:
        return '?';
    }
  }

  static List<Subcategory> _watchSubcategoriesOrEmpty(WidgetRef ref) {
    try {
      return ref.watch(subcategoryProvider);
    } catch (err) {
      if (err is UnimplementedError ||
          err.toString().contains('UnimplementedError')) {
        return const <Subcategory>[];
      }
      rethrow;
    }
  }

  static Subcategory? _findViaFerrataSubcategory(List<Subcategory> subcategories) {
    for (final sub in subcategories) {
      if (sub.name.trim().toLowerCase() == 'via ferrata') {
        return sub;
      }
    }
    return null;
  }

  static List<_ActiveFilterItem> _buildActiveFilterItems(
    BuildContext context,
    WidgetRef ref,
    String filterId,
    TrailFilter filter,
    TrailFilter defaultFilter, {
    String? viaFerrataSubId,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final notifier = ref.read(trailFilterProvider(filterId).notifier);
    final items = <_ActiveFilterItem>[];

    // Difficulty: active dismissible chip when difficulty is filtered to
    // non-default values (except [0] which is represented by the Easy stadium chip).
    final isDifficultyActive =
        (filter.difficulty.length != defaultFilter.difficulty.length ||
            !filter.difficulty.every(defaultFilter.difficulty.contains)) &&
        !(filter.difficulty.length == 1 && filter.difficulty.first == 0);
    if (isDifficultyActive) {
      final names = filter.difficulty
          .map((d) => _difficultyName(context, d))
          .join(', ');
      items.add(
        _ActiveFilterItem(
          key: 'active-filter-difficulty',
          label: '${l10n.difficulty}: $names',
          onDeleted: () => notifier.updateFilter(
            (f) => f.copyWith(
              difficulty: List<int>.from(defaultFilter.difficulty),
            ),
          ),
        ),
      );
    }

    // Tags
    for (final tag in filter.tags) {
      final tagKey = tag.id != null && tag.id!.isNotEmpty ? tag.id! : tag.name;
      items.add(
        _ActiveFilterItem(
          key: 'active-filter-tag-$tagKey',
          label: tag.name,
          onDeleted: () => notifier.updateFilter(
            (f) => f.copyWith(
              tags: f.tags.where((t) => t != tag).toList(),
            ),
          ),
        ),
      );
    }

    // Category
    for (final cat in filter.category) {
      items.add(
        _ActiveFilterItem(
          key: 'active-filter-category-${cat.id}',
          label: cat.name,
          onDeleted: () => notifier.updateFilter(
            (f) => f.copyWith(
              category: f.category.where((c) => c.id != cat.id).toList(),
            ),
          ),
        ),
      );
    }

    // Subcategory
    for (final sub in filter.subcategory) {
      if (viaFerrataSubId != null && sub.id == viaFerrataSubId) {
        continue;
      }
      items.add(
        _ActiveFilterItem(
          key: 'active-filter-subcategory-${sub.id}',
          label: sub.name,
          onDeleted: () => notifier.updateFilter(
            (f) => f.copyWith(
              subcategory: f.subcategory.where((s) => s.id != sub.id).toList(),
            ),
          ),
        ),
      );
    }

    // Distance
    if (filter.distanceMin > 0 ||
        filter.distanceMax < filter.distanceLimit) {
      final unit = ref.watch(unitProvider);
      final distText = filter.distanceMin > 0
          ? '${formatDistance(filter.distanceMin, unit: unit)} - ${formatDistance(filter.distanceMax, unit: unit)}'
          : '< ${formatDistance(filter.distanceMax, unit: unit)}';
      items.add(
        _ActiveFilterItem(
          key: 'active-filter-distance',
          label: '${l10n.distance}: $distText',
          onDeleted: () => notifier.updateFilter(
            (f) => f.copyWith(
              distanceMin: 0,
              distanceMax: filter.distanceLimit,
            ),
          ),
        ),
      );
    }

    // Elevation Gain
    if (filter.elevationGainMin > 0 ||
        filter.elevationGainMax < filter.elevationGainLimit) {
      final unit = ref.watch(unitProvider);
      final eleText = filter.elevationGainMin > 0
          ? '${formatElevation(filter.elevationGainMin, unit: unit)} - ${formatElevation(filter.elevationGainMax, unit: unit)}'
          : '< ${formatElevation(filter.elevationGainMax, unit: unit)}';
      items.add(
        _ActiveFilterItem(
          key: 'active-filter-elevation',
          label: '${l10n.elevation_gain}: $eleText',
          onDeleted: () => notifier.updateFilter(
            (f) => f.copyWith(
              elevationGainMin: 0,
              elevationGainMax: filter.elevationGainLimit,
            ),
          ),
        ),
      );
    }

    // Author
    if (filter.author != null) {
      final authorName = filter.author!.username.isNotEmpty
          ? filter.author!.username
          : filter.author!.preferredUsername;
      items.add(
        _ActiveFilterItem(
          key: 'active-filter-author',
          label: authorName,
          onDeleted: () => notifier.updateFilter(
            (f) => f.copyWith(author: null),
          ),
        ),
      );
    }

    // Offline Only
    if (filter.offlineOnly) {
      items.add(
        _ActiveFilterItem(
          key: 'active-filter-offline',
          label: l10n.available_offline,
          onDeleted: () => notifier.updateFilter(
            (f) => f.copyWith(offlineOnly: false),
          ),
        ),
      );
    }

    // Completed
    if (filter.completed != null) {
      items.add(
        _ActiveFilterItem(
          key: 'active-filter-completed',
          label: filter.completed! ? l10n.completed : l10n.not_completed,
          onDeleted: () => notifier.updateFilter(
            (f) => f.copyWith(completed: null),
          ),
        ),
      );
    }

    return items;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final outdoor = Theme.of(context).extension<OutdoorTokens>();
    final nearMe = ref.watch(exploreNearMeProvider);
    final subcategories = _watchSubcategoriesOrEmpty(ref);
    final viaFerrataSub = _findViaFerrataSubcategory(subcategories);
    final filterAsync = ref.watch(trailFilterProvider(filterId));
    final filter = filterAsync.value;
    final defaultFilter =
        ref.read(trailFilterProvider(filterId).notifier).defaultFilter;

    final byTrain = filter?.trainAccessible ?? false;
    final isLoop = filter?.isLoop ?? false;
    final isViaFerrata =
        viaFerrataSub != null &&
        filter != null &&
        filter.subcategory.any((s) => s.id == viaFerrataSub.id);
    final isEasy =
        filter != null &&
        filter.difficulty.length == 1 &&
        filter.difficulty.first == 0;
    final isUnder4h = filter?.durationMax == kExploreUnder4hSeconds;

    final activeItems = filter != null
        ? _buildActiveFilterItems(
            context,
            ref,
            filterId,
            filter,
            defaultFilter,
            viaFerrataSubId: viaFerrataSub?.id,
          )
        : const <_ActiveFilterItem>[];

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chipSurface = isDark ? HiikoTokens.darkSurface : Colors.white;
    final chipBorder = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final chipInk = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // Clear all chip visible when at least 2 filters are active
          if (activeItems.length >= 2) ...[
            ActionChip(
              key: const ValueKey('explore-chip-clear-all'),
              label: Text(
                l10n.exploreClearAllFilters,
                style: TextStyle(
                  color: outdoor?.statusDanger ?? HiikoTokens.sos,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              avatar: Icon(
                Icons.close,
                size: 16,
                color: outdoor?.statusDanger ?? HiikoTokens.sos,
              ),
              backgroundColor: chipSurface,
              side: BorderSide(color: chipBorder),
              shape: const StadiumBorder(),
              onPressed: () => ref
                  .read(trailFilterProvider(filterId).notifier)
                  .resetFilter(),
            ),
            const SizedBox(width: 8),
          ],

          // Active filter dismissible chips with Icons.close deleteIcon
          for (final item in activeItems) ...[
            InputChip(
              key: ValueKey(item.key),
              label: Text(
                item.label,
                style: TextStyle(
                  color: chipInk,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              backgroundColor: chipSurface,
              deleteIcon: const Icon(Icons.close, size: 18),
              deleteIconColor: isDark
                  ? HiikoTokens.darkTextSecondary
                  : HiikoTokens.textSecondary,
              onDeleted: item.onDeleted,
              side: BorderSide(color: chipBorder),
              shape: const StadiumBorder(),
            ),
            const SizedBox(width: 8),
          ],

          // Quick stadium chips matching VF2-1 canvas order:
          // Lângă mine · Cu trenul · Ușor · Sub 4 ore · Filtre · Circuit · ...
          _QuickStadiumChip(
            key: const ValueKey('explore-chip-near-me'),
            label: l10n.chip_near_me,
            selected: nearMe,
            onTap: () => ref.read(exploreNearMeProvider.notifier).toggle(),
          ),
          const SizedBox(width: 8),
          _QuickStadiumChip(
            key: const ValueKey('explore-chip-by-train'),
            label: l10n.chip_by_train,
            selected: byTrain,
            onTap: () => ref
                .read(trailFilterProvider(filterId).notifier)
                .updateFilter(
                  (f) => f.copyWith(trainAccessible: !f.trainAccessible),
                ),
          ),
          const SizedBox(width: 8),
          _QuickStadiumChip(
            key: const ValueKey('explore-chip-easy'),
            label: l10n.easy,
            selected: isEasy,
            onTap: () {
              final notifier = ref.read(trailFilterProvider(filterId).notifier);
              notifier.updateFilter(
                (f) => f.copyWith(
                  difficulty: isEasy
                      ? List<int>.from(notifier.defaultFilter.difficulty)
                      : const <int>[0],
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          _QuickStadiumChip(
            key: const ValueKey('explore-chip-under-4h'),
            label: l10n.chip_under_4h,
            selected: isUnder4h,
            onTap: () => ref
                .read(trailFilterProvider(filterId).notifier)
                .updateFilter(
                  (f) => f.copyWith(
                    durationMax: isUnder4h ? null : kExploreUnder4hSeconds,
                  ),
                ),
          ),
          if (viaFerrataSub != null) ...[
            const SizedBox(width: 8),
            _QuickStadiumChip(
              key: const ValueKey('explore-chip-via-ferrata'),
              label: viaFerrataSub.displayName(Localizations.localeOf(context)),
              selected: isViaFerrata,
              onTap: () => ref
                  .read(trailFilterProvider(filterId).notifier)
                  .updateFilter(
                    (f) => f.copyWith(
                      subcategory: isViaFerrata
                          ? f.subcategory
                                .where((s) => s.id != viaFerrataSub.id)
                                .toList()
                          : <Subcategory>[...f.subcategory, viaFerrataSub],
                    ),
                  ),
            ),
          ],
          const SizedBox(width: 8),
          _QuickStadiumChip(
            key: const ValueKey('explore-chip-loop'),
            label: l10n.chip_loop,
            selected: isLoop,
            onTap: () => ref
                .read(trailFilterProvider(filterId).notifier)
                .updateFilter((f) => f.copyWith(isLoop: !f.isLoop)),
          ),
          const SizedBox(width: 8),
          _QuickStadiumChip(
            key: const ValueKey('explore-chip-filters'),
            label: l10n.filters_title,
            selected: false,
            onTap:
                onOpenFilters ??
                () => showMapFiltersSheet(context, filterId: filterId),
          ),
          const SizedBox(width: 8),
          _QuickStadiumChip(
            key: const ValueKey('explore-chip-trip-assistant'),
            label: l10n.tripAssistantEntryTitle,
            selected: false,
            onTap: () => GoRouter.maybeOf(context)?.push('/trip-assistant'),
          ),
        ],
      ),
    );
  }
}

class _QuickStadiumChip extends StatelessWidget {
  const _QuickStadiumChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = selected
        ? Colors.white
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);
    final bg = selected
        ? HiikoTokens.forest
        : (isDark ? HiikoTokens.darkSurface : Colors.white);
    final borderColor = selected
        ? HiikoTokens.forest
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);

    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: bg,
        elevation: selected ? 2 : 1.5,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.30 : 0.12),
        shape: StadiumBorder(side: BorderSide(color: borderColor, width: 1)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  height: 1.15,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
