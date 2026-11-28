import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/store/current_account.dart';
import 'package:hiiko/store/local_photo_store.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/geo/polyline_privacy.dart';
import 'package:hiiko/util/gpx/conversion.dart' show parseGpxSafely;
import 'package:hiiko/util/gpx/gpx.dart';
import 'package:hiiko/util/local/id.dart';
import 'package:hiiko/util/tour/photo_window.dart';

enum PublishOutcome { sent, queued, needsAccount, failed }

class TourPublishRequest {
  final String localId;
  final String? originalTrailId;
  final String trailName;
  final DateTime date;
  final double distanceM;
  final double elevationGainM;
  final double elevationLossM;
  final int durationS;
  final String? gpxData;
  final String? gpxPath;
  final List<String> photos;
  final int? rating;
  final Set<TrailCondition> conditions;
  final String tip;
  final bool isPublic;
  final bool showStart;
  final String activityType;

  const TourPublishRequest({
    required this.localId,
    this.originalTrailId,
    this.trailName = '',
    required this.date,
    required this.distanceM,
    required this.elevationGainM,
    this.elevationLossM = 0,
    required this.durationS,
    this.gpxData,
    this.gpxPath,
    this.photos = const [],
    this.rating,
    this.conditions = const {},
    this.tip = '',
    this.isPublic = true,
    this.showStart = true,
    this.activityType = 'hike',
  });
}

/// Persistence seam that updates the locally-captured tour row via
/// [updateLocalTrail] (preserving all draft-gate invariants).
typedef TourLocalTrailSaveFn =
    Future<void> Function({
      required String localId,
      required bool completed,
      required bool isPublic,
      required String trailName,
      required List<String> photoPaths,
    });

/// Copies each photo to a temp dir with EXIF/GPS stripped. A photo whose
/// bytes cannot be stripped (e.g. an undecodable HEIC) is DROPPED: falling back
/// to the original file would publish its GPS EXIF.
@visibleForTesting
Future<({List<String> paths, Future<void> Function() cleanup})>
sanitizePhotoFilesToTemp(List<String> sourcePaths) async {
  if (sourcePaths.isEmpty) {
    return (paths: const <String>[], cleanup: () async {});
  }
  final tempDir = await Directory.systemTemp.createTemp('hiiko_tour_exif_');
  final out = <String>[];
  for (var i = 0; i < sourcePaths.length; i++) {
    final src = File(sourcePaths[i]);
    if (!await src.exists()) continue;
    try {
      final raw = await src.readAsBytes();
      final stripped = await stripTourPhotoBytes(raw);
      final target = File(p.join(tempDir.path, 'photo_$i.jpg'));
      await target.writeAsBytes(stripped, flush: true);
      out.add(target.path);
    } catch (_) {
      // Never fall back to the raw original (privacy): skip this photo.
    }
  }
  return (
    paths: out,
    cleanup: () async {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    },
  );
}

final tourLocalTrailSaverProvider = Provider<TourLocalTrailSaveFn>((ref) {
  return ({
    required String localId,
    required bool completed,
    required bool isPublic,
    required String trailName,
    required List<String> photoPaths,
  }) async {
    final Store store;
    try {
      store = ref.read(objectBoxProvider);
    } catch (_) {
      // No ObjectBox store initialized (e.g. headless unit/widget test).
      return;
    }

    final accountId = currentAccountId(store);
    final existing = accountId != null
        ? (readOwnLocalTrail(store, localId: localId, accountId: accountId) ??
              readGuestLocalTrail(store, localId))
        : readGuestLocalTrail(store, localId);
    if (existing == null) return;

    var copiedPhotos = existing.localPhotos;
    if (photoPaths.isNotEmpty) {
      try {
        final appDir = await getApplicationDocumentsDirectory();
        final bucket = resolveGuestPhotoBucket(accountId);
        final dir = unsyncedTrailPhotoDir(appDir.path, bucket, localId);
        final sanitized = await sanitizePhotoFilesToTemp(photoPaths);
        try {
          final copyRes = await reconcileLocalPhotos(
            dir: dir,
            desiredPaths: sanitized.paths,
          );
          copiedPhotos = copyRes.paths;
        } finally {
          await sanitized.cleanup();
        }
      } catch (_) {
        // Keep the already-saved photos; never persist/publish the raw
        // originals (they may carry GPS EXIF).
        copiedPhotos = existing.localPhotos;
      }
    }

    final updatedTrail = existing.copyWith(
      name: trailName.trim().isNotEmpty ? trailName.trim() : existing.name,
      completed: completed,
      public: isPublic,
    );
    final waypointPhotosByKey = <String, List<String>>{
      for (final w in existing.expand?.waypointsViaTrail ?? const [])
        if (w.localKey != null && w.localPhotos.isNotEmpty)
          w.localKey!: w.localPhotos,
    };

    updateLocalTrail(
      store,
      trail: updatedTrail,
      localId: localId,
      trailLocalPhotos: copiedPhotos,
      waypointLocalPhotosByKey: waypointPhotosByKey,
    );

    if (ref.mounted) {
      ref.invalidate(localTrailProvider(localId));
      ref.invalidate(trailLibraryProvider);
    }
  };
});

