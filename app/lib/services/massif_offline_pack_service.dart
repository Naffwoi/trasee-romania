import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart'
    show
        BaseDirectory,
        DownloadTask,
        FileDownloader,
        TaskStatus,
        TaskStatusUpdate,
        Updates;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' show LngLatBounds;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pmtiles/pmtiles.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/entities/downloaded_tile_package_entity.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_summary.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/saved/favorite_trails_provider.dart';
import 'package:hiiko/provider/trail/trail_download_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart'
    show isLiveSummaryTrailId;
import 'package:hiiko/services/tile_repository_manager.dart';
import 'package:hiiko/services/trail_download_service.dart';
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show smartOutdoorPrefsStoreProvider;
import 'package:hiiko/util/emergency/rescue_coordinates.dart'
    show stripRomanianDiacritics;
import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/region/disk_space.dart';
import 'package:hiiko/util/region/file_path.dart';

export 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show WifiAutoDownloadSavedNotifier, wifiAutoDownloadSavedProvider;

/// Fallback coordinates for all 32 Romanian Carpathian massifs (matching
/// `assets/data/ro_massifs_v1.json`) so bbox overlap and trail matching work
/// deterministically even when `kDefaultRomanianMassifs` has empty `anchors` in
/// isolated unit/widget tests.
const Map<String, (double lat, double lon)> _kFallbackMassifCenters = {
  'bucegi': (45.4309, 25.4721),
  'fagaras': (45.5921, 24.6474),
  'retezat': (45.3662, 22.8939),
  'parang': (45.3401, 23.5411),
  'rodna': (47.5619, 24.7600),
  'piatra_craiului': (45.5245, 25.2145),
  'ceahlau': (46.9653, 25.9477),
  'ciucas': (45.5211, 25.9270),
  'postavarul': (45.5688, 25.5667),
  'piatra_mare': (45.5499, 25.6459),
  'iezer': (45.5092, 24.9489),
  'cozia': (45.3210, 24.3370),
  'buila': (45.2421, 24.1228),
  'lotrului': (45.5318, 23.8060),
  'cindrel': (45.5797, 23.7944),
  'sureanu': (45.5497, 23.5367),
  'tarcu': (45.2814, 22.5339),
  'godeanu': (45.2773, 22.6739),
  'valcan': (45.3079, 23.2652),
  'mehedinti': (44.8716, 22.4436),
  'semenic': (45.1806, 22.0561),
  'bihor': (46.4410, 22.6886),
  'vladeasa': (46.7592, 22.7942),
  'gilau': (46.4911, 23.2292),
  'trascau': (46.4464, 23.5877),
  'calimani': (47.1197, 25.1825),
  'rarau': (47.4435, 25.5292),
  'hasmas': (46.6961, 25.8161),
  'harghita': (46.4561, 25.5767),
  'maramures': (47.9224, 24.3892),
  'gutai': (47.7003, 23.8489),
  'penteleu': (45.5641, 26.2810),
};

List<(double lat, double lon)> _anchorsOrFallback(Massif massif) {
  if (massif.anchors.isNotEmpty) {
    return [for (final a in massif.anchors) (a.lat, a.lon)];
  }
  final fallback = _kFallbackMassifCenters[massif.id];
  return fallback != null ? [(fallback.$1, fallback.$2)] : const [];
}

/// Computes an approximate mountain bounding box (`~18 km` margin around
/// anchors) for [massif].
LngLatBounds massifBounds(Massif massif) {
  final pts = _anchorsOrFallback(massif);
  if (pts.isEmpty) {
    return LngLatBounds(
      longitudeWest: 25.3,
      latitudeSouth: 45.3,
      longitudeEast: 25.6,
      latitudeNorth: 45.6,
    );
  }
  var minLat = pts.first.$1;
  var maxLat = pts.first.$1;
  var minLon = pts.first.$2;
  var maxLon = pts.first.$2;
  for (final p in pts.skip(1)) {
    if (p.$1 < minLat) minLat = p.$1;
    if (p.$1 > maxLat) maxLat = p.$1;
    if (p.$2 < minLon) minLon = p.$2;
    if (p.$2 > maxLon) maxLon = p.$2;
  }
  const latPad = 0.16; // ~17.8 km
  const lonPad = 0.22; // ~17.2 km at 45.5°N
  return LngLatBounds(
    longitudeWest: minLon - lonPad,
    latitudeSouth: minLat - latPad,
    longitudeEast: maxLon + lonPad,
    latitudeNorth: maxLat + latPad,
  );
}

/// Resolves which of the 32 Carpathian [massifs] a [trail] belongs to (by
/// location/name tag match first, then nearest anchor within `20 km`).
Massif? resolveMassifForTrail(
  Trail trail, {
  List<Massif> massifs = kDefaultRomanianMassifs,
}) {
  final haystack = stripRomanianDiacritics(
    '${trail.location ?? ''} ${trail.name} ${trail.tags.join(' ')}',
    asciiOnly: false,
  ).toLowerCase();
  for (final m in massifs) {
    final normName = stripRomanianDiacritics(
      m.name,
      asciiOnly: false,
    ).toLowerCase();
    final firstToken = normName.split(RegExp(r'[-\s]+')).first;
    if (normName.isNotEmpty && haystack.contains(normName)) {
      return m;
    }
    if (firstToken.length >= 4 && haystack.contains(firstToken)) {
      return m;
    }
  }

  final lat = trail.lat;
  final lon = trail.lon;
  if (lat == null || lon == null) return null;

  Massif? closest;
  var bestKm = 20.0;
  for (final m in massifs) {
    for (final anchor in _anchorsOrFallback(m)) {
      final d = haversineMeters(lat, lon, anchor.$1, anchor.$2) / 1000.0;
      if (d <= bestKm) {
        bestKm = d;
        closest = m;
      }
    }
  }
  return closest;
}

/// User-configurable layer selection for massif and region offline downloads
/// (`DJ-14`, `CJ-12`), persisted via [SmartOutdoorPrefs].
@immutable
class OfflineDownloadProfile {
  const OfflineDownloadProfile({
    this.includeDem = true,
    this.includePhotos = false,
    this.includeHighlights = true,
  });

  factory OfflineDownloadProfile.fromPrefs(SmartOutdoorPrefs prefs) {
    return OfflineDownloadProfile(
      includeDem: prefs.offlineIncludeDem,
      includePhotos: prefs.offlineIncludePhotos,
      includeHighlights: prefs.offlineIncludeHighlights,
    );
  }

  final bool includeDem;
  final bool includePhotos;
  final bool includeHighlights;

  OfflineDownloadProfile copyWith({
    bool? includeDem,
    bool? includePhotos,
    bool? includeHighlights,
  }) {
    return OfflineDownloadProfile(
      includeDem: includeDem ?? this.includeDem,
      includePhotos: includePhotos ?? this.includePhotos,
      includeHighlights: includeHighlights ?? this.includeHighlights,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OfflineDownloadProfile &&
        other.includeDem == includeDem &&
        other.includePhotos == includePhotos &&
        other.includeHighlights == includeHighlights;
  }

  @override
  int get hashCode =>
      Object.hash(includeDem, includePhotos, includeHighlights);
}

/// Incremental synchronization plan for a massif (`CJ-12`), naming strictly
/// changed trails (`updated > local snapshot`) and outdated vector regions.
@immutable
class MassifDeltaPlan {
  const MassifDeltaPlan({
    required this.massifId,
    required this.changedTrailIds,
    required this.outdatedRegionPaths,
    required this.estimatedDeltaBytes,
  });

  final String massifId;
  final List<String> changedTrailIds;
  final List<String> outdatedRegionPaths;
  final int estimatedDeltaBytes;

  bool get isEmpty => changedTrailIds.isEmpty && outdatedRegionPaths.isEmpty;
  bool get hasChanges => !isEmpty;
}

/// Contract CI-11 estimate for downloading an entire mountain massif offline
/// (vector tiles <= z15 + DEM + GPX/POI trail packs).
@immutable
class MassifPackEstimate {
  const MassifPackEstimate({
    required this.massifName,
    required this.trailCount,
    required this.estimatedTileBytes,
    required this.estimatedDemBytes,
    required this.estimatedGpxBytes,
  });

  final String massifName;
  final int trailCount;
  final int estimatedTileBytes;
  final int estimatedDemBytes;
  final int estimatedGpxBytes;

  int get totalEstimatedBytes =>
      estimatedTileBytes + estimatedDemBytes + estimatedGpxBytes;

