import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:tracelet/tracelet.dart' as tl;
import 'package:hiiko/provider/foreground_position_stream_provider.dart'
    show LocationMarkerPosition;
import 'package:hiiko/services/power/mountain_power_engine.dart'
    show MountainGpsTier;

/// Seed [geo.Position] for [TraceletPositionSource.start] from an
/// already-resolved marker position. Altitude/speed aren't tracked by
/// [LocationMarkerPosition], so they're zeroed rather than left stale.
geo.Position seedPositionFrom(LocationMarkerPosition pos) => geo.Position(
  latitude: pos.latitude,
  longitude: pos.longitude,
  altitude: 0,
  altitudeAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
  heading: pos.heading ?? 0,
  headingAccuracy: pos.headingAccuracy ?? 0,
  accuracy: pos.accuracy,
  timestamp: DateTime.now(),
);

/// Whether [pos] carries a real altitude, as opposed to the "no altitude"
/// placeholder both [seedPositionFrom] and geolocator express as
/// `altitude == 0` with `altitudeAccuracy == 0`. Every consumer that anchors
/// or diffs elevation must ask this — anchoring on a fabricated 0 turns the
/// next real reading into a full-absolute-altitude climb (see the
/// `recording-elevation-gain-jump` debug session).
///
/// Not `altitudeAccuracy > 0` alone: Android reports vertical accuracy only on
/// API 26+, and this app supports API 21+, so that would disable elevation
/// tracking outright on older devices.
bool hasUsableAltitude(geo.Position pos) =>
    pos.altitude.isFinite && (pos.altitudeAccuracy > 0 || pos.altitude != 0);

/// Returns [pos.altitudeAccuracy] when finite and strictly positive, else null
/// (Android < API 26 reports 0 when vertical accuracy is unavailable).
double? usableVerticalAccuracyM(geo.Position pos) =>
    pos.altitudeAccuracy.isFinite && pos.altitudeAccuracy > 0
    ? pos.altitudeAccuracy
    : null;

/// Bridges tracelet's location engine into a [geo.Position] stream, so the
/// navigation screen's existing consumers stay type-compatible.
///
/// One native session drives both recording/stats and the live UI. GPS tiers
/// (accuracy + distance filter) are changed IN PLACE with
/// `Tracelet.updateLocationProviderOptions` — never with `setConfig`, which
/// restarts the whole native pipeline whenever a location key changes (Wave F
/// T11: 40+ GPS restarts in 5 h on Android).
///
/// Lifecycle: [start] once in initState, [setForeground] from
/// `didChangeAppLifecycleState`, [dispose] in dispose().
class TraceletPositionSource {
  final _controller = StreamController<geo.Position>.broadcast();
  StreamSubscription<tl.Location>? _locationSub;

  String? _notificationTitle;
  String? _notificationText;

  bool _foreground = true;
  bool _cycling = false;
  MountainGpsTier _currentTier = MountainGpsTier.foreground3m;

  /// Provider options actually applied natively (null = the `ready()`
  /// baseline, i.e. the foreground3m options).
  (tl.DesiredAccuracy, double)? _appliedOptions;

  /// Set when the native provider options changed (and on start): the next
  /// fix is a "first fix after a tier change" for the plausibility gate.
  bool _tierChangePending = false;

  /// uuid of the last emitted location, to drop the duplicate a one-shot
  /// [requestSingleFix] may also deliver through `onLocation`.
  String? _lastUuid;

  Stream<geo.Position> get stream => _controller.stream;

  MountainGpsTier get currentTier => _currentTier;
  bool get isCycling => _cycling;

  /// tracelet's native implied-speed gate. 6 m/s (21.6 km/h) for hiking:
  /// above any running pace, below the 20–25 km/h multipath steps of the
  /// 2026-11-21 recording (T1). Cycling keeps 15 m/s (54 km/h).
  static const int hikingMaxImpliedSpeedMps = 6;
  static const int cyclingMaxImpliedSpeedMps = 15;

