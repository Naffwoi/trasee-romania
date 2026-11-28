import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/actions/import_trail_file.dart';
import 'package:hiiko/components/navigation/activity_type_sheet.dart';
import 'package:hiiko/components/navigation/nav_exit_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_travel_bucket.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/profile/profile_trails_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show preferredSportModeProvider;
import 'package:hiiko/provider/subcategory_preference_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/routes/tour_done_screen.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/navigation/nav_camera_follow_controller.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/navigation/nav_map_sources_controller.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/services/power/radio_sync_scheduler.dart';
import 'package:hiiko/services/tile_proxy_server.dart';
import 'package:hiiko/services/tracelet_position_source.dart';
import 'package:hiiko/store/current_account.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/local/id.dart';
import 'package:hiiko/util/map/nav_resume_sequencer.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/nav_fix_pipeline.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/route/planner_handoff.dart';
import 'package:hiiko/util/route/valhalla.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:objectbox/objectbox.dart';

class NavSessionLifecycleCoordinator {
  NavSessionLifecycleCoordinator({
    required this._ref,
    required BuildContext Function() contextGetter,
    required this._isMounted,
    required this._isRecording,
    required this._store,
    required this._demGrid,
    required this._resumeSeeds,
    required this._sessionPersistence,
    required this._navProviderInstance,
    required this._statsProviderInstance,
    required this._statsNotifier,
    required this._positionSource,
    required this._cameraFollow,
    required this._mapSources,
    required this._trackProgress,
    required this._liveSync,
    required this._powerEngine,
    required this._radioScheduler,
    required this._fixPipeline,
    required this._hostController,
    required this._tileProxyServer,
    required this._activeTrailId,
    required this._mapController,
    required this._currentGeoFix,
    required this._rescueRoute,
    required this._pendingOpenOffTrailSheetOnResume,
    required this._onClearPendingOffTrailSheetOnResume,
    required this._onOpenOffTrailSheet,
    required this._onRefreshBatteryHealthStatus,
    required this._onSyncCompassSamplingRate,
    required this._onSyncCoasterTimer,
    required this._onDetachMapForHostHidden,
    required this._onNotifyLockScreenFinished,
    required void Function(void Function()) setStateFn,
  }) : _context = contextGetter,
       _setState = setStateFn;

  final WidgetRef _ref;
  final BuildContext Function() _context;
  final bool Function() _isMounted;
  final bool _isRecording;
  final Store _store;
  final DemTileGrid _demGrid;
  final NavResumeSeeds _resumeSeeds;
  final NavSessionPersistence _sessionPersistence;
  final NavigationProvider _navProviderInstance;
  final NavigationStatsNotifierProvider _statsProviderInstance;
  final NavigationStatsNotifier _statsNotifier;
  final TraceletPositionSource Function() _positionSource;
  final NavCameraFollowController _cameraFollow;
  final NavMapSourcesController _mapSources;
  final NavTrackProgressController _trackProgress;
  final NavLiveSyncController _liveSync;
  final MountainPowerEngine Function() _powerEngine;
  final RadioSyncScheduler Function() _radioScheduler;
  final NavFixPipeline Function() _fixPipeline;
  final ActiveNavigationHostController? Function() _hostController;
  final TileProxyServer? Function() _tileProxyServer;
  final String Function() _activeTrailId;
  final ml.MapController? Function() _mapController;
  final ml.Geographic? Function() _currentGeoFix;
  final OffTrailRerouteResult? Function() _rescueRoute;
  final bool Function() _pendingOpenOffTrailSheetOnResume;
  final VoidCallback _onClearPendingOffTrailSheetOnResume;
  final Future<void> Function() _onOpenOffTrailSheet;
  final Future<void> Function() _onRefreshBatteryHealthStatus;
  final VoidCallback _onSyncCompassSamplingRate;
  final VoidCallback _onSyncCoasterTimer;
  final VoidCallback _onDetachMapForHostHidden;
  final VoidCallback _onNotifyLockScreenFinished;
  final void Function(void Function()) _setState;