  int get totalEstimatedMb => totalEstimatedBytes <= 0
      ? 0
      : (totalEstimatedBytes / (1024 * 1024)).ceil();
}

/// Thrown before downloading any bytes when free storage is below
/// `totalEstimatedBytes * 1.15`.
class InsufficientMassifDiskSpaceException implements Exception {
  const InsufficientMassifDiskSpaceException({
    required this.massifName,
    required this.requiredBytes,
    required this.freeBytes,
    required this.message,
  });

  final String massifName;
  final int requiredBytes;
  final int? freeBytes;
  final String message;

  @override
  String toString() => message;
}

/// Streaming progress snapshot emitted by [MassifOfflinePackService.downloadMassifPack].
@immutable
class MassifDownloadProgress {
  const MassifDownloadProgress({
    required this.massifId,
    required this.massifName,
    required this.completedTrails,
    required this.totalTrails,
    required this.bytesDone,
    required this.totalEstimatedBytes,
    this.isCompleted = false,
    this.isCancelled = false,
    this.highlightsErrorCount = 0,
  });

  final String massifId;
  final String massifName;
  final int completedTrails;
  final int totalTrails;
  final int bytesDone;
  final int totalEstimatedBytes;
  final bool isCompleted;
  final bool isCancelled;
  final int highlightsErrorCount;

  double get fraction {
    if (isCompleted) return 1.0;
    if (totalEstimatedBytes > 0) {
      return (bytesDone / totalEstimatedBytes).clamp(0.0, 1.0);
    }
    if (totalTrails > 0) {
      return (completedTrails / totalTrails).clamp(0.0, 1.0);
    }
    return 0.0;
  }
}

enum NetworkTransportKind {
  wifi,
  cellular,
  offline,
}

enum WifiSavedSyncStatus {
  disabled,
  skippedCellular,
  skippedOffline,
  nothingToSync,
  synced,
}

@immutable
class WifiSavedSyncResult {
  const WifiSavedSyncResult({
    required this.status,
    required this.queuedCount,
  });

  final WifiSavedSyncStatus status;
  final int queuedCount;
}

/// Inspects active OS network interfaces (`en0`/`wlan*`/`wifi*` vs cellular
/// `pdp_ip*`/`rmnet*`/`ccmni*`) without requiring transitive package imports.
Future<NetworkTransportKind> detectCurrentNetworkTransport() async {
  try {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      includeLinkLocal: false,
    );
    var hasCellular = false;
    var hasAny = false;
    for (final iface in interfaces) {
      if (iface.addresses.isEmpty) continue;
      hasAny = true;
      final name = iface.name.toLowerCase();
      if (name == 'en0' ||
          name.startsWith('wlan') ||
          name.startsWith('wifi') ||
          name.startsWith('eth')) {
        return NetworkTransportKind.wifi;
      }
      if (name.startsWith('pdp_ip') ||
          name.startsWith('rmnet') ||
          name.startsWith('ccmni') ||
          name.startsWith('wwan')) {
        hasCellular = true;
      }
    }
    if (hasCellular || hasAny) {
      return NetworkTransportKind.cellular;
    }
  } catch (_) {}
  return NetworkTransportKind.offline;
}

typedef RegionArchiveDownloader =
    Future<void> Function(
      String regionPath, {
      void Function(int received, int total)? onProgress,
      CancelToken? cancelToken,
    });

typedef HighlightsPackDownloader =
    Future<int> Function(List<Trail> trails, {CancelToken? cancelToken});

/// Coordinates 1-tap offline massif pack estimation/downloading (`DI-12`,
/// `CI-11`), configurable layer profiles (`DJ-14`, `CJ-12`), incremental delta
/// synchronization, and Wi-Fi-only Saved trails background synchronization.
class MassifOfflinePackService {
  MassifOfflinePackService({
    required this.trailDownloadService,
    this.tileRepositoryManager,
    SmartOutdoorPrefsStore? prefsStore,
    this.defaultProfile,
    Future<int?> Function()? queryFreeDiskBytes,
    Future<NetworkTransportKind> Function()? detectTransport,
    this.downloadRegionVector,
    this.downloadRegionDem,
    this.downloadHighlights,
  }) : _prefsStore = prefsStore ?? SmartOutdoorPrefsStore(),
       _queryFreeDiskBytes = queryFreeDiskBytes ?? freeDiskSpaceBytes,
       _detectTransport = detectTransport ?? detectCurrentNetworkTransport;

  /// Constructs a [MassifOfflinePackService] wired to Riverpod dependencies
  /// from a [Ref], including sequential highlights warm-up via
  /// [trailHighlightsRepositoryProvider].
  factory MassifOfflinePackService.fromRef(
    Ref ref, {
    TrailDownloadService? trailDownloadService,
    TileRepositoryManager? tileRepositoryManager,
    SmartOutdoorPrefsStore? prefsStore,
    OfflineDownloadProfile? defaultProfile,
    Future<int?> Function()? queryFreeDiskBytes,
    Future<NetworkTransportKind> Function()? detectTransport,
    RegionArchiveDownloader? downloadRegionVector,
    RegionArchiveDownloader? downloadRegionDem,
    HighlightsPackDownloader? downloadHighlights,
  }) {
    final TrailDownloadService resolvedTrailDownloader =
        trailDownloadService ?? ref.read(trailDownloadServiceProvider);
    TileRepositoryManager? resolvedTileManager = tileRepositoryManager;
    if (resolvedTileManager == null) {
      try {
        resolvedTileManager = ref.read(tileRepositoryManagerProvider);
      } catch (_) {}
    }
    SmartOutdoorPrefsStore? resolvedPrefsStore = prefsStore;
    if (resolvedPrefsStore == null) {
      try {
        resolvedPrefsStore = ref.read(smartOutdoorPrefsStoreProvider);
      } catch (_) {}
    }
    HighlightsPackDownloader? resolvedHighlights = downloadHighlights;
    if (resolvedHighlights == null) {
      TrailHighlightsRepository? repo;
      try {
        repo = ref.read(trailHighlightsRepositoryProvider);
      } catch (_) {}
      resolvedHighlights = _highlightsDownloaderFor(repo);
    }
    Future<int?> Function()? resolvedFreeDiskBytes = queryFreeDiskBytes;
    if (resolvedFreeDiskBytes == null) {
      try {
        resolvedFreeDiskBytes = ref.read(massifFreeDiskBytesProvider);
      } catch (_) {}
    }
    return MassifOfflinePackService(
      trailDownloadService: resolvedTrailDownloader,
      tileRepositoryManager: resolvedTileManager,
      prefsStore: resolvedPrefsStore,
      defaultProfile: defaultProfile,
      queryFreeDiskBytes: resolvedFreeDiskBytes,
      detectTransport: detectTransport,
      downloadRegionVector: downloadRegionVector,
      downloadRegionDem: downloadRegionDem,
      downloadHighlights: resolvedHighlights,
    );
  }

  /// Constructs a [MassifOfflinePackService] wired to Riverpod dependencies
  /// from a [WidgetRef], including sequential highlights warm-up via
  /// [trailHighlightsRepositoryProvider].
  factory MassifOfflinePackService.fromWidgetRef(
    WidgetRef ref, {
    TrailDownloadService? trailDownloadService,
    TileRepositoryManager? tileRepositoryManager,
    SmartOutdoorPrefsStore? prefsStore,
    OfflineDownloadProfile? defaultProfile,
    Future<int?> Function()? queryFreeDiskBytes,
    Future<NetworkTransportKind> Function()? detectTransport,
    RegionArchiveDownloader? downloadRegionVector,
    RegionArchiveDownloader? downloadRegionDem,
    HighlightsPackDownloader? downloadHighlights,
  }) {
    final TrailDownloadService resolvedTrailDownloader =
        trailDownloadService ?? ref.read(trailDownloadServiceProvider);
    TileRepositoryManager? resolvedTileManager = tileRepositoryManager;
    if (resolvedTileManager == null) {
      try {
        resolvedTileManager = ref.read(tileRepositoryManagerProvider);
      } catch (_) {}
    }
    SmartOutdoorPrefsStore? resolvedPrefsStore = prefsStore;
    if (resolvedPrefsStore == null) {
      try {
        resolvedPrefsStore = ref.read(smartOutdoorPrefsStoreProvider);
      } catch (_) {}
    }
    HighlightsPackDownloader? resolvedHighlights = downloadHighlights;
    if (resolvedHighlights == null) {
      TrailHighlightsRepository? repo;
      try {
        repo = ref.read(trailHighlightsRepositoryProvider);
      } catch (_) {}
      resolvedHighlights = _highlightsDownloaderFor(repo);
    }
    Future<int?> Function()? resolvedFreeDiskBytes = queryFreeDiskBytes;
    if (resolvedFreeDiskBytes == null) {
      try {
        resolvedFreeDiskBytes = ref.read(massifFreeDiskBytesProvider);
      } catch (_) {}
    }
    return MassifOfflinePackService(
      trailDownloadService: resolvedTrailDownloader,
      tileRepositoryManager: resolvedTileManager,
      prefsStore: resolvedPrefsStore,
      defaultProfile: defaultProfile,
      queryFreeDiskBytes: resolvedFreeDiskBytes,
      detectTransport: detectTransport,
      downloadRegionVector: downloadRegionVector,
      downloadRegionDem: downloadRegionDem,
      downloadHighlights: resolvedHighlights,
    );
  }

