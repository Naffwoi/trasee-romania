import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/components/me/me_group_emergency_card.dart';
import 'package:hiiko/components/me/me_header.dart';
import 'package:hiiko/components/me/me_offline_maps_card.dart';
import 'package:hiiko/components/me/me_photo_tiles_row.dart';
import 'package:hiiko/components/me/offline_download_progress_banner.dart';
import 'package:hiiko/components/saved/library_trail_list.dart';
import 'package:hiiko/components/trail/trail_thumbnail.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_summary.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/saved/favorite_trails_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

JournalStats _emptyJournalStats(DateTime now) => JournalStats(
  year: now.year,
  hikesThisYear: 0,
  kmThisYear: 0,
  gainThisYear: 0,
  kmByYear: SplayTreeMap<int, double>(),
  months: const [],
  monthStreak: 0,
  peaks: const [],
  massifIdsDone: const {},
  totalMassifs: kDefaultRomanianMassifs.length,
  partial: false,
);

/// Eu tab screen (VF2-4, Hub G0).
class MeScreen extends ConsumerStatefulWidget {
  const MeScreen({super.key});

  @override
  ConsumerState<MeScreen> createState() => _MeScreenState();
}

class _MeScreenState extends ConsumerState<MeScreen> {
  final MassifPackEstimateCache _estimateCache = MassifPackEstimateCache();

  List<RegionEntity> _safeRegions() {
    try {
      return ref.watch(regionListNotifierProvider);
    } catch (_) {
      return const <RegionEntity>[];
    }
  }

  List<Trail> _safeLibrary() {
    try {
      return ref.watch(trailLibraryProvider);
    } catch (_) {
      return const <Trail>[];
    }
  }

  Set<String> _safeDownloadedIds() {
    try {
      return ref.watch(downloadedTrailIdsProvider);
    } catch (_) {
      return const <String>{};
    }
  }

  String _safeUnit() {
    try {
      return ref.watch(unitProvider);
    } catch (_) {
      return 'metric';
    }
  }

  OfflineDownloadProfile _safeDownloadProfile() {
    try {
      return OfflineDownloadProfile.fromPrefs(
        ref.watch(smartOutdoorPrefsProvider),
      );
    } catch (_) {
      return const OfflineDownloadProfile();
    }
  }

  ({List<MeOfflinePackRow> packs, int totalBytes}) _resolveOfflinePacks({
    required List<Massif> massifs,
    required List<Trail> library,
    required List<RegionEntity> regions,
    required Set<String> downloadedIds,
    required OfflineDownloadProfile profile,
    required Map<String, MassifDownloadTaskState> activeDownloads,
  }) {
    final activeRows = <MeOfflinePackRow>[];
    final activeIds = <String>{};
    var activeBytes = 0;
    for (final entry in activeDownloads.values) {
      if (entry.status != MassifDownloadStatus.downloading) continue;
      activeIds.add(entry.massif.id);
      activeBytes += entry.progress.bytesDone;
      final pct = (entry.progress.fraction * 100).round().clamp(0, 100);
      activeRows.add(
        MeOfflinePackRow(
          id: entry.massif.id,
          name: entry.massif.name,
          isDownloading: true,
          progressPercent: pct,
        ),
      );
    }

    final readyRows = <MeOfflinePackRow>[];
    for (final massif in massifs) {
      if (activeIds.contains(massif.id)) continue;
      final evaluated = _estimateCache.evaluate(
        massif: massif,
        trails: library,
        regions: regions,
        downloadedTrailIds: downloadedIds,
        profile: profile,
        catalog: massifs,
      );
      if (evaluated.isReady) {
        readyRows.add(MeOfflinePackRow(id: massif.id, name: massif.name));
      }
    }

    var storedBytes = 0;
    for (final region in regions) {
      final vectorPkg = region.vectorPackage.target;
      if (vectorPkg?.status == PackageStatus.downloaded) {
        storedBytes += vectorPkg?.sizeBytesOnDisk ?? region.vectorSize ?? 0;
      }
      final demPkg = region.demPackage.target;
      if (demPkg?.status == PackageStatus.downloaded) {
        storedBytes += demPkg?.sizeBytesOnDisk ?? region.demSize ?? 0;
      }
    }

    final maxReady = (3 - activeRows.length).clamp(0, 3);
    final combined = <MeOfflinePackRow>[
      ...readyRows.take(maxReady),
      ...activeRows,
    ];
    return (packs: combined, totalBytes: storedBytes + activeBytes);
  }

