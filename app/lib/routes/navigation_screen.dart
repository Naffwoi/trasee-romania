import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:hiiko/actions/request_background_location.dart';
import 'package:hiiko/components/navigation/nav_button_row.dart';
import 'package:hiiko/components/navigation/nav_highlight_wizard_launcher.dart';
import 'package:hiiko/components/navigation/nav_screen_overlays_host.dart';
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/entities/active_navigation_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/nav_alert_notification_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/offline_since_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show preferredSportModeProvider;
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart'
    show isLiveSummaryTrailId;
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/navigation/nav_maneuver_helpers.dart';
import 'package:hiiko/services/navigation/nav_screen_coordinators.dart';
import 'package:hiiko/services/navigation/nav_screen_init_flows.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/power/step_permission_prompt.dart';
import 'package:hiiko/services/tile_proxy_server.dart';
import 'package:hiiko/services/tracelet_position_source.dart'
    show hasUsableAltitude;
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/store/breadcrumb_slab_store.dart';
import 'package:hiiko/util/crash_loop_guard.dart';
import 'package:hiiko/util/map/terrain_3d.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart' show NavTrackPoint;
import 'package:hiiko/util/navigation/nav_turn_steps.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:objectbox/objectbox.dart';

export 'package:hiiko/components/navigation/nav_elevation_panel.dart'
    show liveElevationChartRevision;
export 'package:hiiko/components/navigation/nav_env_hazard_banner.dart'
    show
        NavEnvHazardBanner,
        buildNavSosSendRequest,
        buildWaitingForPositionToast;
export 'package:hiiko/services/navigation/nav_maneuver_helpers.dart'
    show
        applyTrailMarkingToManeuvers,
        buildNavLockSnapshot,
        computeNavRightColumnPlacement,
        effectiveNavManeuvers;
export 'package:hiiko/services/navigation/nav_sos_coordinator.dart'
    show triggerNavigationSosFlow;

class NavigationScreen extends ConsumerStatefulWidget {
  final String id;
  final NavigateResponse response;
  final ActiveNavigationEntity? resumeSession;
  final bool isRecording;
  final ml.Geographic? initialCenter;
  final geo.Position? initialPosition;
  final String? recordingCosting;

  const NavigationScreen({
    super.key,
    required this.id,
    required this.response,
    this.resumeSession,
    this.isRecording = false,
    this.initialCenter,
    this.initialPosition,
    this.recordingCosting,
  });