  /// Lightweight estimator wired to [NoopTrailDownloadService.instance] so UI
  /// builds can compute pack size/readiness without initializing ObjectBox.
  factory MassifOfflinePackService.estimator(WidgetRef ref) =>
      MassifOfflinePackService.fromWidgetRef(
        ref,
        trailDownloadService: NoopTrailDownloadService.instance,
      );

  static HighlightsPackDownloader? _highlightsDownloaderFor(
    TrailHighlightsRepository? repo,
  ) {
    if (repo == null) return null;
    return (trails, {cancelToken}) async {
      var errorCount = 0;
      for (final trail in trails) {
        if (cancelToken?.isCancelled ?? false) break;
        if (!isLiveSummaryTrailId(trail.id)) continue;
        try {
          await repo.fetchHighlights(trail.id);
        } catch (_) {
          errorCount++;
        }
      }
      return errorCount;
    };
  }

  static const double diskSafetyMultiplier = 1.15;
  static const int _defaultFallbackVectorBytes = 28 * 1024 * 1024;
  static const int _defaultFallbackDemBytes = 18 * 1024 * 1024;
  static const int _baseTrailMetadataAndPoiBytes = 72 * 1024;
  static const int _avgTrailHighlightsBytes = 24 * 1024;
  static const int _avgTrailPhotoBytes = 380 * 1024;

  final TrailDownloadService trailDownloadService;
  final TileRepositoryManager? tileRepositoryManager;
  final SmartOutdoorPrefsStore _prefsStore;
  final OfflineDownloadProfile? defaultProfile;
  final Future<int?> Function() _queryFreeDiskBytes;
  final Future<NetworkTransportKind> Function() _detectTransport;
  final RegionArchiveDownloader? downloadRegionVector;
  final RegionArchiveDownloader? downloadRegionDem;
  final HighlightsPackDownloader? downloadHighlights;

  Future<OfflineDownloadProfile> _resolveProfile(
    OfflineDownloadProfile? explicit,
  ) async {
    if (explicit != null) return explicit;
    if (defaultProfile != null) return defaultProfile!;
    final prefs = await _prefsStore.load();
    return OfflineDownloadProfile.fromPrefs(prefs);
  }

  static int _estimateTrailBytes(
    Trail trail,
    OfflineDownloadProfile profile,
  ) {
    final rawGpx = trail.expand?.gpxData;
    final gpxSize = rawGpx != null
        ? utf8.encode(rawGpx).length
        : ((trail.distance > 0 ? (trail.distance * 3.2).round() : 32 * 1024));
    final photosSize = profile.includePhotos
        ? trail.photos.length * _avgTrailPhotoBytes
        : 0;
    final highlightsSize = profile.includeHighlights
        ? _avgTrailHighlightsBytes
        : 0;
    return _baseTrailMetadataAndPoiBytes +
        gpxSize +
        photosSize +
        highlightsSize;
  }

  /// Pure `disk_space_2` safety-margin check: requires at least `1.15x`
  /// `totalEstimatedBytes` free on disk; fails closed when `freeBytes == null`.
  ///
  /// Delegates to [hasEnoughSpace] with `safetyMultiplier = 1.15` (Contract
  /// CI-11) and `inclusive = true` — intentionally distinct from single-region
  /// archive downloads' `1.75x` strict `>` margin.
  static bool hasEnoughMassifDiskSpace({
    required int? freeBytes,
    required int totalEstimatedBytes,
  }) => hasEnoughSpace(
    freeBytes: freeBytes,
    declaredSizeBytes: totalEstimatedBytes,
    safetyMultiplier: diskSafetyMultiplier,
    inclusive: true,
  );

  /// Filters [trails] belonging to [massif].
  List<Trail> trailsForMassif(
    Massif massif,
    List<Trail> trails, {
    List<Massif> catalog = kDefaultRomanianMassifs,
  }) {
    return trails
        .where(
          (t) =>
              t.id.isNotEmpty &&
              resolveMassifForTrail(t, massifs: catalog)?.id == massif.id,
        )
        .toList(growable: false);
  }

  /// Finds catalog [regions] overlapping [massif]'s mountain bounding box.
  List<RegionEntity> overlappingRegionsForMassif(
    Massif massif,
    List<RegionEntity> regions,
  ) {
    final bounds = massifBounds(massif);
    return regions
        .where(
          (r) => bboxOverlaps(
            minLon: r.minLon,
            minLat: r.minLat,
            maxLon: r.maxLon,
            maxLat: r.maxLat,
            query: bounds,
          ),
        )
        .toList(growable: false);
  }

  /// True when every overlapping region (vector + DEM when [profile.includeDem]
  /// is enabled) and all known trails in [massif] are already saved offline.
  bool isMassifReadyOffline({
    required Massif massif,
    required List<Trail> trails,
    required Set<String> downloadedTrailIds,
    List<RegionEntity> regions = const [],
    OfflineDownloadProfile? profile,
  }) {
    final effectiveProfile =
        profile ?? defaultProfile ?? const OfflineDownloadProfile();
    final massifTrails = trailsForMassif(massif, trails);
    final overlapping = overlappingRegionsForMassif(massif, regions);
    if (massifTrails.isEmpty && overlapping.isEmpty) return false;

    final allTrailsReady = massifTrails.every(
      (t) => downloadedTrailIds.contains(t.id),
    );
    final allRegionsReady = overlapping.every((r) {
      final vectorOk =
          r.vectorUrl == null ||
          r.vectorPackage.target?.status == PackageStatus.downloaded;
      final demOk =
          !effectiveProfile.includeDem ||
          r.demUrl == null ||
          r.demPackage.target?.status == PackageStatus.downloaded;
      return vectorOk && demOk;
    });
    return allTrailsReady && allRegionsReady;
  }

  /// Deterministically computes [MassifPackEstimate] (`CI-11`) for [massif]
  /// under [profile] (`CJ-12`).
  MassifPackEstimate estimateMassifPack({
    required Massif massif,
    required List<Trail> trails,
    List<RegionEntity> regions = const [],
    Set<String> alreadyDownloadedTrailIds = const {},
    OfflineDownloadProfile? profile,
  }) {
    final effectiveProfile =
        profile ?? defaultProfile ?? const OfflineDownloadProfile();
    final massifTrails = trailsForMassif(massif, trails);
    final overlapping = overlappingRegionsForMassif(massif, regions);

    var tileBytes = 0;
    var demBytes = 0;
    if (overlapping.isEmpty) {
      tileBytes = _defaultFallbackVectorBytes;
      demBytes = effectiveProfile.includeDem ? _defaultFallbackDemBytes : 0;
    } else {
      for (final r in overlapping) {
        final vectorDownloaded =
            r.vectorPackage.target?.status == PackageStatus.downloaded;
        if (!vectorDownloaded && r.vectorUrl != null) {
          tileBytes += r.vectorSize ?? _defaultFallbackVectorBytes;
        }
        if (effectiveProfile.includeDem) {
          final demDownloaded =
              r.demPackage.target?.status == PackageStatus.downloaded;
          if (!demDownloaded && r.demUrl != null) {
            demBytes += r.demSize ?? _defaultFallbackDemBytes;
          }
        }
      }
    }

    var gpxBytes = 0;
    for (final trail in massifTrails) {
      if (alreadyDownloadedTrailIds.contains(trail.id)) continue;
      gpxBytes += _estimateTrailBytes(trail, effectiveProfile);
    }

    return MassifPackEstimate(
      massifName: massif.name,
      trailCount: massifTrails.length,
      estimatedTileBytes: tileBytes,
      estimatedDemBytes: demBytes,
      estimatedGpxBytes: gpxBytes,
    );
  }

