import 'dart:async';
import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/navigation/nav_summit_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_environment_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart'
    show isLiveSummaryTrailId;
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/navigation/nav_lock_screen_presenter.dart';
import 'package:hiiko/services/navigation/nav_maneuver_helpers.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/live/group_alert_watcher.dart';
import 'package:hiiko/util/live/ridge_wind_alert_gate.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/drive_away_reminder_detector.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart' show NavTrackPoint;
import 'package:hiiko/util/navigation/nav_turn_steps.dart';
import 'package:hiiko/util/navigation/return_to_start_detector.dart';
import 'package:hiiko/util/navigation/sunset_alert_gate.dart';
import 'package:maplibre/maplibre.dart' as ml;

class NavAlertsWeatherCoordinator {
  NavAlertsWeatherCoordinator({
    required this._ref,
    required BuildContext Function() contextGetter,
    required this._isMounted,
    required this._isRecording,
    required this._demGrid,
    required this._trackProgress,
    required this._liveSync,
    required this._alertNotificationService,
    required this._powerEngine,
    required this._navProviderInstance,
    required this._statsProviderInstance,
    required this._activeTrailId,
    required this._activeResponse,
    required this._activeManeuverIndex,
    required this._hasSynthesizedAlternateManeuvers,
    required this._activeWaypointsOverride,
    required this._uiVisible,
    required this._isAppForeground,
    required this._isFrozen,
    required this._latestWalkedDistanceM,
    required this._currentGeoFix,
    required this._cachedL10n,
    required this._cachedUnit,
    required this._onPinHighlightPressed,
    required this._onOpenWazeReportSheet,
  }) : _context = contextGetter;

  final WidgetRef _ref;
  final BuildContext Function() _context;
  final bool Function() _isMounted;
  final bool _isRecording;
  final DemTileGrid _demGrid;
  final NavTrackProgressController _trackProgress;
  final NavLiveSyncController _liveSync;
  final NavAlertNotificationService _alertNotificationService;
  final MountainPowerEngine Function() _powerEngine;
  final NavigationProvider _navProviderInstance;
  final NavigationStatsNotifierProvider _statsProviderInstance;
  final String Function() _activeTrailId;
  final NavigateResponse Function() _activeResponse;
  final int Function(int providerIndex) _activeManeuverIndex;
  final bool Function() _hasSynthesizedAlternateManeuvers;
  final List<Waypoint>? Function() _activeWaypointsOverride;
  final bool Function() _uiVisible;
  final bool Function() _isAppForeground;
  final bool Function() _isFrozen;
  final double Function() _latestWalkedDistanceM;
  final ml.Geographic? Function() _currentGeoFix;
  final AppLocalizations? Function() _cachedL10n;
  final String Function() _cachedUnit;
  final Future<void> Function() _onPinHighlightPressed;
  final Future<void> Function(BuildContext context) _onOpenWazeReportSheet;

  late final NavLockScreenPresenter lockScreenPresenter;

  final SunsetAlertGate sunsetAlertGate = SunsetAlertGate();
  final ValueNotifier<SunsetAlertEvent?> activeSunsetAlert =
      ValueNotifier<SunsetAlertEvent?>(null);

  final RidgeWindAlertGate _ridgeWindAlertGate = RidgeWindAlertGate();
  TrailEnvironmentPayload? _trailEnvironment;
  String? _trailEnvironmentFetchedId;
  bool _trailEnvironmentFetchInFlight = false;
  final ValueNotifier<({int windPeakKmh, int etaMinutes})?>
  activeRidgeWindCard = ValueNotifier<({int windPeakKmh, int etaMinutes})?>(
    null,
  );
  final ValueNotifier<bool> activeFreezingChip = ValueNotifier<bool>(false);

  bool _summitCardShownThisSession = false;
  ({String name, double lat, double lon, double? elevationM})? _summitTarget;
  final ValueNotifier<({String name, double? elevationM})?> activeSummitCard =
      ValueNotifier<({String name, double? elevationM})?>(null);

  String? _lastBgNotifiedReportId;
  bool _didNotifyFinish = false;

  late final ReturnToStartDetector returnToStartDetector;
  final ValueNotifier<bool> returnToStartReminderVisible = ValueNotifier<bool>(
    false,
  );
  final DriveAwayReminderDetector driveAwayDetector =
      DriveAwayReminderDetector();
  final ValueNotifier<bool> driveAwayReminderVisible = ValueNotifier<bool>(
    false,
  );
  double? lastReturnEvalLat;
  double? lastReturnEvalLon;
  bool lastFixStationary = false;

