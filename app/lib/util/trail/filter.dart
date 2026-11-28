/// Client-side equivalent of the server's Meilisearch filter.
///
/// Deliberately dependency-light: no Riverpod, no ObjectBox, no Flutter
/// widgets — it is a pure `List<Trail>` → `List<Trail>` transform, unit-tested
/// in `trail_filter_util_test.dart` against plain `Trail(...)` fixtures.
///
/// Used wherever a list of trails is held locally rather than fetched already
/// filtered: the library screen, and the local half of the own-trails list in
/// `ProfileTrailsNotifier`.
library;

import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/trail.dart';

/// Applies [filter] to [trails], then sorts by [TrailFilter.sort]/
/// [TrailFilter.sortOrder].
///
/// Mirrors `TrailFilter.toFilterText()` (`models/trail.dart`) clause for
/// clause, so a locally-held trail is kept or dropped by the same rules
/// Meilisearch would apply to the server-side half of the same list. Two
/// deliberate exceptions, both because [Trail] carries no matching field:
/// - `completed` is skipped.
/// - `tags`, `author`, visibility (`public`/`private`/`shared`), `liked` and
///   the `_geoRadius` clause are skipped — they are server-side concerns.
///
/// `offlineOnly` is the one clause with a server-side counterpart that is not
/// simply a mirror. `toFilterText()` expresses it as an explicit
/// `id IN [...]` whitelist, because the server has no field for a device's
/// library membership and must be told the ids outright. This client-side
/// half is NOT redundant with it: a trail recorded on-device but not yet
/// uploaded has no server id at all, is absent from the Meilisearch index,
/// and so can never come back from the whitelist — it is matched here
/// instead, by `trail.isLocal`.
///
/// A trail is kept when either `trail.isLocal` is true (this row came off the
/// device — the exact definition of offline availability; the ban in
/// `isLocal`'s own doc comment is on gating destructive actions, badges and
/// tab visibility on it, not this) or its id is present in the
/// caller-supplied [downloadedIds] set.
///
/// Range clauses follow `toFilterText()`'s convention: the minimum always
/// applies, the maximum only when it is below its limit. `buildDefaultTrailFilter`
/// constructs every bounded axis with `max == limit`, so an untouched slider
/// imposes no upper bound (and cannot silently drop a trail whose distance
/// exceeds device-derived offline bounds).
///
/// `Trail.difficulty` is a `TrailDifficulty` enum whose index maps to the
/// filter's 0/1/2; a trail with an unknown (null) difficulty only passes while
/// all three are selected. `Trail.category`/`Trail.subcategory` hold record IDs.
/// Shared category/subcategory predicate matching `TrailFilter.toFilterText()`:
/// a category whose subcategories are also selected is represented by those
/// subcategories rather than by itself, so selecting a subcategory narrows its
/// parent instead of widening back out to all trails in the parent category.
bool matchesTrailCategoryFilter(
  TrailFilter filter, {
  required String? categoryId,
  required String? subcategoryId,
}) {
  if (filter.category.isEmpty && filter.subcategory.isEmpty) {
    return true;
  }
  final selectedSubcategoryParentIds = filter.subcategory
      .map((s) => s.category)
      .toSet();
  final categoryIdsWithoutSub = filter.category
      .where((c) => !selectedSubcategoryParentIds.contains(c.id))
      .map((c) => c.id)
      .toSet();
  final subcategoryIds = filter.subcategory.map((s) => s.id).toSet();
  if (categoryIdsWithoutSub.isEmpty && subcategoryIds.isEmpty) {
    return true;
  }
  final matchesCategory =
      categoryId != null && categoryIdsWithoutSub.contains(categoryId);
  final matchesSubcategory =
      subcategoryId != null && subcategoryIds.contains(subcategoryId);
  return matchesCategory || matchesSubcategory;
}

/// Client-side equivalent of [TrailFilter.toFilterText] for [TrailSearchResult]
/// items already fetched for the visible region (used for live hit counts).
bool matchesTrailSearchFilter(TrailSearchResult trail, TrailFilter filter) {
  if (filter.difficulty.length < 3 &&
      !filter.difficulty.contains(trail.difficulty)) {
    return false;
  }
  if (trail.distance < filter.distanceMin) return false;
  if (filter.distanceMax < filter.distanceLimit &&
      trail.distance > filter.distanceMax) {
    return false;
  }
  if (trail.elevationGain < filter.elevationGainMin) return false;
  if (filter.elevationGainMax < filter.elevationGainLimit &&
      trail.elevationGain > filter.elevationGainMax) {
    return false;
  }
  if (trail.elevationLoss < filter.elevationLossMin) return false;
  if (filter.elevationLossMax < filter.elevationLossLimit &&
      trail.elevationLoss > filter.elevationLossMax) {
    return false;
  }
  if (filter.trainAccessible && !trail.trainAccessible) return false;
  if (filter.isLoop && !trail.isLoop) return false;
  if (filter.durationMax != null && trail.duration > filter.durationMax!) {
    return false;
  }
  if (filter.completed != null && trail.completed != filter.completed) {
    return false;
  }
  if (!matchesTrailCategoryFilter(
    filter,
    categoryId: trail.categoryId,
    subcategoryId: trail.subcategoryId,
  )) {
    return false;
  }
  if (filter.tags.isNotEmpty) {
    final trailTags = trail.tags?.toSet() ?? const <String>{};
    for (final tag in filter.tags) {
      if (!trailTags.contains(tag.name) && !trailTags.contains(tag.id)) {
        return false;
      }
    }
  }
  return true;
}