  /// Computes a [MassifDeltaPlan] identifying strictly trails whose remote
  /// [Trail.updated] timestamp is newer than the local snapshot and overlapping
  /// regions that are outdated (`RegionStatus.updateAvailable` or
  /// `version > lastDownloadedVersion`).
  MassifDeltaPlan computeMassifDeltaPlan({
    required Massif massif,
    required List<Trail> trails,
    Map<String, DateTime> localTrailUpdatedById = const {},
    List<Trail> localTrails = const [],
    List<RegionEntity> regions = const [],
    OfflineDownloadProfile? profile,
    bool includeMissingTrails = false,
  }) {
    final effectiveProfile =
        profile ?? defaultProfile ?? const OfflineDownloadProfile();
    final localUpdated = <String, DateTime>{
      for (final t in localTrails)
        if (t.id.isNotEmpty) t.id: t.updated.toUtc(),
      for (final entry in localTrailUpdatedById.entries)
        entry.key: entry.value.toUtc(),
    };

    final massifTrails = trailsForMassif(massif, trails);
    final changedTrailIds = <String>[];
    var deltaBytes = 0;

    for (final trail in massifTrails) {
      final localTime = localUpdated[trail.id];
      final isChanged = localTime == null
          ? includeMissingTrails
          : trail.updated.toUtc().isAfter(localTime);
      if (isChanged) {
        changedTrailIds.add(trail.id);
        deltaBytes += _estimateTrailBytes(trail, effectiveProfile);
      }
    }

    final overlapping = overlappingRegionsForMassif(massif, regions);
    final outdatedRegionPaths = <String>[];
    for (final region in overlapping) {
      if (isRegionOutdated(region)) {
        outdatedRegionPaths.add(region.path);
        deltaBytes += region.vectorSize ?? _defaultFallbackVectorBytes;
      }
    }

    return MassifDeltaPlan(
      massifId: massif.id,
      changedTrailIds: List<String>.unmodifiable(changedTrailIds),
      outdatedRegionPaths: List<String>.unmodifiable(outdatedRegionPaths),
      estimatedDeltaBytes: deltaBytes,
    );
  }

  /// Incrementally re-downloads strictly the trails and vector regions named
  /// by [computeMassifDeltaPlan], enforcing the `1.15x` free-disk guard.
  Future<MassifDeltaPlan> syncMassifDelta({
    required Massif massif,
    required List<Trail> trails,
    Map<String, DateTime> localTrailUpdatedById = const {},
    List<Trail> localTrails = const [],
    List<RegionEntity> regions = const [],
    OfflineDownloadProfile? profile,
    CancelToken? cancelToken,
    String? savedByUserId,
    bool includeMissingTrails = false,
    void Function(MassifDownloadProgress progress)? onProgress,
  }) async {
    final effectiveProfile = await _resolveProfile(profile);
    final plan = computeMassifDeltaPlan(
      massif: massif,
      trails: trails,
      localTrailUpdatedById: localTrailUpdatedById,
      localTrails: localTrails,
      regions: regions,
      profile: effectiveProfile,
      includeMissingTrails: includeMissingTrails,
    );
    if (plan.isEmpty) return plan;

    final freeBytes = await _queryFreeDiskBytes();
    final requiredBytes = (plan.estimatedDeltaBytes * diskSafetyMultiplier)
        .ceil();
    if (!hasEnoughMassifDiskSpace(
      freeBytes: freeBytes,
      totalEstimatedBytes: plan.estimatedDeltaBytes,
    )) {
      final reqMb = (requiredBytes / (1024 * 1024)).ceil();
      final availMb = freeBytes == null
          ? 0
          : (freeBytes / (1024 * 1024)).floor();
      throw InsufficientMassifDiskSpaceException(
        massifName: massif.name,
        requiredBytes: requiredBytes,
        freeBytes: freeBytes,
        message:
            'Nu e destul spațiu liber pe telefon pentru actualizarea masivului '
            '${massif.name} (necesar ~$reqMb MB cu rezerva de siguranță 15%, '
            'disponibil $availMb MB).',
      );
    }

    final sharedToken = cancelToken ?? CancelToken();
    final changedIdSet = plan.changedTrailIds.toSet();
    final changedTrails = trailsForMassif(massif, trails)
        .where((t) => changedIdSet.contains(t.id))
        .toList(growable: false);
    final regionByPath = {for (final r in regions) r.path: r};
    var bytesDone = 0;

    final vectorDownloader =
        downloadRegionVector ?? tileRepositoryManager?.startVectorDownload;
    for (final regionPath in plan.outdatedRegionPaths) {
      if (sharedToken.isCancelled) break;
      final region = regionByPath[regionPath];
      if (vectorDownloader != null &&
          (downloadRegionVector != null || region?.vectorUrl != null)) {
        await vectorDownloader(regionPath, cancelToken: sharedToken);
        if (sharedToken.isCancelled) break;
        bytesDone += region?.vectorSize ?? _defaultFallbackVectorBytes;
        onProgress?.call(
          MassifDownloadProgress(
            massifId: massif.id,
            massifName: massif.name,
            completedTrails: 0,
            totalTrails: changedTrails.length,
            bytesDone: bytesDone.clamp(0, plan.estimatedDeltaBytes),
            totalEstimatedBytes: plan.estimatedDeltaBytes,
          ),
        );
      }
    }

    if (changedTrails.isNotEmpty && !sharedToken.isCancelled) {
      await trailDownloadService.downloadBatch(
        changedTrails,
        maxConcurrent: 3,
        cancelToken: sharedToken,
        savedByUserId: savedByUserId,
        includePhotos: effectiveProfile.includePhotos,
        onTrailCompleted: (completed, total, trail) {
          bytesDone += _estimateTrailBytes(trail, effectiveProfile);
          onProgress?.call(
            MassifDownloadProgress(
              massifId: massif.id,
              massifName: massif.name,
              completedTrails: completed,
              totalTrails: total,
              bytesDone: bytesDone.clamp(0, plan.estimatedDeltaBytes),
              totalEstimatedBytes: plan.estimatedDeltaBytes,
            ),
          );
        },
      );
      if (effectiveProfile.includeHighlights &&
          downloadHighlights != null &&
          !sharedToken.isCancelled) {
        await downloadHighlights!(changedTrails, cancelToken: sharedToken);
      }
    }

    onProgress?.call(
      MassifDownloadProgress(
        massifId: massif.id,
        massifName: massif.name,
        completedTrails: changedTrails.length,
        totalTrails: changedTrails.length,
        bytesDone: plan.estimatedDeltaBytes,
        totalEstimatedBytes: plan.estimatedDeltaBytes,
        isCompleted: !sharedToken.isCancelled,
        isCancelled: sharedToken.isCancelled,
      ),
    );

    return plan;
  }

