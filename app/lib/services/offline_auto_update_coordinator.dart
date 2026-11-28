import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/services/tile_repository_manager.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

/// Active transport kind observed when evaluating offline auto-update rules (`CK-12`).
enum OfflineConnectivityType { none, wifi, cellular }

/// Aggregate counts produced by a single background delta + region sync run.
@immutable
class OfflineSyncOutcome {
  const OfflineSyncOutcome({
    this.updatedRegionsCount = 0,
    this.updatedMassifsCount = 0,
  });

  final int updatedRegionsCount;
  final int updatedMassifsCount;
}

/// Outcome returned by [OfflineAutoUpdateCoordinator.runIfEligible].
@immutable
class OfflineAutoUpdateResult {
  const OfflineAutoUpdateResult({
    required this.executed,
    this.skipReason,
    this.updatedRegionsCount = 0,
    this.updatedMassifsCount = 0,
    required this.checkedAtMs,
  });

  final bool executed;

  /// One of `manualPolicy | offline | wifiRequired | throttled | noSyncFn`
  /// when [executed] is `false`, or `null` when sync ran.
  final String? skipReason;
  final int updatedRegionsCount;
  final int updatedMassifsCount;
  final int checkedAtMs;
}

/// Coordinates silent 24h-throttled background offline delta & region updates
/// (`CK-12`) according to [OfflineAutoUpdatePolicy].
class OfflineAutoUpdateCoordinator {
  OfflineAutoUpdateCoordinator({
    SmartOutdoorPrefsStore? prefsStore,
    DateTime Function()? now,
    Future<OfflineConnectivityType> Function()? getConnectivity,
    this.syncOutdated,
    this.loadPrefs,
    this.persistLastUpdatedAtMs,
    this.onResult,
  }) : _prefsStore = prefsStore ?? SmartOutdoorPrefsStore(),
       _now = now ?? DateTime.now,
       _getConnectivity = getConnectivity ?? defaultGetConnectivity;

  static const Duration minSyncInterval = Duration(hours: 24);

  final SmartOutdoorPrefsStore _prefsStore;
  final DateTime Function() _now;
  final Future<OfflineConnectivityType> Function() _getConnectivity;
  final Future<OfflineSyncOutcome> Function()? syncOutdated;
  final Future<SmartOutdoorPrefs> Function()? loadPrefs;
  final Future<void> Function(int epochMs)? persistLastUpdatedAtMs;
  final void Function(OfflineAutoUpdateResult result)? onResult;

  Future<OfflineAutoUpdateResult>? _inFlight;

  /// Maps [detectCurrentNetworkTransport] to [OfflineConnectivityType].
  static Future<OfflineConnectivityType> defaultGetConnectivity() async {
    final transport = await detectCurrentNetworkTransport();
    switch (transport) {
      case NetworkTransportKind.wifi:
        return OfflineConnectivityType.wifi;
      case NetworkTransportKind.cellular:
        return OfflineConnectivityType.cellular;
      case NetworkTransportKind.offline:
        return OfflineConnectivityType.none;
    }
  }

  /// Checks policy, connectivity, and 24h throttle before invoking
  /// [syncOutdated] and atomically persisting `offlineLastAutoUpdateAtMs`.
  /// Concurrent calls coalesce onto the active run so overlapping resume and
  /// connectivity events never duplicate sync work.
  Future<OfflineAutoUpdateResult> runIfEligible() {
    final existing = _inFlight;
    if (existing != null) return existing;
    final future = _runIfEligibleImpl();
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
  }

