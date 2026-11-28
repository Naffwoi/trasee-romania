import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/navigation/nav_alerts_weather_coordinator.dart';
import 'package:hiiko/services/navigation/nav_camera_follow_controller.dart';
import 'package:hiiko/services/navigation/nav_junction_and_reverse_helper.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/services/power/radio_sync_scheduler.dart';
import 'package:hiiko/services/tracelet_position_source.dart';
import 'package:hiiko/util/map/compass_rate_policy.dart';
import 'package:hiiko/util/navigation/baro_altitude_filter.dart';
import 'package:hiiko/util/navigation/cooperative_gps_fusion.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart';
import 'package:hiiko/util/navigation/nav_fix_pipeline.dart';
import 'package:hiiko/util/navigation/nav_trace.dart';
import 'package:maplibre/maplibre.dart' as ml;

class NavPositionPipelineCoordinator {
  NavPositionPipelineCoordinator({
    required this._ref,
    required BuildContext Function() contextGetter,
    required this._isMounted,
    required this._isRecording,
    required this._initialPosition,
    required this._demGrid,
    required this._navNotifier,
    required this._statsNotifier,
    required this._cameraFollow,
    required this._trackProgress,
    required this._liveSync,
    required this._alertNotificationService,
    required this._alertsWeather,
    required this._junctionHelper,
    required this._activeTrailId,
    required this._uiVisible,
    required this._mapShown,
    required this._cachedL10n,
    required this._onToast,
    required this._onPersistNow,
    required this._activeTrailSegmentHint,
  }) : _context = contextGetter;

  final WidgetRef _ref;
  final BuildContext Function() _context;
  final bool Function() _isMounted;
  final bool _isRecording;
  final geo.Position? _initialPosition;
  final DemTileGrid _demGrid;
  final Navigation _navNotifier;
  final NavigationStatsNotifier _statsNotifier;
  final NavCameraFollowController _cameraFollow;
  final NavTrackProgressController _trackProgress;
  final NavLiveSyncController _liveSync;
  final NavAlertNotificationService _alertNotificationService;
  final NavAlertsWeatherCoordinator _alertsWeather;
  final NavJunctionAndReverseHelper _junctionHelper;
  final String Function() _activeTrailId;
  final bool Function() _uiVisible;
  final bool Function() _mapShown;
  final AppLocalizations? Function() _cachedL10n;
  final void Function(ToastType type, String text) _onToast;
  final VoidCallback _onPersistNow;
  final int? Function() _activeTrailSegmentHint;

  late final TraceletPositionSource positionSource;
  late final Stream<geo.Position> positionStream;
  StreamSubscription<geo.Position>? _sub;

  late final MountainMotionChannel motionChannel;
  late final MountainPowerEngine powerEngine;
  late final NavFixPipeline fixPipeline;
  late final GpsHealthWatchdog gpsWatchdog;
  late final RadioSyncScheduler radioScheduler;

  final ValueNotifier<MountainPowerState> powerStateNotifier =
      ValueNotifier<MountainPowerState>(MountainPowerState.movingActive);
  final ValueNotifier<({bool locked, int count, int total})>
  warmupStateNotifier = ValueNotifier((locked: true, count: 0, total: 6));
  final ValueNotifier<double?> verticalAccuracyNotifier = ValueNotifier<double?>(
    null,
  );
  final ValueNotifier<bool> barometerActiveNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<double?> currentSpeedKmhNotifier = ValueNotifier<double?>(
    null,
  );
  final ValueNotifier<double?> currentAltitudeMNotifier =
      ValueNotifier<double?>(null);

  CompassRateConfig compassRateCfg = CompassRateConfig.disabled;
  StreamSubscription<CompassHeadingReading?>? _headingSub;
  ProviderSubscription<Stream<CompassHeadingReading?>>? _compassProviderSub;
  StreamSubscription<MountainMotionEvent>? _motionSub;
  Timer? _powerWatchdogTimer;
  Duration? _appliedCompassPeriod;

  bool frozen = false;
  int? latestBatteryPercent;
  double? lastKnownAltitudeM;
  double latestWalkedDistanceM = 0.0;
  SelfGpsObservation? lastRawSelfFix;
  double? lastRawSpeed;
  double? lastRawHeading;
  bool dotHeld = false;