  /// Downloads the complete massif pack (overlapping vector + optional DEM
  /// archives and missing trails up to 3 concurrently), honoring [profile] (or
  /// [SmartOutdoorPrefs] defaults) and verifying `1.15x` free disk space
  /// before transferring a single byte.
  Stream<MassifDownloadProgress> downloadMassifPack({
    required Massif massif,
    required List<Trail> trails,
    List<RegionEntity> regions = const [],
    Set<String> alreadyDownloadedTrailIds = const {},
    OfflineDownloadProfile? profile,
    CancelToken? cancelToken,
    String? savedByUserId,
  }) {
    final sharedToken = cancelToken ?? CancelToken();
    final controller = StreamController<MassifDownloadProgress>();

    controller.onListen = () {
      unawaited(() async {
        try {
          final effectiveProfile = await _resolveProfile(profile);
          final estimate = estimateMassifPack(
            massif: massif,
            trails: trails,
            regions: regions,
            alreadyDownloadedTrailIds: alreadyDownloadedTrailIds,
            profile: effectiveProfile,
          );

          final freeBytes = await _queryFreeDiskBytes();
          final requiredBytes =
              (estimate.totalEstimatedBytes * diskSafetyMultiplier).ceil();
          if (!hasEnoughMassifDiskSpace(
            freeBytes: freeBytes,
            totalEstimatedBytes: estimate.totalEstimatedBytes,
          )) {
            final reqMb = (requiredBytes / (1024 * 1024)).ceil();
            final availMb = freeBytes == null
                ? 0
                : (freeBytes / (1024 * 1024)).floor();
            throw InsufficientMassifDiskSpaceException(
              massifName: massif.name,
              requiredBytes: requiredBytes,
              freeBytes: freeBytes,
              message:
                  'Nu e destul spațiu liber pe telefon pentru masivul ${massif.name} '
                  '(necesar ~$reqMb MB cu rezerva de siguranță 15%, disponibil $availMb MB).',
            );
          }

          final missingTrails = trailsForMassif(massif, trails)
              .where((t) => !alreadyDownloadedTrailIds.contains(t.id))
              .toList(growable: false);
          final overlapping = overlappingRegionsForMassif(massif, regions);

          var bytesDone = 0;
          final vectorDownloader =
              downloadRegionVector ?? tileRepositoryManager?.startVectorDownload;
          final demDownloader =
              downloadRegionDem ?? tileRepositoryManager?.startDemDownload;

          final perTrailBytes = missingTrails.isEmpty
              ? 0
              : (estimate.estimatedGpxBytes / missingTrails.length).round();

          void emitProgress({
            int completedTrails = 0,
            bool isCompleted = false,
            bool isCancelled = false,
            int? overrideBytesDone,
            int highlightsErrorCount = 0,
          }) {
            if (controller.isClosed) return;
            final effectiveBytes = (overrideBytesDone ?? bytesDone).clamp(
              0,
              estimate.totalEstimatedBytes,
            );
            controller.add(
              MassifDownloadProgress(
                massifId: massif.id,
                massifName: massif.name,
                completedTrails: completedTrails,
                totalTrails: missingTrails.length,
                bytesDone: effectiveBytes,
                totalEstimatedBytes: estimate.totalEstimatedBytes,
                isCompleted: isCompleted,
                isCancelled: isCancelled,
                highlightsErrorCount: highlightsErrorCount,
              ),
            );
          }

          Future<bool> downloadArchiveWithProgress({
            required RegionArchiveDownloader downloader,
            required String regionPath,
            required int expectedBytes,
          }) async {
            final baseBytes = bytesDone;
            var lastEmitted = 0;
            await downloader(
              regionPath,
              cancelToken: sharedToken,
              onProgress: (received, total) {
                if (sharedToken.isCancelled || controller.isClosed) return;
                final scaled = total > 0
                    ? (expectedBytes * (received / total).clamp(0.0, 1.0))
                          .round()
                    : received.clamp(0, expectedBytes);
                if (scaled > lastEmitted) {
                  lastEmitted = scaled;
                  emitProgress(overrideBytesDone: baseBytes + lastEmitted);
                }
              },
            );
            if (sharedToken.isCancelled) {
              bytesDone = baseBytes + lastEmitted;
              return false;
            }
            bytesDone = baseBytes + expectedBytes;
            if (expectedBytes > lastEmitted) {
              emitProgress();
            }
            return true;
          }

          try {
            emitProgress();

            for (final region in overlapping) {
              if (sharedToken.isCancelled) {
                emitProgress(isCancelled: true);
                return;
              }
              final vectorDone =
                  region.vectorPackage.target?.status ==
                  PackageStatus.downloaded;
              if (!vectorDone &&
                  region.vectorUrl != null &&
                  vectorDownloader != null) {
                final ok = await downloadArchiveWithProgress(
                  downloader: vectorDownloader,
                  regionPath: region.path,
                  expectedBytes:
                      region.vectorSize ?? _defaultFallbackVectorBytes,
                );
                if (!ok) {
                  emitProgress(isCancelled: true);
                  return;
                }
              }
              if (sharedToken.isCancelled) {
                emitProgress(isCancelled: true);
                return;
              }
              final demDone =
                  region.demPackage.target?.status == PackageStatus.downloaded;
              if (effectiveProfile.includeDem &&
                  !demDone &&
                  region.demUrl != null &&
                  demDownloader != null) {
                final ok = await downloadArchiveWithProgress(
                  downloader: demDownloader,
                  regionPath: region.path,
                  expectedBytes: region.demSize ?? _defaultFallbackDemBytes,
                );
                if (!ok) {
                  emitProgress(isCancelled: true);
                  return;
                }
              }
            }

            if (missingTrails.isEmpty) {
              emitProgress(
                isCompleted: !sharedToken.isCancelled,
                isCancelled: sharedToken.isCancelled,
                overrideBytesDone: sharedToken.isCancelled
                    ? bytesDone
                    : estimate.totalEstimatedBytes,
              );
              return;
            }

            await trailDownloadService.downloadBatch(
              missingTrails,
              maxConcurrent: 3,
              cancelToken: sharedToken,
              savedByUserId: savedByUserId,
              includePhotos: effectiveProfile.includePhotos,
              onTrailCompleted: (completed, total, _) {
                bytesDone += perTrailBytes;
                emitProgress(completedTrails: completed);
              },
            );
            var highlightsErrorCount = 0;
            if (effectiveProfile.includeHighlights &&
                downloadHighlights != null &&
                !sharedToken.isCancelled) {
              highlightsErrorCount = await downloadHighlights!(
                missingTrails,
                cancelToken: sharedToken,
              );
            }
            emitProgress(
              completedTrails: missingTrails.length,
              isCompleted: !sharedToken.isCancelled,
              isCancelled: sharedToken.isCancelled,
              overrideBytesDone: sharedToken.isCancelled
                  ? bytesDone
                  : estimate.totalEstimatedBytes,
              highlightsErrorCount: highlightsErrorCount,
            );
          } on DioException catch (e) {
            if (CancelToken.isCancel(e)) {
              emitProgress(isCancelled: true);
            } else if (!controller.isClosed) {
              controller.addError(e);
            }
          }
        } catch (e, st) {
          if (!controller.isClosed) {
            controller.addError(e, st);
          }
        } finally {
          if (!controller.isClosed) {
            await controller.close();
          }
        }
      }());
    };

    return controller.stream;
  }

  /// Synchronizes Saved/Favorite trails in the background strictly over Wi-Fi
  /// (`DI-12`), skipping cellular/offline links and capping concurrency to `3`.
  Future<WifiSavedSyncResult> syncSavedTrailsOnWifi({
    required SmartOutdoorPrefs prefs,
    required List<Trail> savedTrails,
    required Set<String> downloadedTrailIds,
    CancelToken? cancelToken,
    String? savedByUserId,
    int maxConcurrent = 3,
  }) async {
    if (!prefs.wifiAutoDownloadSaved) {
      return const WifiSavedSyncResult(
        status: WifiSavedSyncStatus.disabled,
        queuedCount: 0,
      );
    }

    final transport = await _detectTransport();
    if (transport == NetworkTransportKind.cellular) {
      return const WifiSavedSyncResult(
        status: WifiSavedSyncStatus.skippedCellular,
        queuedCount: 0,
      );
    }
    if (transport == NetworkTransportKind.offline) {
      return const WifiSavedSyncResult(
        status: WifiSavedSyncStatus.skippedOffline,
        queuedCount: 0,
      );
    }

    final missing = savedTrails
        .where((t) => t.id.isNotEmpty && !downloadedTrailIds.contains(t.id))
        .toList(growable: false);
    if (missing.isEmpty) {
      return const WifiSavedSyncResult(
        status: WifiSavedSyncStatus.nothingToSync,
        queuedCount: 0,
      );
    }

    await trailDownloadService.downloadBatch(
      missing,
      maxConcurrent: maxConcurrent,
      cancelToken: cancelToken,
      savedByUserId: savedByUserId,
    );

    return WifiSavedSyncResult(
      status: WifiSavedSyncStatus.synced,
      queuedCount: missing.length,
    );
  }
}

/// Pure placeholder downloader used only for synchronous size estimation in UI
/// builds so estimation never touches ObjectBox when uninitialized in tests.
class NoopTrailDownloadService implements TrailDownloadService {
  const NoopTrailDownloadService._();
  static const NoopTrailDownloadService instance = NoopTrailDownloadService._();

  @override
  Future<void> downloadTrail(
    Trail trail, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
    List<Subcategory> subcategories = const [],
    String? savedByUserId,
    bool includePhotos = true,
  }) async {}
}

/// Bounded memoization cache for massif pack estimates and offline-readiness
/// flags (`MAP-04` / `TRAIL-14`).
///
/// Pre-indexes trails by massif once per `(trails, catalog)` change so UI
/// rebuilds (search keystrokes, progress ticks) never rescan all trails per
/// visible massif card. Strictly capped at [maxEntries] (default 64) and
/// automatically invalidated whenever any input changes.
class MassifPackEstimateCache {
  MassifPackEstimateCache({this.maxEntries = 64});