  // E5 (T12): orders map work after a resume (frame → camera → sources).
  final NavResumeSequencer resumeSequencer = NavResumeSequencer();

  /// False while the app is backgrounded (paused/hidden/detached).
  bool uiVisible = true;
  bool get isAppForeground => uiVisible;

  /// False while the hike is minimised: no MapLibreMap is built.
  bool hostVisible = true;

  /// The native map exists and is on screen. Gates map pushes, the compass
  /// and opening sheets; the hike itself (GPS, ETA, group, SSE) keeps using
  /// [uiVisible] only.
  bool get mapShown => uiVisible && hostVisible;

  /// Guards [saveRecordedTrack] against a double-tap firing two concurrent
  /// conversions/navigations, and drives the completion banner's loading
  /// state.
  bool savingTrack = false;

  /// D6: live paused elapsed timer driving [NavPauseOverlay].
  DateTime? _pausedSince;
  Timer? _pauseElapsedTimer;
  final ValueNotifier<Duration> pausedDurationNotifier =
      ValueNotifier<Duration>(Duration.zero);

  void syncPauseOverlayTimer(bool isPaused) {
    if (isPaused) {
      _pausedSince ??= DateTime.now();
      pausedDurationNotifier.value = DateTime.now().difference(_pausedSince!);
      _pauseElapsedTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!_isMounted() || _pausedSince == null) return;
        pausedDurationNotifier.value = DateTime.now().difference(_pausedSince!);
      });
    } else {
      _pauseElapsedTimer?.cancel();
      _pauseElapsedTimer = null;
      _pausedSince = null;
      if (pausedDurationNotifier.value != Duration.zero) {
        pausedDurationNotifier.value = Duration.zero;
      }
    }
  }

  void onHostVisibilityChanged(bool visible) {
    if (!_isMounted() || visible == hostVisible) return;
    if (!visible) {
      _onDetachMapForHostHidden();
    }
    _setState(() => hostVisible = visible);
    _onSyncCompassSamplingRate();
    if (visible &&
        uiVisible &&
        _pendingOpenOffTrailSheetOnResume() &&
        _trackProgress.isOffTrailAlerting) {
      _onClearPendingOffTrailSheetOnResume();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_isMounted() && mapShown && _trackProgress.isOffTrailAlerting) {
          unawaited(_onOpenOffTrailSheet());
        }
      });
    }
  }

  /// Both exits („Termini tura?” → Ieși, and the banner's leave action).
  void endHostedSession() {
    final host = _hostController();
    if (host != null && host.session != null) {
      host.end();
      return;
    }
    // Not hosted (never expected after G6.1): leave like a normal page.
    final navigator = Navigator.maybeOf(_context());
    if (navigator != null && navigator.canPop()) navigator.pop();
  }

  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        uiVisible = true;
        _powerEngine().setUiForeground(true);
        _radioScheduler().updateState(uiForeground: true);
        unawaited(_positionSource().setForeground(true));
        unawaited(_onRefreshBatteryHealthStatus());
        _onSyncCompassSamplingRate();
        _onSyncCoasterTimer();
        // E5 (T12): never re-push map sources and move the camera in the
        // resume frame. Let it render, hold the follow camera for 250 ms,
        // catch the camera up once, and push the sources one frame later.
        unawaited(
          resumeSequencer.run(
            catchUpCamera: catchUpCameraAfterResume,
            pushSources: pushSourcesAfterResume,
          ),
        );
        unawaited(
          _radioScheduler().triggerImmediateBurst(
            reason: 'app_resumed',
            forceHeartbeat: true,
          ),
        );
        final curFix = _currentGeoFix();
        if (curFix != null && _liveSync.firstHeartbeatSent) {
          _liveSync.connectLiveSse(curFix);
        }
      case AppLifecycleState.inactive:
        // Transient (notification shade, incoming call, app-switcher peek) —
        // treating it as background used to bounce tracelet through a full
        // native setConfig round-trip and kill/restart the heading sensor on
        // every shade pull. A real background always delivers paused/hidden
        // right after, so doing nothing here loses nothing.
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        resumeSequencer.cancel();
        uiVisible = false;
        _powerEngine().setUiForeground(false);
        _radioScheduler().updateState(uiForeground: false);
        unawaited(_positionSource().setForeground(false));
        _onSyncCompassSamplingRate();
        _onSyncCoasterTimer();
        // An SOS must reach a hiker whose phone is in the pocket: navigation
        // runs a location foreground service (Android) / background location
        // (iOS) for its whole life, so the live stream stays open in
        // background and is closed only when the app is torn down
        // (NavLiveSyncController keepSseInBackground, G4 D1).
        if (state == AppLifecycleState.detached) {
          _liveSync.disconnectLiveSse();
        }
        trimMemoryForBackground();
    }
  }

  /// E5: one camera move to where the user is now — a jump when the camera
  /// is more than 200 m away, a short animation when it is a few metres off.
  void catchUpCameraAfterResume() {
    if (!_isMounted() || !uiVisible || !_cameraFollow.followEnabled) return;
    final controller = _mapController();
    final lat = _cameraFollow.latestLat;
    final lon = _cameraFollow.latestLon;
    if (controller == null || lat == null || lon == null) return;
    final target = ml.Geographic(lat: lat, lon: lon);
    final current = controller.camera?.center;
    final gap = current == null
        ? double.infinity
        : approxDistanceMeters(current.lat, current.lon, lat, lon);
    if (gap > kResumeJumpThresholdM) {
      unawaited(
        controller.safeMoveCamera(
          center: target,
          bearing: _cameraFollow.mapBearing,
          tag: 'nav_resume',
        ),
      );
    } else if (gap > kResumeNudgeThresholdM) {
      unawaited(
        controller.safeAnimateCamera(
          center: target,
          bearing: _cameraFollow.mapBearing,
          nativeDuration: const Duration(milliseconds: 300),
          tag: 'nav_resume',
        ),
      );
    }
  }

  /// E5: catches the native map up on everything recorded while
  /// backgrounded (per-fix pushes are skipped while !uiVisible). Runs one
  /// frame after the camera catch-up.
  void pushSourcesAfterResume() {
    if (!_isMounted() || !uiVisible) return;
    _mapSources.pushBreadcrumbSources(
      _ref.read(_navProviderInstance).breadcrumb,
    );
    if (!_isRecording) {
      final opts = _trackProgress.offTrailOptions.value;
      if (opts.backtrack != null ||
          opts.shortest != null ||
          opts.minClimb != null) {
        _mapSources.pushOffTrailCandidates(
          sheetOpen: _trackProgress.isOffTrailSheetOpen,
          selectedChoice: _trackProgress.selectedOffTrailChoice,
          backtrack: opts.backtrack,
          shortest: opts.shortest,
          minClimb: opts.minClimb,
        );
      } else {
        _mapSources.pushOffTrailSource(_trackProgress.offTrailListenable.value);
      }
      if (_pendingOpenOffTrailSheetOnResume() &&
          hostVisible &&
          _trackProgress.isOffTrailAlerting) {
        _onClearPendingOffTrailSheetOnResume();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_isMounted() && mapShown && _trackProgress.isOffTrailAlerting) {
            unawaited(_onOpenOffTrailSheet());
          }
        });
      }
    }
    _mapSources.pushRescueSource(_rescueRoute());
  }

  /// E5: shrinks what iOS sees when deciding to kill a suspended app:
  /// DEM tiles 48 → 9 (≈ 24 → 4.5 MiB) and all generated terrain PNGs.
  void trimMemoryForBackground() {
    _demGrid.trimMemory();
    _tileProxyServer()?.trimMemory();
  }

  NavPersistSnapshot capturePersistSnapshot() {
    final navState = _ref.read(_navProviderInstance);
    final stats = _ref.read(_statsProviderInstance);
    return NavPersistSnapshot(
      breadcrumb: navState.breadcrumb,
      currentManeuverIndex: navState.currentManeuverIndex,
      distanceMeters: stats.distanceMeters,
      elevationGainMeters: stats.elevationGainMeters,
      elevationLossMeters: stats.elevationLossMeters,
      elapsedSeconds: stats.elapsed.inSeconds,
      pausedAccumSeconds: _statsNotifier.pausedAccum.inSeconds,
      isPaused: stats.isPaused,
    );
  }

  /// Persists a snapshot of the current navigation progress + stats +
  /// breadcrumb via [_sessionPersistence].
  void persistNow({bool force = false}) {
    _sessionPersistence.persistNow(capturePersistSnapshot(), force: force);
  }

  /// Whether the recorded breadcrumb has enough points for "Save track" to be
  /// offered at all — a 0-1 point track has nothing meaningful to convert.
  bool hasSavableTrack() {
    return _ref.read(_navProviderInstance).breadcrumb.length >= 2;
  }

  /// Builds a stub [Trail] from the recorded breadcrumb (via `buildDraftTrail`)
  /// and hands off to `tour_done_screen` / `trail_create_screen`.
  Future<void> saveRecordedTrack(BuildContext context) async {
    if (savingTrack) return;
    _setState(() => savingTrack = true);

    try {
      final navState = _ref.read(_navProviderInstance);
      final navStats = _ref.read(_statsProviderInstance);

      final originalTrail = _ref.read(trailProvider(_activeTrailId())).value;

      // The full recorded breadcrumb, times and all, doubling as the
      // draft's original track.
      // New <trkseg> at holes (> 120 s) and jumps (> 6 m/s on foot,
      // 20 m/s cycling), so neither adds distance (Wave F A2, T2).
      final gpx = buildBreadcrumbGpx(
        navState.breadcrumb,
        maxSpeedMps: _fixPipeline().isCycling ? 20.0 : 6.0,
      );

      final recordingCosting = _resumeSeeds.recordingCosting;
      final recordingBucket = recordingCosting == null
          ? null
          : (recordingCosting == 'bicycle'
                ? RouteTravelBucket.bikingHybrid
                : RouteTravelBucket.hiking);
      final selection = recordingBucket == null
          ? null
          : categorySelectionForBucket(
              recordingBucket,
              _ref.read(categoryProvider).value ?? const [],
              _ref.read(subcategoryProvider),
              // Never auto-assign a subcategory the user has hidden.
              subcategoryPrefs:
                  _ref.read(subcategoryPreferenceProvider).value ?? const [],
            );

      final category = originalTrail?.categoryId ?? selection?.categoryId;
      final subcategory =
          originalTrail?.subcategoryId ?? selection?.subcategoryId;

      final draft = await buildDraftTrail(
        _ref,
        gpx,
        category: category,
        subcategory: subcategory,
        movingDuration: navStats.elapsed,
      );
      final trail = draft.copyWith(
        originalGpxData: draft.expand?.gpxData ?? '',
        completed: true,
      );

      // Durability ordering: the draft row is written BEFORE the session row
      // is released, so an OS kill in between can never lose the recording.
      final localId = persistDraftThenClearSession(
        writeDraft: () {
          // Read fresh at the point of use, never from a cached field.
          // Null when recording as a guest — stored locally with `owner = null`
          // and surfaced in Salvate/Bibliotecă until uploaded to an account.
          final accountId = currentAccountId(_store);
          return saveNewLocalTrail(
            _store,
            trail: trail,
            ownerAccountId: accountId,
            authorActorId: _ref.read(authProvider).value?.actorId,
            localId: mintLocalId(),
            trailLocalPhotos: const [],
            waypointLocalPhotosByKey: const {},
            asDraft: true,
          );
        },
        clearSession: () {
          // Stops the periodic persist timer from re-writing the session row
          // during the pushReplacement transition, then clears both the active
          // session row and breadcrumb slab. Kept inside clearSession so a
          // failed draft write leaves the timer and session intact.
          _sessionPersistence.clearAndStop();
        },
      );

      final draftTrail = trail.copyWith(
        localId: localId,
        syncState: TrailSyncState.draft,
      );

      _ref.invalidate(trailLibraryProvider);
      final username = _ref.read(authProvider).value?.preferredUsername;
      if (username != null) {
        _ref.invalidate(profileTrailsProvider('@$username'));
      }

      final endedAt = navState.breadcrumb.lastOrNull?.time ?? DateTime.now();
      final startedAt =
          navState.breadcrumb.firstOrNull?.time ??
          endedAt.subtract(navStats.elapsed);
      pendingImportedTrail = draftTrail;
      if (!_isRecording) _onNotifyLockScreenFinished();
      if (context.mounted) {
        final router = _ref.read(navHostGoRouterProvider);
        endHostedSession();
        unawaited(
          router.push('/tour/done', extra: TourDoneArgs(
            localId: localId,
              originalTrailId: (originalTrail?.id ?? '').isNotEmpty
                  ? originalTrail!.id
                  : null,
              trailName: draftTrail.name,
              stats: navStats,
              startedAt: startedAt,
              endedAt: endedAt,
              gpxData: draft.expand?.gpxData,
            )),
        );
      }
    } catch (_) {
      if (!context.mounted) return;
      _ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.circleExclamation,
              text: AppLocalizations.of(context)!.error_saving_trail,
            ),
          );
    } finally {
      if (_isMounted()) _setState(() => savingTrack = false);
    }
  }

  String buildExitSummary() {
    final stats = _ref.read(_statsProviderInstance);
    final unit = _ref.read(unitProvider);
    final hasAnyProgress =
        stats.distanceMeters > 0 ||
        stats.elapsed.inSeconds > 0 ||
        stats.elevationGainMeters > 0;
    if (!hasAnyProgress) return '';
    return '${formatDistance(stats.distanceMeters, unit: unit)}'
        ' · ${formatElapsed(stats.elapsed)}'
        ' · ↑ ${formatElevation(stats.elevationGainMeters, unit: unit)}';
  }

  void confirmExit(BuildContext context, AppLocalizations localizations) {
    final stats = _ref.read(_statsProviderInstance);
    if (stats.isPaused) {
      _statsNotifier.togglePause();
      syncPauseOverlayTimer(false);
    }
    final trail = _ref.read(trailProvider(_activeTrailId())).value;
    final sportMode = _ref.read(preferredSportModeProvider);
    final activityLabel = activityTypeLabel(
      localizations,
      sportMode.apiActivityType,
    );
    showNavExitSheet(
      context,
      canSave: hasSavableTrack(),
      summary: buildExitSummary(),
      trailName: _isRecording ? null : trail?.name,
      activityLabel: activityLabel,
      onActivityTap: () => unawaited(showActivityTypeSheet(context)),
      stats: NavExitStats(
        distanceM: stats.distanceMeters,
        duration: stats.elapsed,
        elevationGainM: stats.elevationGainMeters,
      ),
    ).then((choice) {
      switch (choice) {
        case NavExitChoice.saveTrack:
          if (context.mounted) saveRecordedTrack(context);
        case NavExitChoice.exit:
          // Deliberate exit — best-effort clear so no stale resume prompt
          // appears on next launch.
          _sessionPersistence.clear();
          endHostedSession();
        case NavExitChoice.cont:
        case null:
          break;
      }
    });
  }

  void dispose() {
    _pauseElapsedTimer?.cancel();
    _pauseElapsedTimer = null;
    pausedDurationNotifier.dispose();
  }
}