  Future<OfflineAutoUpdateResult> _runIfEligibleImpl() async {
    final nowMs = _now().millisecondsSinceEpoch;
    final prefs = await (loadPrefs?.call() ?? _prefsStore.load());

    if (prefs.offlineAutoUpdatePolicy == OfflineAutoUpdatePolicy.manual) {
      return OfflineAutoUpdateResult(
        executed: false,
        skipReason: 'manualPolicy',
        checkedAtMs: nowMs,
      );
    }

    final connectivity = await _getConnectivity();
    if (connectivity == OfflineConnectivityType.none) {
      return OfflineAutoUpdateResult(
        executed: false,
        skipReason: 'offline',
        checkedAtMs: nowMs,
      );
    }

    if (prefs.offlineAutoUpdatePolicy == OfflineAutoUpdatePolicy.wifiOnly &&
        connectivity != OfflineConnectivityType.wifi) {
      return OfflineAutoUpdateResult(
        executed: false,
        skipReason: 'wifiRequired',
        checkedAtMs: nowMs,
      );
    }

    final lastCheckedAtMs = prefs.offlineLastAutoUpdateAtMs;
    if (lastCheckedAtMs != null &&
        lastCheckedAtMs > 0 &&
        nowMs - lastCheckedAtMs < minSyncInterval.inMilliseconds) {
      return OfflineAutoUpdateResult(
        executed: false,
        skipReason: 'throttled',
        checkedAtMs: nowMs,
      );
    }

    final syncFn = syncOutdated;
    if (syncFn == null) {
      return OfflineAutoUpdateResult(
        executed: false,
        skipReason: 'noSyncFn',
        checkedAtMs: nowMs,
      );
    }

    final outcome = await syncFn();
    if (persistLastUpdatedAtMs != null) {
      await persistLastUpdatedAtMs!(nowMs);
    } else {
      await _prefsStore.update(
        (current) => current.copyWith(offlineLastAutoUpdateAtMs: nowMs),
      );
    }

    final result = OfflineAutoUpdateResult(
      executed: true,
      updatedRegionsCount: outcome.updatedRegionsCount,
      updatedMassifsCount: outcome.updatedMassifsCount,
      checkedAtMs: nowMs,
    );
    onResult?.call(result);
    return result;
  }
}

Future<OfflineSyncOutcome> _runDefaultOfflineAutoSync(Ref ref) async {
  try {
    await ref.read(regionRepositoryProvider).refreshCatalogAndFetchHierarchy();
    if (ref.mounted) {
      ref.invalidate(regionListNotifierProvider);
    }
  } catch (_) {}

  final massifs =
      ref.read(massifCatalogProvider).value ?? kDefaultRomanianMassifs;
  final localTrails = ref.read(trailLibraryProvider);
  final regions = ref.read(regionListNotifierProvider);

  TileRepositoryManager? tileManager;
  try {
    tileManager = ref.read(tileRepositoryManagerProvider);
  } catch (_) {}

  String? userId;
  try {
    userId = ref.read(authProvider).value?.id;
  } catch (_) {}

  final packService = MassifOfflinePackService.fromRef(
    ref,
    tileRepositoryManager: tileManager,
  );

  final localTrailsByMassif = <String, List<Trail>>{};
  for (final trail in localTrails) {
    if (trail.id.isEmpty) continue;
    final massif = resolveMassifForTrail(trail, massifs: massifs);
    if (massif == null) continue;
    (localTrailsByMassif[massif.id] ??= <Trail>[]).add(trail);
  }

  final downloadedMassifs = <Massif>[];
  for (final massif in massifs) {
    final hasLocalTrails =
        localTrailsByMassif[massif.id]?.isNotEmpty ?? false;
    final hasDownloadedRegion = packService
        .overlappingRegionsForMassif(massif, regions)
        .any((r) => r.vectorPackage.target?.status == PackageStatus.downloaded);
    if (hasLocalTrails || hasDownloadedRegion) {
      downloadedMassifs.add(massif);
    }
  }

  final updatedRegionPaths = <String>{};
  var updatedMassifsCount = 0;

  if (downloadedMassifs.isNotEmpty) {
    final api = ref.read(apiProvider);
    for (final massif in downloadedMassifs) {
      final massifLocalTrails =
          localTrailsByMassif[massif.id] ?? const <Trail>[];
      final remoteTrails = <Trail>[];
      for (final localTrail in massifLocalTrails) {
        try {
          final res = await api.get<dynamic>('/trails/${localTrail.id}');
          if (res.data is Map) {
            remoteTrails.add(
              Trail.fromJson(Map<String, dynamic>.from(res.data as Map)),
            );
            continue;
          }
        } catch (_) {}
        remoteTrails.add(localTrail);
      }

      try {
        final plan = await packService.syncMassifDelta(
          massif: massif,
          trails: remoteTrails,
          localTrails: massifLocalTrails,
          regions: regions,
          savedByUserId: userId,
        );
        if (plan.hasChanges) {
          updatedMassifsCount++;
          updatedRegionPaths.addAll(plan.outdatedRegionPaths);
        }
      } catch (_) {}
    }
  }

  if (tileManager != null) {
    final remainingRegions = regions
        .where((r) => !updatedRegionPaths.contains(r.path))
        .toList(growable: false);
    final updatedRemaining = await tileManager.updateAllOutdatedRegions(
      regions: remainingRegions,
    );
    updatedRegionPaths.addAll(updatedRemaining);
  }

  if ((updatedRegionPaths.isNotEmpty || updatedMassifsCount > 0) &&
      ref.mounted) {
    ref.invalidate(regionListNotifierProvider);
    ref.invalidate(trailLibraryProvider);
  }

  return OfflineSyncOutcome(
    updatedRegionsCount: updatedRegionPaths.length,
    updatedMassifsCount: updatedMassifsCount,
  );
}