  @override
  ConsumerState<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends ConsumerState<NavigationScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin
    implements ActiveNavigationSessionHandle {
  late final Store _store;
  late final NavResumeSeeds _resumeSeeds;
  late final NavSessionPersistence _sessionPersistence;
  late final NavSheetElevationToggleController _sheetElevationToggle;
  late final NavigationProvider _navProviderInstance;
  late final NavigationStatsNotifierProvider _statsProviderInstance;
  late final Navigation _navNotifier;
  late final NavigationStatsNotifier _statsNotifier;
  late final NavAlertNotificationService _navAlertNotificationService;
  late final OfflinePeakFinder _peakFinder = OfflinePeakFinder();
  late final DemTileGrid _demGrid = () {
    try {
      final base = ref.read(tileProxyBaseUrlProvider);
      if (base.isNotEmpty) {
        return DemTileGrid(tileUrlTemplate: '$base/dem/{z}/{x}/{y}.png');
      }
    } catch (_) {}
    return DemTileGrid();
  }();

  late final NavScreenCoordinators _c;
  StreamSubscription<OffTrailNotificationAction>? _offTrailActionSub;
  VoidCallback? _lockScreenSyncListener;
  VoidCallback? _nearbyPromptBgListener;

  double? _statusStripHeight;
  AppLocalizations? _cachedL10n;
  String _cachedUnit = 'metric';
  bool _didAutoExpandSheet = false;
  String _localeCode = 'ro';
  bool get _ro => _localeCode.toLowerCase().startsWith('ro');
  TrailLiveService? _liveService;
  bool _batteryWarningBannerDismissed = false;
  List<double> _baseManeuverStarts = const <double>[];
  int _latestProviderManeuverIndex = 0;
  late bool _showReadyCard =
      !widget.isRecording && widget.resumeSession == null;
  bool _showPreStartPermissionsPrompt = false;

  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  final ValueNotifier<double> _bannerHeightNotifier = ValueNotifier<double>(
    84.0,
  );
  late final Listenable _rightControlsListenable = Listenable.merge([
    _sheetController,
    _bannerHeightNotifier,
    _c.cameraFollow.compassBearingNotifier,
  ]);
  final ValueNotifier<double?> _miniBarDistanceM = ValueNotifier<double?>(null);
  ActiveNavigationHostController? _hostController;
  TileProxyServer? _tileProxyServer;

  @override
  void initState() {
    super.initState();
    _sheetElevationToggle = NavSheetElevationToggleController(
      initialShowingElevation: false,
    );
    WidgetsBinding.instance.addObserver(this);

    _hostController = ref.read(activeNavigationHostProvider.notifier);
    _tileProxyServer = ref.read(tileProxyServerProvider);
    Future.microtask(() {
      if (mounted) _hostController?.attach(this);
    });
    ref.read(offlineSinceProvider);
    _store = ref.read(objectBoxProvider);
    _navAlertNotificationService = ref.read(
      navAlertNotificationServiceProvider,
    );

    final slab = ref.read(breadcrumbSlabStoreProvider);
    _resumeSeeds = NavResumeSeeds.decode(
      isRecording: widget.isRecording,
      response: widget.response,
      resumeSession: widget.resumeSession,
      freshRecordingCosting: widget.recordingCosting,
      slab: slab,
    );
    _sessionPersistence = NavSessionPersistence.forStore(
      store: _store,
      isRecording: widget.isRecording,
      trailId: widget.id,
      recordingCosting: _resumeSeeds.recordingCosting,
      sessionNavJson: _resumeSeeds.sessionNavJson,
      initialObxId: _resumeSeeds.activeRowObxId,
      slab: slab,
    );
    _navProviderInstance = navigationProvider(
      widget.response,
      resumeManeuverIndex: _resumeSeeds.maneuverIndex,
      resumeBreadcrumb: _resumeSeeds.breadcrumb,
    );
    _statsProviderInstance = navigationStatsProvider(
      widget.response,
      resume: _resumeSeeds.statsSeed,
    );
    _navNotifier = ref.read(_navProviderInstance.notifier);
    _statsNotifier = ref.read(_statsProviderInstance.notifier);

    _c = NavScreenCoordinators.wire(
      ref: ref,
      vsync: this,
      contextGetter: () => context,
      isMounted: () => mounted,
      setStateFn: setState,
      baseTrailId: widget.id,
      baseResponse: widget.response,
      isRecording: widget.isRecording,
      initialCenter: widget.initialCenter,
      initialPosition: widget.initialPosition,
      store: _store,
      demGrid: _demGrid,
      peakFinder: _peakFinder,
      resumeSeeds: _resumeSeeds,
      sessionPersistence: _sessionPersistence,
      navProviderInstance: _navProviderInstance,
      statsProviderInstance: _statsProviderInstance,
      navNotifier: _navNotifier,
      statsNotifier: _statsNotifier,
      alertNotificationService: _navAlertNotificationService,
      sheetElevationToggle: _sheetElevationToggle,
      sheetController: _sheetController,
      hostController: () => _hostController,
      tileProxyServer: () => _tileProxyServer,
      liveService: () => _liveService,
      localeCode: () => _localeCode,
      ro: () => _ro,
      cachedL10n: () => _cachedL10n,
      cachedUnit: () => _cachedUnit,
      baseManeuverStarts: () => _baseManeuverStarts,
      latestProviderManeuverIndex: () => _latestProviderManeuverIndex,
      onPinHighlightPressed: _onPinHighlightPressed,
    );

    _c.alertsWeather.isPreStart = () => _showReadyCard;
    final seedPos = widget.initialPosition;
    if (seedPos != null && hasUsableAltitude(seedPos)) {
      _c.pipeline.currentAltitudeMNotifier.value = seedPos.altitude;
    }
    if (_showReadyCard) {
      unawaited(_refreshPreStartPermissionsState());
    }

    if (!CrashLoopGuard.instance.isSafeStart) {
      ref.read(tileProxyServerProvider)?.terrainDemGrid = _demGrid;
    }
    unawaited(_peakFinder.ensureLoaded());

    final subs = startNavInitFlows(
      c: _c,
      ref: ref,
      contextGetter: () => context,
      isMounted: () => mounted,
      trailId: widget.id,
      response: widget.response,
      resumeSession: widget.resumeSession,
      isRecording: widget.isRecording,
      initialPosition: widget.initialPosition,
      resumeSeeds: _resumeSeeds,
      sessionPersistence: _sessionPersistence,
      navProviderInstance: _navProviderInstance,
      statsProviderInstance: _statsProviderInstance,
      statsNotifier: _statsNotifier,
      alertNotificationService: _navAlertNotificationService,
      sheetController: _sheetController,
      miniBarDistanceM: _miniBarDistanceM,
      localeCode: () => _localeCode,
      setLocaleCode: (code) => _localeCode = code,
      setLiveService: (service) => _liveService = service,
      setBaseManeuverStarts: (starts) => _baseManeuverStarts = starts,
      setLatestProviderManeuverIndex: (idx) =>
          _latestProviderManeuverIndex = idx,
    );
    _offTrailActionSub = subs.offTrailActionSub;
    _nearbyPromptBgListener = subs.nearbyPromptBgListener;
    _lockScreenSyncListener = subs.lockScreenSyncListener;
  }

  Future<void> _refreshPreStartPermissionsState() async {
    if (kIsWeb) return;
    var needsPerm = false;
    try {
      final locPerm = await geo.Geolocator.checkPermission();
      if (locPerm != geo.LocationPermission.always) {
        needsPerm = true;
      }
      final plugin = FlutterLocalNotificationsPlugin();
      if (Platform.isAndroid) {
        final enabled = await plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.areNotificationsEnabled();
        if (enabled == false) needsPerm = true;
      } else if (Platform.isIOS) {
        final perms = await plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        if (perms?.isEnabled != true) needsPerm = true;
      }
    } catch (_) {
      needsPerm = false;
    }
    if (!mounted || _showPreStartPermissionsPrompt == needsPerm) return;
    setState(() => _showPreStartPermissionsPrompt = needsPerm);
  }

  Future<void> _requestPreStartPermissions() async {
    if (kIsWeb) return;
    try {
      await ensureLocalNotificationsInitialized(
        FlutterLocalNotificationsPlugin(),
        chosenLocale: ref.read(localeProvider),
      );
    } catch (_) {}
    if (!mounted) return;
    try {
      var perm = await geo.Geolocator.checkPermission();
      if (perm == geo.LocationPermission.denied) {
        perm = await geo.Geolocator.requestPermission();
      }
      if (mounted && perm == geo.LocationPermission.whileInUse) {
        await requestBackgroundLocation(context, ref, perm);
      }
    } catch (_) {}
    if (mounted) {
      try {
        await askStepPermissionOnce(context, _c.pipeline.motionChannel);
      } catch (_) {}
    }
    await _refreshPreStartPermissionsState();
  }

  Future<void> _onPinHighlightPressed() async {
    if (!mounted || widget.isRecording) return;
    final l10n = AppLocalizations.of(context) ?? _cachedL10n;
    final trailId = _c.routeSwitch.activeTrailId;
    if (l10n == null || !isLiveSummaryTrailId(trailId)) return;
    await showNavPinHighlightSheet(
      context: context,
      ref: ref,
      isMounted: () => mounted,
      l10n: l10n,
      trailId: trailId,
      geo: _c.pipeline.reportGeoFix(),
      ele: _c.pipeline.lastKnownAltitudeM ?? 0.0,
      alongM:
          _c.trackProgress.lastMatchedAlongTrackM ??
          _c.trackProgress.liveTrackMeters.value,
      ro: _ro,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _c.lifecycle.didChangeAppLifecycleState(state);

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    _c.lifecycle.trimMemoryForBackground();
  }

  @override
  ValueListenable<DisplayPosition?> get displayPosition =>
      _c.trackProgress.displayPosition;

  @override
  ValueListenable<double?> get miniBarDistanceM => _miniBarDistanceM;

  @override
  Future<bool> switchToTrail({
    required String trailId,
    required String trailName,
    required List<NavTrackPoint> trailPoints,
  }) => _c.routeSwitch.switchToTrail(
    trailId: trailId,
    trailName: trailName,
    trailPoints: trailPoints,
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hostController?.detach(this);
    _miniBarDistanceM.dispose();
    disposeNavCoordinators(
      c: _c,
      store: _store,
      demGrid: _demGrid,
      tileProxyServer: _tileProxyServer,
      liveService: _liveService,
      sessionPersistence: _sessionPersistence,
      alertNotificationService: _navAlertNotificationService,
      sheetElevationToggle: _sheetElevationToggle,
      sheetController: _sheetController,
      offTrailActionSub: _offTrailActionSub,
      lockScreenSyncListener: _lockScreenSyncListener,
      nearbyPromptBgListener: _nearbyPromptBgListener,
    );
    _lockScreenSyncListener = null;
    _nearbyPromptBgListener = null;
    _bannerHeightNotifier.dispose();
    _sheetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(compassCalibrationHintProvider, (_, show) {
      if (!show) return;
      ref.read(compassCalibrationHintProvider.notifier).consume();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.compass_calibrate_hint),
          duration: const Duration(seconds: 6),
        ),
      );
    });
    if (!widget.isRecording && widget.id.isNotEmpty) {
      ref.listen(trailProvider(widget.id), (_, next) {
        final trail = next.value;
        if (trail?.expand?.gpx == null) return;
        _c.routeSwitch.initTrailNavigation(trail!);
        final style = _c.mapSources.loadedStyle;
        if (style == null) return;
        unawaited(
          _c.mapSources.addTrailOutline(style).catchError((Object e) {
            debugPrint('NavigationScreen: failed to add trail outline — $e');
          }),
        );
      });
    }
    ref.listen(mapStyleJsonProvider, (_, _) => _c.mapSources.swapStyle());
    ref.listen<bool>(map3dProvider, (prev, next) {
      final ctrl = _c.mapInteraction.controller;
      if (ctrl != null && prev != next) {
        unawaited(apply3dCamera(ctrl, next));
      }
    });
    ref.listen(showAvalancheSlopeProvider, (_, next) {
      unawaited(_c.mapInteraction.resyncTerrainIntel(showAvalancheSlope: next));
    });
    ref.listen(showSolarShadowsProvider, (_, next) {
      unawaited(_c.mapInteraction.resyncTerrainIntel(showSolarShadows: next));
    });
    ref.listen(_navProviderInstance, (prev, next) {
      if (prev?.currentManeuverIndex != next.currentManeuverIndex) {
        _c.alertsWeather.syncLockScreenSnapshot();
      }
      if (prev?.breadcrumbLength == next.breadcrumbLength) return;
      if (_c.offTrailVoice.outdoorPrefs.preferredSportMode.isWinterSnow) {
        _c.climbs.refreshWinterSummary(next.breadcrumb);
      }
      if (!_c.lifecycle.mapShown) return;
      _c.mapSources.pushBreadcrumbSources(next.breadcrumb);
    });

