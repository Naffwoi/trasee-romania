import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/map/map_layers_sheet.dart';
import 'package:hiiko/components/navigation/gps_diagnostics_sheet.dart';
import 'package:hiiko/components/navigation/nav_env_hazard_banner.dart';
import 'package:hiiko/components/navigation/nav_menu_sheet.dart';
import 'package:hiiko/components/navigation/peak_finder_sheet.dart';
import 'package:hiiko/components/navigation/waze_report_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart'
    show isLiveSummaryTrailId;
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/navigation/nav_camera_follow_controller.dart';
import 'package:hiiko/services/navigation/nav_junction_and_reverse_helper.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/navigation/nav_map_sources_controller.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/crash_loop_guard.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/map/terrain_3d.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:maplibre/maplibre.dart' as ml;

class NavMapInteractionCoordinator {
  NavMapInteractionCoordinator({
    required this._ref,
    required this._isMounted,
    required this._isRecording,
    required this._baseResponse,
    required this._initialCenter,
    required this._demGrid,
    required this._peakFinder,
    required this._navProviderInstance,
    required this._statsNotifier,
    required this._statsProviderInstance,
    required this._cameraFollow,
    required this._mapSources,
    required this._trackProgress,
    required this._liveSync,
    required this._junctionHelper,
    required this._hostController,
    required this._activeTrailId,
    required this._localeCode,
    required this._ro,
    required this._cachedL10n,
    required this._currentGeoFix,
    required this._reportGeoFix,
    required this._lastKnownAltitudeM,
    required this._gpsWatchdog,
    required this._verticalAccuracyNotifier,
    required this._barometerActiveNotifier,
    required this._rescueRoute,
    required this._onOpenLiveGroupSheet,
    required this._onToggleVoiceCoach,
    required this._onPinHighlightPressed,
    required this._onPersistNow,
    required void Function(void Function()) setStateFn,
  }) : _setState = setStateFn;

  final WidgetRef _ref;
  final bool Function() _isMounted;
  final bool _isRecording;
  final NavigateResponse _baseResponse;
  final ml.Geographic? _initialCenter;
  final DemTileGrid _demGrid;
  final OfflinePeakFinder _peakFinder;
  final NavigationProvider _navProviderInstance;
  final NavigationStatsNotifier _statsNotifier;
  final NavigationStatsNotifierProvider _statsProviderInstance;
  final NavCameraFollowController _cameraFollow;
  final NavMapSourcesController _mapSources;
  final NavTrackProgressController _trackProgress;
  final NavLiveSyncController _liveSync;
  final NavJunctionAndReverseHelper _junctionHelper;
  final ActiveNavigationHostController? Function() _hostController;
  final String Function() _activeTrailId;
  final String Function() _localeCode;
  final bool Function() _ro;
  final AppLocalizations? Function() _cachedL10n;
  final ml.Geographic? Function() _currentGeoFix;
  final ml.Geographic? Function() _reportGeoFix;
  final double? Function() _lastKnownAltitudeM;
  final GpsHealthWatchdog Function() _gpsWatchdog;
  final ValueNotifier<double?> _verticalAccuracyNotifier;
  final ValueNotifier<bool> _barometerActiveNotifier;
  final OffTrailRerouteResult? Function() _rescueRoute;
  final Future<void> Function(BuildContext context) _onOpenLiveGroupSheet;
  final Future<void> Function() _onToggleVoiceCoach;
  final Future<void> Function() _onPinHighlightPressed;
  final VoidCallback _onPersistNow;
  final void Function(void Function()) _setState;

  final ValueNotifier<DateTime?> simulatedSolarTimeNotifier =
      ValueNotifier<DateTime?>(null);
  final ValueNotifier<bool> modalSheetOpenNotifier = ValueNotifier<bool>(false);
  final DraggableScrollableController waypointSheetController =
      DraggableScrollableController();

  Waypoint? selectedWaypoint;
  ml.MapController? controller;
  ml.StyleController? pendingStyle;
  ml.MapOptions? mapOptions;
  int activePointers = 0;

  /// Set once the first native map was created; a re-created map then opens
  /// at the current position instead of the trail start.
  bool mapCreatedOnce = false;

  void detachMapForHostHidden() {
    // The MapLibreMap leaves the tree in the rebuild below; forget it now
    // so camera follow and source pushes stop touching it.
    _mapSources.detachStyle();
    _junctionHelper.junctionPreviewLayerAdded = false;
    controller = null;
    pendingStyle = null;
    mapOptions = null;
    activePointers = 0;
  }

  ml.Geographic mapInitCenter() => safeInitCenter([
    if (mapCreatedOnce) _currentGeoFix(),
    _initialCenter,
    _baseResponse.shapeAsGeographic.firstOrNull,
  ], fallback: const ml.Geographic(lat: 45.9, lon: 25.0));

