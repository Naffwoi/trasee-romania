import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:maplibre/maplibre.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/category_preference_provider.dart';
import 'package:hiiko/provider/subcategory_preference_provider.dart';
import 'package:hiiko/provider/trail/trail_deletion_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/util/map/tile_math.dart';

part 'map_cluster_search_provider.g.dart';

const int _kMaxCachedTiles = 200;

/// How long a server that answered 404 for cluster tiles is treated as lacking
/// the endpoint before tiles are probed again (picks up a later server deploy).
const Duration _kTileReprobeInterval = Duration(minutes: 30);

class _CachedClusterTile {
  const _CachedClusterTile({required this.etag, required this.features});

  final String etag;
  final List<Map<String, dynamic>> features;
}

/// Debounced, bounds+zoom-keyed provider feeding the native cluster layers.
///
/// For eligible default map views (D10), fetches cacheable public cluster tiles
/// (`GET /trails/clusters/{z}/{x}/{y}` with ETag / `If-None-Match` + 304) and,
/// when signed in, overlays private/shared trails via a single uncached
/// `POST /search/trails/cluster`. All filtered/profile/offline/preference views
/// keep using `POST /search/trails/cluster`.
@Riverpod(keepAlive: true)
class MapClusterSearch extends _$MapClusterSearch {
  LngLatBounds? _lastBounds;
  double? _lastZoom;
  Timer? _debounce;
  CancelToken? _activeCancelToken;
  int _requestSeq = 0;
  final LinkedHashMap<String, _CachedClusterTile> _tileCache = LinkedHashMap();
  // Base URL -> when tile requests last 404'd (endpoint missing on that server).
  final Map<String, DateTime> _tileUnsupportedSince = {};

  @override
  FutureOr<Map<String, dynamic>> build({
    String? authorId,
    required String filterId,
  }) async {
    ref.onDispose(() {
      _debounce?.cancel();
      _activeCancelToken?.cancel('disposed');
      _activeCancelToken = null;
    });

    ref.listen(trailFilterProvider(filterId), (previous, next) {
      if (_lastBounds != null && next.hasValue && !next.isLoading) {
        final currentFilter = next.value;
        if (currentFilter != null) {
          searchInBounds(
            _lastBounds!,
            _lastZoom ?? 0,
            passedFilter: currentFilter,
          );
        }
      }
    });

    ref.listen(trailDeletionsProvider, (previous, next) {
      if (next != null) _removeTrail(next.id);
    });

    return <String, dynamic>{
      'type': 'FeatureCollection',
      'features': <Object>[],
    };
  }

  /// Drops the deleted trail's marker from the feature collection so its
  /// category-icon pin disappears with the sheet entry.
  ///
  /// Only ever matches an unclustered feature: the server stamps `id` on
  /// single-trail (`point_count == 1`) features, and a real cluster carries a
  /// count instead of an id. A trail deleted out of a multi-trail cluster
  /// therefore leaves the circle's count one too high until the next bounds
  /// search — the alternative (decrementing a count we didn't compute) would
  /// desync the marker layer from the server's clustering.
  void _removeTrail(String id) {
    final current = state.value;
    if (current == null) return;
    final features = current['features'];
    if (features is! List) return;

    final remaining = features.where((feature) {
      if (feature is! Map) return true;
      final properties = feature['properties'];
      if (properties is! Map) return true;
      return properties['id'] != id;
    }).toList();

    for (final key in _tileCache.keys.toList(growable: false)) {
      final entry = _tileCache[key]!;
      final filtered = entry.features
          .where((feature) {
            final properties = feature['properties'];
            if (properties is! Map) return true;
            return properties['id'] != id;
          })
          .toList(growable: false);
      if (filtered.length != entry.features.length) {
        _tileCache[key] = _CachedClusterTile(
          etag: entry.etag,
          features: filtered,
        );
      }
    }

    if (remaining.length == features.length) return;

    state = AsyncData(<String, dynamic>{...current, 'features': remaining});
  }