    final sportMode = ref.watch(preferredSportModeProvider);
    final isPaused = ref.watch(
      _statsProviderInstance.select((s) => s.isPaused),
    );
    final currentIndex = _c.routeSwitch.activeManeuverIndex(
      ref.watch(_navProviderInstance.select((s) => s.currentManeuverIndex)),
    );
    final trailAsync = ref.watch(trailProvider(_c.routeSwitch.activeTrailId));
    final loadedTrailName = trailAsync.value?.name;
    if (loadedTrailName != null && loadedTrailName.isNotEmpty) {
      final host = _hostController;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        host?.renameSession(loadedTrailName);
      });
    }
    final user = ref.watch(authProvider).value;
    final localizations = AppLocalizations.of(context)!;
    _cachedL10n = localizations;
    _localeCode = localizations.localeName;
    final unit = ref.watch(unitProvider);
    _cachedUnit = unit;
    final baseAsync = ref.watch(mapStyleJsonProvider);
    final baseJson = baseAsync.value;
    final error = baseAsync.error;
    final styleJson = _c.mapSources.resolveStyleJson(baseJson);
    final screenSize = MediaQuery.sizeOf(context);
    final screenHeight = screenSize.height;
    final padding = MediaQuery.paddingOf(context);
    final bottomInset = padding.bottom;
    final topInset = padding.top;
    final textScaler = MediaQuery.textScalerOf(context);
    final navTextTheme = Theme.of(context).textTheme;

    NavSheetSnaps currentSnaps() => computeNavSheetSnaps(
      screenHeight: screenHeight,
      screenWidth: screenSize.width,
      bottomInset: bottomInset,
      isRecording: widget.isRecording,
      textScaler: textScaler,
      textTheme: navTextTheme,
      hasSunset: _c.trackProgress.solarForecastListenable.value != null,
      hasActiveHikers: (_c.liveSync.activeHikers30m.value ?? 0) > 0,
      statusStripHeight: _statusStripHeight,
    );
    final snaps = currentSnaps();
    _c.climbs.latestNavSnaps = snaps;
    final sheetMinSize = snaps.min;
    final elevationSheetSize = snaps.elevation;

    if (styleJson != null &&
        !widget.isRecording &&
        _sheetElevationToggle.showingElevation &&
        !_didAutoExpandSheet) {
      _didAutoExpandSheet = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _sheetElevationToggle.showingElevation &&
            _sheetController.isAttached) {
          _sheetController.animateTo(
            elevationSheetSize,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    }

    final maneuvers = buildNavInstructionSteps(
      applyTrailMarkingToManeuvers(
        _c.routeSwitch.activeResponse.maneuvers,
        localizations,
        trailAsync.value,
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _c.lifecycle.confirmExit(context, localizations);
      },
      child: Scaffold(
        body: styleJson == null
            ? (error != null
                  ? Center(child: Text(error.toString()))
                  : const Center(child: CircularProgressIndicator()))
            : Stack(
                children: buildNavScreenStackChildren(
                  context: context,
                  ref: ref,
                  c: _c,
                  isMounted: () => mounted,
                  setStateFn: setState,
                  isRecording: widget.isRecording,
                  styleJson: styleJson,
                  trailAsync: trailAsync,
                  user: user,
                  localizations: localizations,
                  unit: unit,
                  ro: _ro,
                  sportMode: sportMode,
                  isPaused: isPaused,
                  currentIndex: currentIndex,
                  maneuvers: maneuvers,
                  screenHeight: screenHeight,
                  bottomInset: bottomInset,
                  topInset: topInset,
                  sheetMinSize: sheetMinSize,
                  currentSnaps: currentSnaps,
                  sheetElevationToggle: _sheetElevationToggle,
                  sheetController: _sheetController,
                  bannerHeightNotifier: _bannerHeightNotifier,
                  rightControlsListenable: _rightControlsListenable,
                  navProviderInstance: _navProviderInstance,
                  statsProviderInstance: _statsProviderInstance,
                  statsNotifier: _statsNotifier,
                  sessionPersistence: _sessionPersistence,
                  navAlertNotificationService: _navAlertNotificationService,
                  batteryWarningBannerDismissed: _batteryWarningBannerDismissed,
                  onDismissBatteryWarning: () =>
                      setState(() => _batteryWarningBannerDismissed = true),
                  showReadyCard: _showReadyCard,
                  showPermissionsPrompt: _showPreStartPermissionsPrompt,
                  onRequestPermissions: () =>
                      unawaited(_requestPreStartPermissions()),
                  onOpenTrailFromReady: () {
                    _sessionPersistence.clear();
                    _c.lifecycle.endHostedSession();
                  },
                  isModalSheetOpenListenable:
                      _c.mapInteraction.modalSheetOpenNotifier,
                  onDismissReadyCard: () {
                    setState(() => _showReadyCard = false);
                    _c.alertsWeather.evaluateSunsetAlert();
                  },
                  onPinHighlightPressed: _onPinHighlightPressed,
                  onStatusStripHeightChanged: (h) {
                    if (!mounted) return;
                    final prev = _statusStripHeight;
                    if (prev == null || (prev - h).abs() > 0.5) {
                      setState(() => _statusStripHeight = h);
                    }
                  },
                ),
              ),
      ),
    );
  }
}