List<Trail> applyTrailFilter(
  List<Trail> trails,
  TrailFilter filter, {
  Set<String> downloadedIds = const {},
}) {
  // Precompute category/subcategory sets once for the whole list.
  final selectedSubcategoryParentIds = filter.subcategory
      .map((s) => s.category)
      .toSet();
  final categoryIdsWithoutSub = filter.category
      .where((c) => !selectedSubcategoryParentIds.contains(c.id))
      .map((c) => c.id)
      .toSet();
  final subcategoryIds = filter.subcategory.map((s) => s.id).toSet();
  final hasCategoryConstraint =
      categoryIdsWithoutSub.isNotEmpty || subcategoryIds.isNotEmpty;

  List<Trail> result = trails.where((trail) {
    // Difficulty
    final difficulty = trail.difficulty;
    if (difficulty == null
        ? filter.difficulty.length < TrailDifficulty.values.length
        : !filter.difficulty.contains(difficulty.index)) {
      return false;
    }

    // Distance / elevation ranges
    if (trail.distance < filter.distanceMin) return false;
    if (filter.distanceMax < filter.distanceLimit &&
        trail.distance > filter.distanceMax) {
      return false;
    }

    if (trail.elevationGain < filter.elevationGainMin) return false;
    if (filter.elevationGainMax < filter.elevationGainLimit &&
        trail.elevationGain > filter.elevationGainMax) {
      return false;
    }

    if (trail.elevationLoss < filter.elevationLossMin) return false;
    if (filter.elevationLossMax < filter.elevationLossLimit &&
        trail.elevationLoss > filter.elevationLossMax) {
      return false;
    }

    // Offline availability. `toFilterText()` emits an `id IN [...]` sibling
    // for the network half; this half additionally catches unsynced local
    // captures, which have no server id to whitelist.
    if (filter.offlineOnly && !trail.isLocal && !downloadedIds.contains(trail.id)) {
      return false;
    }

    if (filter.trainAccessible && !trail.trainAccessible) {
      return false;
    }

    if (filter.isLoop && !trail.isLoop) {
      return false;
    }

    // Category / subcategory
    if (hasCategoryConstraint) {
      final matchesCategory =
          trail.category != null &&
          categoryIdsWithoutSub.contains(trail.category);
      final matchesSubcategory =
          trail.subcategory != null &&
          subcategoryIds.contains(trail.subcategory);
      if (!matchesCategory && !matchesSubcategory) return false;
    }

    // Date range
    final trailDate = trail.date;
    if (trailDate != null) {
      if (filter.startDate != null && trailDate.isBefore(filter.startDate!)) {
        return false;
      }
      if (filter.endDate != null && trailDate.isAfter(filter.endDate!)) {
        return false;
      }
    }

    return true;
  }).toList();

  // Sort
  result.sort((a, b) {
    int cmp;
    switch (filter.sort) {
      case TrailFilterSort.name:
        cmp = a.name.compareTo(b.name);
        break;
      case TrailFilterSort.date:
        final aDate = a.date ?? DateTime(0);
        final bDate = b.date ?? DateTime(0);
        cmp = aDate.compareTo(bDate);
        break;
      case TrailFilterSort.difficulty:
        cmp = (a.difficulty?.index ?? -1).compareTo(b.difficulty?.index ?? -1);
        break;
      case TrailFilterSort.distance:
        cmp = a.distance.compareTo(b.distance);
        break;
      case TrailFilterSort.duration:
        cmp = a.duration.compareTo(b.duration);
        break;
      case TrailFilterSort.elevation_gain:
        cmp = a.elevationGain.compareTo(b.elevationGain);
        break;
      case TrailFilterSort.elevation_loss:
        cmp = a.elevationLoss.compareTo(b.elevationLoss);
        break;
      case TrailFilterSort.created:
        cmp = a.created.compareTo(b.created);
        break;
      case TrailFilterSort.like_count:
        cmp = a.likeCount.compareTo(b.likeCount);
        break;
    }
    return filter.sortOrder == SortOrder.asc ? cmp : -cmp;
  });

  return result;
}

/// The local half of the own-trails search filter.
///
/// The network half is already filtered server-side by Meilisearch; this
/// is its local equivalent, so a search does not make locally-held trails
/// vanish from the list.
///
/// Returns [local] unchanged for an empty or whitespace-only [q]. Otherwise
/// keeps rows whose `name`, or non-null `location`, contains [q]
/// case-insensitively.
List<Trail> filterOwnTrailsByQuery(List<Trail> local, String q) {
  final trimmed = q.trim();
  if (trimmed.isEmpty) return local;

  final lowerQuery = trimmed.toLowerCase();
  return local.where((t) {
    if (t.name.toLowerCase().contains(lowerQuery)) return true;
    final location = t.location;
    if (location != null && location.toLowerCase().contains(lowerQuery)) {
      return true;
    }
    return false;
  }).toList();
}