  bool Function()? isPreStart;

  void resetForSwitchedTrail() {
    _trailEnvironment = null;
    _trailEnvironmentFetchedId = null;
    activeRidgeWindCard.value = null;
    activeFreezingChip.value = false;
  }

  void evaluateSunsetAlert() {
    if (!_isMounted() || _isRecording || (isPreStart?.call() ?? false)) return;
    final eta = _trackProgress.etaListenable.value;
    if (eta == null || eta.remainingSeconds <= 0) return;
    final now = DateTime.now();
    final etaFinish = now.add(Duration(seconds: eta.remainingSeconds));
    final fix = _currentGeoFix();
    final pts = _trackProgress.navTrackPoints;
    final lat = fix?.lat ?? (pts.isNotEmpty ? pts.last.lat : null);
    final lon = fix?.lon ?? (pts.isNotEmpty ? pts.last.lon : null);
    if (lat == null || lon == null) return;

    final forecast = _trackProgress.solarForecastListenable.value;
    final forecastSunset =
        forecast?.finishRidgeSunset.ridgeSunset ??
        forecast?.finishRidgeSunset.astroSunset;
    final SunsetAlertEvent? event;
    if (forecast != null && forecastSunset != null) {
      final isRidge = forecast.finishRidgeSunset.ridgeSunset != null;
      final gate = sunsetAlertGate;
      if (gate.isSnoozed) {
        event = null;
      } else if (etaFinish.isAfter(forecastSunset) &&
          !gate.afterSunsetFired) {
        event = gate.evaluate(
          etaFinish: etaFinish,
          lat: lat,
          lon: lon,
          solarForecast: forecast,
          now: now,
        );
      } else {
        event = gate.evaluate(
          etaFinish: etaFinish,
          lat: lat,
          lon: lon,
          solarForecast: forecast,
          now: now,
        );
      }
      if (event != null && event.sunsetTime != forecastSunset) {
        activeSunsetAlert.value = SunsetAlertEvent(
          tier: event.tier,
          sunsetTime: forecastSunset,
          isRidgeSunset: isRidge,
          etaFinish: event.etaFinish,
        );
        return;
      }
    } else {
      event = sunsetAlertGate.evaluate(
        etaFinish: etaFinish,
        lat: lat,
        lon: lon,
        solarForecast: forecast,
        now: now,
      );
    }
    if (event == null) return;
    activeSunsetAlert.value = event;

    if (!_uiVisible()) {
      final ctx = _context();
      final l10n =
          (_isMounted() ? AppLocalizations.of(ctx) : null) ?? _cachedL10n();
      if (l10n != null) {
        final hhMm = formatClock(event.sunsetTime.toLocal());
        final title = event.isAfterSunset
            ? l10n.nav_sunset_alert_after_title
            : l10n.nav_sunset_alert_30_title;
        final body = event.isAfterSunset
            ? l10n.nav_sunset_alert_after_body(hhMm)
            : l10n.nav_sunset_alert_30_body(hhMm);
        unawaited(
          _alertNotificationService.showSunset(title: title, body: body),
        );
      }
    }
  }

  /// RD11-6: best-effort authenticated fetch of `/live/trail/$id/environment`
  /// once per active server trail when online.
  void fetchTrailEnvironmentIfNeeded() {
    if (!_isMounted() || _isRecording) return;
    final trailId = _activeTrailId();
    if (!isLiveSummaryTrailId(trailId)) return;
    if (!_ref.read(onlineStatusProvider)) return;
    if (_trailEnvironmentFetchedId == trailId ||
        _trailEnvironmentFetchInFlight) {
      return;
    }
    _trailEnvironmentFetchInFlight = true;
    unawaited(
      _ref
          .read(apiProvider)
          .get<Map<String, dynamic>>('/live/trail/$trailId/environment')
          .then((res) {
            if (!_isMounted() ||
                _activeTrailId() != trailId ||
                res.data == null) {
              return;
            }
            _trailEnvironmentFetchedId = trailId;
            _trailEnvironment = TrailEnvironmentPayload.fromJson(res.data!);
            evaluateRidgeEnvironmentAlerts();
          })
          .catchError((Object _) {})
          .whenComplete(() {
            _trailEnvironmentFetchInFlight = false;
          }),
    );
  }

