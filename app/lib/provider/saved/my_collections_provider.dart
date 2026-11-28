import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/list.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/services/list_api.dart';

/// Lists authored by or shared with the signed-in user via `POST /search/lists`.
///
/// Guest: returns an empty list without making network requests.
final myCollectionsProvider =
    FutureProvider.autoDispose<List<ListSearchResult>>((ref) async {
      final user = ref.watch(authProvider).value;
      final actorId = user?.actorId;
      if (actorId == null || actorId.isEmpty) {
        return const <ListSearchResult>[];
      }

      final api = ref.watch(apiProvider);
      final response = await api.post<dynamic>(
        '/search/lists',
        data: <String, dynamic>{
          'q': '',
          'options': <String, dynamic>{
            'filter': 'author = $actorId OR shares = $actorId',
            'sort': const ['created:desc'],
            'hitsPerPage': 100,
            'page': 1,
          },
        },
      );

      final data = response.data;
      final List<dynamic> hits = data is Map && data['hits'] is List
          ? data['hits'] as List<dynamic>
          : const <dynamic>[];

      return hits
          .whereType<Map>()
          .map(
            (json) =>
                ListSearchResult.fromJson(Map<String, dynamic>.from(json)),
          )
          .toList();
    });

/// Full collection records owned by the signed-in user (including `trails` ID
/// lists), used by the Save trail sheet to render membership checkboxes.
final ownedListsProvider = FutureProvider.autoDispose<List<HiikoList>>((
  ref,
) async {
  final user = ref.watch(authProvider).value;
  final actorId = user?.actorId;
  if (actorId == null || actorId.isEmpty) {
    return const <HiikoList>[];
  }

  final listApi = ref.watch(listApiProvider);
  return listApi.fetchOwned(authorActorId: actorId);
});
