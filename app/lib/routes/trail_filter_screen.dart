import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:textfield_tags/textfield_tags.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/hiiko_actor_search.dart';
import 'package:hiiko/components/base/hiiko_autocomplete.dart';
import 'package:hiiko/components/base/hiiko_date_picker.dart';
import 'package:hiiko/components/base/hiiko_error.dart';
import 'package:hiiko/components/base/hiiko_filter_chip.dart';
import 'package:hiiko/components/base/hiiko_radio_group.dart';
import 'package:hiiko/components/base/hiiko_range_slider.dart';
import 'package:hiiko/components/trail/trail_category_subcategory_picker.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/tag.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/tag_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/image_cache.dart';
import 'package:hiiko/util/trail/filter.dart' show matchesTrailSearchFilter;

class TrailFilterScreen extends ConsumerStatefulWidget {
  final String filterId;
  final List<TrailSearchResult>? allTrails;

  const TrailFilterScreen({
    super.key,
    this.filterId = 'map',
    this.allTrails,
  });

  @override
  ConsumerState<TrailFilterScreen> createState() => _TrailFilterScreenState();
}

enum CompletionStatus {
  completed,
  notCompleted,
  noPreference;

  bool? toBool() => switch (this) {
    CompletionStatus.completed => true,
    CompletionStatus.notCompleted => false,
    CompletionStatus.noPreference => null,
  };

  static CompletionStatus fromBool(bool? value) => switch (value) {
    true => CompletionStatus.completed,
    false => CompletionStatus.notCompleted,
    null => CompletionStatus.noPreference,
  };
}