  /// Never let tracelet's own speed state machine reach STATIONARY: its
  /// periodic mode (one coarse fix every 300 s) fought the app's sleep tier
  /// and left 3–16 min holes in the track (T2). There is no "disabled"
  /// stationary mode in tracelet 3.8.8, so the slowing delay is set to 24 h.
  static const int disabledStationaryDelayS = 86400;

  /// Pedestrian-tuned rejection of bad fixes, shared by every tier.
  ///
  /// tracelet's own defaults are vehicle-scale — `maxImpliedSpeed: 80` (288
  /// km/h) and `trackingAccuracyThreshold: 100` m can never be tripped by a
  /// walker, and the default `policy: adjust` *corrects and records* a
  /// breaching fix rather than dropping it. Left at those defaults, multipath
  /// spikes in a street canyon land in the breadcrumb verbatim and the saved
  /// track becomes a starburst — see the `recording-gps-jitter-still` debug
  /// session.
  ///
  /// One builder, not per-tier literals, because the presets inherit
  /// *different* filters: `highAccuracy` enables the Kalman filter,
  /// `balanced` disables it. Every tier gets the same filter.
  ///
  /// 30 m rather than a tighter urban ceiling: most recording happens outdoors
  /// in non-urban terrain, where conifer canopy and gorges routinely report
  /// 15–25 m, and dropping those would empty the track instead of cleaning it.
  /// The accuracy ceiling is the weaker of the two gates anyway — multipath
  /// spikes frequently report optimistic accuracy — so `maxImpliedSpeed` is
  /// what actually catches them: [hikingMaxImpliedSpeedMps] for walking,
  /// [cyclingMaxImpliedSpeedMps] for a fast bike descent. The Dart gate
  /// (`util/navigation/fix_plausibility_gate.dart`, A1) is the second,
  /// stricter layer.
  static tl.LocationFilter locationFilterFor({required bool cycling}) =>
      tl.LocationFilter(
        trackingAccuracyThreshold: 30, // m
        maxImpliedSpeed: cycling
            ? cyclingMaxImpliedSpeedMps
            : hikingMaxImpliedSpeedMps,
        policy: tl.LocationFilterPolicy.ignore,
        rejectMockLocations: true,
        // Off since Wave F: StepKalmanFilter (A7) is the only smoother. Two
        // filters in series hand A7 time-correlated fixes, which its
        // innovation test assumes are independent (02-amendments AM-3).
        useKalmanFilter: false,
      );

  /// One motion block for every tier, so a tier change never touches a
  /// motion key (motion keys restart the native pipeline).
  static const _pedestrianMotionConfig = tl.MotionConfig(
    disableMotionActivityUpdates: true,
    motionDetectionMode: tl.MotionDetectionMode.speed,
    speedMovingThreshold: 0.4,
    speedStationaryDelay: disabledStationaryDelayS,
    stationaryTrackingMode: tl.StationaryTrackingMode.periodic,
    stationaryPeriodicInterval: 300,
    stationaryPeriodicAccuracy: tl.DesiredAccuracy.low,
  );

  /// Native provider options per tier. `foreground3m` and `background5m`
  /// are deliberately identical so screen on/off changes nothing natively.
  /// Sleep: 25 m on both platforms (was 500 m iOS / 250 m Android, T2);
  /// accuracy stays coarse so GNSS is off while you sit.
  @visibleForTesting
  static (tl.DesiredAccuracy, double) providerOptionsForTier(
    MountainGpsTier tier, {
    TargetPlatform? platform,
  }) {
    final effPlatform = platform ?? defaultTargetPlatform;
    return switch (tier) {
      MountainGpsTier.sosMax2m => (tl.DesiredAccuracy.high, 2.0),
      MountainGpsTier.foreground3m => (tl.DesiredAccuracy.high, 3.0),
      MountainGpsTier.background5m => (tl.DesiredAccuracy.high, 3.0),
      MountainGpsTier.expedition12m => (tl.DesiredAccuracy.high, 12.0),
      MountainGpsTier.stationarySleep =>
        effPlatform == TargetPlatform.iOS
            ? (tl.DesiredAccuracy.veryLow, 25.0)
            : (tl.DesiredAccuracy.low, 25.0),
    };
  }