  void searchInBounds(
    LngLatBounds bounds,
    double zoom, {
    TrailFilter? passedFilter,
  }) {
    _lastBounds = bounds;
    _lastZoom = zoom;
    _debounce?.cancel();
    _requestSeq++;
    _activeCancelToken?.cancel('superseded');
    _activeCancelToken = null;
    final seq = _requestSeq;
    _debounce = Timer(
      const Duration(milliseconds: 400),
      () => _executeSearch(bounds, zoom, seq, passedFilter: passedFilter),
    );
  }

  Future<void> _executeSearch(
    LngLatBounds bounds,
    double zoom,
    int seq, {
    TrailFilter? passedFilter,
  }) async {
    final TrailFilter filter =
        passedFilter ?? await ref.read(trailFilterProvider(filterId).future);
    if (!ref.mounted || seq != _requestSeq) return;
    final user = await ref.read(authProvider.future);
    // The debounce timer is cancelled on dispose, but a search already past
    // it can still be awaiting the filter or the user when that happens.
    if (!ref.mounted || seq != _requestSeq) return;

    final bool useTileMode =
        _isDefaultFilterEligible(filter) &&
        !(await _hasHiddenPreferences(user, seq));
    if (!ref.mounted || seq != _requestSeq) return;

    final api = ref.read(apiProvider);
    final baseUrl = api.options.baseUrl;

    _activeCancelToken?.cancel('superseded');
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    state = const AsyncLoading();
    try {
      Map<String, dynamic>? collection;
      if (useTileMode && !_isTileModeUnsupported(baseUrl)) {
        collection = await _executeTileSearch(
          api: api,
          bounds: bounds,
          zoom: zoom,
          user: user,
          cancelToken: cancelToken,
        );
        if (collection == null) {
          // Server has no cluster tile endpoint (older/self-hosted): remember
          // it for the session and use the legacy search from now on.
          _tileUnsupportedSince[baseUrl] = DateTime.now();
        }
      }
      if (collection == null) {
        collection = await _executePostSearch(
          api: api,
          bounds: bounds,
          zoom: zoom,
          filter: filter,
          user: user,
          cancelToken: cancelToken,
          seq: seq,
        );
      }

      if (!ref.mounted || seq != _requestSeq || cancelToken.isCancelled) return;
      state = AsyncData(collection);
    } on DioException catch (e, st) {
      if (e.type == DioExceptionType.cancel || cancelToken.isCancelled) {
        return;
      }
      if (!ref.mounted || seq != _requestSeq) return;
      state = AsyncError(e, st);
    } catch (e, st) {
      if (cancelToken.isCancelled) return;
      if (!ref.mounted || seq != _requestSeq) return;
      state = AsyncError(e, st);
    } finally {
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
    }
  }

  bool _isTileModeUnsupported(String baseUrl) {
    final since = _tileUnsupportedSince[baseUrl];
    if (since == null) return false;
    if (DateTime.now().difference(since) >= _kTileReprobeInterval) {
      _tileUnsupportedSince.remove(baseUrl);
      return false;
    }
    return true;
  }

  bool _isDefaultFilterEligible(TrailFilter filter) {
    if (authorId != null) return false;
    if (filter.q.trim().isNotEmpty) return false;
    if (filter.category.isNotEmpty || filter.subcategory.isNotEmpty) {
      return false;
    }
    if (filter.tags.isNotEmpty) return false;
    final diffSet = filter.difficulty.toSet();
    if (diffSet.length != 3 || !diffSet.containsAll(const {0, 1, 2})) {
      return false;
    }
    if (filter.author != null && filter.author!.id.isNotEmpty) return false;
    if (filter.public != true ||
        filter.shared != true ||
        filter.private != true) {
      return false;
    }
    if (filter.liked == true) return false;
    if (filter.completed != null) return false;
    if (filter.startDate != null || filter.endDate != null) return false;
    if (filter.distanceMin > 0 || filter.distanceMax < filter.distanceLimit) {
      return false;
    }
    if (filter.elevationGainMin > 0 ||
        filter.elevationGainMax < filter.elevationGainLimit) {
      return false;
    }
    if (filter.elevationLossMin > 0 ||
        filter.elevationLossMax < filter.elevationLossLimit) {
      return false;
    }
    if (filter.offlineOnly || filter.trainAccessible || filter.isLoop) {
      return false;
    }
    if (filter.durationMax != null) return false;
    return true;
  }

