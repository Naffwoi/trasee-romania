import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart'
    show stripRomanianDiacritics;
import 'package:hiiko/util/journal/massifs.dart';
import 'package:hiiko/util/search/global_search_grouping.dart';

export 'package:hiiko/util/search/global_search_grouping.dart';

part 'global_search_provider.g.dart';

/// Pure diacritic-insensitive local search over downloaded/offline [trails].
/// Matches against name, location, tags, and description, ranking title matches
/// ahead of location/tag and description matches.
List<TrailSearchResult> searchLocalDownloadedTrails(
  List<Trail> trails,
  String query,
) {
  final normalizedQuery = stripRomanianDiacritics(
    query,
    asciiOnly: false,
  ).trim().toLowerCase();
  if (normalizedQuery.isEmpty) return const <TrailSearchResult>[];

  final scored = <(int score, Trail trail)>[];
  for (final trail in trails) {
    final name = stripRomanianDiacritics(
      trail.name,
      asciiOnly: false,
    ).toLowerCase();
    final location = stripRomanianDiacritics(
      trail.location ?? '',
      asciiOnly: false,
    ).toLowerCase();
    final tags = stripRomanianDiacritics(
      trail.tags.join(' '),
      asciiOnly: false,
    ).toLowerCase();
    final description = stripRomanianDiacritics(
      trail.description,
      asciiOnly: false,
    ).toLowerCase();

    int score = 0;
    if (name.contains(normalizedQuery)) {
      score = name.startsWith(normalizedQuery) ? 4 : 3;
    } else if (location.contains(normalizedQuery) ||
        tags.contains(normalizedQuery)) {
      score = 2;
    } else if (description.contains(normalizedQuery)) {
      score = 1;
    }
    if (score > 0) {
      scored.add((score, trail));
    }
  }

  scored.sort((a, b) {
    final cmp = b.$1.compareTo(a.$1);
    if (cmp != 0) return cmp;
    return a.$2.name.toLowerCase().compareTo(b.$2.name.toLowerCase());
  });

  return scored
      .map((entry) => _trailToSearchResult(entry.$2))
      .toList(growable: false);
}

TrailSearchResult _trailToSearchResult(Trail trail) {
  final double lat = trail.lat ?? (trail.minLat + trail.maxLat) / 2;
  final double lng = trail.lon ?? (trail.minLon + trail.maxLon) / 2;
  final hasStationCoords =
      trail.railStationLat != null &&
      trail.railStationLon != null &&
      (trail.railStationLat != 0 || trail.railStationLon != 0);
  return TrailSearchResult(
    id: trail.id,
    collectionId: trail.collectionId,
    author: trail.summaryAuthorActorId ?? '',
    authorName: trail.summaryAuthorName,
    authorAvatar: trail.summaryAuthorAvatar,
    name: trail.name,
    description: trail.description,
    location: trail.location ?? '',
    distance: trail.distance,
    elevationGain: trail.elevationGain,
    elevationLoss: trail.elevationLoss,
    duration: trail.duration,
    difficulty: trail.summaryDifficulty ?? 0,
    categoryId: trail.category,
    subcategoryId: trail.subcategory,
    completed: trail.completed,
    date: trail.date != null ? trail.date!.millisecondsSinceEpoch ~/ 1000 : 0,
    created: trail.created.millisecondsSinceEpoch ~/ 1000,
    public: trail.public,
    thumbnail: trail.summaryThumbnail,
    polyline: trail.polyline,
    likeCount: trail.likeCount,
    shares: trail.summaryShares,
    tags: trail.summaryTags,
    domain: trail.domain,
    iri: trail.iri,
    gpx: trail.gpx ?? '',
    geo: GeoLocation(lat: lat, lng: lng),
    trainAccessible: trail.trainAccessible,
    railStationName: trail.railStationName,
    railStationDistanceM: trail.railStationDistanceM,
    railStationLat: hasStationCoords ? trail.railStationLat : null,
    railStationLon: hasStationCoords ? trail.railStationLon : null,
    isWaterGorge: trail.isWaterGorge,
  );
}