  @visibleForTesting
  static tl.Config buildConfigForTier({
    required MountainGpsTier tier,
    required String notificationTitle,
    required String notificationText,
    TargetPlatform? platform,
    bool cycling = false,
  }) {
    final base = tl.Config.highAccuracy();
    final (accuracy, distanceFilter) = providerOptionsForTier(
      tier,
      platform: platform,
    );
    return base.copyWith(
      geo: base.geo.copyWith(
        desiredAccuracy: accuracy,
        distanceFilter: distanceFilter,
        enableDeadReckoning: false,
        filter: locationFilterFor(cycling: cycling),
      ),
      motion: _pedestrianMotionConfig,
      app: const tl.AppConfig(stopOnTerminate: false),
      // tracelet's native default lets iOS pause location updates by itself
      // (ConfigManager.swift:574), and a paused manager does not resume on
      // its own: a likely part of the 3–16 min holes (T2, 02-amendments AM-2).
      ios: const tl.IosConfig(
        pausesLocationUpdatesAutomatically: false,
        activityType: tl.LocationActivityType.otherNavigation,
      ),
      android: base.android.copyWith(
        foregroundService: _foregroundServiceConfigFor(
          notificationTitle,
          notificationText,
        ),
      ),
    );
  }

  /// The `ready()` baseline. Every `setConfig` this class sends uses the
  /// baseline too, so no location/motion key ever differs from what is
  /// persisted natively and no restart is triggered.
  tl.Config _baselineConfig() => buildConfigForTier(
    tier: MountainGpsTier.foreground3m,
    notificationTitle: _notificationTitle!,
    notificationText: _notificationText!,
    cycling: _cycling,
  );

  static tl.ForegroundServiceConfig _foregroundServiceConfigFor(
    String notificationTitle,
    String notificationText,
  ) => tl.ForegroundServiceConfig(
    channelId: 'hiiko_tracking',
    channelName: 'hiiko · înregistrare tură',
    notificationTitle: notificationTitle,
    notificationText: notificationText,
    notificationSmallIcon: 'ic_notification_icon',
  );

  Future<void> start({
    required String notificationTitle,
    required String notificationText,
    geo.Position? seed,
  }) async {
    _notificationTitle = notificationTitle;
    _notificationText = notificationText;
    _locationSub = tl.Tracelet.onLocation(_onLocation);

    // Emit the caller's fix immediately so the live marker isn't blank through
    // tracelet's cold GPS acquisition; overwritten by the first `_onLocation`.
    if (seed != null && !_controller.isClosed) {
      _controller.add(seed);
    }

    await ensureReady(
      notificationTitle: notificationTitle,
      notificationText: notificationText,
      cycling: _cycling,
    );
    await tl.Tracelet.start();
    // A speed state persisted by an older session must not resume as
    // STATIONARY (periodic coarse fixes).
    try {
      await tl.Tracelet.changePace(true);
    } catch (_) {}
    _appliedOptions = null;
    _tierChangePending = true; // first fix of a session is a cold fix
    await _syncProviderOptions();
  }