/// Injectable connectivity probe used by [offlineAutoUpdateCoordinatorProvider]
/// (overridable in tests).
final offlineConnectivityProbeProvider =
    Provider<Future<OfflineConnectivityType> Function()>(
      (_) => OfflineAutoUpdateCoordinator.defaultGetConnectivity,
    );

/// Most recent executed [OfflineAutoUpdateResult] observed during this session
/// so `SettingsOfflineRegionsScreen` reflects fresh auto-update checks
/// immediately alongside persisted [SmartOutdoorPrefs.offlineLastAutoUpdateAtMs].
final lastOfflineAutoUpdateResultProvider =
    NotifierProvider<
      LastOfflineAutoUpdateResultNotifier,
      OfflineAutoUpdateResult?
    >(LastOfflineAutoUpdateResultNotifier.new);

class LastOfflineAutoUpdateResultNotifier
    extends Notifier<OfflineAutoUpdateResult?> {
  @override
  OfflineAutoUpdateResult? build() => null;

  void record(OfflineAutoUpdateResult result) {
    state = result;
  }
}

/// Riverpod 3 [Provider] wiring [OfflineAutoUpdateCoordinator] to
/// [smartOutdoorPrefsStoreProvider], [smartOutdoorPrefsProvider],
/// [MassifOfflinePackService.syncMassifDelta], and
/// [TileRepositoryManager.updateAllOutdatedRegions].
final offlineAutoUpdateCoordinatorProvider =
    Provider<OfflineAutoUpdateCoordinator>((ref) {
      final store = ref.watch(smartOutdoorPrefsStoreProvider);
      final getConnectivity = ref.watch(offlineConnectivityProbeProvider);
      return OfflineAutoUpdateCoordinator(
        prefsStore: store,
        getConnectivity: getConnectivity,
        persistLastUpdatedAtMs: (epochMs) async {
          if (ref.mounted) {
            await ref
                .read(smartOutdoorPrefsProvider.notifier)
                .setOfflineLastAutoUpdateAtMs(epochMs);
          } else {
            await store.update(
              (current) => current.copyWith(offlineLastAutoUpdateAtMs: epochMs),
            );
          }
        },
        onResult: (result) {
          if (ref.mounted) {
            ref
                .read(lastOfflineAutoUpdateResultProvider.notifier)
                .record(result);
          }
        },
        syncOutdated: () => _runDefaultOfflineAutoSync(ref),
      );
    });