  /// RD11-6: evaluates once-per-day freezing chip and `< 60 min` danger ridge
  /// wind warning against the active track elevation profile.
  void evaluateRidgeEnvironmentAlerts() {
    if (!_isMounted() || _isRecording) return;
    final weather = _trailEnvironment?.weather;
    if (weather == null) return;
    final trailId = _activeTrailId();
    final now = DateTime.now();

    if (weather.freezingOnTrail &&
        !activeFreezingChip.value &&
        _ridgeWindAlertGate.shouldShowFreezingChip(
          trailKey: trailId,
          freezingOnTrail: true,
          now: now,
        )) {
      activeFreezingChip.value = true;
    }

    if (weather.ridgeWindSeverity.trim().toLowerCase() == 'danger' &&
        activeRidgeWindCard.value == null) {
      final pts = _trackProgress.navTrackPoints;
      final currentAlong =
          _trackProgress.lastMatchedAlongTrackM ??
          _trackProgress.liveTrackMeters.value ??
          0.0;
      final eta = _trackProgress.etaListenable.value;
      final upcoming = estimateUpcomingRidgeSegment(
        points: pts,
        currentAlongM: currentAlong,
        remainingSeconds: eta?.remainingSeconds,
        trailKey: trailId,
      );
      if (upcoming != null &&
          _ridgeWindAlertGate.shouldShowWindCard(
            segmentKey: upcoming.segmentKey,
            ridgeWindSeverity: weather.ridgeWindSeverity,
            etaToRidgeMinutes: upcoming.etaMinutes,
            now: now,
          )) {
        final peakKmh = max(
          weather.ridgeWindPeakKmh,
          max(weather.ridgeWindNowKmh, weather.ridgeGustNowKmh),
        ).round();
        activeRidgeWindCard.value = (
          windPeakKmh: peakKmh,
          etaMinutes: max(1, upcoming.etaMinutes),
        );
      }
    }
  }

  void refreshSummitTarget(Trail? trail) {
    if (_isRecording) {
      _summitTarget = null;
      return;
    }
    final waypoints =
        _activeWaypointsOverride() ??
        trail?.expand?.waypointsViaTrail ??
        const <Waypoint>[];
    Waypoint? peakWp;
    for (final wp in waypoints) {
      if (!wp.lat.isFinite || !wp.lon.isFinite) continue;
      final lower = (wp.name ?? '').toLowerCase();
      final isPeakName =
          lower.contains('vârf') ||
          lower.contains('varf') ||
          lower.contains('vf.') ||
          lower.contains('peak') ||
          lower.contains('summit');
      if (isPeakName) {
        peakWp ??= wp;
      }
    }

    final pts = _trackProgress.navTrackPoints;
    NavTrackPoint? highestPt;
    var minEle = double.infinity;
    var maxEle = double.negativeInfinity;
    for (final p in pts) {
      if (!p.lat.isFinite || !p.lon.isFinite || !p.ele.isFinite) continue;
      if (p.ele < minEle) minEle = p.ele;
      if (p.ele > maxEle) {
        maxEle = p.ele;
        highestPt = p;
      }
    }

    if (peakWp != null) {
      final wpEle =
          (highestPt != null &&
              isWithinSummitRadius(
                userLat: peakWp.lat,
                userLon: peakWp.lon,
                summitLat: highestPt.lat,
                summitLon: highestPt.lon,
                radiusM: 120.0,
              ))
          ? highestPt.ele
          : _demGrid.sampleElevation(peakWp.lat, peakWp.lon);
      _summitTarget = (
        name: (peakWp.name ?? '').trim(),
        lat: peakWp.lat,
        lon: peakWp.lon,
        elevationM: (wpEle != null && wpEle > 0) ? wpEle : null,
      );
      return;
    }

    if (highestPt != null &&
        highestPt.ele > 0 &&
        (maxEle - minEle) >= 30.0) {
      final trailName = (trail?.name ?? '').trim();
      _summitTarget = (
        name: trailName.isNotEmpty
            ? trailName
            : (_cachedL10n()?.nav_summit_title ?? ''),
        lat: highestPt.lat,
        lon: highestPt.lon,
        elevationM: highestPt.ele,
      );
      return;
    }

    _summitTarget = null;
  }

  void evaluateSummitArrival({required double lat, required double lon}) {
    if (!_isMounted() || _isRecording || _summitCardShownThisSession) return;
    final target = _summitTarget;
    if (target == null) return;
    if (!isWithinSummitRadius(
      userLat: lat,
      userLon: lon,
      summitLat: target.lat,
      summitLon: target.lon,
    )) {
      return;
    }
    _summitCardShownThisSession = true;
    activeSummitCard.value = (
      name: target.name,
      elevationM: target.elevationM,
    );
    unawaited(HapticFeedback.mediumImpact());
  }