class GlobalSearchState {
  final String query;
  final GlobalSearchCategory category;
  final List<Massif> massifs;
  final List<LocationSearchResult> cabins;
  final List<StationSearchResult> stations;
  final List<TrailSearchResult> trails;
  final List<ListSearchResult> lists;
  final List<LocationSearchResult> locations;
  final List<ActorSearchResult> actors;
  final bool isLoading;
  final bool isOffline;
  final String? error;

  const GlobalSearchState({
    required this.query,
    required this.category,
    this.massifs = const [],
    this.cabins = const [],
    this.stations = const [],
    required this.trails,
    required this.lists,
    required this.locations,
    required this.actors,
    required this.isLoading,
    this.isOffline = false,
    this.error,
  });

  factory GlobalSearchState.initial() => const GlobalSearchState(
    query: '',
    category: GlobalSearchCategory.all,
    massifs: [],
    cabins: [],
    stations: [],
    trails: [],
    lists: [],
    locations: [],
    actors: [],
    isLoading: false,
    isOffline: false,
  );

  static const _unset = Object();

  GlobalSearchState copyWith({
    String? query,
    GlobalSearchCategory? category,
    List<Massif>? massifs,
    List<LocationSearchResult>? cabins,
    List<StationSearchResult>? stations,
    List<TrailSearchResult>? trails,
    List<ListSearchResult>? lists,
    List<LocationSearchResult>? locations,
    List<ActorSearchResult>? actors,
    bool? isLoading,
    bool? isOffline,
    Object? error = _unset,
  }) {
    return GlobalSearchState(
      query: query ?? this.query,
      category: category ?? this.category,
      massifs: massifs ?? this.massifs,
      cabins: cabins ?? this.cabins,
      stations: stations ?? this.stations,
      trails: trails ?? this.trails,
      lists: lists ?? this.lists,
      locations: locations ?? this.locations,
      actors: actors ?? this.actors,
      isLoading: isLoading ?? this.isLoading,
      isOffline: isOffline ?? this.isOffline,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }

  List<Massif> get visibleMassifs =>
      category == GlobalSearchCategory.all ? massifs : const [];

  List<LocationSearchResult> get visibleCabins =>
      (category == GlobalSearchCategory.all ||
          category == GlobalSearchCategory.locations)
      ? cabins
      : const [];

  List<StationSearchResult> get visibleStations =>
      (category == GlobalSearchCategory.all ||
          category == GlobalSearchCategory.locations)
      ? stations
      : const [];

  List<TrailSearchResult> get visibleTrails =>
      (category == GlobalSearchCategory.all ||
          category == GlobalSearchCategory.trails)
      ? trails
      : [];

  List<ListSearchResult> get visibleLists =>
      (category == GlobalSearchCategory.all ||
          category == GlobalSearchCategory.lists)
      ? lists
      : [];

  List<LocationSearchResult> get visibleLocations =>
      (category == GlobalSearchCategory.all ||
          category == GlobalSearchCategory.locations)
      ? locations
      : [];

  List<LocationSearchResult> get visibleOtherLocations => visibleLocations
      .where(
        (loc) =>
            !isCabinGeocodingResult(loc) && !isStationGeocodingResult(loc),
      )
      .toList(growable: false);

  List<ActorSearchResult> get visibleActors =>
      (category == GlobalSearchCategory.all ||
          category == GlobalSearchCategory.actors)
      ? actors
      : [];

  bool get hasResults =>
      visibleMassifs.isNotEmpty ||
      visibleCabins.isNotEmpty ||
      visibleStations.isNotEmpty ||
      visibleTrails.isNotEmpty ||
      visibleLists.isNotEmpty ||
      visibleLocations.isNotEmpty ||
      visibleActors.isNotEmpty;
}

@riverpod
class GlobalSearchNotifier extends _$GlobalSearchNotifier {
  Timer? _debounce;
  bool _cancelled = false;

  @override
  GlobalSearchState build() {
    ref.onDispose(() {
      _cancelled = true;
      _debounce?.cancel();
    });
    return GlobalSearchState.initial();
  }