class TourPublish extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData<void>(null);

  Future<UserEntity?> _resolveSignedInUser() async {
    final current = ref.read(authProvider);
    if (current.hasValue) return current.value;
    if (current.isLoading) {
      try {
        return await ref.read(authProvider.future);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  String? _readFallbackLocalGpxData(String localId) {
    try {
      final store = ref.read(objectBoxProvider);
      final accountId = currentAccountId(store);
      final trail = accountId != null
          ? (readOwnLocalTrail(store, localId: localId, accountId: accountId) ??
                readGuestLocalTrail(store, localId))
          : readGuestLocalTrail(store, localId);
      return trail?.expand?.gpxData;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _computePublicSummitPolyline({
    required String? gpxData,
    required String? gpxPath,
    required bool showStart,
  }) async {
    String? xml = (gpxData != null && gpxData.trim().isNotEmpty)
        ? gpxData
        : null;
    if (xml == null && gpxPath != null && gpxPath.trim().isNotEmpty) {
      try {
        final file = File(gpxPath);
        if (await file.exists()) {
          xml = await file.readAsString();
        }
      } catch (_) {
        xml = null;
      }
    }
    if (xml == null || xml.trim().isEmpty) return null;
    try {
      final gpx = parseGpxSafely(xml);
      final points = gpx.allPoints;
      if (points.length < 2) return null;
      return encodePublicSummitPolyline(points, showStart: showStart);
    } catch (_) {
      return null;
    }
  }

  Future<void> _uploadAndDrainDraft(String localId) async {
    final syncNotifier = ref.read(trailSyncProvider.notifier);
    final promoted = await syncNotifier.uploadDraft(localId);
    if (!promoted) {
      try {
        await syncNotifier.drainIfOnline();
      } catch (_) {
        // Best-effort when Store is uninitialized in headless tests.
      }
    }
  }

  Future<PublishOutcome> publishReview({
    required String trailId,
    int? rating,
    required Set<TrailCondition> conditions,
    required String text,
  }) async {
    final user = await _resolveSignedInUser();
    if (user == null) return PublishOutcome.needsAccount;

    state = const AsyncLoading<void>();
    try {
      final reviewId = mintPocketBaseId();
      final outbox = ref.read(liveOutboxProvider.notifier);
      final item = await outbox.enqueueReview(
        id: reviewId,
        trailId: trailId,
        authorId: user.actorId,
        rating: rating,
        conditions: conditions.map((c) => c.wire).toList(),
        text: text.trim(),
      );

      if (ref.read(onlineStatusProvider)) {
        await outbox.flush(ignoreBackoff: true);
      }

      if (ref.mounted) {
        state = const AsyncData<void>(null);
      }

      final stillQueued = ref
          .read(liveOutboxProvider)
          .items
          .any((i) => i.id == item.id);
      return stillQueued ? PublishOutcome.queued : PublishOutcome.sent;
    } catch (e, st) {
      if (ref.mounted) {
        state = AsyncError<void>(e, st);
      }
      return PublishOutcome.failed;
    }
  }

  Future<PublishOutcome> publishTour(TourPublishRequest r) async {
    final user = await _resolveSignedInUser();
    if (r.isPublic && user == null) {
      return PublishOutcome.needsAccount;
    }

    state = const AsyncLoading<void>();
    try {
      final saveLocal = ref.read(tourLocalTrailSaverProvider);
      final isNavigatedExisting =
          r.originalTrailId != null && r.originalTrailId!.trim().isNotEmpty;

      if (!r.isPublic) {
        // "Doar salvează pentru mine": mark completed: true, keep private.
        await saveLocal(
          localId: r.localId,
          completed: true,
          isPublic: false,
          trailName: r.trailName,
          photoPaths: r.photos,
        );
        if (user != null) {
          await _uploadAndDrainDraft(r.localId);
          if (ref.mounted) state = const AsyncData<void>(null);
          return ref.read(onlineStatusProvider)
              ? PublishOutcome.sent
              : PublishOutcome.queued;
        }
        if (ref.mounted) state = const AsyncData<void>(null);
        return PublishOutcome.sent;
      }

      if (isNavigatedExisting) {
        // Navigated existing trail + public share:
        // 1. Mark local trail completed: true (kept private until summitLog retires it).
        await saveLocal(
          localId: r.localId,
          completed: true,
          isPublic: false,
          trailName: r.trailName,
          photoPaths: const [],
        );

        // 2. Mint PocketBase IDs BEFORE enqueueing.
        final summitLogId = mintPocketBaseId();
        final strippedPhotoBytes = <Uint8List>[];
        for (final path in r.photos) {
          final file = File(path);
          if (!await file.exists()) continue;
          try {
            final raw = await file.readAsBytes();
            strippedPhotoBytes.add(await stripTourPhotoBytes(raw));
          } catch (_) {
            // Undecodable photo: skip it rather than upload raw GPS EXIF.
          }
        }

        final resolvedGpxData =
            (r.gpxData != null && r.gpxData!.isNotEmpty)
                ? r.gpxData
                : (r.gpxPath == null ? _readFallbackLocalGpxData(r.localId) : null);

        final publicPolyline = await _computePublicSummitPolyline(
          gpxData: resolvedGpxData,
          gpxPath: r.gpxPath,
          showStart: r.showStart,
        );

        final outbox = ref.read(liveOutboxProvider.notifier);
        final queuedIds = <String>{};

        final summitItem = await outbox.enqueueSummitLog(
          id: summitLogId,
          trailId: r.originalTrailId!.trim(),
          authorId: user!.actorId,
          date: r.date,
          distanceM: r.distanceM,
          elevationGainM: r.elevationGainM,
          elevationLossM: r.elevationLossM,
          durationS: r.durationS,
          gpxData: resolvedGpxData,
          gpxPath: r.gpxPath,
          polyline: publicPolyline,
          showStart: r.showStart,
          activityType: r.activityType,
          photoPaths: const <String>[],
          photoBytesList: strippedPhotoBytes,
          retireLocalId: r.localId,
        );
        queuedIds.add(summitItem.id);

        final hasReview =
            r.rating != null ||
            r.conditions.isNotEmpty ||
            r.tip.trim().isNotEmpty;
        if (hasReview) {
          final reviewId = mintPocketBaseId();
          final reviewItem = await outbox.enqueueReview(
            id: reviewId,
            trailId: r.originalTrailId!.trim(),
            authorId: user.actorId,
            rating: r.rating,
            conditions: r.conditions.map((c) => c.wire).toList(),
            text: r.tip.trim(),
          );
          queuedIds.add(reviewItem.id);
        }

        if (ref.read(onlineStatusProvider)) {
          await outbox.flush(ignoreBackoff: true);
        }

        if (ref.mounted) state = const AsyncData<void>(null);
        final stillQueued = ref
            .read(liveOutboxProvider)
            .items
            .any((i) => queuedIds.contains(i.id));
        return stillQueued ? PublishOutcome.queued : PublishOutcome.sent;
      }

      // Free recording + public share: set public: true + completed: true via
      // updateLocalTrail and trigger uploadDraft.
      await saveLocal(
        localId: r.localId,
        completed: true,
        isPublic: true,
        trailName: r.trailName,
        photoPaths: r.photos,
      );
      await _uploadAndDrainDraft(r.localId);

      if (ref.mounted) state = const AsyncData<void>(null);
      return ref.read(onlineStatusProvider)
          ? PublishOutcome.sent
          : PublishOutcome.queued;
    } catch (e, st) {
      if (ref.mounted) {
        state = AsyncError<void>(e, st);
      }
      return PublishOutcome.failed;
    }
  }
}

final tourPublishProvider = NotifierProvider<TourPublish, AsyncValue<void>>(
  TourPublish.new,
);
