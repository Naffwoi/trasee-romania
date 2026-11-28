import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/models/api_error.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/store/local_trail_store.dart'
    show isLocalPhotoOnServer;
import 'package:hiiko/util/local/id.dart';

part 'waypoint_provider.g.dart';

/// Thrown by [WaypointSave.create] when `PUT /waypoint` SUCCEEDED but the
/// follow-up photo upload did not.
///
/// It exists to carry [created] -- the record the server already holds -- out
/// to the caller. Without it, a photo-upload failure (the largest and most
/// timeout-prone request in the create sequence) was indistinguishable from a
/// failure to create the record at all, so the upload drain retried the whole
/// step and `PUT /waypoint` ran a second time. There is no server-side
/// idempotency key, so that produced a duplicate
/// waypoint on the server -- up to `kMaxSyncAttempts` of them.
///
/// A caller that can persist an id should persist `created.id` before
/// rethrowing; a caller that only counts failures can treat this like any
/// other throw.
class WaypointPhotoUploadException implements Exception {
  /// The waypoint record the server created, with its server-assigned id.
  final Waypoint created;

  /// The underlying photo-upload failure.
  final Object cause;

  const WaypointPhotoUploadException(this.created, this.cause);

  @override
  String toString() =>
      'WaypointPhotoUploadException(waypoint "${created.id}" was created but '
      'its photos failed to upload: $cause)';
}

@Riverpod(keepAlive: true)
class WaypointSave extends _$WaypointSave {
  @override
  FutureOr<void> build() {}

  Future<Waypoint> create(
    Waypoint waypoint, {
    required String authorId,
    required String trailId,
    String? clientId,
    String Function()? onIdTakenRemint,
    void Function(Waypoint created, {required bool alreadyExisted})?
    onRecordCreated,
    Future<List<String>> Function(String serverWaypointId)?
    fetchExistingServerPhotos,
    void Function(String uploadedLocalPath, Waypoint updated)? onPhotoUploaded,
  }) async {
    final api = ref.read(apiProvider);
    var effectiveClientId = clientId;
    late Waypoint created;
    var alreadyExisted = false;

    for (var idAttempt = 0; idAttempt < 2; idAttempt++) {
      final body = waypoint.toJson()
        ..remove('id')
        ..remove('collectionId')
        ..remove('collectionName')
        ..remove('created')
        ..remove('updated')
        ..['author'] = authorId
        ..['trail'] = trailId;
      if (effectiveClientId != null && effectiveClientId.isNotEmpty) {
        body['id'] = effectiveClientId;
      }

      try {
        final response = await api.put('/waypoint', data: body);
        created = Waypoint.fromJson(response.data);
        break;
      } on DioException catch (e) {
        if (e.response?.statusCode == 409) {
          final envelope = ApiErrorEnvelope.fromDio(e);
          if (envelope?.code == 'already_exists') {
            final detailId = envelope?.details?['id'];
            final resolvedId = (detailId is String && detailId.isNotEmpty)
                ? detailId
                : (effectiveClientId ?? '');
            created = waypoint.copyWith(
              id: resolvedId,
              author: authorId,
              trail: trailId,
            );
            alreadyExisted = true;
            break;
          }
          if (envelope?.code == 'id_taken' &&
              idAttempt == 0 &&
              onIdTakenRemint != null) {
            effectiveClientId = onIdTakenRemint();
            continue;
          }
        }
        rethrow;
      }
    }

    onRecordCreated?.call(created, alreadyExisted: alreadyExisted);

    if (waypoint.localPhotos.isEmpty) return created;

    List<String>? knownServerPhotos;
    if (alreadyExisted && fetchExistingServerPhotos != null) {
      knownServerPhotos = await fetchExistingServerPhotos(created.id);
    }

    return uploadWaypointPhotos(
      created,
      newPhotos: waypoint.localPhotos,
      knownServerPhotos: knownServerPhotos,
      onPhotoUploaded: onPhotoUploaded,
    );
  }