  void setQuery(String q) {
    _debounce?.cancel();
    if (q.isEmpty) {
      state = GlobalSearchState.initial().copyWith(category: state.category);
      return;
    }
    state = state.copyWith(query: q, isLoading: true);
    _debounce = Timer(const Duration(milliseconds: 500), _search);
  }

  void setCategory(GlobalSearchCategory category) {
    state = state.copyWith(category: category);
    if (state.query.isNotEmpty) {
      _debounce?.cancel();
      _search();
    }
  }

  /// Re-probes connectivity and re-runs the active search query so a hiker who
  /// regains signal can recover straight from the offline state.
  Future<void> retrySearch() async {
    _debounce?.cancel();
    try {
      await ref.read(onlineStatusProvider.notifier).refresh();
    } catch (_) {}
    if (_cancelled || state.query.isEmpty) return;
    await _search();
  }

  List<Trail> _readLocalTrails() {
    try {
      return ref
          .read(trailLibraryProvider)
          .where((t) => t.id.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const <Trail>[];
    }
  }

  List<Massif> _readMassifCatalog() {
    try {
      return ref.read(massifCatalogProvider).value ?? kDefaultRomaniaMassifs;
    } catch (_) {
      return kDefaultRomaniaMassifs;
    }
  }

  Future<void> _search() async {
    final q = state.query;
    final category = state.category;
    if (q.isEmpty) return;

    final bool searchTrails =
        category == GlobalSearchCategory.all ||
        category == GlobalSearchCategory.trails;
    final bool searchLists =
        category == GlobalSearchCategory.all ||
        category == GlobalSearchCategory.lists;
    final bool searchLocations =
        category == GlobalSearchCategory.all ||
        category == GlobalSearchCategory.locations;
    final bool searchActors =
        category == GlobalSearchCategory.all ||
        category == GlobalSearchCategory.actors;

    if (!ref.read(onlineStatusProvider)) {
      final localMatches = searchTrails
          ? searchLocalDownloadedTrails(_readLocalTrails(), q)
          : const <TrailSearchResult>[];
      if (_cancelled || state.query != q || state.category != category) return;
      state = state.copyWith(
        massifs: const [],
        cabins: const [],
        stations: const [],
        trails: localMatches,
        lists: const [],
        locations: const [],
        actors: const [],
        isLoading: false,
        isOffline: true,
        error: null,
      );
      return;
    }

    state = state.copyWith(isLoading: true, isOffline: false, error: null);

    final api = ref.read(apiProvider);
    final matchedMassifs = searchLocalMassifs(_readMassifCatalog(), q);
    final stationBounds =
        (matchedMassifs.isNotEmpty &&
            (category == GlobalSearchCategory.all ||
                category == GlobalSearchCategory.locations))
        ? massifSearchBounds(matchedMassifs.first)
        : null;

    List<TrailSearchResult> trails = [];
    List<TrailSearchResult> massifTrainTrails = [];
    List<ListSearchResult> lists = [];
    List<LocationSearchResult> locations = [];
    List<ActorSearchResult> actors = [];

    var anySucceeded = false;
    var anyConnectionFailure = false;

    void onRequestError(Object err) {
      if (err is DioException && isConnectionFailure(err)) {
        anyConnectionFailure = true;
      }
    }

    await Future.wait([
      if (searchTrails)
        api
            .post(
              '/search/trails',
              data: {
                'q': q,
                'options': {'hitsPerPage': 10, 'page': 1},
              },
            )
            .then((response) {
              anySucceeded = true;
              trails = (response.data['hits'] as List<dynamic>)
                  .map(
                    (e) =>
                        TrailSearchResult.fromJson(e as Map<String, dynamic>),
                  )
                  .toList();
            })
            .catchError(onRequestError),
      if (stationBounds != null)
        api
            .post(
              '/search/trails',
              data: {
                'q': '',
                'options': {
                  'filter': [
                    '_geoBoundingBox([${stationBounds.north}, ${stationBounds.east}], [${stationBounds.south}, ${stationBounds.west}])',
                    'train_accessible = true',
                  ],
                  'hitsPerPage': 50,
                  'page': 1,
                },
              },
            )
            .then((response) {
              anySucceeded = true;
              massifTrainTrails =
                  ((response.data['hits'] as List<dynamic>?) ?? [])
                      .map((raw) {
                        final map = Map<String, dynamic>.from(raw as Map);
                        map['description'] ??= '';
                        map['author_name'] ??= '';
                        map['author_avatar'] ??= '';
                        map['gpx'] ??= '';
                        return TrailSearchResult.fromJson(map);
                      })
                      .toList();
            })
            .catchError((_) {}),
      if (searchLists)
        api
            .post(
              '/search/lists',
              data: {
                'q': q,
                'options': {'hitsPerPage': 10, 'page': 1},
              },
            )
            .then((response) {
              anySucceeded = true;
              lists = (response.data['hits'] as List<dynamic>)
                  .map(
                    (e) => ListSearchResult.fromJson(e as Map<String, dynamic>),
                  )
                  .toList();
            })
            .catchError(onRequestError),
      if (searchLocations)
        api
            .get('/geocoding/search', queryParameters: {'q': q})
            .then((response) {
              anySucceeded = true;
              final features =
                  response.data['features'] as List<dynamic>? ?? [];
              locations = features.map((f) {
                final props = f['properties'] as Map<String, dynamic>;
                final coords = f['geometry']['coordinates'] as List<dynamic>;
                final address = props['address'] as Map<String, dynamic>? ?? {};
                final rawName = props['name'] as String?;
                return LocationSearchResult(
                  name: (rawName != null && rawName.isNotEmpty)
                      ? rawName
                      : (props['display_name'] as String?) ?? '',
                  description: _buildLocationDescription(address),
                  lat: (coords[1] as num).toDouble(),
                  lon: (coords[0] as num).toDouble(),
                  category: (props['category'] as String?) ?? '',
                  type: props['type'] == 'administrative'
                      ? (props['addresstype'] as String?) ?? ''
                      : (props['type'] as String?) ?? '',
                );
              }).toList();
            })
            .catchError(onRequestError),
      if (searchActors)
        api
            .get('/search/actor', queryParameters: {'q': q})
            .then((response) {
              anySucceeded = true;
              actors = ((response.data['hits'] as List<dynamic>?) ?? [])
                  .map(
                    (e) =>
                        ActorSearchResult.fromJson(e as Map<String, dynamic>),
                  )
                  .toList();
            })
            .catchError(onRequestError),
    ]);

    if (_cancelled || state.query != q || state.category != category) return;

    final isNowOffline =
        !anySucceeded &&
        (anyConnectionFailure || !ref.read(onlineStatusProvider));
    if (isNowOffline && searchTrails) {
      trails = searchLocalDownloadedTrails(_readLocalTrails(), q);
    }

    final cabins = isNowOffline
        ? const <LocationSearchResult>[]
        : locations.where(isCabinGeocodingResult).toList(growable: false);
    final geocodedStations = isNowOffline
        ? const <LocationSearchResult>[]
        : locations.where(isStationGeocodingResult);
    final stations = isNowOffline
        ? const <StationSearchResult>[]
        : mergeStationResults(
            collectStationsFromTrails([...trails, ...massifTrainTrails]),
            geocodedStations,
          );

    state = state.copyWith(
      massifs: isNowOffline || category != GlobalSearchCategory.all
          ? const []
          : matchedMassifs,
      cabins: cabins,
      stations: stations,
      trails: trails,
      lists: lists,
      locations: locations,
      actors: actors,
      isLoading: false,
      isOffline: isNowOffline,
      error: null,
    );
  }

  static String _buildLocationDescription(Map<String, dynamic> address) {
    final parts = <String>[];
    final city =
        address['city'] ??
        address['town'] ??
        address['hamlet'] ??
        address['village'];
    if (city != null) parts.add(city as String);
    if (address['state'] != null) parts.add(address['state'] as String);
    if (address['country'] != null) parts.add(address['country'] as String);
    return parts.join(', ');
  }
}