  void onMapCreated(ml.MapController mapController) {
    controller = mapController;
    mapCreatedOnce = true;
    if (_ref.read(map3dProvider) && !CrashLoopGuard.instance.isSafeStart) {
      unawaited(apply3dCamera(mapController, true));
    }
    final pending = pendingStyle;
    if (pending != null) {
      pendingStyle = null;
      unawaited(onStyleLoaded(pending));
    }
  }

  void handleStyleLoadedCallback(ml.StyleController style) {
    if (controller == null) {
      pendingStyle = style;
      return;
    }
    unawaited(onStyleLoaded(style));
  }

  void onMapEvent(ml.MapEvent event) {
    if (event is ml.MapEventClick) {
      _liveSync.selectedGroupMember.value = null;
      if (selectedWaypoint != null && _isMounted()) {
        _setState(() => selectedWaypoint = null);
      }
    } else if (event is ml.MapEventMoveCamera) {
      _cameraFollow.syncCompassBearing(event.camera.bearing);
    } else if (event is ml.MapEventStartMoveCamera &&
        event.reason == ml.CameraChangeReason.apiGesture &&
        activePointers <= 1 &&
        _cameraFollow.followEnabled) {
      _cameraFollow.onPanStart();
    }
  }

  void onWaypointSelected(Waypoint wp) {
    if (!_isMounted() || selectedWaypoint == wp) return;
    _setState(() => selectedWaypoint = wp);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isMounted() && waypointSheetController.isAttached) {
        waypointSheetController.animateTo(
          0.35,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> onStyleLoaded(ml.StyleController style) async {
    _mapSources.beginStyleLoad(style);
    _junctionHelper.junctionPreviewLayerAdded = false;
    try {
      await _mapSources.addTrailOutline(style);
      await _mapSources.initBreadcrumbLayers(
        style,
        _ref.read(_navProviderInstance).breadcrumb,
      );
      if (!_isRecording) {
        await _mapSources.initOffTrailLayers(
          style,
          _trackProgress.offTrailListenable.value,
        );
        if (_junctionHelper.selectedJunctionAlt.value != null) {
          await _junctionHelper.pushJunctionPreviewToMap(
            _junctionHelper.selectedJunctionAlt.value,
            style: style,
          );
        }
      }
      await _mapSources.initRescueLayers(style, _rescueRoute());
      final localSettings = _ref.read(localSettingsProvider);
      await resyncTerrainIntel(
        style: style,
        showAvalancheSlope: localSettings.showAvalancheSlope,
        showSolarShadows: localSettings.showSolarShadows,
      );
    } catch (e) {
      debugPrint('NavigationScreen: onStyleLoaded failed — $e');
    }
  }

  ml.Geographic resolveTerrainCenter() =>
      _currentGeoFix() ??
      _trackProgress.navTrackPoints.firstOrNull?.geographic ??
      const ml.Geographic(lat: 45.4457, lon: 25.4563);

  /// Single entry point for refreshing avalanche-slope and solar-shadow raster
  /// layers on the active map style (N13).
  Future<void> resyncTerrainIntel({
    ml.StyleController? style,
    bool? showAvalancheSlope,
    bool? showSolarShadows,
    DateTime? solarTime,
    ml.Geographic? center,
  }) => _mapSources.syncTerrainIntelLayers(
    style: style,
    showAvalancheSlope:
        showAvalancheSlope ?? _ref.read(showAvalancheSlopeProvider),
    showSolarShadows: showSolarShadows ?? _ref.read(showSolarShadowsProvider),
    solarTime: solarTime ?? simulatedSolarTimeNotifier.value ?? DateTime.now(),
    center: center ?? resolveTerrainCenter(),
  );

  void openNavMenu(BuildContext context, AppLocalizations localizations) {
    unawaited(_openNavMenuAsync(context, localizations));
  }

  Future<void> _openNavMenuAsync(
    BuildContext context,
    AppLocalizations localizations,
  ) async {
    final isPaused = _ref.read(_statsProviderInstance).isPaused;
    final trail = _isRecording
        ? null
        : _ref.read(trailProvider(_activeTrailId())).value;
    final eta = _trackProgress.etaListenable.value;
    final pts = _trackProgress.navTrackPoints;
    final currentAlt = (eta != null && eta.currentEleM > 0)
        ? eta.currentEleM
        : _lastKnownAltitudeM();
    final group = _liveSync.groupSession.value;
    final groupCount = group?.members.length ?? 0;
    final is3d = _ref.read(map3dProvider);
    final acc = _trackProgress.effectiveGpsAccuracy.value;
    final gpsValue = acc.isFinite && acc > 0 ? '±${acc.round()} m' : null;
    final hasGpx = trail?.expand?.gpx != null;
    final startEle = !hasGpx && pts.isNotEmpty && pts.first.ele > 0
        ? formatElevation(pts.first.ele)
        : null;
    final endEle = !hasGpx && pts.isNotEmpty && pts.last.ele > 0
        ? formatElevation(pts.last.ele)
        : null;

    modalSheetOpenNotifier.value = true;
    try {
      await showNavMenuSheet(
        context,
        isPaused: isPaused,
        destinationName: trail?.name,
        etaLabel: eta == null ? null : formatDuration(eta.remainingDuration),
        currentAltitudeM: currentAlt,
        trail: trail,
        livePositionMeters: _trackProgress.liveTrackMeters,
        startLabel: startEle,
        endLabel: endEle,
        liveLocationValue: _liveSync.firstHeartbeatSent
            ? localizations.nav_menu_live_on
            : localizations.nav_menu_live_off,
        groupValue: groupCount > 0
            ? localizations.nav_menu_group_count(groupCount)
            : null,
        alertsValue: localizations.nav_menu_alerts_summary,
        layers3dValue: is3d ? localizations.nav_menu_layers_3d_on : null,
        gpsDetailsValue: gpsValue,
        onTogglePause: () {
          _statsNotifier.togglePause();
          _onPersistNow();
        },
        onLiveLocation: () => unawaited(_onOpenLiveGroupSheet(context)),
        onGroup: () => unawaited(_onOpenLiveGroupSheet(context)),
        onAlerts: () => unawaited(_onToggleVoiceCoach()),
        onSwitchTrail: _isRecording
            ? null
            : () => _hostController()?.minimise(),
        onAddWaypoint:
            !_isRecording && isLiveSummaryTrailId(_activeTrailId())
            ? () => unawaited(_onPinHighlightPressed())
            : () => unawaited(openWazeReportSheet(context)),
        onLayersAnd3d: () => unawaited(_openLayersAnd3dSheet(context)),
        onGpsDetails: () => unawaited(
          GpsDiagnosticsSheet.show(
            context,
            snapshotListenable: _gpsWatchdog().snapshotNotifier,
            fallbackHorizontalAccuracyM:
                _trackProgress.effectiveGpsAccuracy.value,
            verticalAccuracyM: _verticalAccuracyNotifier.value,
            barometerActive: _barometerActiveNotifier.value,
          ),
        ),
      );
    } finally {
      modalSheetOpenNotifier.value = false;
    }
  }

  Future<void> _openLayersAnd3dSheet(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: tokens.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => Consumer(
        builder: (ctx, ref, _) {
          final is3d = ref.watch(map3dProvider);
          return SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Icon(
                    Icons.layers_outlined,
                    color: tokens.actionPrimary,
                  ),
                  title: Text(l10n.nav_map_layers),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: tokens.inkSecondary,
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    showMapLayersSheet(
                      context,
                      showTerrainSafetyLayers: true,
                    );
                  },
                ),
                SwitchListTile(
                  secondary: Icon(
                    Icons.terrain_outlined,
                    color: tokens.actionPrimary,
                  ),
                  title: Text(l10n.map_3d),
                  value: is3d,
                  onChanged: (_) => ref.read(map3dProvider.notifier).toggle(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showLiveReportQueuedToast(String? message) {
    if (!_isMounted() || message == null || message.isEmpty) return;
    _ref
        .read(toastProvider.notifier)
        .add(
          ToastMessage(
            type: ToastType.info,
            icon: FontAwesomeIcons.cloudArrowUp,
            text: message,
          ),
        );
  }

  void _showWaitingForPositionToast(String message) {
    if (!_isMounted() || message.isEmpty) return;
    _ref.read(toastProvider.notifier).add(buildWaitingForPositionToast(message));
  }

  Future<void> openWazeReportSheet(BuildContext context) async {
    final pos = _reportGeoFix();
    if (pos == null) {
      final l10n = AppLocalizations.of(context) ?? _cachedL10n();
      if (l10n != null) {
        _showWaitingForPositionToast(l10n.nav_waiting_for_position);
      }
      return;
    }
    final submission = await showWazeReportSheet(
      context,
      isRo: _ro(),
      userLat: pos.lat,
      userLon: pos.lon,
    );
    if (submission == null || !_isMounted()) return;

    final outbox = _ref.read(liveOutboxProvider.notifier);
    await _liveSync.submitWazeReport(
      submission: submission,
      pos: pos,
      ele: _lastKnownAltitudeM(),
      alongTrackM: _trackProgress.lastMatchedAlongTrackM,
      enqueueInOutbox: () async => (await outbox.enqueueReport(
        trailId: _liveSync.effectiveTrailId,
        category: submission.category,
        note: submission.note,
        lat: pos.lat,
        lon: pos.lon,
        ele: _lastKnownAltitudeM(),
        alongTrackM: _trackProgress.lastMatchedAlongTrackM,
        photoJpegBytes: submission.photoJpegBytes,
        photoVerified: submission.photoVerified,
      )).id,
      onQueued: () => _showLiveReportQueuedToast(
        _isMounted() ? AppLocalizations.of(context)?.live_report_queued : null,
      ),
    );
  }

  Future<void> handleVoteReport(
    TrailReportModel report,
    TrailReportVoteType vote,
  ) async {
    final outbox = _ref.read(liveOutboxProvider.notifier);
    await _liveSync.submitReportVote(
      report: report,
      vote: vote,
      enqueueInOutbox: () =>
          outbox.enqueueVote(reportId: report.id, vote: vote),
      onQueued: () => _showLiveReportQueuedToast(
        _isMounted()
            ? AppLocalizations.of(_ref.context)?.live_report_queued
            : null,
      ),
    );
  }

  Future<void> openPeakFinderSheet(BuildContext context) async {
    await _peakFinder.ensureLoaded();
    if (!_isMounted()) return;
    // A7 filtered fix (the camera follow controller is fed the filtered
    // position), else the track start, else Bucegi.
    ml.Geographic observer() =>
        _currentGeoFix() ??
        _trackProgress.navTrackPoints.firstOrNull?.geographic ??
        const ml.Geographic(lat: 45.4457, lon: 25.4563);

    var center = observer();
    // Observer height: barometer (A8) when known, else the DEM — never GPS.
    // NAV-07: run initial 720-ray panorama off the UI isolate via terrain worker.
    final initialPanorama = await _trackProgress.computePeakPanorama(
      finder: _peakFinder,
      lat: center.lat,
      lon: center.lon,
      observerGroundEleM: _statsNotifier.baroAltitudeM,
      localeCode: _localeCode(),
    );
    if (!_isMounted()) return;
    final panorama = ValueNotifier<HorizonPanorama>(initialPanorama);
    var closed = false;
    var computing = false;
    var recomputePending = false;

    Future<void> recompute() async {
      if (closed) return;
      if (computing) {
        recomputePending = true;
        return;
      }
      computing = true;
      try {
        do {
          recomputePending = false;
          final at = observer();
          final next = await _trackProgress.computePeakPanorama(
            finder: _peakFinder,
            lat: at.lat,
            lon: at.lon,
            observerGroundEleM: _statsNotifier.baroAltitudeM,
            localeCode: _localeCode(),
          );
          if (!closed && _isMounted()) {
            center = at;
            panorama.value = next;
          }
        } while (!closed && _isMounted() && recomputePending);
      } catch (e) {
        debugPrint('NavigationScreen: peak finder recompute failed — $e');
      } finally {
        computing = false;
      }
    }

    if (_ref.read(onlineStatusProvider)) {
      unawaited(
        Future.wait<void>([
              _demGrid.prefetchRadius(
                center.lat,
                center.lon,
                radiusMeters: kPeakFinderFineRadiusM,
                maxTiles: kPeakFinderFineMaxTiles,
              ),
              _demGrid.prefetchCoarseRadius(
                center.lat,
                center.lon,
                radiusMeters: kPeakFinderCoarseRadiusM,
                maxTiles: kPeakFinderCoarseMaxTiles,
              ),
            ])
            .timeout(const Duration(seconds: 20), onTimeout: () => const [])
            .then((_) => recompute(), onError: (Object _) => recompute()),
      );
    }

    void onFix() {
      final at = observer();
      if (ml.SphericalGreatCircle(center).distanceTo(at) >
          kPeakFinderRecomputeMoveM) {
        unawaited(recompute());
      }
    }

    _cameraFollow.rawFixNotifier.addListener(onFix);
    try {
      if (!_isMounted() || !context.mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => PeakFinderSheet(
          panorama: panorama,
          finder: _peakFinder,
          // The sheet's list tile already pops itself (no second pop here:
          // it could close the route under the sheet).
          onSelectPeak: (peak) {
            unawaited(
              controller?.safeAnimateCamera(
                center: ml.Geographic(lat: peak.lat, lon: peak.lon),
                nativeDuration: const Duration(milliseconds: 500),
                tag: 'peak_finder',
              ),
            );
          },
        ),
      );
    } finally {
      closed = true;
      _cameraFollow.rawFixNotifier.removeListener(onFix);
      _demGrid.clearCoarseTiles();
      // `panorama` is not disposed: the sheet may still be animating out and
      // listening; it is garbage-collected with the closure.
    }
  }

  void dispose() {
    simulatedSolarTimeNotifier.dispose();
    modalSheetOpenNotifier.dispose();
    waypointSheetController.dispose();
  }
}
