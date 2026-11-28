import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:gpx/gpx.dart' show Wpt;
import 'package:hiiko/components/base/hiiko_no_results.dart';
import 'package:hiiko/components/search/search_history_list.dart';
import 'package:hiiko/components/search/search_result_tiles.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/search_history_item.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/search/global_search_provider.dart';
import 'package:hiiko/provider/search/search_history_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/gpx/conversion.dart' show haversineMeters;

class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({super.key});

  @override
  ConsumerState<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends ConsumerState<GlobalSearchScreen> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final state = ref.watch(globalSearchProvider);
    final notifier = ref.read(globalSearchProvider.notifier);
    final unit = ref.watch(unitProvider);

    final surface = isDark ? HiikoTokens.darkSurface : Colors.white;
    final fieldFill = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.sage;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;
    final forest = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;

    return Scaffold(
      backgroundColor: surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('search-screen-input'),
                      controller: _controller,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => FocusScope.of(context).unfocus(),
                      onChanged: notifier.setQuery,
                      cursorColor: forest,
                      style: TextStyle(
                        color: ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        hintText: l10n.explore_search_hint,
                        hintStyle: TextStyle(color: muted, fontSize: 15.5),
                        filled: true,
                        fillColor: fieldFill,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        prefixIcon: Icon(Icons.search, size: 20, color: ink),
                        suffixIcon: _controller.text.isNotEmpty
                            ? IconButton(
                                key: const ValueKey('search-clear-input-btn'),
                                tooltip: l10n.search_clear_short,
                                onPressed: () {
                                  _controller.clear();
                                  notifier.setQuery('');
                                },
                                icon: Container(
                                  width: 20,
                                  height: 20,
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? HiikoTokens.darkBorder
                                        : HiikoTokens.borderStrong,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close_rounded,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                ),
                              )
                            : null,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: BorderSide(color: border, width: 1),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: BorderSide(color: forest, width: 1.5),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    key: const ValueKey('search-cancel-btn'),
                    onPressed: () => context.pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: forest,
                      minimumSize: const Size(48, 48),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(l10n.cancel),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<LocationMarkerPosition?>(
                initialData: _safeLatestFix(ref),
                stream: _safePositionStream(ref),
                builder: (context, posSnapshot) => _ResultsList(
                  state: state,
                  l10n: l10n,
                  unit: unit,
                  userPosition: posSnapshot.data,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens [item] and remembers it in the search history -- the one path
/// for both a live result and a history entry, so tapping either moves it
/// to the top of the history.
void _open(BuildContext context, WidgetRef ref, SearchHistoryItem item) {
  ref.read(searchHistoryProvider.notifier).record(item);
  switch (item) {
    case TrailHistoryItem(:final trail):
      context.push('/trail/${trail.id}');
    case ListHistoryItem(:final list):
      context.push('/list/${list.id}');
    case LocationHistoryItem(:final location):
      context.go(
        '/map',
        extra: {'lat': location.lat, 'lon': location.lon, 'zoom': 13.0},
      );
    case ActorHistoryItem(:final actor):
      context.push(
        actor.isLocal
            ? '/profile/@${actor.preferredUsername}'
            : '/profile/@${actor.preferredUsername}@${actor.domain}',
      );
  }
}

LocationMarkerPosition? _safeLatestFix(WidgetRef ref) {
  try {
    return ref.read(foregroundPositionStreamProvider.notifier).latestFix;
  } catch (_) {
    return null;
  }
}

Stream<LocationMarkerPosition?>? _safePositionStream(WidgetRef ref) {
  try {
    return ref.watch(foregroundPositionStreamProvider);
  } catch (_) {
    return null;
  }
}

double? _distanceMetersFromUser(
  LocationMarkerPosition? userPosition,
  double lat,
  double lon,
) {
  if (userPosition == null ||
      !lat.isFinite ||
      !lon.isFinite ||
      (lat == 0 && lon == 0)) {
    return null;
  }
  final dist = haversineMeters(
    Wpt(lat: userPosition.latitude, lon: userPosition.longitude),
    Wpt(lat: lat, lon: lon),
  );
  return dist.isFinite ? dist : null;
}

double? _distanceToMassif(
  LocationMarkerPosition? userPosition,
  Massif massif,
) {
  if (userPosition == null || massif.anchors.isEmpty) return null;
  double? best;
  for (final anchor in massif.anchors) {
    final dist = _distanceMetersFromUser(userPosition, anchor.lat, anchor.lon);
    if (dist != null && (best == null || dist < best)) {
      best = dist;
    }
  }
  return best;
}

class _ResultsList extends ConsumerWidget {
  final GlobalSearchState state;
  final AppLocalizations l10n;
  final String unit;
  final LocationMarkerPosition? userPosition;

  const _ResultsList({
    required this.state,
    required this.l10n,
    required this.unit,
    required this.userPosition,
  });

  Widget _tile(
    BuildContext context,
    WidgetRef ref,
    SearchHistoryItem item, {
    bool isHistory = false,
  }) {
    void onTap() => _open(context, ref, item);
    return switch (item) {
      TrailHistoryItem(:final trail) => SearchTrailTile(
        trail: trail,
        unit: unit,
        distanceMeters: _distanceMetersFromUser(
          userPosition,
          trail.geo.lat,
          trail.geo.lng,
        ),
        isHistory: isHistory,
        onTap: onTap,
      ),
      ListHistoryItem(:final list) => SearchListTile(list: list, onTap: onTap),
      LocationHistoryItem(:final location) => SearchLocationTile(
        location: location,
        unit: unit,
        distanceMeters: _distanceMetersFromUser(
          userPosition,
          location.lat,
          location.lon,
        ),
        isHistory: isHistory,
        onTap: onTap,
      ),
      ActorHistoryItem(:final actor) => SearchActorTile(
        actor: actor,
        onTap: onTap,
      ),
    };
  }

  Widget _sectionHeading(
    BuildContext context,
    String label, {
    Widget? trailing,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: isDark ? HiikoTokens.darkInk : HiikoTokens.ink,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;
    final history = ref.watch(searchHistoryProvider);

    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.query.isEmpty) {
      if (history.isNotEmpty) {
        return SearchHistoryList(
          items: history,
          tileBuilder: (item) => _tile(context, ref, item, isHistory: true),
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.search_rounded,
                size: 56,
                color: muted.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.search_for_trails_places,
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 15),
              ),
            ],
          ),
        ),
      );
    }

    final isOffline = state.isOffline || !ref.watch(onlineStatusProvider);

    if (!state.hasResults) {
      if (isOffline) {
        final theme = Theme.of(context);
        final supportsLocalTrails =
            state.category == GlobalSearchCategory.all ||
            state.category == GlobalSearchCategory.trails;
        return Center(
          key: const ValueKey('search-offline-empty-state'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FaIcon(FontAwesomeIcons.linkSlash, size: 36, color: muted),
                const SizedBox(height: 16),
                Text(
                  l10n.offline_title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  supportsLocalTrails
                      ? l10n.searchOfflineEmptyBody(state.query)
                      : l10n.searchOfflineCategoryUnavailable,
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () =>
                      ref.read(globalSearchProvider.notifier).retrySearch(),
                  child: Text(l10n.offline_try_again),
                ),
              ],
            ),
          ),
        );
      }
      return HiikoNoResults(query: state.query);
    }

    final stations = List<StationSearchResult>.from(state.visibleStations);
    if (userPosition != null) {
      stations.sort((a, b) {
        final da =
            _distanceMetersFromUser(userPosition, a.lat, a.lon) ??
            double.infinity;
        final db =
            _distanceMetersFromUser(userPosition, b.lat, b.lon) ??
            double.infinity;
        return da.compareTo(db);
      });
    }
    final displayedStations = state.visibleTrails.isNotEmpty
        ? stations.take(4).toList(growable: false)
        : stations;
    final showRecenteInResults =
        !isOffline &&
        state.category == GlobalSearchCategory.all &&
        history.isNotEmpty;
    final recentSlice = history.take(3).toList(growable: false);

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (isOffline)
          Container(
            key: const ValueKey('search-offline-banner'),
            width: double.infinity,
            color: isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                FaIcon(FontAwesomeIcons.linkSlash, size: 13, color: muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.searchOfflineBanner,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        if (showRecenteInResults) ...[
          _sectionHeading(
            context,
            l10n.search_recent_heading,
            trailing: TextButton(
              key: const ValueKey('search-results-clear-history-btn'),
              onPressed: () => confirmClearSearchHistory(context, ref, history),
              style: TextButton.styleFrom(
                foregroundColor: muted,
                minimumSize: const Size(48, 36),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(l10n.search_clear_short),
            ),
          ),
          for (final item in recentSlice)
            _tile(context, ref, item, isHistory: true),
        ],
        if (state.visibleMassifs.isNotEmpty) ...[
          _sectionHeading(context, l10n.journal_massifs),
          for (final m in state.visibleMassifs)
            SearchMassifTile(
              massif: m,
              unit: unit,
              distanceMeters: _distanceToMassif(userPosition, m),
              onTap: () {
                FocusScope.of(context).unfocus();
                context.push('/massif/${m.id}');
              },
            ),
        ],
        if (state.visibleCabins.isNotEmpty) ...[
          _sectionHeading(context, l10n.search_cabins_heading),
          for (final c in state.visibleCabins)
            SearchCabinTile(
              cabin: c,
              unit: unit,
              distanceMeters: _distanceMetersFromUser(
                userPosition,
                c.lat,
                c.lon,
              ),
              onTap: () {
                FocusScope.of(context).unfocus();
                context.go(
                  '/map',
                  extra: {'lat': c.lat, 'lon': c.lon, 'zoom': 14.0},
                );
              },
            ),
        ],
        if (displayedStations.isNotEmpty) ...[
          _sectionHeading(context, l10n.search_stations_heading),
          for (final s in displayedStations)
            SearchStationTile(
              station: s,
              unit: unit,
              distanceMeters: _distanceMetersFromUser(
                userPosition,
                s.lat,
                s.lon,
              ),
              onTap: () {
                FocusScope.of(context).unfocus();
                context.go(
                  '/map',
                  extra: {'lat': s.lat, 'lon': s.lon, 'zoom': 14.0},
                );
              },
            ),
        ],
        if (state.visibleTrails.isNotEmpty) ...[
          _sectionHeading(context, l10n.trail(2)),
          for (final t in state.visibleTrails)
            _tile(context, ref, TrailHistoryItem(t)),
        ],
        if (state.visibleOtherLocations.isNotEmpty) ...[
          _sectionHeading(context, l10n.locations),
          for (final l in state.visibleOtherLocations)
            _tile(context, ref, LocationHistoryItem(l)),
        ],
        if (state.visibleLists.isNotEmpty) ...[
          _sectionHeading(context, l10n.list(2)),
          for (final l in state.visibleLists)
            _tile(context, ref, ListHistoryItem(l)),
        ],
        if (state.visibleActors.isNotEmpty) ...[
          _sectionHeading(context, l10n.users),
          for (final a in state.visibleActors)
            _tile(context, ref, ActorHistoryItem(a)),
        ],
      ],
    );
  }
}
