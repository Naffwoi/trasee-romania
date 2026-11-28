import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/components/trail/missing_coverage_sheet.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/download_notification_provider.dart';
import 'package:hiiko/provider/glyph_sprite_cache_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_download_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/store/current_account.dart';
import 'package:hiiko/util/region/coverage.dart';

part 'trail_download_state_provider.g.dart';

/// Maximum vector archive size (150 MB) eligible for automatic silent download
/// when starting navigation on an un-downloaded trail (DD-2-6).
const int kMaxSilentRegionVectorBytes = 150 * 1024 * 1024;

/// Trail ids currently being downloaded, shared across every download entry
/// point (detail screen button, dropdown menu item) so starting a download
/// from one immediately disables the others instead of allowing a duplicate,
/// racing download of the same trail. `keepAlive` so the in-progress state
/// survives whichever widget happens to rebuild or unmount mid-download.
@Riverpod(keepAlive: true)
class DownloadingTrailIds extends _$DownloadingTrailIds {
  @override
  Set<String> build() => {};

  AppLocalizations _resolveL10n() {
    final ctx = navigatorKey.currentContext;
    if (ctx != null) {
      final fromCtx = AppLocalizations.of(ctx);
      if (fromCtx != null) return fromCtx;
    }
    return lookupAppLocalizations(const Locale('ro'));
  }

  String? _resolveSavedByUserId() {
    try {
      return currentAccountId(ref.read(objectBoxProvider));
    } catch (_) {
      return null;
    }
  }