  Future<bool> _hasHiddenPreferences(UserEntity? user, int seq) async {
    if (user == null) return false;
    try {
      final catPrefs = await ref.read(categoryPreferenceProvider.future);
      if (!ref.mounted || seq != _requestSeq) return true;
      final subPrefs = await ref.read(subcategoryPreferenceProvider.future);
      if (!ref.mounted || seq != _requestSeq) return true;
      return catPrefs.any((p) => p.visible == false) ||
          subPrefs.any((p) => p.visible == false);
    } catch (_) {
      // Fail closed to the server-filtered POST path if preferences could not
      // be verified, so hidden categories never leak onto the map.
      return true;
    }
  }

  _CachedClusterTile? _getCachedTile(String key) {
    final entry = _tileCache.remove(key);
    if (entry != null) {
      _tileCache[key] = entry;
    }
    return entry;
  }

  void _putCachedTile(String key, _CachedClusterTile entry) {
    _tileCache.remove(key);
    _tileCache[key] = entry;
    while (_tileCache.length > _kMaxCachedTiles) {
      _tileCache.remove(_tileCache.keys.first);
    }
  }

  Future<Response<dynamic>> _getTileResponse({
    required Dio api,
    required TileCoord tile,
    required CancelToken cancelToken,
    required String? etag,
  }) {
    return api.get(
      '/trails/clusters/${tile.z}/${tile.x}/${tile.y}',
      cancelToken: cancelToken,
      options: Options(
        headers: etag != null ? <String, dynamic>{'If-None-Match': etag} : null,
        validateStatus: (status) =>
            status != null &&
            ((status >= 200 && status < 300) || status == 304),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _fetchTile({
    required Dio api,
    required TileCoord tile,
    required CancelToken cancelToken,
  }) async {
    final cached = _getCachedTile(tile.cacheKey);
    var response = await _getTileResponse(
      api: api,
      tile: tile,
      cancelToken: cancelToken,
      etag: cached?.etag,
    );
    if (response.statusCode == 304) {
      if (cached != null) return cached.features;
      // 304 without a cached body (entry evicted, or an intermediary answered
      // a conditional request we never sent): refetch once unconditionally
      // instead of rendering an empty tile.
      response = await _getTileResponse(
        api: api,
        tile: tile,
        cancelToken: cancelToken,
        etag: null,
      );
      if (response.statusCode == 304) return const <Map<String, dynamic>>[];
    }
    final data = response.data;
    final rawFeatures =
        (data is Map ? data['features'] : null) as List<dynamic>? ?? const [];
    final features = rawFeatures
        .whereType<Map>()
        .map((f) => Map<String, dynamic>.from(f))
        .toList(growable: false);
    final etag = response.headers.value('etag');
    if (etag != null && etag.isNotEmpty) {
      _putCachedTile(
        tile.cacheKey,
        _CachedClusterTile(etag: etag, features: features),
      );
    }
    return features;
  }

  /// Returns `null` when every tile answered 404 (endpoint missing on this
  /// server) so the caller can fall back to the legacy POST search.
  Future<Map<String, dynamic>?> _executeTileSearch({
    required Dio api,
    required LngLatBounds bounds,
    required double zoom,
    required UserEntity? user,
    required CancelToken cancelToken,
  }) async {
    final tiles = tilesForBounds(bounds, zoom);
    // A single failed tile must not blank the whole map: capture per-tile
    // outcomes (cancellation still propagates) and render what succeeded.
    Object? firstTileError;
    StackTrace? firstTileStack;
    var notFoundTiles = 0;
    final tileFutures = tiles
        .map((tile) async {
          try {
            return await _fetchTile(
              api: api,
              tile: tile,
              cancelToken: cancelToken,
            );
          } on DioException catch (e, st) {
            if (e.type == DioExceptionType.cancel || cancelToken.isCancelled) {
              rethrow;
            }
            if (e.response?.statusCode == 404) notFoundTiles++;
            firstTileError ??= e;
            firstTileStack ??= st;
            debugPrint('map_cluster_search: tile ${tile.cacheKey} failed: $e');
            return null;
          } catch (e, st) {
            if (cancelToken.isCancelled) rethrow;
            firstTileError ??= e;
            firstTileStack ??= st;
            debugPrint('map_cluster_search: tile ${tile.cacheKey} failed: $e');
            return null;
          }
        })
        .toList(growable: false);

    final actor = user?.actorId;
    final Future<List<Map<String, dynamic>>>? overlayFuture =
        (actor != null && actor.isNotEmpty)
        ? _fetchPrivateOverlay(
            api: api,
            bounds: bounds,
            zoom: zoom,
            actor: actor,
            cancelToken: cancelToken,
          ).catchError((Object e, StackTrace st) {
            if (e is DioException && e.type == DioExceptionType.cancel) {
              throw e;
            }
            if (cancelToken.isCancelled) throw e;
            // The private overlay is best-effort: keep the public clusters.
            debugPrint('map_cluster_search: private overlay failed: $e');
            return const <Map<String, dynamic>>[];
          })
        : null;

    final tileResultsNullable = await Future.wait(tileFutures);
    if (tiles.isNotEmpty && notFoundTiles == tiles.length) {
      return null;
    }
    final overlayFeatures = overlayFuture != null
        ? await overlayFuture
        : const <Map<String, dynamic>>[];
    final tileResults = tileResultsNullable
        .whereType<List<Map<String, dynamic>>>()
        .toList(growable: false);
    if (tiles.isNotEmpty &&
        tileResults.isEmpty &&
        overlayFeatures.isEmpty &&
        firstTileError != null) {
      // Nothing at all to show: surface the failure.
      Error.throwWithStackTrace(
        firstTileError!,
        firstTileStack ?? StackTrace.current,
      );
    }

    final merged = <Map<String, dynamic>>[];
    final seenKeys = <String>{};

    void addFeatures(
      Iterable<Map<String, dynamic>> features,
      String namespace,
    ) {
      for (final feature in features) {
        final key = _featureDedupeKey(feature, sourceNamespace: namespace);
        if (seenKeys.add(key)) {
          merged.add(feature);
        }
      }
    }

    for (final list in tileResults) {
      addFeatures(list, 'tile');
    }
    addFeatures(overlayFeatures, 'overlay');

    return <String, dynamic>{'type': 'FeatureCollection', 'features': merged};
  }

  Future<List<Map<String, dynamic>>> _fetchPrivateOverlay({
    required Dio api,
    required LngLatBounds bounds,
    required double zoom,
    required String actor,
    required CancelToken cancelToken,
  }) async {
    final safeActor = actor.replaceAll('"', '\\"');
    final data = await _postClusterSearch(
      api: api,
      bounds: bounds,
      zoom: zoom,
      filterText:
          'public = false AND (author = "$safeActor" OR shares = "$safeActor")',
      cancelToken: cancelToken,
    );
    final rawFeatures = data['features'] as List<dynamic>? ?? const [];
    return rawFeatures
        .whereType<Map>()
        .map((f) => Map<String, dynamic>.from(f))
        .toList(growable: false);
  }

  static String _searchErrorText(DioException e) {
    final status = e.response?.statusCode;
    if (status != 400 && status != 500) return '';
    final data = e.response?.data;
    if (data == null) return '';
    try {
      return (data is String ? data : jsonEncode(data)).toLowerCase();
    } catch (_) {
      return data.toString().toLowerCase();
    }
  }

  bool _isInvalidSearchFilter(DioException e) {
    final text = _searchErrorText(e);
    return text.contains('invalid_search_filter') ||
        text.contains('not filterable');
  }

  Future<Map<String, dynamic>> _executePostSearch({
    required Dio api,
    required LngLatBounds bounds,
    required double zoom,
    required TrailFilter filter,
    required UserEntity? user,
    required CancelToken cancelToken,
    required int seq,
  }) async {
    final offlineIds = offlineTrailIdsForMapSearch(
      ref,
      offlineOnly: filter.offlineOnly,
      authorId: authorId,
    );
    String buildFilterText(TrailFilter f) {
      final baseFilterText = f.toFilterText(
        actor: user?.actorId,
        includeGeo: false,
        offlineTrailIds: offlineIds,
      );
      // The cluster endpoint takes `filterText` as a single string (unlike
      // `/search/trails`'s `filter` array), so the author clause must be
      // ` AND `-joined rather than appended as a third array element.
      return authorId == null
          ? baseFilterText
          : (baseFilterText.isEmpty
                ? 'author = $authorId'
                : '$baseFilterText AND author = $authorId');
    }

    try {
      return await _postClusterSearch(
        api: api,
        bounds: bounds,
        zoom: zoom,
        filterText: buildFilterText(filter),
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      if ((filter.durationMax != null || filter.isLoop) &&
          _isInvalidSearchFilter(e) &&
          !cancelToken.isCancelled &&
          ref.mounted &&
          seq == _requestSeq) {
        final retried = await _postClusterSearch(
          api: api,
          bounds: bounds,
          zoom: zoom,
          filterText: buildFilterText(
            filter.copyWith(durationMax: null, isLoop: false),
          ),
          cancelToken: cancelToken,
        );
        if (filter.isLoop) {
          return const <String, dynamic>{
            'type': 'FeatureCollection',
            'features': <Object>[],
          };
        }
        return retried;
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _postClusterSearch({
    required Dio api,
    required LngLatBounds bounds,
    required double zoom,
    required String filterText,
    required CancelToken cancelToken,
  }) async {
    final response = await api.post(
      '/search/trails/cluster',
      cancelToken: cancelToken,
      data: {
        'southWest': {
          'lat': bounds.latitudeSouth,
          'lng': _wrapLng(bounds.longitudeWest),
        },
        'northEast': {
          'lat': bounds.latitudeNorth,
          'lng': _wrapLng(bounds.longitudeEast),
        },
        'zoom': zoom,
        'filterText': filterText,
        'q': '',
      },
    );
    return response.data as Map<String, dynamic>;
  }

  String _featureDedupeKey(
    Map<String, dynamic> feature, {
    required String sourceNamespace,
  }) {
    final props = feature['properties'];
    final propsMap = props is Map ? props : null;
    final isCluster = propsMap?['cluster'] == true;
    final geometry = feature['geometry'];
    final coords = geometry is Map ? geometry['coordinates'] : null;
    final coordKey = coords is List && coords.length >= 2
        ? '${coords[0]},${coords[1]}'
        : '';

    if (!isCluster) {
      final trailId = propsMap?['id'];
      if (trailId is String && trailId.isNotEmpty) {
        return 'trail:$trailId';
      }
      final pointCount = propsMap?['point_count'] ?? '';
      return '$sourceNamespace:point:$coordKey:$pointCount';
    }

    final clusterId = propsMap?['cluster_id'] ?? feature['id'];
    if (clusterId != null) {
      return '$sourceNamespace:cluster:$clusterId:$coordKey';
    }
    final pointCount = propsMap?['point_count'] ?? '';
    return '$sourceNamespace:cluster_pos:$coordKey:$pointCount';
  }

  // Wrap coordinate longitudes to [-180, 180]
  double _wrapLng(double lng) {
    return ((((lng + 180) % 360) + 360) % 360) - 180;
  }
}