  void onSummitTakePhoto(BuildContext context) {
    activeSummitCard.value = null;
    if (!_isMounted()) return;
    if (!_isRecording && isLiveSummaryTrailId(_activeTrailId())) {
      unawaited(_onPinHighlightPressed());
    } else {
      unawaited(_onOpenWazeReportSheet(context));
    }
  }

  void handleGroupAlert(GroupAlert alert) {
    if (!_isMounted()) return;
    final ctx = _context();
    final l10n = AppLocalizations.of(ctx) ?? _cachedL10n();
    if (l10n == null) return;
    final text = switch (alert.kind) {
      GroupAlertKind.behind => l10n.group_alert_behind(
        alert.memberName,
        formatDistance(alert.distanceM ?? 1000, unit: _cachedUnit()),
      ),
      GroupAlertKind.offTrail => l10n.group_alert_off_trail(alert.memberName),
    };
    final messenger = ScaffoldMessenger.maybeOf(ctx);
    messenger?.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 5)),
    );
    unawaited(
      _alertNotificationService.showGroupAlert(
        title: l10n.nav_group_short,
        body: text,
      ),
    );
  }

  String _localizedReportCategory(
    AppLocalizations l10n,
    TrailReportCategory category,
  ) => switch (category) {
    TrailReportCategory.bear => l10n.report_kind_bear,
    TrailReportCategory.deer => l10n.report_kind_deer,
    TrailReportCategory.shepherdDogs => l10n.report_kind_dogs,
    TrailReportCategory.iceMud => l10n.report_kind_ice_mud,
    TrailReportCategory.fallenTreeTerrain => l10n.report_kind_fallen_tree,
    TrailReportCategory.snow => l10n.report_kind_snow,
    TrailReportCategory.spring => l10n.report_kind_spring,
    TrailReportCategory.viewpoint => l10n.report_kind_viewpoint,
    TrailReportCategory.shelter => l10n.report_kind_shelter,
  };

  void onNearbyPromptChanged() {
    final prompt = _liveSync.nearbyPromptReport.value;
    if (prompt == null ||
        !_liveSync.isAheadHazardForNotification(prompt.report)) {
      if (_lastBgNotifiedReportId != null) {
        _lastBgNotifiedReportId = null;
        unawaited(_alertNotificationService.clearHazard());
      }
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final notResumed =
        !_uiVisible() ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed);
    if (!notResumed || _lastBgNotifiedReportId == prompt.report.id) return;

    final ctx = _context();
    final l10n =
        (_isMounted() ? AppLocalizations.of(ctx) : null) ?? _cachedL10n();
    if (l10n == null) return;
    _lastBgNotifiedReportId = prompt.report.id;
    final kind = _localizedReportCategory(l10n, prompt.report.category);
    final dist = formatDistance(prompt.distanceM ?? 0.0, unit: _cachedUnit());
    final body = prompt.report.note.trim().isNotEmpty
        ? prompt.report.note.trim()
        : l10n.report_ahead_title(kind);
    unawaited(
      _alertNotificationService.showHazardAhead(
        title: l10n.lock_hazard_title(kind, dist),
        body: body,
      ),
    );
  }

  /// Locale for text rendered outside the widget tree (lock screen). The
  /// user's chosen app language wins, then the device language when the app
  /// ships it, else English.
  Locale resolveLockScreenLocale() {
    final chosen = _ref.read(localeProvider);
    final device = ui.PlatformDispatcher.instance.locale;
    final wanted = chosen ?? device;
    final supported = AppLocalizations.supportedLocales.any(
      (l) => l.languageCode == wanted.languageCode,
    );
    return supported ? Locale(wanted.languageCode) : const Locale('en');
  }

  void syncLockScreenSnapshot() {
    if (!_isMounted() || _isRecording || _didNotifyFinish) return;
    final l10n = AppLocalizations.of(_context()) ?? _cachedL10n();
    if (l10n == null) return;

    final trail = _ref.read(trailProvider(_activeTrailId())).value;
    final markedManeuvers = buildNavInstructionSteps(
      applyTrailMarkingToManeuvers(
        _activeResponse().maneuvers,
        l10n,
        trail,
      ),
    );
    final navState = _ref.read(_navProviderInstance);
    final eta = _trackProgress.etaListenable.value;
    final forecast = _trackProgress.solarForecastListenable.value;
    final sunset =
        forecast?.finishRidgeSunset.ridgeSunset ??
        forecast?.finishRidgeSunset.astroSunset;
    final sunsetHhMm = sunset == null ? '' : formatClock(sunset.toLocal());
    final isOff =
        _trackProgress.isOffTrailAlerting ||
        (_trackProgress.offTrailListenable.value != null &&
            _trackProgress.farPreviewDistanceM.value == null);

    final trackPts = _trackProgress.navTrackPoints;
    final totalTrailDistanceM =
        (!_isRecording && trackPts.isNotEmpty && trackPts.last.distanceM > 0)
        ? trackPts.last.distanceM
        : null;
    final rawCompletedM =
        _trackProgress.lastMatchedAlongTrackM ??
        _trackProgress.liveTrackMeters.value;
    final double? completedDistanceM = totalTrailDistanceM == null
        ? null
        : (rawCompletedM != null
              ? rawCompletedM.clamp(0.0, totalTrailDistanceM).toDouble()
              : (eta != null
                    ? (totalTrailDistanceM - eta.remainingDistanceM)
                          .clamp(0.0, totalTrailDistanceM)
                          .toDouble()
                    : 0.0));

    lockScreenPresenter.update(
      buildNavLockSnapshot(
        activeManeuvers: markedManeuvers,
        lastReplaceReason: _trackProgress.lastReplaceReason,
        hasSynthesizedAlternateManeuvers: _hasSynthesizedAlternateManeuvers(),
        currentIndex: _activeManeuverIndex(navState.currentManeuverIndex),
        unit: _cachedUnit(),
        eta: eta,
        sunsetHhMm: sunsetHhMm,
        isOffTrail: isOff,
        offTrailMeters: _trackProgress.lastCrossTrackMeters.round(),
        completedDistanceM: completedDistanceM,
        totalTrailDistanceM: totalTrailDistanceM,
        remainingAscentM: eta?.remainingAscentM,
      ),
    );
  }

  void notifyLockScreenFinished() {
    if (_didNotifyFinish) return;
    _didNotifyFinish = true;
    final stats = _ref.read(_statsProviderInstance);
    unawaited(
      lockScreenPresenter.finish(
        NavFinishSnapshot(
          distanceLabel: formatDistance(
            stats.distanceMeters,
            unit: _cachedUnit(),
          ),
          durationLabel: formatElapsed(stats.elapsed),
        ),
      ),
    );
  }

  void evaluateReturnToStart({
    required double lat,
    required double lon,
    required bool isStationary,
    required DateTime timestamp,
  }) {
    if (!_isMounted() || _isRecording) return;
    final snap = returnToStartDetector.evaluate(
      userLat: lat,
      userLon: lon,
      isStationary: isStationary,
      timestamp: timestamp,
      walkedDistanceM: _latestWalkedDistanceM(),
    );
    if (!snap.shouldRemind) return;
    returnToStartReminderVisible.value = true;
    final l10n = _cachedL10n();
    if (!_uiVisible() && l10n != null) {
      unawaited(
        _alertNotificationService.showReturnToStartReminder(
          title: l10n.returnToStartReminderTitle,
          body: l10n.returnToStartReminderBody,
        ),
      );
    }
  }

  void evaluateReturnToStartTimerTick() {
    final lat = lastReturnEvalLat;
    final lon = lastReturnEvalLon;
    if (lat == null || lon == null) return;
    evaluateReturnToStart(
      lat: lat,
      lon: lon,
      isStationary:
          _powerEngine().isStationarySleep || _isFrozen() || lastFixStationary,
      timestamp: DateTime.now(),
    );
  }

  void evaluateDriveAway({
    required double speedMps,
    required DateTime timestamp,
  }) {
    if (!_isMounted()) return;
    final snap = driveAwayDetector.evaluate(
      speedMps: speedMps,
      timestamp: timestamp,
    );
    if (!snap.shouldPromptStopRecording) return;
    driveAwayReminderVisible.value = true;
    final ctx = _context();
    final l10n =
        _cachedL10n() ?? (_isMounted() ? AppLocalizations.of(ctx) : null);
    if (!_isAppForeground() && l10n != null) {
      // Uses the cached navAlertNotificationServiceProvider instance from initState.
      unawaited(
        _alertNotificationService.showDriveAwayReminder(
          title: l10n.driveAwayReminderTitle,
          body: l10n.driveAwayReminderBody,
        ),
      );
    }
  }

  void dispose() {
    activeSunsetAlert.dispose();
    activeRidgeWindCard.dispose();
    activeFreezingChip.dispose();
    activeSummitCard.dispose();
    returnToStartReminderVisible.dispose();
    driveAwayDetector.reset();
    driveAwayReminderVisible.dispose();
  }
}