class _TrailFilterScreenState extends ConsumerState<TrailFilterScreen> {
  int _computeMatchingCount(TrailFilter currentFilter) {
    final trails =
        widget.allTrails ??
        ref
            .watch(
              mapTrailSearchProvider(
                authorId: null,
                filterId: widget.filterId,
              ),
            )
            .value;
    if (trails == null || trails.isEmpty) {
      return 0;
    }
    return trails
        .where((t) => matchesTrailSearchFilter(t, currentFilter))
        .length;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final outdoor = Theme.of(context).extension<OutdoorTokens>();

    final filter = ref.watch(trailFilterProvider(widget.filterId));
    final unit = ref.watch(unitProvider);

    final matchingCount =
        filter.hasValue ? _computeMatchingCount(filter.value!) : 0;

    return Scaffold(
      appBar: HiikoPageHeader(
        titleText: l10n.filter_trails,
        actions: [
          HiikoHeaderIconButton(
            onPressed: () => ref
                .read(trailFilterProvider(widget.filterId).notifier)
                .resetFilter(),
            icon: Icons.filter_alt_off_rounded,
          ),
        ],
      ),
      body: filter.when(
        data: (f) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: ListView(
              children: [
                ListTile(
                  key: const ValueKey('trail-filter-sort-row'),
                  contentPadding: EdgeInsets.zero,
                  leading: const FaIcon(
                    FontAwesomeIcons.arrowDownShortWide,
                    size: 16,
                  ),
                  title: Text(
                    l10n.sort_by,
                    style: TextTheme.of(context).labelLarge,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/trail/sort'),
                ),
                const Divider(height: 24),
                Text(l10n.categories, style: TextTheme.of(context).labelLarge),
                const SizedBox(height: 8),
                Text(
                  l10n.filter_category_deselect_hint,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface
                        .withValues(alpha: 0.5),
                  ),
                ),
                const SizedBox(height: 8),

                TrailCategorySubcategoryPicker(
                  filterId: widget.filterId,
                  fallbackFilter: f,
                  subcategoriesTitleStyle: TextTheme.of(context).labelLarge,
                  requireCategorySelectedForSubcategories: true,
                  spacingBetweenSections: 16,
                  trailingSpacing: 16,
                ),
                const SizedBox(height: 16),

                Text(l10n.tags, style: TextTheme.of(context).labelLarge),
                const SizedBox(height: 8),

                HiikoAutocomplete<Tag>(
                  hintText:
                      AppLocalizations.of(context)?.filter_tags ??
                      "Filter tags",
                  initialTags: filter.value?.tags
                      .map((t) => DynamicTagData(t.name, t))
                      .toList(),
                  optionsBuilder: (textEditingValue) async {
                    final tags = await ref
                        .read(tagProvider.notifier)
                        .searchByName(textEditingValue.text);
                    final tagData = tags
                        .map((t) => DynamicTagData(t.name, t))
                        .toList();

                    return tagData;
                  },
                  onSubmitted: (value) {
                    final newTag = Tag(name: value);

                    ref
                        .read(trailFilterProvider(widget.filterId).notifier)
                        .addTag(newTag);
                    return DynamicTagData(value, Tag(name: value));
                  },
                  onSelected: (value) => ref
                      .read(trailFilterProvider(widget.filterId).notifier)
                      .addTag(value.data),
                  onDeleted: (value) => ref
                      .read(trailFilterProvider(widget.filterId).notifier)
                      .removeTag(value.data),
                ),
                const SizedBox(height: 16),

                Text(l10n.author, style: TextTheme.of(context).labelLarge),
                const SizedBox(height: 8),

                if (f.author != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _AuthorChip(
                      actor: f.author!,
                      onDeleted: () => ref
                          .read(trailFilterProvider(widget.filterId).notifier)
                          .updateFilter(
                            (filter) => filter.copyWith(author: null),
                          ),
                    ),
                  )
                else
                  HiikoActorSearch(
                    hintText: l10n.author,
                    onSelected: (actor) => ref
                        .read(trailFilterProvider(widget.filterId).notifier)
                        .updateFilter(
                          (filter) => filter.copyWith(author: actor),
                        ),
                    onCleared: () => ref
                        .read(trailFilterProvider(widget.filterId).notifier)
                        .updateFilter(
                          (filter) => filter.copyWith(author: null),
                        ),
                  ),
                const SizedBox(height: 16),

                Text(
                  AppLocalizations.of(context)?.visibilty_status ??
                      "Visibility status",
                  style: TextTheme.of(context).labelLarge,
                ),
                CheckboxListTile(
                  dense: true,
                  value: filter.value?.public,
                  title: Text(l10n.public),
                  onChanged: (value) => ref
                      .read(trailFilterProvider(widget.filterId).notifier)
                      .updateFilter((filter) => filter.copyWith(public: value)),
                ),
                CheckboxListTile(
                  dense: true,
                  value: filter.value?.private,
                  title: Text(l10n.private),
                  onChanged: (value) => ref
                      .read(trailFilterProvider(widget.filterId).notifier)
                      .updateFilter(
                        (filter) => filter.copyWith(private: value),
                      ),
                ),
                CheckboxListTile(
                  dense: true,
                  value: filter.value?.shared,
                  title: Text(l10n.shared),

                  onChanged: (value) => ref
                      .read(trailFilterProvider(widget.filterId).notifier)
                      .updateFilter((filter) => filter.copyWith(shared: value)),
                ),
                const SizedBox(height: 16),

                Text(l10n.difficulty, style: TextTheme.of(context).labelLarge),
                const SizedBox(height: 8),

                HiikoFilterChip<int>(
                  options: [0, 1, 2],
                  multiple: true,
                  selectedValues: f.difficulty,
                  labelBuilder: (c) {
                    switch (c) {
                      case 0:
                        return l10n.easy;
                      case 1:
                        return AppLocalizations.of(context)?.moderate ??
                            "Moderate";
                      case 2:
                        return AppLocalizations.of(context)?.difficult ??
                            "Difficult";
                    }

                    return "Unknown";
                  },
                  onChanged: (difficulty) {
                    ref
                        .read(trailFilterProvider(widget.filterId).notifier)
                        .updateFilter(
                          (filter) => filter.copyWith(difficulty: difficulty),
                        );
                  },
                ),
                const SizedBox(height: 16),

                Text(l10n.distance, style: TextTheme.of(context).labelLarge),
                HiikoRangeSlider(
                  values: RangeValues(
                    filter.value?.distanceMin ?? 0,
                    filter.value?.distanceMax ?? 0,
                  ),

                  min: 0,
                  max: filter.value?.distanceLimit ?? 0,
                  labelsBuilder: (values) => RangeLabels(
                    formatDistance(values.start, unit: unit),
                    "${formatDistance(values.end, unit: unit)}${values.end == filter.value?.distanceLimit ? "+" : ""}",
                  ),
                  onChangeEnd: (RangeValues values) {
                    ref
                        .read(trailFilterProvider(widget.filterId).notifier)
                        .updateFilter(
                          (filter) => filter.copyWith(
                            distanceMin: values.start,
                            distanceMax: values.end,
                          ),
                        );
                  },
                ),
                const SizedBox(height: 16),

                Text(
                  l10n.elevation_gain,
                  style: TextTheme.of(context).labelLarge,
                ),
                HiikoRangeSlider(
                  values: RangeValues(
                    filter.value?.elevationGainMin ?? 0,
                    filter.value?.elevationGainMax ?? 0,
                  ),

                  min: 0,
                  max: filter.value?.elevationGainLimit ?? 0,
                  labelsBuilder: (values) => RangeLabels(
                    formatElevation(values.start, unit: unit),
                    "${formatElevation(values.end, unit: unit)}${values.end == filter.value?.elevationGainLimit ? "+" : ""}",
                  ),
                  onChangeEnd: (RangeValues values) {
                    ref
                        .read(trailFilterProvider(widget.filterId).notifier)
                        .updateFilter(
                          (filter) => filter.copyWith(
                            elevationGainMin: values.start,
                            elevationGainMax: values.end,
                          ),
                        );
                  },
                ),
                const SizedBox(height: 16),

                Text(
                  l10n.elevation_loss,
                  style: TextTheme.of(context).labelLarge,
                ),
                HiikoRangeSlider(
                  values: RangeValues(
                    filter.value?.elevationLossMin ?? 0,
                    filter.value?.elevationLossMax ?? 0,
                  ),
                  min: 0,
                  max: filter.value?.elevationLossLimit ?? 0,
                  labelsBuilder: (values) => RangeLabels(
                    formatElevation(values.start, unit: unit),
                    "${formatElevation(values.end, unit: unit)}${values.end == filter.value?.elevationLossLimit ? "+" : ""}",
                  ),
                  onChangeEnd: (RangeValues values) {
                    ref
                        .read(trailFilterProvider(widget.filterId).notifier)
                        .updateFilter(
                          (filter) => filter.copyWith(
                            elevationLossMin: values.start,
                            elevationLossMax: values.end,
                          ),
                        );
                  },
                ),
                const SizedBox(height: 16),

                Text(l10n.before, style: TextTheme.of(context).labelLarge),
                const SizedBox(height: 8),

                HiikoDatePicker(
                  name: "start",
                  initialValue: filter.value?.startDate,
                  onChanged: (value) {
                    ref
                        .read(trailFilterProvider(widget.filterId).notifier)
                        .updateFilter(
                          (filter) => filter.copyWith(startDate: value),
                        );
                  },
                ),
                const SizedBox(height: 16),

                Text(l10n.after, style: TextTheme.of(context).labelLarge),
                const SizedBox(height: 8),

                HiikoDatePicker(
                  name: "end",
                  initialValue: filter.value?.endDate,
                  onChanged: (value) {
                    ref
                        .read(trailFilterProvider(widget.filterId).notifier)
                        .updateFilter(
                          (filter) => filter.copyWith(endDate: value),
                        );
                  },
                ),
                const SizedBox(height: 16),

                Text(l10n.like_status, style: TextTheme.of(context).labelLarge),
                CheckboxListTile(
                  dense: true,
                  value: filter.value?.liked,
                  title: Text(l10n.liked),
                  onChanged: (value) => ref
                      .read(trailFilterProvider(widget.filterId).notifier)
                      .updateFilter((filter) => filter.copyWith(liked: value)),
                ),
                CheckboxListTile(
                  dense: true,
                  value: filter.value?.trainAccessible ?? false,
                  title: Text(l10n.filter_train_accessible),
                  secondary: const FaIcon(FontAwesomeIcons.train, size: 16),
                  onChanged: (value) => ref
                      .read(trailFilterProvider(widget.filterId).notifier)
                      .updateFilter(
                        (flt) => flt.copyWith(trainAccessible: value ?? false),
                      ),
                ),
                const SizedBox(height: 16),

                Text(
                  l10n.completion_status,
                  style: TextTheme.of(context).labelLarge,
                ),
                const SizedBox(height: 8),

                HiikoRadioGroup<CompletionStatus>(
                  name: "completion_status",
                  initialValue: CompletionStatus.fromBool(
                    filter.value?.completed,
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
                        .read(trailFilterProvider(widget.filterId).notifier)
                        .updateFilter(
                          (f) => f.copyWith(completed: status?.toBool()),
                        );
                  },
                ),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
        loading: () => Center(child: CircularProgressIndicator()),
        error: (err, stack) => HiikoError(err: err, stack: stack),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: FilledButton(
            key: const ValueKey('trail-filter-apply-btn'),
            style: matchingCount == 0
                ? FilledButton.styleFrom(
                    backgroundColor: outdoor?.surfaceCard ??
                        Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                    foregroundColor: outdoor?.inkSecondary ??
                        Theme.of(context).colorScheme.onSurfaceVariant,
                  )
                : (outdoor != null
                    ? FilledButton.styleFrom(
                        backgroundColor: outdoor.actionPrimary,
                        foregroundColor: outdoor.onActionPrimary,
                      )
                    : null),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                Navigator.of(context).maybePop();
              }
            },
            child: Text(
              l10n.exploreShowResultsCount(matchingCount),
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthorChip extends StatelessWidget {
  final ActorSearchResult actor;
  final VoidCallback onDeleted;

  const _AuthorChip({required this.actor, required this.onDeleted});

  @override
  Widget build(BuildContext context) {
    final displayName = actor.username.isNotEmpty
        ? actor.username
        : actor.preferredUsername;
    final handle =
        '@${actor.preferredUsername}${actor.isLocal ? "" : "@${actor.domain}"}';
    final ImageProvider avatarImage =
        actor.icon != null && actor.icon!.isNotEmpty
        ? hiikoImageProvider(actor.icon!)
        : hiikoImageProvider(
            'https://api.dicebear.com/7.x/initials/png?seed=$displayName',
          );

    return InputChip(
      avatar: CircleAvatar(
        backgroundImage: avatarImage,
        backgroundColor: Colors.grey.shade300,
      ),
      shape: StadiumBorder(),
      label: Text(handle),
      onDeleted: onDeleted,
    );
  }
}