  void startMotionAndWatchdogTimers() {
    _motionSub = motionChannel.events.listen((event) {
      if (event.batteryPercent != null) {
        latestBatteryPercent = event.batteryPercent;
      }
      if (event.kind == MountainMotionEventKind.steps &&
          event.stepsTotal != null) {
        gpsWatchdog.onStepsTotal(event.stepsTotal!);
      }
      powerEngine.ingestMotionEvent(event);
    });
    unawaited(motionChannel.startStepMonitoring());
    unawaited(
      motionChannel.getBatterySnapshot().then((snap) {
        latestBatteryPercent = snap.batteryPercent;
        powerEngine.ingestBatterySnapshot(snap);
      }),
    );
    unawaited(refreshBatteryHealthStatus());
    _powerWatchdogTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      powerEngine.evaluateTick();
      unawaited(
        motionChannel.getBatterySnapshot().then((snap) {
          latestBatteryPercent = snap.batteryPercent;
          powerEngine.ingestBatterySnapshot(snap);
        }),
      );
      unawaited(refreshBatteryHealthStatus());
      _alertsWeather.evaluateReturnToStartTimerTick();
    });
  }

  void initFixPipeline({required String? recordingCosting}) {
    fixPipeline = NavFixPipeline(
      engine: powerEngine,
      isRecording: _isRecording,
      consumeTierChange: positionSource.consumeTierChange,
      isActive: _isMounted,
      seed: _initialPosition,
      strideStore: StrideStore(),
      // A8 / G1b I-4: FilteredFix.altitudeM = barometer when present.
      fusedAltitudeM: () => _statsNotifier.baroAltitudeM,
      activeSegmentHint: _activeTrailSegmentHint,
    );
    if (_isRecording && recordingCosting == 'bicycle') {
      fixPipeline.setCycling(true);
      unawaited(positionSource.setCycling(true));
    }
    unawaited(fixPipeline.loadStride());
    warmupStateNotifier.value = (
      locked: fixPipeline.isWarmupLocked,
      count: fixPipeline.warmupAcceptedFixes,
      total: fixPipeline.warmupRequiredFixes,
    );
  }

  void subscribeToPositionStream() {
    unawaited(_sub?.cancel());
    _sub = positionStream.listen(
      (pos) {
        // HOT PATH — one call per GPS fix for the whole session. Zero
        // provider lookups here by design: every ref.read hashes the family
        // argument, which deep-walks the full route shape (see the
        // _navProviderInstance field docs).
        final result = fixPipeline.onPosition(pos);
        final nextWarmup = (
          locked: fixPipeline.isWarmupLocked,
          count: fixPipeline.warmupAcceptedFixes,
          total: fixPipeline.warmupRequiredFixes,
        );
        if (warmupStateNotifier.value != nextWarmup) {
          warmupStateNotifier.value = nextWarmup;
        }
        if (!result.isSeed) {
          gpsWatchdog.onRawFix(result.raw);
          if (result.raw.isValid && pos.speed.isFinite && pos.speed >= 0) {
            _alertsWeather.evaluateDriveAway(
              speedMps: pos.speed,
              timestamp: result.raw.time,
            );
          }
          if (result.verdict.accepted && result.filtered != null) {
            gpsWatchdog.onAcceptedFix(result.raw);
          } else if (!result.verdict.accepted &&
              result.verdict.reason != null) {
            gpsWatchdog.onRejectedFix(
              result.verdict.reason!,
              result.raw.accuracyM,
              0,
            );
          }
        }
        final f = result.filtered;
        // Rejected by the gate or the filter: nothing downstream sees it.
        if (f == null) return;
        if (result.isSeed) {
          // Last-known / marker seed: shown, never recorded or trusted.
          _cameraFollow.onFix(lat: f.lat, lon: f.lon, accuracy: f.accuracyM);
          NavTrace.instance.dot(DotSource.raw, f.lat, f.lon);
          return;
        }

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        // C-1 adapter (G2 note 3): the fix's own time, so fusion's 6 s
        // freshness and G2's fix_age_s age a fix from when it was taken.
        lastRawSelfFix = selfObservationFromFilteredFix(f);
        lastRawSpeed = f.speedMps;
        lastRawHeading = f.courseDeg ?? lastRawHeading;

        final fused = _trackProgress.fuseIncomingFix(
          lastRawSelfFix!,
          rawAccuracy: f.accuracyM,
          nowMs: nowMs,
        );

        // The group, standing together, says this fix is a jump (B4): keep
        // the dot where it is; nothing is recorded, no distance is added, and
        // the barometer is not anchored to a rejected jump's DEM elevation.
        if (fused?.source == FusedGpsSource.consensusHold) {
          NavTrace.instance.dot(
            DotSource.frozen,
            _cameraFollow.latestLat ?? f.lat,
            _cameraFollow.latestLon ?? f.lon,
          );
          return;
        }

        // A8: terrain anchor for the barometer (DEM under a good accepted fix;
        // GPS altitude is never an anchor). Load the tile under the fix when
        // it is missing; the grid de-duplicates concurrent loads.
        if (pos.accuracy <= BaroAltitudeFilter.maxAnchorAccuracyM) {
          final demEle = _demGrid.sampleElevation(pos.latitude, pos.longitude);
          if (demEle != null) {
            _statsNotifier.onTerrainElevation(
              demEle,
              accuracyM: pos.accuracy,
              at: f.time,
            );
          } else if (_ref.read(onlineStatusProvider)) {
            final tile = DemTileGrid.latLonToTile(pos.latitude, pos.longitude);
            unawaited(_demGrid.ensureTileLoaded(tile.x, tile.y));
          }
        }
        final baroAlt = _statsNotifier.baroAltitudeM;
        final vAcc = f.verticalAccuracyM ?? result.raw.verticalAccuracyM;
        if (verticalAccuracyNotifier.value != vAcc) {
          verticalAccuracyNotifier.value = vAcc;
        }
        final baroActive = baroAlt != null;
        if (barometerActiveNotifier.value != baroActive) {
          barometerActiveNotifier.value = baroActive;
        }
        final usableAlt = baroAlt ?? f.altitudeM ?? result.raw.altitudeM;
        if (usableAlt != null) {
          lastKnownAltitudeM = usableAlt;
          if (currentAltitudeMNotifier.value != usableAlt) {
            currentAltitudeMNotifier.value = usableAlt;
          }
        }

        final effectiveLat = fused?.lat ?? f.lat;
        final effectiveLon = fused?.lon ?? f.lon;
        final effectiveAcc = fused?.accuracy ?? f.accuracyM;
        final fix = ml.Geographic(lat: effectiveLat, lon: effectiveLon);

        // G1a A3 stationary hold: the dot stays put while the filter says
        // the user stands still (a gate re-anchor may still move it).
        dotHeld =
            f.stationary &&
            !result.reanchored &&
            _cameraFollow.latestLat != null;
        // C-8: the dot is drawn from the progress controller's
        // displayPosition (recordings: the filtered fix as it is).
        _trackProgress.onFilteredFix(f);

        // Frozen (manually paused and/or stationary) must not append to the
        // breadcrumb — that's the data persisted to disk and exported as the
        // saved trail's GPX. Maneuver-advance detection keeps running.
        final advanced = _navNotifier.onPosition(
          fix,
          // `null`, never a fabricated 0, when there is no real altitude
          // (computeTrailMetrics skips waypoints without `ele`).
          altitude: usableAlt,
          heading: f.courseDeg,
          speed: f.speedMps,
          accuracy: effectiveAcc,
          recordBreadcrumb: !frozen && !f.isWarmup,
          time: f.time,
        );
        _statsNotifier.onFilteredFix(f, reanchor: result.reanchored);
        final nextSpeedKmh = (f.speedMps.isFinite && f.speedMps >= 0)
            ? f.speedMps * 3.6
            : null;
        if (currentSpeedKmhNotifier.value != nextSpeedKmh) {
          currentSpeedKmhNotifier.value = nextSpeedKmh;
        }
        _alertsWeather.evaluateSummitArrival(
          lat: effectiveLat,
          lon: effectiveLon,
        );
        _alertsWeather.lastReturnEvalLat = effectiveLat;
        _alertsWeather.lastReturnEvalLon = effectiveLon;
        _alertsWeather.lastFixStationary = f.stationary;
        _alertsWeather.evaluateReturnToStart(
          lat: effectiveLat,
          lon: effectiveLon,
          isStationary: f.stationary,
          timestamp: f.time,
        );
        _cameraFollow.onFix(
          lat: effectiveLat,
          lon: effectiveLon,
          accuracy: effectiveAcc,
          gpsHeading: f.courseDeg ?? pos.heading,
          gpsSpeed: f.speedMps,
          deadbandDeg: compassRateCfg.deadbandDeg,
          // A gate re-anchor corrects a wrong position: let the dot move.
          stationary: f.stationary && !result.reanchored,
          fixTime: f.time,
          stepsPerSecond: powerEngine.stepsPerSecond,
          // G3 C8: the marker follows displayPosition, not this fix.
          moveMarker: false,
        );
        NavTrace.instance.dot(
          f.stationary
              ? DotSource.frozen
              : (fused != null && fused.source != FusedGpsSource.self
                    ? DotSource.fused
                    : DotSource.filtered),
          _cameraFollow.latestLat ?? effectiveLat,
          _cameraFollow.latestLon ?? effectiveLon,
        );
        // Same position that just drove the map marker, so the map marker
        // and the elevation chart's marker never disagree. Not gated on
        // _frozen — a paused user's position is still valid.
        final matcher = _trackProgress.trackMatcher;
        if (!_isRecording && matcher != null) {
          _trackProgress.handleNavMatchFix(
            pos,
            fix,
            displayFix:
                ((fused == null || fused.source == FusedGpsSource.self) &&
                    f.displayLat != null &&
                    f.displayLon != null)
                ? ml.Geographic(lat: f.displayLat!, lon: f.displayLon!)
                : null,
            matcher: matcher,
            effectiveAccuracy: effectiveAcc,
            fusedSource: fused?.source ?? FusedGpsSource.self,
            nowMs: nowMs,
          );
          if (_junctionHelper.localCatalogTrailsWithGpx.isNotEmpty) {
            _trackProgress.observeCatalogPathChange(
              position: fix,
              catalogTrails: _junctionHelper.localCatalogTrailsWithGpx,
              crossTrackToActiveM:
                  matcher.nearestProjection(fix)?.crossTrackMeters ??
                  _trackProgress.lastCrossTrackMeters,
              remainingPlannedSec:
                  _trackProgress.etaListenable.value?.remainingSeconds
                      .toDouble(),
            );
            _junctionHelper.evaluateJunctionAlternatives(position: fix);
          }
        }
        _liveSync.onLiveCommunityFix(
          ml.Geographic(lat: f.lat, lon: f.lon),
          usableAlt,
        );
        if (advanced) {
          _onPersistNow();
        }
      },
      onError: (Object error) {
        debugPrint('NavigationScreen: GPS stream error — $error');
      },
    );
  }

  Future<void> refreshBatteryHealthStatus() async {
    final status = await motionChannel.getBatteryHealthStatus();
    if (!_isMounted()) return;
    gpsWatchdog.onBatteryStatus(status);
  }

  void handleWatchdogRestartRequested() {
    if (!_isMounted()) return;
    NavTrace.instance.event('gps_watchdog_restart', {
      'attempts': gpsWatchdog.snapshot.autoRecoveryAttempts,
      'issue': gpsWatchdog.snapshot.issue.name,
    });
    subscribeToPositionStream();
    unawaited(positionSource.requestSingleFix());
    final ctx = _context();
    final l10n =
        (_isMounted() ? AppLocalizations.of(ctx) : null) ?? _cachedL10n();
    if (l10n != null) {
      _onToast(ToastType.warning, l10n.gpsHealthRestartedToast);
    }
  }

  void handleBatterySaverBlockingNotify() {
    if (!_isMounted()) return;
    final ctx = _context();
    final l10n =
        (_isMounted() ? AppLocalizations.of(ctx) : null) ?? _cachedL10n();
    if (l10n == null) return;
    unawaited(
      _alertNotificationService.showBatterySaverWarning(
        title: l10n.gpsHealthBatteryWarningTitle,
        body: l10n.gpsHealthBatteryWarningBody,
      ),
    );
  }

  /// G3 C8: the dot (and the follow camera) are driven by the progress
  /// controller's display position — snapped, coasted or tethered.
  void onDisplayPositionChanged() {
    final p = _trackProgress.displayPosition.value;
    if (p == null || dotHeld) return;
    _cameraFollow.animateMarkerTo(p.lat, p.lon, p.accuracyM);
  }

  List<PeerGpsObservation> peerObservations(int nowMs) {
    final session = _liveSync.groupSession.value;
    if (session == null) return const <PeerGpsObservation>[];
    final peers = session.peers;
    if (peers.isEmpty) return const <PeerGpsObservation>[];
    return <PeerGpsObservation>[
      for (final p in peers)
        if (!p.viaBluetooth || p.bleHopCount == 0)
          PeerGpsObservation(
            memberId: p.memberId,
            lat: p.lat,
            lon: p.lon,
            accuracy: p.accuracy,
            ele: p.ele,
            // No timestamp = unknown age = never fused (B4).
            updatedAtMs: p.updatedAt?.millisecondsSinceEpoch ?? 0,
            fixTime: p.updatedAt,
            stale: p.updatedAt == null || isStaleWireAccuracy(p.accuracy),
          ),
    ];
  }

  void syncCompassSamplingRate() {
    final rateCfg = resolveCompassRatePolicy(
      uiVisible: _mapShown(),
      headingUp: _cameraFollow.headingUp,
      isStationary: powerEngine.isStationarySleep,
      expeditionMode: powerEngine.effectiveExpeditionMode,
    );
    compassRateCfg = rateCfg;
    final desired = rateCfg.sensorEnabled ? rateCfg.samplingPeriod : null;
    if (desired == _appliedCompassPeriod &&
        (desired == null) == (_compassProviderSub == null)) {
      return;
    }
    _appliedCompassPeriod = desired;
    _headingSub?.cancel();
    _headingSub = null;
    _compassProviderSub?.close();
    _compassProviderSub = null;

    if (desired != null) {
      // A6: the app-wide true-north compass (rotation vector / CoreMotion)
      // with its real accuracy. Native rate is fixed at kCompassSamplePeriod
      // (50 ms); the policy only switches the sensor on/off and sets the
      // deadband.
      _compassProviderSub = _ref.listenManual<Stream<CompassHeadingReading?>>(
        liveCompassProvider,
        (_, stream) {
          _headingSub?.cancel();
          _headingSub = stream.listen(
            (reading) {
              if (reading == null) return;
              _cameraFollow.onHeading(
                reading.heading,
                deadbandDeg: compassRateCfg.deadbandDeg,
                accuracyDeg: reading.accuracy,
              );
            },
            onError: (Object error) {
              debugPrint('NavigationScreen: heading sensor error — $error');
            },
          );
        },
        fireImmediately: true,
      );
    }
    _cameraFollow.syncHeadingSensorActive(_compassProviderSub != null);
  }

  void syncCoasterTimer() => _trackProgress.syncCoasterTimer(
    uiVisible: _uiVisible(),
    isStationarySleep: powerEngine.isStationarySleep,
  );

  ml.Geographic? currentGeoFix() {
    final lat = _cameraFollow.latestLat;
    final lon = _cameraFollow.latestLon;
    if (lat != null && lon != null) {
      return ml.Geographic(lat: lat, lon: lon);
    }
    final seed = _initialPosition;
    if (seed != null) {
      return ml.Geographic(lat: seed.latitude, lon: seed.longitude);
    }
    return null;
  }

  /// Reports, photos and SOS: the last raw accepted own fix (≤ 60 s), never
  /// the snapped / coasted dot (G3 C6, amendments R-8).
  ml.Geographic? reportGeoFix() {
    final raw = _trackProgress.positionForReports();
    if (raw != null) return ml.Geographic(lat: raw.lat, lon: raw.lon);
    return currentGeoFix();
  }

  /// Body of the Android foreground-service notification for this session.
  ///
  /// Recording says what it is doing; navigating names the trail being
  /// followed, which is the only thing that distinguishes the two sessions
  /// from the notification shade. Falls back to the recording wording while
  /// the trail model is still loading (or failed to load) — the listener in
  /// `initState` rewrites the text if the name lands later.
  String notificationText(AppLocalizations localizations) {
    if (_isRecording) {
      return localizations.location_tracking_notification_text;
    }
    final name =
        _trackProgress.activeTrailName ??
        _ref.read(trailProvider(_activeTrailId())).value?.name;
    return name == null || name.isEmpty
        ? localizations.location_tracking_notification_text
        : localizations.location_tracking_notification_text_navigating(name);
  }

  void dispose() {
    _sub?.cancel();
    _headingSub?.cancel();
    _compassProviderSub?.close();
    _motionSub?.cancel();
    unawaited(motionChannel.dispose());
    _powerWatchdogTimer?.cancel();
    gpsWatchdog.dispose();
    warmupStateNotifier.dispose();
    verticalAccuracyNotifier.dispose();
    barometerActiveNotifier.dispose();
    currentSpeedKmhNotifier.dispose();
    currentAltitudeMNotifier.dispose();
    powerStateNotifier.dispose();
    fixPipeline.dispose();
    powerEngine.dispose();
    radioScheduler.dispose();
  }
}