  final int maxEntries;

  List<Trail>? _indexedTrails;
  List<Massif>? _indexedCatalog;
  Map<String, List<Trail>> _trailsByMassif = const <String, List<Trail>>{};

  List<RegionEntity>? _cachedRegions;
  Set<String>? _cachedDownloadedIds;
  OfflineDownloadProfile? _cachedProfile;
  final Map<String, ({MassifPackEstimate estimate, bool isReady})> _entries =
      <String, ({MassifPackEstimate estimate, bool isReady})>{};

  void clear() {
    _indexedTrails = null;
    _indexedCatalog = null;
    _trailsByMassif = const <String, List<Trail>>{};
    _cachedRegions = null;
    _cachedDownloadedIds = null;
    _cachedProfile = null;
    _entries.clear();
  }

  ({MassifPackEstimate estimate, bool isReady}) evaluate({
    required Massif massif,
    required List<Trail> trails,
    List<RegionEntity> regions = const <RegionEntity>[],
    Set<String> downloadedTrailIds = const <String>{},
    OfflineDownloadProfile profile = const OfflineDownloadProfile(),
    List<Massif> catalog = kDefaultRomanianMassifs,
  }) {
    final trailsChanged =
        !identical(_indexedTrails, trails) ||
        !identical(_indexedCatalog, catalog);
    if (trailsChanged) {
      final byMassif = <String, List<Trail>>{};
      for (final t in trails) {
        if (t.id.isEmpty) continue;
        final resolved = resolveMassifForTrail(t, massifs: catalog);
        if (resolved == null) continue;
        (byMassif[resolved.id] ??= <Trail>[]).add(t);
      }
      _indexedTrails = trails;
      _indexedCatalog = catalog;
      _trailsByMassif = byMassif;
      _entries.clear();
    }

    if (!identical(_cachedRegions, regions) ||
        !identical(_cachedDownloadedIds, downloadedTrailIds) ||
        _cachedProfile != profile) {
      _cachedRegions = regions;
      _cachedDownloadedIds = downloadedTrailIds;
      _cachedProfile = profile;
      _entries.clear();
    }

    final existing = _entries[massif.id];
    if (existing != null) return existing;

    final massifTrails = _trailsByMassif[massif.id] ?? const <Trail>[];
    final bounds = massifBounds(massif);
    final overlapping = <RegionEntity>[
      for (final r in regions)
        if (bboxOverlaps(
          minLon: r.minLon,
          minLat: r.minLat,
          maxLon: r.maxLon,
          maxLat: r.maxLat,
          query: bounds,
        ))
          r,
    ];

    var tileBytes = 0;
    var demBytes = 0;
    if (overlapping.isEmpty) {
      tileBytes = MassifOfflinePackService._defaultFallbackVectorBytes;
      demBytes = profile.includeDem
          ? MassifOfflinePackService._defaultFallbackDemBytes
          : 0;
    } else {
      for (final r in overlapping) {
        final vectorDownloaded =
            r.vectorPackage.target?.status == PackageStatus.downloaded;
        if (!vectorDownloaded && r.vectorUrl != null) {
          tileBytes +=
              r.vectorSize ??
              MassifOfflinePackService._defaultFallbackVectorBytes;
        }
        if (profile.includeDem) {
          final demDownloaded =
              r.demPackage.target?.status == PackageStatus.downloaded;
          if (!demDownloaded && r.demUrl != null) {
            demBytes +=
                r.demSize ?? MassifOfflinePackService._defaultFallbackDemBytes;
          }
        }
      }
    }

    var gpxBytes = 0;
    var allTrailsReady = true;
    for (final trail in massifTrails) {
      if (downloadedTrailIds.contains(trail.id)) continue;
      allTrailsReady = false;
      gpxBytes += MassifOfflinePackService._estimateTrailBytes(trail, profile);
    }

    final isReady =
        (massifTrails.isNotEmpty || overlapping.isNotEmpty) &&
        allTrailsReady &&
        overlapping.every((r) {
          final vectorOk =
              r.vectorUrl == null ||
              r.vectorPackage.target?.status == PackageStatus.downloaded;
          final demOk =
              !profile.includeDem ||
              r.demUrl == null ||
              r.demPackage.target?.status == PackageStatus.downloaded;
          return vectorOk && demOk;
        });

    final result = (
      estimate: MassifPackEstimate(
        massifName: massif.name,
        trailCount: massifTrails.length,
        estimatedTileBytes: tileBytes,
        estimatedDemBytes: demBytes,
        estimatedGpxBytes: gpxBytes,
      ),
      isReady: isReady,
    );

    if (_entries.length >= maxEntries && _entries.isNotEmpty) {
      _entries.remove(_entries.keys.first);
    }
    _entries[massif.id] = result;
    return result;
  }
}

/// Shared UI orchestration for 1-tap massif pack downloads (used by both
/// `SettingsOfflineRegionsScreen` and `TrailGettingThereCard`).
Future<void> runMassifPackDownload({
  required WidgetRef ref,
  required Massif massif,
  required List<Trail> trails,
  required List<RegionEntity> regions,
  required Set<String> downloadedIds,
  required CancelToken cancelToken,
  required bool Function() isMounted,
  required void Function(MassifDownloadProgress progress) onProgress,
  OfflineDownloadProfile? profile,
  void Function(String message)? onInsufficientDiskSpace,
  void Function(Object error)? onError,
}) async {
  try {
    final trailDownloader = ref.read(trailDownloadServiceProvider);
    TileRepositoryManager? tileManager;
    try {
      tileManager = ref.read(tileRepositoryManagerProvider);
    } catch (_) {}
    String? userId;
    try {
      userId = ref.read(authProvider).value?.id;
    } catch (_) {}

    final service = MassifOfflinePackService.fromWidgetRef(
      ref,
      trailDownloadService: trailDownloader,
      tileRepositoryManager: tileManager,
    );
    await for (final progress in service.downloadMassifPack(
      massif: massif,
      trails: trails,
      regions: regions,
      alreadyDownloadedTrailIds: downloadedIds,
      profile: profile,
      cancelToken: cancelToken,
      savedByUserId: userId,
    )) {
      if (!isMounted()) return;
      onProgress(progress);
    }
    if (isMounted()) {
      try {
        ref.invalidate(trailLibraryProvider);
        ref.invalidate(regionListNotifierProvider);
      } catch (_) {}
    }
  } on InsufficientMassifDiskSpaceException catch (e) {
    if (isMounted()) {
      onInsufficientDiskSpace?.call(e.message);
    }
  } catch (e) {
    if (isMounted()) {
      onError?.call(e);
    }
  }
}

/// Injectable free-disk-space probe used by [MassifOfflinePackService.fromRef]
/// and [MassifOfflinePackService.fromWidgetRef] (overridable in tests).
final massifFreeDiskBytesProvider = Provider<Future<int?> Function()>(
  (_) => freeDiskSpaceBytes,
);

/// Dedicated `background_downloader` task group for massif offline pack archive
/// transfers so callbacks and OS tracking never collide with photo uploads.
const String kMassifPackDownloadGroup = 'hiiko_massif_packs';

/// Injectable boundary over `background_downloader`'s [FileDownloader] for
/// massif pack region archives (S0-9), enabling downloads to survive leaving
/// `SettingsOfflineRegionsScreen` and app backgrounding.
abstract interface class BackgroundMassifDownloadGateway {
  Future<void> ensureStarted();

  Future<TaskStatusUpdate> downloadArchive(
    DownloadTask task, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  });

  Future<bool> cancelTaskWithId(String taskId);
}

/// Real [BackgroundMassifDownloadGateway] backed by `background_downloader`'s
/// [FileDownloader] singleton (`URLSession` on iOS, `WorkManager` on Android).
class FileDownloaderMassifGateway implements BackgroundMassifDownloadGateway {
  FileDownloaderMassifGateway({FileDownloader? downloader})
    : _downloader = downloader ?? FileDownloader();

  final FileDownloader _downloader;
  Future<void>? _startFuture;

  @override
  Future<void> ensureStarted() {
    return _startFuture ??= _downloader
        .start(
          doTrackTasks: true,
          doRescheduleKilledTasks: true,
          autoCleanDatabase: true,
        )
        .catchError((Object e, StackTrace st) {
          _startFuture = null;
          Error.throwWithStackTrace(e, st);
        });
  }

