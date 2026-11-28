import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show Notifier, NotifierProvider;
import 'package:maplibre/maplibre.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/trail/trail_deletion_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/util/trail/nearby_sort.dart';

part 'map_trail_search_provider.g.dart';

class MapTrailSearchTotalController extends Notifier<int> {
  @override
  int build() => 0;

  void set(int value) => state = value;
}

final mapTrailSearchTotalProvider =
    NotifierProvider<MapTrailSearchTotalController, int>(
      MapTrailSearchTotalController.new,
    );

@Riverpod(keepAlive: true)
class MapTrailSearch extends _$MapTrailSearch {
  LngLatBounds? _lastBounds;
  ({double lat, double lon})? _lastNearestTo;
  Timer? _debounce;
  CancelToken? _activeCancelToken;
  int _requestSeq = 0;

  @override
  FutureOr<List<TrailSearchResult>> build({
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
          searchInBounds(_lastBounds!, passedFilter: currentFilter);
        }
      }
    });

    if (filterId == 'map') {
      ref.listen<bool>(exploreNearMeProvider, (previous, next) {
        if (_lastBounds != null && previous != next) {
          searchInBounds(_lastBounds!);
        }
      });
    }

    // A deleted trail must leave the bottom-sheet list immediately rather than
    // waiting for the next bounds search: the user is popped straight back
    // onto the map from the detail screen without moving the camera, so
    // nothing would re-run the search. Re-running it wouldn't be reliable
    // anyway — Meilisearch's index drops the document asynchronously, so a
    // search fired right after the DELETE can still return the hit.
    ref.listen(trailDeletionsProvider, (previous, next) {
      if (next != null) _removeTrail(next.id);
    });

    return [];
  }

  void setNearestTo(({double lat, double lon})? nearestTo) {
    _lastNearestTo = nearestTo;
  }

  void _removeTrail(String id) {
    final current = state.value;
    if (current == null) return;
    final remaining = current.where((t) => t.id != id).toList();
    if (remaining.length == current.length) return;
    if (filterId == 'map') {
      final prev = ref.read(mapTrailSearchTotalProvider);
      if (prev > 0) {
        ref.read(mapTrailSearchTotalProvider.notifier).set(prev - 1);
      }
    }
    // Written as AsyncData, not `state = AsyncData(...)` on a loading state:
    // if a bounds search is in flight it will overwrite this shortly anyway,
    // and the deleted trail is gone from the server by then.
    state = AsyncData(remaining);
  }

  void searchInBounds(LngLatBounds bounds, {TrailFilter? passedFilter}) {
    _lastBounds = bounds;
    _debounce?.cancel();
    _requestSeq++;
    _activeCancelToken?.cancel('superseded');
    _activeCancelToken = null;
    final seq = _requestSeq;
    _debounce = Timer(
      const Duration(milliseconds: 400),
      () => _executeSearch(bounds, seq, passedFilter: passedFilter),
    );
  }

  /// Lower-cased error body. Older servers answer a rejected Meilisearch
  /// sort/filter with HTTP 500 and `{name, cause: {message}}` instead of the
  /// 400 envelope, so both shapes and both statuses are accepted.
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

  bool _isInvalidSearchSort(DioException e) {
    final text = _searchErrorText(e);
    return text.contains('invalid_search_sort') ||
        text.contains('not sortable') ||
        text.contains('invalid sort');
  }

  /// Until the server redeploys with the new Meilisearch settings, filtering on
  /// `duration` is rejected (`invalid_search_filter` / "not filterable").
  bool _isInvalidSearchFilter(DioException e) {
    final text = _searchErrorText(e);
    return text.contains('invalid_search_filter') ||
        text.contains('not filterable');
  }

  Future<void> _executeSearch(
    LngLatBounds bounds,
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
    final api = ref.read(apiProvider);

    _activeCancelToken?.cancel('superseded');
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    state = const AsyncLoading();
    try {
      final offlineIds = offlineTrailIdsForMapSearch(
        ref,
        offlineOnly: filter.offlineOnly,
        authorId: authorId,
      );
      String buildFilterText(TrailFilter f) => f.toFilterText(
        actor: user?.actorId,
        includeGeo: false,
        offlineTrailIds: offlineIds,
      );
      final filterText = buildFilterText(filter);

      // Wrap coordinate longitudes to [-180, 180]
      double wrapLng(double lng) {
        return ((((lng + 180) % 360) + 360) % 360) - 180;
      }

      final neLat = bounds.latitudeNorth;
      final neLng = wrapLng(bounds.longitudeEast);
      final swLat = bounds.latitudeSouth;
      final swLng = wrapLng(bounds.longitudeWest);

      final nearestTarget = _lastNearestTo;
      final useNearest =
          filterId == 'map' &&
          ref.read(exploreNearMeProvider) &&
          nearestTarget != null;
      final defaultSort = ["${filter.sort.name}:${filter.sortOrder.name}"];
      final primarySort = useNearest
          ? [nearestSortClause(nearestTarget.lat, nearestTarget.lon)]
          : defaultSort;

      Future<Response<dynamic>> postWithSort(List<String> sort, String filterText) {
        return api.post(
          '/search/trails',
          queryParameters: const {'map': '1'},
          cancelToken: cancelToken,
          data: {
            'q': '',
            'options': {
              'filter': [
                '_geoBoundingBox([$neLat, $neLng], [$swLat, $swLng])',
                if (filterText.isNotEmpty) filterText,
                if (authorId != null) 'author = $authorId',
              ],
              'sort': sort,
              'attributesToRetrieve': [...defaultTrailSearchAttributes],
              'hitsPerPage': 100,
              'page': 1,
            },
          },
        );
      }

      Future<Response<dynamic>> postWithSortFallback(String text) async {
        try {
          return await postWithSort(primarySort, text);
        } on DioException catch (e) {
          if (useNearest &&
              _isInvalidSearchSort(e) &&
              !cancelToken.isCancelled &&
              ref.mounted &&
              seq == _requestSeq) {
            return postWithSort(defaultSort, text);
          }
          rethrow;
        }
      }

      Response<dynamic> response;
      // Set when filter clauses had to be dropped server-side.
      double? clientDurationMax;
      var clientIsLoop = false;
      try {
        response = await postWithSortFallback(filterText);
      } on DioException catch (e) {
        if ((filter.durationMax != null || filter.isLoop) &&
            _isInvalidSearchFilter(e) &&
            !cancelToken.isCancelled &&
            ref.mounted &&
            seq == _requestSeq) {
          clientDurationMax = filter.durationMax;
          clientIsLoop = filter.isLoop;
          response = await postWithSortFallback(
            buildFilterText(filter.copyWith(durationMax: null, isLoop: false)),
          );
        } else {
          rethrow;
        }
      }

      if (!ref.mounted || seq != _requestSeq || cancelToken.isCancelled) return;
      final rawTotal =
          response.data['totalHits'] ?? response.data['estimatedTotalHits'];
      final List<dynamic> hits = response.data['hits'] ?? [];
      var results = hits.map((raw) {
        final map = Map<String, dynamic>.from(raw as Map);
        map['description'] ??= '';
        return TrailSearchResult.fromJson(map);
      }).toList();
      if (clientDurationMax != null) {
        results = results
            .where((t) => t.duration > 0 && t.duration <= clientDurationMax!)
            .toList();
      }
      if (clientIsLoop) {
        results = results.where((t) => t.isLoop).toList();
      }
      if (filterId == 'map') {
        final total = (clientDurationMax != null || clientIsLoop)
            ? results.length
            : (rawTotal is num ? rawTotal.toInt() : results.length);
        ref.read(mapTrailSearchTotalProvider.notifier).set(total);
      }
      state = AsyncData(results);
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
}
