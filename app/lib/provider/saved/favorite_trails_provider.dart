import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_summary.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';

/// In-memory cache of the last fetched favorite trail IDs per actor, used as
/// the offline fallback for [favoriteTrailsProvider].
class LastFetchedFavoriteIdsNotifier
    extends Notifier<Map<String, Set<String>>> {
  @override
  Map<String, Set<String>> build() => const {};

  void record(String actorId, Set<String> trailIds) {
    state = <String, Set<String>>{
      ...state,
      actorId: Set<String>.unmodifiable(trailIds),
    };
  }

  void clear(String actorId) {
    if (!state.containsKey(actorId)) return;
    final next = <String, Set<String>>{...state}..remove(actorId);
    state = next;
  }
}

final lastFetchedFavoriteIdsProvider =
    NotifierProvider<LastFetchedFavoriteIdsNotifier, Map<String, Set<String>>>(
      LastFetchedFavoriteIdsNotifier.new,
    );

/// Trails liked by the signed-in user.
///
/// Online: queries `POST /search/trails` with `likes = <actorId>` and standard
/// visibility clauses (100 per page), caching the fetched trail IDs in memory.
/// Offline (or on connection failure): returns downloaded library rows whose
/// `id` is in the last fetched favorite ID set.
/// Guest: returns an empty list without making network requests.
final favoriteTrailsProvider =
    FutureProvider.autoDispose<List<TrailSummary>>((ref) async {
      final user = ref.watch(authProvider).value;
      final actorId = user?.actorId;
      if (actorId == null || actorId.isEmpty) {
        return const <TrailSummary>[];
      }

      final isOnline = ref.watch(onlineStatusProvider);

      List<TrailSummary> offlineFallback() {
        final knownIds =
            ref.read(lastFetchedFavoriteIdsProvider)[actorId] ??
            const <String>{};
        if (knownIds.isEmpty) return const <TrailSummary>[];
        final library = ref.read(trailLibraryProvider);
        return library.where((t) => knownIds.contains(t.id)).toList();
      }

      if (!isOnline) {
        final knownIds =
            ref.watch(lastFetchedFavoriteIdsProvider)[actorId] ??
            const <String>{};
        if (knownIds.isEmpty) return const <TrailSummary>[];
        final library = ref.watch(trailLibraryProvider);
        return library.where((t) => knownIds.contains(t.id)).toList();
      }

      final api = ref.watch(apiProvider);
      try {
        final response = await api.post<dynamic>(
          '/search/trails',
          data: <String, dynamic>{
            'q': '',
            'options': <String, dynamic>{
              'filter':
                  '((public = TRUE OR author = $actorId) OR shares = $actorId) AND likes = $actorId',
              'sort': const ['created:desc'],
              'hitsPerPage': 100,
              'page': 1,
              'attributesToRetrieve': defaultTrailSearchAttributes,
            },
          },
        );

        final data = response.data;
        final List<dynamic> hits = data is Map && data['hits'] is List
            ? data['hits'] as List<dynamic>
            : const <dynamic>[];

        final results = hits
            .whereType<Map>()
            .map(
              (json) =>
                  TrailSearchResult.fromJson(Map<String, dynamic>.from(json)),
            )
            .toList();

        ref
            .read(lastFetchedFavoriteIdsProvider.notifier)
            .record(actorId, results.map((t) => t.id).toSet());

        return results;
      } on DioException catch (e) {
        if (isConnectionFailure(e)) {
          return offlineFallback();
        }
        rethrow;
      }
    });