  ({
    int savedCount,
    TrailSummary? savedPhotoTrail,
    String? latestHikeName,
    TrailSummary? latestHikePhotoTrail,
  })
  _resolveTilesData({
    required String? actorId,
    required List<Trail> library,
    required List<TrailSummary> favorites,
    required List<HikeSummary> hikes,
  }) {
    final downloaded = selectLibrarySegmentTrails(
      library,
      segment: LibrarySegment.downloaded,
      actorId: actorId,
    );
    final seenSavedIds = <String>{};
    final savedItems = <TrailSummary>[];
    for (final t in [...downloaded, ...favorites]) {
      if (t.id.isEmpty || seenSavedIds.add(t.id)) {
        savedItems.add(t);
      }
    }

    TrailSummary? savedPhoto;
    for (final t in savedItems) {
      if (TrailThumbnail.hasPhotoCandidate(t)) {
        savedPhoto = t;
        break;
      }
    }
    savedPhoto ??= savedItems.isNotEmpty ? savedItems.first : null;

    final mineTrails = selectLibrarySegmentTrails(
      library,
      segment: LibrarySegment.mine,
      actorId: actorId,
    );
    HikeSummary? latestHike;
    for (final h in hikes) {
      if (latestHike == null || h.date.isAfter(latestHike.date)) {
        latestHike = h;
      }
    }

    String? latestName = latestHike?.name.trim();
    if ((latestName == null || latestName.isEmpty) && mineTrails.isNotEmpty) {
      latestName = mineTrails.first.name.trim();
    }

    TrailSummary? latestPhoto;
    if (latestHike?.trailId != null) {
      for (final t in library) {
        if (t.id == latestHike!.trailId && TrailThumbnail.hasPhotoCandidate(t)) {
          latestPhoto = t;
          break;
        }
      }
    }
    if (latestPhoto == null) {
      for (final t in mineTrails) {
        if (TrailThumbnail.hasPhotoCandidate(t)) {
          latestPhoto = t;
          break;
        }
      }
    }

    return (
      savedCount: savedItems.length,
      savedPhotoTrail: savedPhoto,
      latestHikeName: latestName,
      latestHikePhotoTrail: latestPhoto,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    final unit = _safeUnit();

    final user = ref.watch(authProvider).value;
    final actor = user != null ? ref.watch(ownProfileProvider).value : null;
    final hikes = ref.watch(myHikesProvider).value ?? const <HikeSummary>[];
    final stats =
        ref.watch(journalStatsProvider).value ??
        _emptyJournalStats(DateTime.now());
    final massifs =
        ref.watch(massifCatalogProvider).value ?? kDefaultRomanianMassifs;
    final regions = _safeRegions();
    final library = _safeLibrary();
    final downloadedIds = _safeDownloadedIds();
    final profile = _safeDownloadProfile();
    final activeDownloads = ref.watch(massifPackDownloadsProvider);
    final favorites = user != null
        ? (ref.watch(favoriteTrailsProvider).value ?? const <TrailSummary>[])
        : const <TrailSummary>[];
    final emergencyContact = ref.watch(emergencyContactProvider).value;

    final hikeCount = hikes.isNotEmpty ? hikes.length : stats.hikesThisYear;
    final totalDistanceM = hikes.isNotEmpty
        ? hikes.fold<double>(
            0,
            (sum, h) =>
                sum + (h.distanceM.isFinite && h.distanceM > 0 ? h.distanceM : 0),
          )
        : (stats.kmByYear.isNotEmpty
                  ? stats.kmByYear.values.fold<double>(0, (a, b) => a + b)
                  : stats.kmThisYear) *
              1000.0;
    final peakCount = stats.peaks.length;

    final offlineData = _resolveOfflinePacks(
      massifs: massifs,
      library: library,
      regions: regions,
      downloadedIds: downloadedIds,
      profile: profile,
      activeDownloads: activeDownloads,
    );

    final tilesData = _resolveTilesData(
      actorId: user?.actorId,
      library: library,
      favorites: favorites,
      hikes: hikes,
    );

    Future<void> onRefresh() async {
      ref.invalidate(myHikesResultProvider);
      ref.invalidate(ownProfileProvider);
      ref.invalidate(emergencyContactProvider);
      ref.invalidate(favoriteTrailsProvider);
      try {
        ref.invalidate(regionListNotifierProvider);
      } catch (_) {}
      try {
        await ref.read(journalStatsProvider.future);
      } catch (_) {
        // Ignore refresh failures; UI retains cached/fallback state.
      }
    }

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: RefreshIndicator(
          color: tokens.actionPrimary,
          onRefresh: onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(20, 16, 20, navClearance(context) + 16),
            children: [
              MeHeader(
                user: user,
                actor: actor,
                hikeCount: hikeCount,
                totalDistanceM: totalDistanceM,
                peakCount: peakCount,
                unit: unit,
              ),
              const SizedBox(height: 18),
              MeOfflineMapsCard(
                packs: offlineData.packs,
                totalBytes: offlineData.totalBytes,
              ),
              const SizedBox(height: 14),
              const OfflineDownloadProgressBanner(),
              MePhotoTilesRow(
                savedCount: tilesData.savedCount,
                savedPhotoTrail: tilesData.savedPhotoTrail,
                latestHikeName: tilesData.latestHikeName,
                latestHikePhotoTrail: tilesData.latestHikePhotoTrail,
              ),
              const SizedBox(height: 14),
              MeGroupEmergencyCard(emergencyContact: emergencyContact),
            ],
          ),
        ),
      ),
    );
  }
}