  Future<void> download(Trail trail, {bool silent = false}) async {
    if (state.contains(trail.id)) return;
    state = {...state, trail.id};

    // Hoisted above the outer try/finally below so the post-try
    // region-futures wait, aggregate-subscription close, and glyph-cache
    // await (all of which must run AFTER the trail download settles, exactly
    // as before) can still reference them. Populated inside the try; the
    // only ways to reach the code below the try are (a) normal completion,
    // where all three are assigned, since (b) the dismiss-abort `return` and
    // any exception both exit via the outer `finally` first.
    final regionFutures = <Future<void>>[];
    ProviderSubscription? aggregateSub;
    Future<void>? glyphCacheWarm;
    // Set once the trail's own download resolves so
    // the deferred aggregate success below (fired after all region futures
    // settle) knows whether the trail side actually succeeded.
    var trailSucceeded = false;

    try {
      final l10n = _resolveL10n();
      // Coverage guard: a local-only, synchronous check
      // against the region catalog snapshot, run BEFORE any download starts.
      // Read the already-persisted local snapshot only -- never trigger
      // a network catalog fetch on the download tap.
      final regions = ref.read(regionListNotifierProvider);
      // Usable coverage = overlapping regions that either already cover offline
      // or are downloadable from the server right now. A region that overlaps
      // but is still building/errored or was removed from the server is NOT
      // usable coverage, so a trail covered only by such regions correctly
      // warns "not covered by any offered region" instead of silently
      // downloading with no offline map — and never gets offered a Download
      // action that can only fail.
      final usable = usableCoverageRegions(trail, regions);
      final missing = missingCoverageRegions(trail, regions);

      MissingCoverageSelection? selection;

      if (usable.isEmpty) {
        if (!silent) {
          // The trail's bbox falls inside no usable catalog region at all
          // -- a genuine no-region gap. Non-blocking warning; the download still
          // proceeds below, unchanged, no sheet.
          ref
              .read(toastProvider.notifier)
              .add(
                ToastMessage(
                  type: ToastType.info,
                  icon: FontAwesomeIcons.triangleExclamation,
                  text: l10n.trail_download_partial_coverage,
                ),
              );
        }
      } else if (missing.isNotEmpty) {
        if (silent) {
          final allSmallEnough = missing.every(
            (r) =>
                r.vectorSize != null &&
                r.vectorSize! <= kMaxSilentRegionVectorBytes,
          );
          if (allSmallEnough) {
            selection = MissingCoverageSelection(
              vectorRegions: missing,
              demRegions: const <RegionEntity>[],
            );
          } else {
            selection = const MissingCoverageSelection(
              vectorRegions: <RegionEntity>[],
              demRegions: <RegionEntity>[],
            );
            ref
                .read(toastProvider.notifier)
                .add(
                  ToastMessage(
                    type: ToastType.info,
                    icon: FontAwesomeIcons.triangleExclamation,
                    text: l10n.offline_map_missing,
                  ),
                );
          }
        } else {
          // One or more overlapping regions aren't downloaded/updateAvailable --
          // surface the missing-coverage sheet.
          final ctx = navigatorKey.currentContext;
          if (ctx != null) {
            selection = await showMissingCoverageSheet(ctx, trail, missing);
            if (selection == null) {
              // Dismissed (swipe/tap-outside) -- abort the whole download.
              // Nothing starts at all, matching the architecture
              // diagram's "dismiss -> download() ABORTS". The outer `finally`
              // below clears trail.id from state.
              return;
            }
          }
          // ctx == null: never strand the user -- fall through to a trail-only
          // download exactly as the fully-covered path below.
        }
      }
      // else: overlapping.isNotEmpty && missing.isEmpty -- fully covered:
      // fall straight through to the existing download body below,
      // no sheet, no extra toast, byte-for-byte unchanged from today.

      final trailDownloadService = ref.read(trailDownloadServiceProvider);
      final notificationService = ref.read(downloadNotificationServiceProvider);
      final toastNotifier = ref.read(toastProvider.notifier);

      // Trail download is a second, independent trigger for the shared
      // app-wide glyph/sprite cache warm. Fire it concurrently with the trail
      // download and await it separately (below) so a glyph-cache failure never
      // fails or corrupts the trail entity write. Idempotent + keepAlive → a
      // no-op if the map was already opened first.
      glyphCacheWarm = ref.read(glyphSpriteCacheProvider.future);

      if (!silent) {
        toastNotifier.add(
          ToastMessage(
            type: ToastType.info,
            icon: FontAwesomeIcons.download,
            text: l10n.trail_download_starting(trail.name),
          ),
        );
      }

      // Start every checked region package alongside the trail, all
      // fire-and-forget -- never awaited before the trail download starts.
      // downloadVector/downloadDem are already idempotent/re-entry-guarded, so
      // no second guard is added here.
      final vectorRegions = selection?.vectorRegions ?? const <RegionEntity>[];
      final demRegions = selection?.demRegions ?? const <RegionEntity>[];
      final hasSelectedPackages =
          vectorRegions.isNotEmpty || demRegions.isNotEmpty;
      final tileRepoNotifier = ref.read(tileRepositoryStatusProvider.notifier);

      // Unified id-42 notification aggregating the trail's onProgress
      // callback with every selected package's live progress -- only when at
      // least one package was selected. The 0-region path below keeps calling
      // showProgress(trail.name, ...) completely unchanged.
      var lastTrailFraction = 0.0;
      final itemCount = 1 + vectorRegions.length + demRegions.length;

      // Per-package monotonic completion latches.
      final vectorLatched = {
        for (final region in vectorRegions) region.path: 0.0,
      };
      final demLatched = {for (final region in demRegions) region.path: 0.0};

      void updateAggregate() {
        if (silent) return;
        final packageStates = ref.read(tileRepositoryStatusProvider);
        var sum = lastTrailFraction;
        for (final region in vectorRegions) {
          final live = packageStates[region.path]?.vectorProgress;
          if (live != null && live > vectorLatched[region.path]!) {
            vectorLatched[region.path] = live;
          }
          sum += vectorLatched[region.path]!;
        }
        for (final region in demRegions) {
          final live = packageStates[region.path]?.demProgress;
          if (live != null && live > demLatched[region.path]!) {
            demLatched[region.path] = live;
          }
          sum += demLatched[region.path]!;
        }
        final combined = (sum / itemCount).clamp(0.0, 1.0);
        final percent = (combined * 100).round();
        notificationService
            .showAggregateProgress(
              l10n.trail_download_aggregate_title,
              l10n.trail_download_aggregate_body(percent, itemCount),
              percent,
              100,
            )
            .catchError((_) {});
      }

      // `showNotification: false` on both: the aggregate id-42 notification
      // built above already spans the trail plus every selected package, so
      // letting each package raise its own would double-report one transfer.
      // The Settings/Regions screen, which has no aggregate, keeps the default.
      regionFutures.addAll([
        for (final region in vectorRegions)
          tileRepoNotifier
              .downloadVector(region.path, showNotification: false)
              .whenComplete(() {
                vectorLatched[region.path] = 1.0;
                updateAggregate();
              }),
        for (final region in demRegions)
          tileRepoNotifier
              .downloadDem(region.path, showNotification: false)
              .whenComplete(() {
                demLatched[region.path] = 1.0;
                updateAggregate();
              }),
      ]);

      aggregateSub = (hasSelectedPackages && !silent)
          ? ref.container.listen(
              tileRepositoryStatusProvider,
              (_, _) => updateAggregate(),
            )
          : null;

      if (!silent) {
        if (hasSelectedPackages) {
          updateAggregate();
        } else {
          await notificationService.showProgress(trail.name, 0, 0);
        }
      }

      try {
        await trailDownloadService.downloadTrail(
          trail,
          subcategories: ref.read(subcategoryProvider),
          // Claims this trail for the downloading account -- what scopes the
          // offline library without deleting anything on logout. When guest
          // (`null`), caches the trail row + Valhalla route without leaking
          // into any signed-in account's `savedByUserIds`.
          savedByUserId: _resolveSavedByUserId(),
          onProgress: (done, total) {
            if (silent) return;
            if (hasSelectedPackages) {
              lastTrailFraction = total > 0 ? (done / total).clamp(0, 1) : 0;
              updateAggregate();
            } else {
              notificationService
                  .showProgress(trail.name, done, total)
                  .catchError((_) {});
            }
          },
        );
        lastTrailFraction = 1.0;
        trailSucceeded = true;
        if (!silent && regionFutures.isEmpty) {
          await notificationService.showSuccess(trail.name);
        }
        ref.invalidate(trailLibraryProvider);
        if (!silent) {
          toastNotifier.add(
            ToastMessage(
              type: ToastType.success,
              icon: FontAwesomeIcons.circleCheck,
              text: l10n.trail_download_saved,
            ),
          );
        }
      } catch (e) {
        if (!silent) {
          await notificationService.showError(trail.name);
          toastNotifier.add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.xmark,
              text: l10n.trail_download_error,
            ),
          );
        }
      }
    } finally {
      state = {...state}..remove(trail.id);
    }

    if (regionFutures.isNotEmpty) {
      try {
        await Future.wait(regionFutures);
      } catch (_) {
        // Isolated from the trail download above; nothing to do here.
      } finally {
        ref.invalidate(regionListNotifierProvider);
      }
    }
    aggregateSub?.close();

    if (!silent && regionFutures.isNotEmpty && trailSucceeded) {
      await ref
          .read(downloadNotificationServiceProvider)
          .showSuccess(trail.name)
          .catchError((_) {});
    }

    try {
      await glyphCacheWarm;
    } catch (_) {
      // Best-effort: glyph/sprite cache warm failure must not block or fail
      // the offline trail download.
    }
  }
}
