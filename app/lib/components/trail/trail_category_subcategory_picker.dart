import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/base/hiiko_filter_chip.dart';
import 'package:hiiko/components/category/category_icon.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/category_preference_provider.dart';
import 'package:hiiko/provider/subcategory_preference_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';

/// Shared category & subcategory chip picker used by both [TrailFilterScreen]
/// and [TrailQuickFilterBar]'s category bottom sheet (`TRAIL-23`).
///
/// Owns `_focusedCategoryId` in widget state so no `ValueNotifier` is leaked.
class TrailCategorySubcategoryPicker extends ConsumerStatefulWidget {
  const TrailCategorySubcategoryPicker({
    super.key,
    required this.filterId,
    this.fallbackFilter,
    this.subcategoriesTitleStyle,
    this.requireCategorySelectedForSubcategories = false,
    this.spacingBetweenSections = 12,
    this.trailingSpacing = 0,
  });

  final String filterId;
  final TrailFilter? fallbackFilter;
  final TextStyle? subcategoriesTitleStyle;
  final bool requireCategorySelectedForSubcategories;
  final double spacingBetweenSections;
  final double trailingSpacing;

  @override
  ConsumerState<TrailCategorySubcategoryPicker> createState() =>
      _TrailCategorySubcategoryPickerState();
}

class _TrailCategorySubcategoryPickerState
    extends ConsumerState<TrailCategorySubcategoryPicker> {
  String? _focusedCategoryId;

  @override
  Widget build(BuildContext context) {
    final filterAsync = ref.watch(trailFilterProvider(widget.filterId));
    final currentFilter = filterAsync.value ?? widget.fallbackFilter;
    if (currentFilter == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context);
    final categories = ref.watch(categoryProvider);
    final catPrefs = ref.watch(categoryPreferenceProvider).value ?? const [];
    final visibleCategories = (categories.value ?? const <Category>[])
        .where(
          (c) =>
              catPrefs.firstWhereOrNull((p) => p.category == c.id)?.visible !=
              false,
        )
        .toList();

    final subcategories = ref.watch(subcategoryProvider);
    final subPrefs = ref.watch(subcategoryPreferenceProvider).value ?? const [];
    final visibleSubs = subcategories
        .where((s) => s.category == _focusedCategoryId)
        .where(
          (s) =>
              subPrefs.firstWhereOrNull((p) => p.subcategory == s.id)?.visible !=
              false,
        )
        .toList();

    final showSubs =
        visibleSubs.isNotEmpty &&
        (!widget.requireCategorySelectedForSubcategories ||
            currentFilter.category.isNotEmpty);

    final theme = Theme.of(context);
    Color iconColor(bool selected) => theme.brightness == Brightness.light
        ? (selected ? theme.colorScheme.surface : theme.primaryColor)
        : theme.colorScheme.onSurface;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HiikoFilterChip<Category>(
          options: visibleCategories,
          selectedValues: currentFilter.category,
          multiple: true,
          keepSelectedOnTap: true,
          labelBuilder: (c) => c.displayName(locale),
          avatarBuilder: (c, selected) =>
              categoryFilterAvatar(c, color: iconColor(selected)),
          badgeCountBuilder: (c) =>
              currentFilter.subcategory.where((s) => s.category == c.id).length,
          onItemTap: (c) => setState(() => _focusedCategoryId = c.id),
          onChanged: (selected) {
            final removedIds = currentFilter.category
                .map((c) => c.id)
                .toSet()
                .difference(selected.map((c) => c.id).toSet());
            final newSubs = currentFilter.subcategory
                .where((s) => !removedIds.contains(s.category))
                .toList();
            ref
                .read(trailFilterProvider(widget.filterId).notifier)
                .updateFilter(
                  (f) => f.copyWith(category: selected, subcategory: newSubs),
                );
          },
          onLongPress: (c) {
            if (_focusedCategoryId == c.id) {
              setState(() => _focusedCategoryId = null);
            }
            final newCats = currentFilter.category
                .where((cat) => cat.id != c.id)
                .toList();
            final newSubs = currentFilter.subcategory
                .where((s) => s.category != c.id)
                .toList();
            ref
                .read(trailFilterProvider(widget.filterId).notifier)
                .updateFilter(
                  (f) => f.copyWith(category: newCats, subcategory: newSubs),
                );
          },
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: !showSubs
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: widget.spacingBetweenSections),
                    Text(
                      l10n.subcategories,
                      style:
                          widget.subcategoriesTitleStyle ??
                          theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    HiikoFilterChip<Subcategory>(
                      options: visibleSubs,
                      selectedValues: currentFilter.subcategory,
                      multiple: true,
                      labelBuilder: (s) => s.displayName(locale),
                      avatarBuilder: (s, selected) => subcategoryFilterAvatar(
                        s,
                        currentFilter.category.firstWhereOrNull(
                          (c) => c.id == s.category,
                        ),
                        locale,
                        color: iconColor(selected),
                      ),
                      onChanged: (sel) => ref
                          .read(trailFilterProvider(widget.filterId).notifier)
                          .updateFilter((f) => f.copyWith(subcategory: sel)),
                    ),
                    if (widget.trailingSpacing > 0)
                      SizedBox(height: widget.trailingSpacing),
                  ],
                ),
        ),
      ],
    );
  }
}
