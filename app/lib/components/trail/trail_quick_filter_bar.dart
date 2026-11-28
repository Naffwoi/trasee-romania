import 'package:flutter/material.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/base/hiiko_date_picker.dart';
import 'package:hiiko/components/base/hiiko_filter_chip.dart';
import 'package:hiiko/components/base/hiiko_radio_group.dart';
import 'package:hiiko/components/base/hiiko_range_slider.dart';
import 'package:hiiko/components/base/hiiko_sort_chip_group.dart';
import 'package:hiiko/components/trail/trail_category_subcategory_picker.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/routes/trail_filter_screen.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

class TrailQuickFilterBar extends ConsumerWidget {
  final String filterId;

  /// Whether the "Available offline" chip renders at all.
  ///
  /// Exists solely for surfaces that cannot honor a device-local clause:
  /// the profile trail MAP screen renders server-side aggregated clusters,
  /// not individual trails, so device library membership cannot be
  /// intersected against a cluster count. Defaults to `true` -- every other
  /// surface renders the chip.
  final bool showOfflineChip;

  const TrailQuickFilterBar({
    super.key,
    required this.filterId,
    this.showOfflineChip = true,
  });

  bool _isSortActive(TrailFilter filter) {
    return filter.sort != TrailFilterSort.created ||
        filter.sortOrder != SortOrder.desc;
  }

  bool _isOfflineActive(TrailFilter filter) => filter.offlineOnly;

  bool _isCategoryActive(TrailFilter filter) {
    return filter.category.isNotEmpty || filter.subcategory.isNotEmpty;
  }

  bool _isDifficultyActive(TrailFilter filter) {
    return filter.difficulty.length != 3;
  }

  bool _isDistanceActive(TrailFilter filter) {
    return filter.distanceMin > 0 || filter.distanceMax < filter.distanceLimit;
  }

  bool _isElevationActive(TrailFilter filter) {
    return filter.elevationGainMin > 0 ||
        filter.elevationGainMax < filter.elevationGainLimit ||
        filter.elevationLossMin > 0 ||
        filter.elevationLossMax < filter.elevationLossLimit;
  }

  bool _isDateActive(TrailFilter filter) {
    return filter.startDate != null || filter.endDate != null;
  }

  bool _isCompletionActive(TrailFilter filter) {
    return filter.completed != null;
  }

  bool _isTrainActive(TrailFilter filter) => filter.trainAccessible;

  bool _isAnyActive(TrailFilter filter) {
    return _isSortActive(filter) ||
        _isOfflineActive(filter) ||
        _isTrainActive(filter) ||
        _isCategoryActive(filter) ||
        _isDifficultyActive(filter) ||
        _isDistanceActive(filter) ||
        _isElevationActive(filter) ||
        _isDateActive(filter) ||
        _isCompletionActive(filter);
  }

