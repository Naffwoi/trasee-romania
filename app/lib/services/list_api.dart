import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/list.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/util/local/id.dart';

/// Plain Riverpod provider for [ListApi] (no codegen).
final listApiProvider = Provider<ListApi>((ref) {
  return ListApi(ref.watch(apiProvider));
});

/// Client for `/api/v1/list` collection CRUD and trail membership operations.
class ListApi {
  const ListApi(this._dio);

  final Dio _dio;

  /// Fetches collections owned by [authorActorId] with their full `trails` ID
  /// arrays via `GET /list`.
  Future<List<HiikoList>> fetchOwned({
    required String authorActorId,
    int perPage = 200,
    int page = 1,
  }) async {
    final safeAuthor = recordIdDirSegment(authorActorId);
    final response = await _dio.get<dynamic>(
      '/list',
      queryParameters: <String, dynamic>{
        'perPage': perPage,
        'page': page,
        'sort': '-created',
        'filter': 'author="$safeAuthor"',
      },
    );
    final data = response.data;
    if (data is! Map) return const <HiikoList>[];
    final items = data['items'];
    if (items is! List) return const <HiikoList>[];
    return items
        .whereType<Map>()
        .map((e) => HiikoList.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Creates a new collection via `PUT /list/form` (multipart form data).
  Future<HiikoList> create({
    required String name,
    required String author,
    bool public = false,
    List<String> trails = const [],
    String? description,
  }) async {
    final fields = <MapEntry<String, String>>[
      MapEntry('name', name),
      MapEntry('public', public.toString()),
      MapEntry('author', author),
      if (description != null) MapEntry('description', description),
      if (trails.isEmpty)
        const MapEntry('trails', '')
      else
        for (final trailId in trails) MapEntry('trails', trailId),
    ];

    final formData = FormData()..fields.addAll(fields);
    final response = await _dio.put<dynamic>('/list/form', data: formData);
    return _parseListResponse(response.data);
  }

  /// Renames collection [id] via `POST /list/{id}` with `{name}`.
  Future<HiikoList> rename(String id, {required String name}) async {
    final safeId = recordIdDirSegment(id);
    final response = await _dio.post<dynamic>(
      '/list/$safeId',
      data: <String, dynamic>{'name': name},
    );
    return _parseListResponse(response.data);
  }

  /// Updates visibility of collection [id] via `POST /list/{id}` with `{public}`.
  Future<HiikoList> setPublic(String id, {required bool public}) async {
    final safeId = recordIdDirSegment(id);
    final response = await _dio.post<dynamic>(
      '/list/$safeId',
      data: <String, dynamic>{'public': public},
    );
    return _parseListResponse(response.data);
  }

  /// Adds [trailId] to collection [id] via `POST /list/{id}` with `{"trails+": trailId}`.
  Future<HiikoList> addTrail(String id, String trailId) async {
    final safeId = recordIdDirSegment(id);
    final response = await _dio.post<dynamic>(
      '/list/$safeId',
      data: <String, dynamic>{'trails+': trailId},
    );
    return _parseListResponse(response.data);
  }

  /// Removes [trailId] from collection [id] via `POST /list/{id}` with `{"trails-": trailId}`.
  Future<HiikoList> removeTrail(String id, String trailId) async {
    final safeId = recordIdDirSegment(id);
    final response = await _dio.post<dynamic>(
      '/list/$safeId',
      data: <String, dynamic>{'trails-': trailId},
    );
    return _parseListResponse(response.data);
  }

  /// Deletes collection [id] via `DELETE /list/{id}`.
  Future<void> delete(String id) async {
    final safeId = recordIdDirSegment(id);
    await _dio.delete<dynamic>('/list/$safeId');
  }

  HiikoList _parseListResponse(dynamic data) {
    if (data is! Map) {
      throw Exception('Invalid list response from server');
    }
    return HiikoList.fromJson(Map<String, dynamic>.from(data));
  }
}