  @override
  Future<TaskStatusUpdate> downloadArchive(
    DownloadTask task, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    await ensureStarted();
    if (cancelToken?.isCancelled ?? false) {
      return TaskStatusUpdate(task, TaskStatus.canceled);
    }
    if (cancelToken != null) {
      unawaited(
        cancelToken.whenCancel.then((_) => cancelTaskWithId(task.taskId)),
      );
    }
    return _downloader.download(
      task,
      onProgress: (p) {
        if (p >= 0.0 && p <= 1.0) {
          onProgress?.call(p);
        }
      },
    );
  }

  @override
  Future<bool> cancelTaskWithId(String taskId) {
    return _downloader.cancelTaskWithId(taskId);
  }
}

/// Provides the OS background download gateway on iOS and Android runtimes.
/// Returns `null` on desktop/test hosts unless overridden in tests.
final backgroundMassifDownloadGatewayProvider =
    Provider<BackgroundMassifDownloadGateway?>((ref) {
      if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
      if (Platform.isIOS || Platform.isAndroid) {
        return FileDownloaderMassifGateway();
      }
      return null;
    });

/// Builds a [DownloadTask] targeting `/regions/<path>/download[-dem]` into the
/// region's `.part` path under `BaseDirectory.applicationDocuments`.
DownloadTask buildMassifRegionDownloadTask({
  required String apiBaseUrl,
  required String regionPath,
  required bool dem,
  required String displayName,
}) {
  final safePath = assertValidRegionPath(regionPath);
  final trimmedBase = apiBaseUrl.endsWith('/')
      ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
      : apiBaseUrl;
  final endpoint = dem
      ? '/regions/$safePath/download-dem'
      : '/regions/$safePath/download';
  final filename = dem ? 'dem.pmtiles.part' : 'vector.pmtiles.part';
  return DownloadTask(
    taskId: 'massif_${safePath}_${dem ? 'dem' : 'vector'}',
    url: '$trimmedBase$endpoint',
    directory: p.join('regions', safePath),
    filename: filename,
    baseDirectory: BaseDirectory.applicationDocuments,
    group: kMassifPackDownloadGroup,
    updates: Updates.statusAndProgress,
    allowPause: true,
    retries: 2,
    displayName: displayName,
  );
}

/// Lifecycle state of an active or recently failed background massif download.
enum MassifDownloadStatus { downloading, completed, failed, cancelled }

/// Immutable state tracked by [massifPackDownloadsProvider] per massif id.
@immutable
class MassifDownloadTaskState {
  const MassifDownloadTaskState({
    required this.massif,
    required this.progress,
    required this.status,
    this.errorMessage,
    this.isInsufficientDiskSpace = false,
  });

  final Massif massif;
  final MassifDownloadProgress progress;
  final MassifDownloadStatus status;
  final String? errorMessage;
  final bool isInsufficientDiskSpace;

  bool get isActive => status == MassifDownloadStatus.downloading;

  MassifDownloadTaskState copyWith({
    MassifDownloadProgress? progress,
    MassifDownloadStatus? status,
    String? errorMessage,
    bool? isInsufficientDiskSpace,
  }) {
    return MassifDownloadTaskState(
      massif: massif,
      progress: progress ?? this.progress,
      status: status ?? this.status,
      errorMessage: errorMessage ?? this.errorMessage,
      isInsufficientDiskSpace:
          isInsufficientDiskSpace ?? this.isInsufficientDiskSpace,
    );
  }
}

class _MassifDownloadRequest {
  const _MassifDownloadRequest({
    required this.massif,
    required this.trails,
    required this.regions,
    required this.downloadedIds,
    required this.profile,
  });

  final Massif massif;
  final List<Trail> trails;
  final List<RegionEntity> regions;
  final Set<String> downloadedIds;
  final OfflineDownloadProfile? profile;
}

/// KeepAlive Riverpod controller owning massif pack downloads (S0-9) so
/// navigating away from `SettingsOfflineRegionsScreen` never cancels transfers
/// and progress remains observable in Eu (`OfflineDownloadProgressBanner`) and
/// on returning to Offline Maps.
final massifPackDownloadsProvider =
    NotifierProvider<
      MassifPackDownloadController,
      Map<String, MassifDownloadTaskState>
    >(MassifPackDownloadController.new);

