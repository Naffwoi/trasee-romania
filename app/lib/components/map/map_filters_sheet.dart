import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/async_loader.dart';
import 'package:hiiko/components/map/map_filters_widgets.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/trail/filter.dart' show matchesTrailSearchFilter;

/// Opens the canvas-styled map Filters modal bottom sheet (`B02`).
Future<void> showMapFiltersSheet(
  BuildContext context, {
  String filterId = 'map',
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => MapFiltersSheet(filterId: filterId),
  );
}

class MapFiltersSheet extends ConsumerWidget {
  const MapFiltersSheet({super.key, this.filterId = 'map'});

  final String filterId;

  static const double _kDurationMaxHoursSlider = 12.0;
  static const double _kDistanceMaxKmSlider = 52.0;
  static const double _kElevationMaxSlider = 2600.0;

  static List<Subcategory> _safeSubcategories(WidgetRef ref) {
    try {
      return ref.watch(subcategoryProvider);
    } catch (_) {
      return const <Subcategory>[];
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final filterAsync = ref.watch(trailFilterProvider(filterId));
    final notifier = ref.read(trailFilterProvider(filterId).notifier);
    final unit = ref.watch(unitProvider);
    final locale = Localizations.localeOf(context).toString();
    final trails = ref
        .watch(mapTrailSearchProvider(authorId: null, filterId: filterId))
        .value;
    final searchTotal = filterId == 'map'
        ? ref.watch(mapTrailSearchTotalProvider)
        : 0;

    final surface = isDark ? HiikoTokens.darkSurface : Colors.white;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final forestColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final closeBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.90;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Container(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: AsyncLoader<TrailFilter>(
            asyncValue: filterAsync,
            mockData: notifier.defaultFilter,
            builder: (filter) {
              final pageMatchingCount = trails == null
                  ? 0
                  : trails
                        .where((t) => matchesTrailSearchFilter(t, filter))
                        .length;
              final effectiveTotal = searchTotal > 0
                  ? searchTotal
                  : pageMatchingCount;
              final subcategories = _safeSubcategories(ref);
              final viaFerrataSub = subcategories.firstWhereOrNull(
                (s) => s.name.trim().toLowerCase() == 'via ferrata',
              );

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: isDark
                            ? HiikoTokens.darkBorder
                            : HiikoTokens.borderStrong,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 14, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.filters_title,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: inkColor,
                            ),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: l10n.close,
                          child: Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => Navigator.of(context).pop(),
                              child: SizedBox(
                                width: 48,
                                height: 48,
                                child: Center(
                                  child: Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: closeBg,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 20,
                                      color: inkColor,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MapFiltersSectionTitle(
                            title: l10n.difficulty,
                            color: inkColor,
                          ),
                          const SizedBox(height: 10),
                          MapFiltersDifficultyRow(
                            filter: filter,
                            isDark: isDark,
                            l10n: l10n,
                            onToggle: (code) {
                              notifier.updateFilter((f) {
                                final current = List<int>.from(f.difficulty);
                                final allSelected = current.length >= 3;
                                List<int> next;
                                if (allSelected) {
                                  next = <int>[code];
                                } else if (current.contains(code)) {
                                  current.remove(code);
                                  next = current.isEmpty
                                      ? const <int>[0, 1, 2]
                                      : current;
                                } else {
                                  current.add(code);
                                  current.sort();
                                  next = current;
                                }
                                return f.copyWith(difficulty: next);
                              });
                            },
                          ),
                          const SizedBox(height: 18),
                          MapFiltersSliderSection(
                            label: l10n.duration,
                            valueText: filter.durationMax == null
                                ? l10n.filters_any
                                : l10n.filters_under_hours(
                                    (filter.durationMax! / 3600).round().clamp(
                                      1,
                                      11,
                                    ),
                                  ),
                            value: filter.durationMax == null
                                ? _kDurationMaxHoursSlider
                                : (filter.durationMax! / 3600).clamp(
                                    1.0,
                                    _kDurationMaxHoursSlider - 1,
                                  ),
                            min: 1,
                            max: _kDurationMaxHoursSlider,
                            divisions: 11,
                            forestColor: forestColor,
                            inkColor: inkColor,
                            inactiveColor: borderColor,
                            onChanged: (v) {
                              final rounded = v.round();
                              notifier.updateFilter(
                                (f) => f.copyWith(
                                  durationMax:
                                      rounded >= _kDurationMaxHoursSlider
                                      ? null
                                      : rounded * 3600.0,
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 14),
                          MapFiltersSliderSection(
                            label: l10n.distance,
                            valueText:
                                filter.distanceMax >= filter.distanceLimit
                                ? l10n.filters_any
                                : l10n.filters_up_to_distance(
                                    formatDistance(
                                      filter.distanceMax,
                                      unit: unit,
                                      locale: locale,
                                    ),
                                  ),
                            value: filter.distanceMax >= filter.distanceLimit
                                ? _kDistanceMaxKmSlider
                                : (filter.distanceMax / 1000).clamp(
                                    2.0,
                                    _kDistanceMaxKmSlider - 2,
                                  ),
                            min: 2,
                            max: _kDistanceMaxKmSlider,
                            divisions: 25,
                            forestColor: forestColor,
                            inkColor: inkColor,
                            inactiveColor: borderColor,
                            onChanged: (v) {
                              final km = (v / 2).round() * 2;
                              notifier.updateFilter(
                                (f) => f.copyWith(
                                  distanceMin: 0,
                                  distanceMax: km >= _kDistanceMaxKmSlider
                                      ? f.distanceLimit
                                      : math.min(km * 1000.0, f.distanceLimit),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 14),
                          MapFiltersSliderSection(
                            label: l10n.elevation_gain,
                            valueText:
                                filter.elevationGainMax >=
                                    filter.elevationGainLimit
                                ? l10n.filters_any
                                : l10n.filters_up_to_climb(
                                    formatElevation(
                                      filter.elevationGainMax,
                                      unit: unit,
                                    ),
                                  ),
                            value:
                                filter.elevationGainMax >=
                                    filter.elevationGainLimit
                                ? _kElevationMaxSlider
                                : filter.elevationGainMax.clamp(
                                    100.0,
                                    _kElevationMaxSlider - 100,
                                  ),
                            min: 100,
                            max: _kElevationMaxSlider,
                            divisions: 25,
                            forestColor: forestColor,
                            inkColor: inkColor,
                            inactiveColor: borderColor,
                            onChanged: (v) {
                              final elev = (v / 100).round() * 100.0;
                              notifier.updateFilter(
                                (f) => f.copyWith(
                                  elevationGainMin: 0,
                                  elevationGainMax: elev >= _kElevationMaxSlider
                                      ? f.elevationGainLimit
                                      : math.min(elev, f.elevationGainLimit),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 14),
                          MapFiltersSectionTitle(
                            title: l10n.filters_type_title,
                            color: inkColor,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              MapFilterPill(
                                key: const ValueKey('filters-type-all'),
                                label: l10n.filters_type_all,
                                selected:
                                    !filter.isLoop &&
                                    filter.subcategory.isEmpty,
                                isDark: isDark,
                                onTap: () => notifier.updateFilter(
                                  (f) => f.copyWith(
                                    isLoop: false,
                                    subcategory: const [],
                                  ),
                                ),
                              ),
                              MapFilterPill(
                                key: const ValueKey('filters-type-loop'),
                                label: l10n.chip_loop,
                                selected: filter.isLoop,
                                isDark: isDark,
                                onTap: () => notifier.updateFilter(
                                  (f) => f.copyWith(isLoop: !f.isLoop),
                                ),
                              ),
                              if (viaFerrataSub != null)
                                MapFilterPill(
                                  key: const ValueKey(
                                    'filters-type-via-ferrata',
                                  ),
                                  label: viaFerrataSub.displayName(
                                    Localizations.localeOf(context),
                                  ),
                                  selected: filter.subcategory.any(
                                    (s) => s.id == viaFerrataSub.id,
                                  ),
                                  isDark: isDark,
                                  onTap: () {
                                    final has = filter.subcategory.any(
                                      (s) => s.id == viaFerrataSub.id,
                                    );
                                    notifier.updateFilter(
                                      (f) => f.copyWith(
                                        subcategory: has
                                            ? f.subcategory
                                                  .where(
                                                    (s) =>
                                                        s.id !=
                                                        viaFerrataSub.id,
                                                  )
                                                  .toList()
                                            : [
                                                ...f.subcategory,
                                                viaFerrataSub,
                                              ],
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Divider(height: 1, color: borderColor),
                          MapFiltersSwitchRow(
                            key: const ValueKey('filters-toggle-train'),
                            title: l10n.filters_starts_near_station,
                            value: filter.trainAccessible,
                            inkColor: inkColor,
                            onChanged: (v) => notifier.updateFilter(
                              (f) => f.copyWith(trainAccessible: v),
                            ),
                          ),
                          Divider(height: 1, color: borderColor),
                          MapFiltersSwitchRow(
                            key: const ValueKey('filters-toggle-offline'),
                            title: l10n.available_offline,
                            value: filter.offlineOnly,
                            inkColor: inkColor,
                            onChanged: (v) => notifier.updateFilter(
                              (f) => f.copyWith(offlineOnly: v),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Divider(height: 1, color: borderColor),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Row(
                      children: [
                        TextButton(
                          key: const ValueKey('map-filters-reset-btn'),
                          onPressed: () => notifier.resetFilter(),
                          style: TextButton.styleFrom(
                            foregroundColor: forestColor,
                            minimumSize: const Size(48, 48),
                            textStyle: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: Text(l10n.reset),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: FilledButton(
                            key: const ValueKey('map-filters-apply-btn'),
                            style: FilledButton.styleFrom(
                              backgroundColor: HiikoTokens.forest,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 50),
                              shape: const StadiumBorder(),
                            ),
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(
                              l10n.exploreShowResultsCount(effectiveTotal),
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