  /// Brings tracelet's native SDK to its `ready` state with the foreground
  /// profile, without subscribing to anything or starting a session.
  ///
  /// This is a precondition for reading tracelet's store, not just for
  /// tracking: the native SDK answers `getLocations()` with an empty list until
  /// `ready()` has run in the current process, and does so as an ordinary
  /// success rather than an error. A relaunch after the process was killed is a
  /// fresh process, so `session_gap_backfill.dart` has to ready the SDK itself
  /// before it can see the fixes recorded while the app was dead.
  ///
  /// Idempotent in practice — every recording after the first in a process
  /// calls `ready()` again through [start] — but not free: with a session
  /// enabled natively, `ready()` re-enters it.
  static Future<void> ensureReady({
    required String notificationTitle,
    required String notificationText,
    bool cycling = false,
  }) async {
    // Must happen before the service exists: on Android 13+ the
    // foreground-service notification is suppressed without
    // POST_NOTIFICATIONS, and granting it later doesn't surface the running
    // service's notification retroactively.
    await _ensureNotificationPermission();

    await tl.Tracelet.ready(
      buildConfigForTier(
        tier: MountainGpsTier.foreground3m,
        notificationTitle: notificationTitle,
        notificationText: notificationText,
        cycling: cycling,
      ),
    );
  }