  void _showSortSheet(BuildContext context, WidgetRef ref, TrailFilter filter) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.5,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (ctx, scrollController) {
            return Consumer(
              builder: (context, ref, _) {
                final filterAsync = ref.watch(trailFilterProvider(filterId));
                final currentFilter = filterAsync.value ?? filter;
                final l10n = AppLocalizations.of(context)!;

                final List<SortOption<TrailFilterSort>> sortOptions = [
                  SortOption(text: l10n.name, value: TrailFilterSort.name),
                  SortOption(
                    text: l10n.creation_date,
                    value: TrailFilterSort.created,
                  ),
                  SortOption(text: l10n.date, value: TrailFilterSort.date),
                  SortOption(
                    text: l10n.difficulty,
                    value: TrailFilterSort.difficulty,
                  ),
                  SortOption(
                    text: l10n.distance,
                    value: TrailFilterSort.distance,
                  ),
                  SortOption(
                    text: l10n.duration,
                    value: TrailFilterSort.duration,
                  ),
                  SortOption(
                    text: l10n.elevation_gain,
                    value: TrailFilterSort.elevation_gain,
                  ),
                  SortOption(
                    text: l10n.elevation_loss,
                    value: TrailFilterSort.elevation_loss,
                  ),
                  SortOption(
                    text: l10n.likes,
                    value: TrailFilterSort.like_count,
                  ),
                ];

                return SingleChildScrollView(
                  controller: scrollController,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              l10n.sort,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: FaIcon(FontAwesomeIcons.xmark, size: 18),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        HiikoSortChipGroup(
                          options: sortOptions,
                          currentSort: currentFilter.sort,
                          sortOrder: currentFilter.sortOrder,
                          onSortChanged: (newSort, newOrder) {
                            ref
                                .read(trailFilterProvider(filterId).notifier)
                                .updateFilter(
                                  (f) => f.copyWith(
                                    sort: newSort,
                                    sortOrder: newOrder,
                                  ),
                                );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showCategorySheet(
    BuildContext context,
    WidgetRef ref,
    TrailFilter filter,
  ) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.5,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (ctx, scrollController) {
            final l10n = AppLocalizations.of(ctx)!;
            return SingleChildScrollView(
              controller: scrollController,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l10n.categories,
                          style: Theme.of(ctx).textTheme.titleMedium,
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: FaIcon(FontAwesomeIcons.xmark, size: 18),
                        ),
                      ],
                    ),
                    Text(
                      l10n.filter_category_deselect_hint,
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        color: Theme.of(
                          ctx,
                        ).colorScheme.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TrailCategorySubcategoryPicker(
                      filterId: filterId,
                      fallbackFilter: filter,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showDifficultySheet(
    BuildContext context,
    WidgetRef ref,
    TrailFilter filter,
  ) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.4,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (ctx, scrollController) {
            return Consumer(
              builder: (context, ref, _) {
                final filterAsync = ref.watch(trailFilterProvider(filterId));
                final currentFilter = filterAsync.value ?? filter;
                final l10n = AppLocalizations.of(context)!;

                return SingleChildScrollView(
                  controller: scrollController,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              l10n.difficulty,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: FaIcon(FontAwesomeIcons.xmark, size: 18),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        HiikoFilterChip<int>(
                          options: [0, 1, 2],
                          multiple: true,
                          selectedValues: currentFilter.difficulty,
                          labelBuilder: (c) {
                            switch (c) {
                              case 0:
                                return l10n.easy;
                              case 1:
                                return l10n.moderate;
                              case 2:
                                return l10n.difficult;
                            }
                            return 'Unknown';
                          },
                          onChanged: (selected) {
                            ref
                                .read(trailFilterProvider(filterId).notifier)
                                .updateFilter(
                                  (f) => f.copyWith(difficulty: selected),
                                );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showElevationSheet(
    BuildContext context,
    WidgetRef ref,
    TrailFilter filter,
  ) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.5,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (ctx, scrollController) {
            return Consumer(
              builder: (context, ref, _) {
                final filterAsync = ref.watch(trailFilterProvider(filterId));
                final currentFilter = filterAsync.value ?? filter;
                final unit = ref.watch(unitProvider);
                final l10n = AppLocalizations.of(context)!;

                return SingleChildScrollView(
                  controller: scrollController,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              l10n.elevation_gain,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: FaIcon(FontAwesomeIcons.xmark, size: 18),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.elevation_gain,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        HiikoRangeSlider(
                          values: RangeValues(
                            currentFilter.elevationGainMin,
                            currentFilter.elevationGainMax,
                          ),
                          min: 0,
                          max: currentFilter.elevationGainLimit > 0
                              ? currentFilter.elevationGainLimit
                              : 1,
                          labelsBuilder: (values) => RangeLabels(
                            formatElevation(values.start, unit: unit),
                            '${formatElevation(values.end, unit: unit)}${values.end >= currentFilter.elevationGainLimit ? "+" : ""}',
                          ),
                          onChangeEnd: (values) {
                            ref
                                .read(trailFilterProvider(filterId).notifier)
                                .updateFilter(
                                  (f) => f.copyWith(
                                    elevationGainMin: values.start,
                                    elevationGainMax: values.end,
                                  ),
                                );
                          },
                        ),
                        const SizedBox(height: 16),
                        Text(
                          l10n.elevation_loss,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        HiikoRangeSlider(
                          values: RangeValues(
                            currentFilter.elevationLossMin,
                            currentFilter.elevationLossMax,
                          ),
                          min: 0,
                          max: currentFilter.elevationLossLimit > 0
                              ? currentFilter.elevationLossLimit
                              : 1,
                          labelsBuilder: (values) => RangeLabels(
                            formatElevation(values.start, unit: unit),
                            '${formatElevation(values.end, unit: unit)}${values.end >= currentFilter.elevationLossLimit ? "+" : ""}',
                          ),
                          onChangeEnd: (values) {
                            ref
                                .read(trailFilterProvider(filterId).notifier)
                                .updateFilter(
                                  (f) => f.copyWith(
                                    elevationLossMin: values.start,
                                    elevationLossMax: values.end,
                                  ),
                                );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showDistanceSheet(
    BuildContext context,
    WidgetRef ref,
    TrailFilter filter,
  ) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.3,
          minChildSize: 0.3,
          maxChildSize: 0.5,
          expand: false,
          builder: (ctx, scrollController) {
            return Consumer(
              builder: (context, ref, _) {
                final filterAsync = ref.watch(trailFilterProvider(filterId));
                final currentFilter = filterAsync.value ?? filter;
                final unit = ref.watch(unitProvider);
                final l10n = AppLocalizations.of(context)!;

                return SingleChildScrollView(
                  controller: scrollController,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              l10n.distance,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: FaIcon(FontAwesomeIcons.xmark, size: 18),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.distance,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        HiikoRangeSlider(
                          values: RangeValues(
                            currentFilter.distanceMin,
                            currentFilter.distanceMax,
                          ),
                          min: 0,
                          max: currentFilter.distanceLimit > 0
                              ? currentFilter.distanceLimit
                              : 1,
                          labelsBuilder: (values) => RangeLabels(
                            formatDistance(values.start, unit: unit),
                            '${formatDistance(values.end, unit: unit)}${values.end >= currentFilter.distanceLimit ? "+" : ""}',
                          ),
                          onChangeEnd: (values) {
                            ref
                                .read(trailFilterProvider(filterId).notifier)
                                .updateFilter(
                                  (f) => f.copyWith(
                                    distanceMin: values.start,
                                    distanceMax: values.end,
                                  ),
                                );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showDateSheet(BuildContext context, WidgetRef ref, TrailFilter filter) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.5,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (ctx, scrollController) {
            return Consumer(
              builder: (context, ref, _) {
                final filterAsync = ref.watch(trailFilterProvider(filterId));
                final currentFilter = filterAsync.value ?? filter;
                final l10n = AppLocalizations.of(context)!;

                return SingleChildScrollView(
                  controller: scrollController,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              l10n.date,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: FaIcon(FontAwesomeIcons.xmark, size: 18),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.before,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 8),
                        FormBuilder(
                          child: HiikoDatePicker(
                            name: 'startDate_$filterId',
                            initialValue: currentFilter.startDate,
                            onChanged: (value) {
                              ref
                                  .read(trailFilterProvider(filterId).notifier)
                                  .updateFilter(
                                    (f) => f.copyWith(startDate: value),
                                  );
                            },
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          l10n.after,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 8),
                        FormBuilder(
                          child: HiikoDatePicker(
                            name: 'endDate_$filterId',
                            initialValue: currentFilter.endDate,
                            onChanged: (value) {
                              ref
                                  .read(trailFilterProvider(filterId).notifier)
                                  .updateFilter(
                                    (f) => f.copyWith(endDate: value),
                                  );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showCompletionSheet(
    BuildContext context,
    WidgetRef ref,
    TrailFilter filter,
  ) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.4,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (ctx, scrollController) {
            return Consumer(
              builder: (context, ref, _) {
                final filterAsync = ref.watch(trailFilterProvider(filterId));
                final currentFilter = filterAsync.value ?? filter;
                final l10n = AppLocalizations.of(context)!;

                return SingleChildScrollView(
                  controller: scrollController,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              l10n.completion_status,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: FaIcon(FontAwesomeIcons.xmark, size: 18),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FormBuilder(
                          child: HiikoRadioGroup<CompletionStatus>(
                            name: 'completion_$filterId',
                            initialValue: CompletionStatus.fromBool(
                              currentFilter.completed,
                            ),
                            options: [
                              HiikoRadioOption(
                                label: l10n.completed,
                                value: CompletionStatus.completed,
                              ),
                              HiikoRadioOption(
                                label: l10n.not_completed,
                                value: CompletionStatus.notCompleted,
                              ),
                              HiikoRadioOption(
                                label: l10n.no_preference,
                                value: CompletionStatus.noPreference,
                              ),
                            ],
                            onValueChanged: (status) {
                              ref
                                  .read(trailFilterProvider(filterId).notifier)
                                  .updateFilter(
                                    (f) =>
                                        f.copyWith(completed: status?.toBool()),
                                  );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filterAsync = ref.watch(trailFilterProvider(filterId));
    final filter = filterAsync.value;

    final colorScheme = Theme.of(context).colorScheme;

    Color chipBg(bool active) =>
        active ? colorScheme.primaryContainer : colorScheme.secondaryContainer;

    Color chipLabelColor(bool active) =>
        active ? colorScheme.onPrimaryContainer : colorScheme.onSurface;

    Widget buildChip({
      required String label,
      required IconData icon,
      required bool active,
      required VoidCallback onPressed,
    }) {
      return ActionChip(
        backgroundColor: chipBg(active),
        labelStyle: TextStyle(color: chipLabelColor(active)),
        avatar: Icon(icon, size: 16, color: chipLabelColor(active)),
        label: Text(label),
        onPressed: onPressed,
        shape: StadiumBorder(side: BorderSide(color: Colors.transparent)),
      );
    }

    final sortActive = filter != null && _isSortActive(filter);
    final offlineActive = filter != null && _isOfflineActive(filter);
    final trainActive = filter != null && _isTrainActive(filter);
    final categoryActive = filter != null && _isCategoryActive(filter);
    final difficultyActive = filter != null && _isDifficultyActive(filter);
    final elevationActive = filter != null && _isElevationActive(filter);
    final distanceActive = filter != null && _isDistanceActive(filter);
    final dateActive = filter != null && _isDateActive(filter);
    final completionActive = filter != null && _isCompletionActive(filter);
    final anyActive = filter != null && _isAnyActive(filter);

    final l10n = AppLocalizations.of(context)!;
    final outdoor = Theme.of(context).extension<OutdoorTokens>();
    final defaultFilter =
        ref.read(trailFilterProvider(filterId).notifier).defaultFilter;

    final activeFilterItems = <({String label, VoidCallback onDeleted})>[];
    if (filter != null) {
      if (filter.difficulty.length != defaultFilter.difficulty.length ||
          !filter.difficulty.every(defaultFilter.difficulty.contains)) {
        String diffName(int d) => switch (d) {
          0 => l10n.easy,
          1 => l10n.moderate,
          2 => l10n.difficult,
          _ => '?',
        };
        final names = filter.difficulty.map(diffName).join(', ');
        activeFilterItems.add((
          label: '${l10n.difficulty}: $names',
          onDeleted: () => ref
              .read(trailFilterProvider(filterId).notifier)
              .updateFilter(
                (f) => f.copyWith(
                  difficulty: List<int>.from(defaultFilter.difficulty),
                ),
              ),
        ));
      }
      for (final tag in filter.tags) {
        activeFilterItems.add((
          label: tag.name,
          onDeleted: () => ref
              .read(trailFilterProvider(filterId).notifier)
              .updateFilter(
                (f) => f.copyWith(
                  tags: f.tags.where((t) => t != tag).toList(),
                ),
              ),
        ));
      }
      final activeLocale = Localizations.localeOf(context);
      for (final cat in filter.category) {
        activeFilterItems.add((
          label: cat.displayName(activeLocale),
          onDeleted: () => ref
              .read(trailFilterProvider(filterId).notifier)
              .updateFilter(
                (f) => f.copyWith(
                  category: f.category.where((c) => c.id != cat.id).toList(),
                ),
              ),
        ));
      }
      for (final sub in filter.subcategory) {
        activeFilterItems.add((
          label: sub.displayName(activeLocale),
          onDeleted: () => ref
              .read(trailFilterProvider(filterId).notifier)
              .updateFilter(
                (f) => f.copyWith(
                  subcategory:
                      f.subcategory.where((s) => s.id != sub.id).toList(),
                ),
              ),
        ));
      }
    }

    return SizedBox(
      height: 48,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (activeFilterItems.length >= 2) ...[
                ActionChip(
                  key: const ValueKey('quick-filter-clear-all'),
                  label: Text(
                    l10n.exploreClearAllFilters,
                    style: TextStyle(
                      color: outdoor?.statusDanger ?? Colors.red.shade700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  avatar: Icon(
                    Icons.close,
                    size: 16,
                    color: outdoor?.statusDanger ?? Colors.red.shade700,
                  ),
                  onPressed: () => ref
                      .read(trailFilterProvider(filterId).notifier)
                      .resetFilter(),
                ),
                const SizedBox(width: 8),
              ],
              for (final item in activeFilterItems) ...[
                InputChip(
                  label: Text(item.label),
                  deleteIcon: const Icon(Icons.close, size: 18),
                  onDeleted: item.onDeleted,
                ),
                const SizedBox(width: 8),
              ],
              buildChip(
                label: l10n.sort,
                icon: Icons.swap_vert,
                active: sortActive,
                onPressed: filter != null
                    ? () => _showSortSheet(context, ref, filter)
                    : () {},
              ),
              if (showOfflineChip) ...[
                const SizedBox(width: 8),
                buildChip(
                  label: l10n.available_offline,
                  icon: Icons.cloud_done_outlined,
                  active: offlineActive,
                  // Unlike every other chip, this is a plain toggle -- it
                  // opens no sheet.
                  onPressed: filter != null
                      ? () => ref
                            .read(trailFilterProvider(filterId).notifier)
                            .updateFilter(
                              (f) => f.copyWith(offlineOnly: !f.offlineOnly),
                            )
                      : () {},
                ),
              ],
              const SizedBox(width: 8),
              buildChip(
                label: l10n.chip_by_train,
                icon: Icons.train_outlined,
                active: trainActive,
                onPressed: filter != null
                    ? () => ref
                          .read(trailFilterProvider(filterId).notifier)
                          .updateFilter(
                            (f) => f.copyWith(
                              trainAccessible: !f.trainAccessible,
                            ),
                          )
                    : () {},
              ),
              const SizedBox(width: 8),
              buildChip(
                label: l10n.categories,
                icon: Icons.category_outlined,
                active: categoryActive,
                onPressed: filter != null
                    ? () => _showCategorySheet(context, ref, filter)
                    : () {},
              ),
              const SizedBox(width: 8),
              buildChip(
                label: l10n.difficulty,
                icon: Icons.signal_cellular_alt_outlined,
                active: difficultyActive,
                onPressed: filter != null
                    ? () => _showDifficultySheet(context, ref, filter)
                    : () {},
              ),
              const SizedBox(width: 8),
              buildChip(
                label: l10n.distance,
                icon: Icons.straighten,
                active: distanceActive,
                onPressed: filter != null
                    ? () => _showDistanceSheet(context, ref, filter)
                    : () {},
              ),
              const SizedBox(width: 8),
              buildChip(
                label: l10n.elevation_gain,
                icon: Icons.landscape_outlined,
                active: elevationActive,
                onPressed: filter != null
                    ? () => _showElevationSheet(context, ref, filter)
                    : () {},
              ),
              const SizedBox(width: 8),
              buildChip(
                label: l10n.date,
                icon: Icons.calendar_today_outlined,
                active: dateActive,
                onPressed: filter != null
                    ? () => _showDateSheet(context, ref, filter)
                    : () {},
              ),
              const SizedBox(width: 8),
              buildChip(
                label: l10n.completion_status,
                icon: Icons.check_circle_outline,
                active: completionActive,
                onPressed: filter != null
                    ? () => _showCompletionSheet(context, ref, filter)
                    : () {},
              ),
              if (anyActive) ...[
                const SizedBox(width: 4),
                TextButton(
                  onPressed: () => ref
                      .read(trailFilterProvider(filterId).notifier)
                      .resetFilter(),
                  child: Text(l10n.reset),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