class MassifPackDownloadController
    extends Notifier<Map<String, MassifDownloadTaskState>> {
  final Map<String, CancelToken> _cancelTokens = <String, CancelToken>{};
  final Map<String, _MassifDownloadRequest> _lastRequests =
      <String, _MassifDownloadRequest>{};

  @override
  Map<String, MassifDownloadTaskState> build() {
    ref.onDispose(() {
      for (final token in _cancelTokens.values) {
        if (!token.isCancelled) token.cancel('provider_disposed');
      }
      _cancelTokens.clear();
    });
    return const <String, MassifDownloadTaskState>{};
  }

  /// Starts (or joins an already active) background massif download. Survives
  /// widget disposal because the token and task lifecycle live on this
  /// keepAlive controller and delegate region archives to
  /// [backgroundMassifDownloadGatewayProvider] (`background_downloader`).
  Future<void> startDownload({
    required Massif massif,
    required List<Trail> trails,
    required List<RegionEntity> regions,
    required Set<String> downloadedIds,
    OfflineDownloadProfile? profile,
  }) async {
    if (_cancelTokens.containsKey(massif.id)) return;

    final request = _MassifDownloadRequest(
      massif: massif,
      trails: trails,
      regions: regions,
      downloadedIds: downloadedIds,
      profile: profile,
    );
    _lastRequests[massif.id] = request;

    final token = CancelToken();
    _cancelTokens[massif.id] = token;

    final initialProgress = MassifDownloadProgress(
      massifId: massif.id,
      massifName: massif.name,
      completedTrails: 0,
      totalTrails: 0,
      bytesDone: 0,
      totalEstimatedBytes: 0,
    );
    state = {
      ...state,
      massif.id: MassifDownloadTaskState(
        massif: massif,
        progress: initialProgress,
        status: MassifDownloadStatus.downloading,
      ),
    };

    try {
      final trailDownloader = ref.read(trailDownloadServiceProvider);
      TileRepositoryManager? tileManager;
      try {
        tileManager = ref.read(tileRepositoryManagerProvider);
      } catch (_) {}
      String? userId;
      try {
        userId = ref.read(authProvider).value?.id;
      } catch (_) {}

      final gateway = ref.read(backgroundMassifDownloadGatewayProvider);
      RegionArchiveDownloader? bgVectorDownloader;
      RegionArchiveDownloader? bgDemDownloader;
      if (gateway != null) {
        final apiBaseUrl = _resolveApiBaseUrl();
        if (apiBaseUrl != null) {
          bgVectorDownloader = _buildBackgroundRegionDownloader(
            gateway: gateway,
            apiBaseUrl: apiBaseUrl,
            regions: regions,
            dem: false,
          );
          bgDemDownloader = _buildBackgroundRegionDownloader(
            gateway: gateway,
            apiBaseUrl: apiBaseUrl,
            regions: regions,
            dem: true,
          );
        }
      }

      final service = MassifOfflinePackService.fromRef(
        ref,
        trailDownloadService: trailDownloader,
        tileRepositoryManager: tileManager,
        downloadRegionVector: bgVectorDownloader,
        downloadRegionDem: bgDemDownloader,
      );

      MassifDownloadProgress? lastProgress;
      await for (final progress in service.downloadMassifPack(
        massif: massif,
        trails: trails,
        regions: regions,
        alreadyDownloadedTrailIds: downloadedIds,
        profile: profile,
        cancelToken: token,
        savedByUserId: userId,
      )) {
        if (!ref.mounted) return;
        lastProgress = progress;
        if (progress.isCancelled) {
          _removeEntry(massif.id);
          return;
        }
        state = {
          ...state,
          massif.id: MassifDownloadTaskState(
            massif: massif,
            progress: progress,
            status: progress.isCompleted
                ? MassifDownloadStatus.completed
                : MassifDownloadStatus.downloading,
          ),
        };
      }

      if (!ref.mounted) return;
      if (lastProgress?.isCancelled == true || token.isCancelled) {
        _removeEntry(massif.id);
        return;
      }

      try {
        ref.invalidate(trailLibraryProvider);
        ref.invalidate(regionListNotifierProvider);
      } catch (_) {}
      _removeEntry(massif.id);
    } on InsufficientMassifDiskSpaceException catch (e) {
      if (!ref.mounted) return;
      final current = state[massif.id];
      state = {
        ...state,
        massif.id: MassifDownloadTaskState(
          massif: massif,
          progress: current?.progress ?? initialProgress,
          status: MassifDownloadStatus.failed,
          errorMessage: e.message,
          isInsufficientDiskSpace: true,
        ),
      };
    } catch (e) {
      if (!ref.mounted) return;
      if (token.isCancelled) {
        _removeEntry(massif.id);
        return;
      }
      final current = state[massif.id];
      state = {
        ...state,
        massif.id: MassifDownloadTaskState(
          massif: massif,
          progress: current?.progress ?? initialProgress,
          status: MassifDownloadStatus.failed,
          errorMessage: e.toString(),
        ),
      };
    } finally {
      if (identical(_cancelTokens[massif.id], token)) {
        _cancelTokens.remove(massif.id);
      }
    }
  }

  /// Explicitly cancels an in-flight massif download (user-initiated).
  void cancelDownload(String massifId) {
    final token = _cancelTokens.remove(massifId);
    if (token != null && !token.isCancelled) {
      token.cancel('user cancelled');
    }
    _removeEntry(massifId);
  }

  /// Retries a failed massif download using its stored request parameters.
  Future<void> retryDownload(String massifId) async {
    final req = _lastRequests[massifId];
    if (req == null) return;
    _removeEntry(massifId);
    await startDownload(
      massif: req.massif,
      trails: req.trails,
      regions: req.regions,
      downloadedIds: req.downloadedIds,
      profile: req.profile,
    );
  }

  /// Dismisses a failed or completed entry from the active banner state.
  void dismiss(String massifId) {
    final entry = state[massifId];
    if (entry == null || entry.isActive) return;
    _removeEntry(massifId);
  }

  void _removeEntry(String massifId) {
    if (!state.containsKey(massifId)) return;
    final next = Map<String, MassifDownloadTaskState>.from(state)
      ..remove(massifId);
    state = next;
  }

  String? _resolveApiBaseUrl() {
    try {
      final base = ref.read(apiProvider).options.baseUrl.trim();
      return base.isEmpty ? null : base;
    } catch (_) {
      return null;
    }
  }

  RegionArchiveDownloader _buildBackgroundRegionDownloader({
    required BackgroundMassifDownloadGateway gateway,
    required String apiBaseUrl,
    required List<RegionEntity> regions,
    required bool dem,
  }) {
    final regionByPath = <String, RegionEntity>{
      for (final r in regions) r.path: r,
    };
    return (
      String regionPath, {
      void Function(int received, int total)? onProgress,
      CancelToken? cancelToken,
    }) async {
      final region = regionByPath[regionPath];
      final expectedBytes = dem
          ? (region?.demSize ?? MassifOfflinePackService._defaultFallbackDemBytes)
          : (region?.vectorSize ??
                MassifOfflinePackService._defaultFallbackVectorBytes);
      final task = buildMassifRegionDownloadTask(
        apiBaseUrl: apiBaseUrl,
        regionPath: regionPath,
        dem: dem,
        displayName: region?.name ?? regionPath,
      );

      final update = await gateway.downloadArchive(
        task,
        cancelToken: cancelToken,
        onProgress: (fraction) {
          final clamped = fraction.clamp(0.0, 1.0);
          onProgress?.call((expectedBytes * clamped).round(), expectedBytes);
        },
      );

      if (update.status == TaskStatus.canceled ||
          (cancelToken?.isCancelled ?? false)) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: task.url),
          reason: 'cancelled',
        );
      }
      if (update.status != TaskStatus.complete) {
        throw StateError(
          update.exception?.description ??
              'Background download failed (${update.status.name})',
        );
      }

      onProgress?.call(expectedBytes, expectedBytes);
      await _promoteDownloadedArchiveBestEffort(regionPath, dem: dem);
    };
  }

  Future<void> _promoteDownloadedArchiveBestEffort(
    String regionPath, {
    required bool dem,
  }) async {
    final Store liveStore;
    try {
      liveStore = ref.read(objectBoxProvider);
    } catch (_) {
      return;
    }
    try {
      final safePath = assertValidRegionPath(regionPath);
      final root = (await getApplicationDocumentsDirectory()).path;
      final finalPath = dem
          ? regionDemPath(root, safePath)
          : regionVectorPath(root, safePath);
      final partFile = File('$finalPath.part');
      if (!await partFile.exists()) return;

      // Validate archive header before promoting to final path.
      try {
        final archive = await PmTilesArchive.fromFile(partFile);
        await archive.close();
      } on CorruptArchiveException {
        await partFile.delete();
        throw StateError('Corrupt PMTiles archive for $safePath');
      } on UnsupportedError {
        await partFile.delete();
        throw StateError('Unsupported PMTiles archive for $safePath');
      }

      Directory(regionStorageDir(root, safePath)).createSync(recursive: true);
      partFile.renameSync(finalPath);
      final sizeBytes = File(finalPath).lengthSync();

      try {
        await ref.read(tileProxyServerProvider)?.invalidateRegion(finalPath);
      } catch (_) {}

      liveStore.runInTransaction(TxMode.write, () {
        final regionBox = liveStore.box<RegionEntity>();
        final q = regionBox.query(RegionEntity_.path.equals(safePath)).build();
        final freshRegion = q.findFirst();
        q.close();
        if (freshRegion == null) return;
        final pkgBox = liveStore.box<DownloadedTilePackageEntity>();
        final existing = dem
            ? freshRegion.demPackage.target
            : freshRegion.vectorPackage.target;
        final pkg = existing ?? DownloadedTilePackageEntity();
        pkg.status = PackageStatus.downloaded;
        pkg.localFilePath = finalPath;
        pkg.sizeBytesOnDisk = sizeBytes;
        pkg.downloadedAtUtc = DateTime.now().toUtc();
        pkgBox.put(pkg);
        if (dem) {
          freshRegion.demPackage.target = pkg;
        } else {
          freshRegion.vectorPackage.target = pkg;
          freshRegion.lastDownloadedVersion = freshRegion.version;
        }
        regionBox.put(freshRegion);
      });
    } on StateError {
      rethrow;
    } catch (_) {
      // Bare tests without path_provider skip local promotion.
    }
  }
}

/// Injectable runner executed when Wi-Fi auto-download of Saved trails is
/// enabled or triggered from `SavedScreen`.
final wifiSavedAutoSyncRunnerProvider =
    Provider<Future<void> Function(WidgetRef ref)>((_) {
      return (WidgetRef ref) async {
        try {
          final transport = await detectCurrentNetworkTransport();
          if (transport != NetworkTransportKind.wifi) return;

          final favorites = await ref.read(favoriteTrailsProvider.future);
          if (favorites.isEmpty) return;

          final downloadedIds = ref.read(downloadedTrailIdsProvider);
          final missingIds = <String>[
            for (final TrailSummary s in favorites)
              if (s.id.isNotEmpty && !downloadedIds.contains(s.id)) s.id,
          ];
          if (missingIds.isEmpty) return;

          final api = ref.read(apiProvider);
          final fullTrails = <Trail>[];
          for (final id in missingIds) {
            try {
              final res = await api.get<dynamic>('/trails/$id');
              if (res.data is Map) {
                fullTrails.add(
                  Trail.fromJson(Map<String, dynamic>.from(res.data as Map)),
                );
              }
            } catch (_) {}
          }
          if (fullTrails.isEmpty) return;

          final trailDownloader = ref.read(trailDownloadServiceProvider);
          TileRepositoryManager? tileManager;
          try {
            tileManager = ref.read(tileRepositoryManagerProvider);
          } catch (_) {}

          final service = MassifOfflinePackService.fromWidgetRef(
            ref,
            trailDownloadService: trailDownloader,
            tileRepositoryManager: tileManager,
          );
          final store = ref.read(smartOutdoorPrefsStoreProvider);
          final prefs = await store.load();
          final userId = ref.read(authProvider).value?.id;
          await service.syncSavedTrailsOnWifi(
            prefs: prefs.copyWith(wifiAutoDownloadSaved: true),
            savedTrails: fullTrails,
            downloadedTrailIds: downloadedIds,
            savedByUserId: userId,
          );
          ref.invalidate(trailLibraryProvider);
        } catch (_) {}
      };
    });