  /// Best-effort POST_NOTIFICATIONS request; a no-op below Android 13 and on
  /// iOS. Failures are swallowed: a denied permission costs visibility of the
  /// foreground-service notification, never the recording itself.
  static Future<void> _ensureNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }

  /// Foreground and background now share provider options, so this only
  /// changes the tier bookkeeping; nothing native happens on screen on/off.
  Future<void> setForeground(bool foreground) async {
    _foreground = foreground;
    if (_currentTier == MountainGpsTier.foreground3m ||
        _currentTier == MountainGpsTier.background5m) {
      await applyGpsTier(
        _foreground
            ? MountainGpsTier.foreground3m
            : MountainGpsTier.background5m,
      );
    }
  }

  /// Applies [tier] in place. Returns true when the native provider options
  /// actually changed (the caller logs it; the next fix is gated as a "first
  /// fix after a tier change").
  Future<bool> applyGpsTier(MountainGpsTier tier) async {
    if (_currentTier == tier) return false;
    _currentTier = tier;
    return _syncProviderOptions();
  }

  /// Cycling switches tracelet's native implied-speed gate (6 → 15 m/s).
  /// `maxImpliedSpeed` is a tuning key: iOS applies it without restarting
  /// the pipeline (`TraceletSdk.setConfig` tuningKeys).
  Future<void> setCycling(bool cycling) async {
    if (_cycling == cycling) return;
    _cycling = cycling;
    if (_locationSub == null) return; // start() applies it via ready()
    try {
      await tl.Tracelet.setConfig(
        tl.Config(
          geo: tl.GeoConfig(filter: locationFilterFor(cycling: cycling)),
        ),
      );
    } catch (_) {}
  }

  /// Returns and clears the "provider options changed" flag. Read once per
  /// fix by `NavFixPipeline`.
  bool consumeTierChange() {
    final v = _tierChangePending;
    _tierChangePending = false;
    return v;
  }

  /// One high-accuracy fix while the sleep tier keeps GNSS off (GPS
  /// watchdog, A3). The result goes through the normal stream.
  Future<void> requestSingleFix() async {
    if (_locationSub == null) return;
    try {
      final loc = await tl.Tracelet.getCurrentPosition(
        desiredAccuracy: tl.DesiredAccuracy.high,
        timeout: 30,
        persist: false,
        samples: 1,
      );
      _onLocation(loc);
    } catch (_) {}
  }

  Future<bool> _syncProviderOptions() async {
    if (_locationSub == null ||
        _notificationTitle == null ||
        _notificationText == null) {
      return false;
    }
    final wanted = providerOptionsForTier(_currentTier);
    final current =
        _appliedOptions ??
        providerOptionsForTier(MountainGpsTier.foreground3m);
    if (wanted == current) return false;
    bool ok;
    try {
      ok = await tl.Tracelet.updateLocationProviderOptions(
        desiredAccuracy: wanted.$1,
        distanceFilter: wanted.$2,
      );
    } catch (_) {
      ok = false;
    }
    if (ok) {
      _appliedOptions = wanted;
      _tierChangePending = true;
    }
    return ok;
  }

  /// Rewrites the running session's notification body, leaving the tracking
  /// profile untouched (the baseline config carries no location/motion key
  /// change, so no restart). A no-op before [start].
  Future<void> setNotificationText(String text) async {
    if (_locationSub == null || _notificationText == text) return;
    _notificationText = text;
    await _pushNotificationConfig();
  }

  /// Rewrites both the running session's notification title and body and
  /// reposts the Android foreground-service notification without restarting the
  /// tracking pipeline. A no-op before [start].
  Future<void> setNotificationTitleAndText(String title, String text) async {
    if (_locationSub == null ||
        (_notificationTitle == title && _notificationText == text)) {
      return;
    }
    _notificationTitle = title;
    _notificationText = text;
    await _pushNotificationConfig();
  }

  Future<void> _pushNotificationConfig() async {
    await tl.Tracelet.setConfig(_baselineConfig());
    if (Platform.isAndroid) {
      await tl.Tracelet.updateNotification();
    }
    // Re-assert an in-place override (cheap no-op when on the baseline).
    final applied = _appliedOptions;
    if (applied != null) {
      try {
        await tl.Tracelet.updateLocationProviderOptions(
          desiredAccuracy: applied.$1,
          distanceFilter: applied.$2,
        );
      } catch (_) {}
    }
  }

  /// Parses tracelet's ISO-8601 fix time. Unparseable → [now]; a fix "from
  /// the future" (clock skew, > 2 s ahead) is clamped to [now].
  @visibleForTesting
  static DateTime parseFixTime(String iso, DateTime now) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return now;
    final local = parsed.toLocal();
    if (local.isAfter(now.add(const Duration(seconds: 2)))) return now;
    return local;
  }

  void _onLocation(tl.Location location) {
    if (_controller.isClosed) return;
    final uuid = location.uuid;
    if (uuid.isNotEmpty && uuid == _lastUuid) return;
    _lastUuid = uuid;
    final c = location.coords;
    final vAcc = c.altitudeAccuracy.isFinite && c.altitudeAccuracy > 0
        ? c.altitudeAccuracy
        : 0.0;
    _controller.add(
      geo.Position(
        latitude: c.latitude,
        longitude: c.longitude,
        altitude: c.altitude,
        altitudeAccuracy: vAcc,
        speed: c.speed,
        speedAccuracy: c.speedAccuracy,
        heading: c.heading,
        headingAccuracy: c.headingAccuracy,
        accuracy: c.accuracy,
        timestamp: parseFixTime(location.timestamp, DateTime.now()),
      ),
    );
  }

  /// Tear down the Dart-side listeners but leave the native session running,
  /// for when the screen goes away mid-recording (task swiped off recents,
  /// route popped). `stopOnTerminate: false` keeps tracelet recording through
  /// it; the startup reconciliation in `main.dart` then owns the session,
  /// resuming it or calling [stopOrphanedTracking].
  Future<void> detach() async {
    await _locationSub?.cancel();
    _locationSub = null;
    await _controller.close();
  }

  /// Tear down everything, native tracking session included. Only correct when
  /// the session is genuinely over — use [detach] otherwise.
  Future<void> dispose() async {
    await detach();
    await tl.Tracelet.stop();
  }

  /// Whether a native tracking session is currently running — true after the
  /// app process was killed while `stopOnTerminate: false` kept tracelet
  /// recording, so relaunching should drop straight back into the live session
  /// rather than offering a resume prompt. False when the state can't be read.
  static Future<bool> isTracking() async {
    try {
      return (await tl.Tracelet.getState()).enabled;
    } catch (_) {
      return false;
    }
  }

  /// Best-effort stop of a session left running by a killed app process. When
  /// the persisted session row is dropped rather than resumed, nothing else
  /// ever tells the native service to stop. Called from the startup
  /// reconciliation in `main.dart`; a no-op when nothing is running.
  static Future<void> stopOrphanedTracking() async {
    try {
      await tl.Tracelet.stop();
    } catch (_) {}
  }
}