  /// Uploads [newPhotos] for an already-created server [waypoint] one photo
  /// per request (`photos+`), wrapping any transport/file error in
  /// [WaypointPhotoUploadException] with the most recent server [Waypoint].
  Future<Waypoint> uploadWaypointPhotos(
    Waypoint waypoint, {
    required List<String> newPhotos,
    List<String>? knownServerPhotos,
    void Function(String uploadedLocalPath, Waypoint updated)? onPhotoUploaded,
  }) async {
    var current = waypoint;
    final seededPhotos = <String>[
      ...waypoint.photos,
      ...?knownServerPhotos,
    ];
    try {
      current = await _uploadPhotos(
        current,
        newPhotos: newPhotos,
        removedFilenames: const [],
        knownServerPhotos: seededPhotos,
        onPhotoUploaded: (localPath, updated) {
          current = updated;
          onPhotoUploaded?.call(localPath, updated);
        },
      );
      return current;
    } catch (e) {
      throw WaypointPhotoUploadException(current, e);
    }
  }

  Future<Waypoint> updateWaypoint(
    Waypoint oldWaypoint,
    Waypoint newWaypoint, {
    required String authorId,
  }) async {
    final api = ref.read(apiProvider);

    final body = newWaypoint.toJson()
      ..remove('id')
      ..remove('collectionId')
      ..remove('collectionName')
      ..remove('created')
      ..remove('updated')
      ..remove('author')
      ..remove('trail');

    final response = await api.post('/waypoint/${newWaypoint.id}', data: body);
    var updated = Waypoint.fromJson(response.data);

    final removedFilenames = oldWaypoint.photos
        .where((p) => !newWaypoint.photos.contains(p))
        .toList();

    if (newWaypoint.localPhotos.isNotEmpty || removedFilenames.isNotEmpty) {
      updated = await _uploadPhotos(
        updated,
        newPhotos: newWaypoint.localPhotos,
        removedFilenames: removedFilenames,
      );
    }

    return updated;
  }

  Future<void> delete(Waypoint waypoint) async {
    await ref.read(apiProvider).delete('/waypoint/${waypoint.id}');
  }

  Future<Waypoint> _uploadPhotos(
    Waypoint waypoint, {
    required List<String> newPhotos,
    required List<String> removedFilenames,
    List<String>? knownServerPhotos,
    void Function(String uploadedLocalPath, Waypoint updated)? onPhotoUploaded,
  }) async {
    final api = ref.read(apiProvider);
    final safeId = recordIdDirSegment(waypoint.id);
    var current = waypoint;
    final activeServerPhotos = <String>[
      ...waypoint.photos,
      if (knownServerPhotos != null)
        for (final name in knownServerPhotos)
          if (name.isNotEmpty && !waypoint.photos.contains(name)) name,
    ];

    if (removedFilenames.isNotEmpty) {
      final removeForm = FormData();
      for (final filename in removedFilenames) {
        removeForm.fields.add(
          MapEntry('photos-', filename.split(RegExp(r'[\\/]')).last),
        );
      }
      final removeRes = await api.post(
        '/waypoint/$safeId/file',
        data: removeForm,
      );
      current = Waypoint.fromJson(removeRes.data);
      activeServerPhotos
        ..clear()
        ..addAll(current.photos);
    }

    for (final path in newPhotos) {
      if (knownServerPhotos != null &&
          isLocalPhotoOnServer(path, activeServerPhotos)) {
        current = current.copyWith(photos: List<String>.from(activeServerPhotos));
        onPhotoUploaded?.call(path, current);
        continue;
      }

      final formData = FormData()
        ..files.add(
          MapEntry(
            'photos+',
            await MultipartFile.fromFile(
              path,
              filename: File(path).uri.pathSegments.last,
            ),
          ),
        );

      final response = await api.post(
        '/waypoint/$safeId/file',
        data: formData,
      );
      current = Waypoint.fromJson(response.data);
      for (final name in current.photos) {
        if (name.isNotEmpty && !activeServerPhotos.contains(name)) {
          activeServerPhotos.add(name);
        }
      }
      onPhotoUploaded?.call(path, current);
    }

    return current;
  }
}
