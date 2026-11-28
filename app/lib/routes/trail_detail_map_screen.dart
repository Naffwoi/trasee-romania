import 'dart:async';
import 'dart:math' as math;

import 'package:hiiko/components/map/map_ui_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/hiiko_error.dart';
import 'package:hiiko/components/base/trail_map.dart';
import 'package:hiiko/components/map/center_on_location_button.dart';
import 'package:hiiko/components/map/map_layers_sheet.dart';
import 'package:hiiko/components/map/map_zoom_buttons.dart';
import 'package:hiiko/components/map/track_replay_heatmap_layer.dart';
import 'package:hiiko/components/map/track_replay_player_sheet.dart';
import 'package:hiiko/components/map/trail_view_layer.dart';
import 'package:hiiko/components/trail/elevation_profile.dart';
import 'package:hiiko/components/trail/trail_highlights_section.dart';
import 'package:hiiko/components/trail/trail_view_viewer_sheet.dart';
import 'package:hiiko/components/trail/waypoint_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/location_tracking_mode_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/actions/launch_navigation.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/gpx/gps_track_cropper.dart'
    show GpsTrackCropper, TimedNavTrackPoint;
import 'package:hiiko/util/map/reliable_fit_bounds.dart';
import 'package:hiiko/util/map/terrain_3d.dart';
import 'package:hiiko/util/map/track_replay_engine.dart';
import 'package:hiiko/util/map/trail_flyover_controller.dart';
import 'package:hiiko/util/map/zoom_step.dart';

class TrailDetailMapScreen extends ConsumerStatefulWidget {
  final String id;

  /// The local identity of a not-yet-uploaded trail. When set, [id] is empty
  /// (a local-sentinel id is blanked at the model boundary) and the screen
  /// reads its data from [localTrailProvider] instead of [trailProvider].
  final String? localId;

  const TrailDetailMapScreen({super.key, required this.id, this.localId});

  @override
  ConsumerState<TrailDetailMapScreen> createState() =>
      _TrailDetailMapScreenState();
}

/// Single-entry identity cache for [buildRawTrackPoints] (bounded to 1 GPX
/// instance; invalidated whenever a different [Gpx] instance is passed).
@visibleForTesting
class RawTrackPointCache {
  RawTrackPointCache({
    List<TrackPoint> Function(Gpx gpx)? builder,
  }) : _builder = builder ?? buildRawTrackPoints;

  final List<TrackPoint> Function(Gpx gpx) _builder;
  Gpx? _lastGpx;
  List<TrackPoint> _lastPoints = const <TrackPoint>[];

  List<TrackPoint> get(Gpx gpx) {
    if (identical(_lastGpx, gpx)) return _lastPoints;
    final pts = _builder(gpx);
    _lastGpx = gpx;
    _lastPoints = pts;
    return pts;
  }
}

class _TrailDetailMapScreenState extends ConsumerState<TrailDetailMapScreen>
    with TickerProviderStateMixin {
  bool showElevationProfile = true;
  bool showTrail = true;
  ml.Geographic? elevationMarkerPosition;
  double? _highlightedDistanceM;
  Waypoint? selectedWaypoint;
  bool _isLaunching = false;
  TrailFlyoverController? _flyoverController;
  bool _isFlyoverPlaying = false;

  TrackReplayEngine? _replayEngine;
  final TrackReplayHeatmapLayer _replayHeatmapLayer =
      TrackReplayHeatmapLayer();
  bool _isReplayOpen = false;
  Gpx? _cachedReplayGpx;
  ActivitySportMode? _cachedReplaySportMode;
  List<TimedNavTrackPoint> _cachedReplayPoints = const [];
  List<ClassifiedActivitySegment> _cachedReplaySegments = const [];

  final _trailViewLayer = TrailViewLayer();
  bool _showTrailView = false;
  ml.StyleController? _resolvedStyle;
  bool _suppressNextMapTap = false;
  List<TrailViewPhoto> _lastTrailViewPhotos = const [];
  List<TrailHighlight> _lastHighlights = const [];
  final RawTrackPointCache _rawTrackCache = RawTrackPointCache();
  ml.StyleController? _syncedTrailViewStyle;
  String? _syncedTrailViewTrailId;
  Gpx? _syncedTrailViewGpx;
  List<TrailViewPhoto>? _syncedTrailViewPhotos;
  List<TrailHighlight>? _syncedTrailViewHighlights;

  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  final ValueNotifier<LocationTrackingMode> _trackingMode = ValueNotifier(
    LocationTrackingMode.freeTracking,
  );

  ml.MapController? _mapController;
  double? _zoomTarget;

  void _zoomBy({required bool zoomIn}) {
    final c = _mapController;
    if (c == null) return;
    final base = _zoomTarget ?? c.getCamera().zoom;
    final target = nextZoom(base, zoomIn: zoomIn);
    _zoomTarget = target;
    c.safeAnimateCamera(
      zoom: target,
      nativeDuration: kZoomTapDuration,
      tag: 'trail_detail_zoom',
    );
  }

  void _onWaypointSelected(Waypoint waypoint) {
    if (_isReplayOpen) {
      _closeReplay(resetCamera: false);
    }
    setState(() {
      selectedWaypoint = waypoint;
      showElevationProfile = false;
    });

    if (_sheetController.isAttached) {
      _sheetController.animateTo(
        0.35,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  void _toggleFlyover(Trail trail) {
    final existing = _flyoverController;
    if (existing != null && existing.isPlaying) {
      existing.stop();
      final c = _mapController;
      if (c != null) {
        apply3dCamera(c, false);
      }
      setState(() => _isFlyoverPlaying = false);
      return;
    }

    final gpx = trail.expand?.gpx;
    if (gpx == null) return;
    final raw = _rawTrackCache.get(gpx);
    if (raw.length < 2) return;

    if (_isReplayOpen) {
      _closeReplay(resetCamera: false);
    }

    _flyoverController?.dispose();
    final coords = <({double lat, double lon})>[
      for (final pt in raw) (lat: pt.lonlat.lat, lon: pt.lonlat.lon),
    ];

    final controller = TrailFlyoverController(
      vsync: this,
      points: coords,
      onCameraFrame: (frame) {
        if (!mounted) return;
        setState(() {
          showElevationProfile = true;
          selectedWaypoint = null;
          _highlightedDistanceM = frame.distanceM;
          elevationMarkerPosition = ml.Geographic(
            lat: frame.lat,
            lon: frame.lon,
          );
        });
        _mapController?.safeMoveCamera(
          center: ml.Geographic(lat: frame.lat, lon: frame.lon),
          zoom: frame.zoom,
          bearing: frame.bearingDeg,
          pitch: frame.pitchDeg,
          tag: 'trail_flyover',
        );
      },
      onCompleted: () {
        if (!mounted) return;
        final c = _mapController;
        if (c != null) {
          apply3dCamera(c, false);
        }
        setState(() => _isFlyoverPlaying = false);
      },
    );
    _flyoverController = controller;
    setState(() => _isFlyoverPlaying = true);
    controller.start();
  }

  ({List<TimedNavTrackPoint> points, List<ClassifiedActivitySegment> segments})
  _resolveReplayTrack(Gpx gpx, ActivitySportMode sportMode) {
    if (identical(_cachedReplayGpx, gpx) &&
        _cachedReplaySportMode == sportMode) {
      return (points: _cachedReplayPoints, segments: _cachedReplaySegments);
    }
    final points = GpsTrackCropper.extractTrackPoints(gpx);
    final summary = ActivitySegmentClassifier.classify(
      points,
      sportMode: sportMode,
    );
    _cachedReplayGpx = gpx;
    _cachedReplaySportMode = sportMode;
    _cachedReplayPoints = points;
    _cachedReplaySegments = summary.segments;
    return (points: points, segments: summary.segments);
  }

  void _toggleReplay(Trail trail) {
    if (_isReplayOpen) {
      _closeReplay();
      return;
    }

    final gpx = trail.expand?.gpx;
    if (gpx == null) return;
    final sportMode = ref.read(preferredSportModeProvider);
    final track = _resolveReplayTrack(gpx, sportMode);
    if (track.points.length < 2) return;

    // Stop active 3D flyover so only one camera driver runs at a time.
    final flyover = _flyoverController;
    if (flyover != null && flyover.isPlaying) {
      flyover.stop();
      _isFlyoverPlaying = false;
    }

    final skipLifts = ref.read(replaySkipPausesAndLiftsProvider);
    final engine = TrackReplayEngine(
      points: track.points,
      segments: track.segments,
      skipLiftsAndPauses: skipLifts,
    )..addListener(_onReplayEngineChanged);

    setState(() {
      _replayEngine = engine;
      _isReplayOpen = true;
      selectedWaypoint = null;
    });
    unawaited(_syncReplayLayer());
    _updateReplayCamera(engine.activePoint, animate: true);
  }

  void _closeReplay({bool resetCamera = true}) {
    final engine = _replayEngine;
    if (engine != null) {
      engine.removeListener(_onReplayEngineChanged);
      engine.dispose();
    }
    if (mounted) {
      setState(() {
        _replayEngine = null;
        _isReplayOpen = false;
      });
    } else {
      _replayEngine = null;
      _isReplayOpen = false;
    }
    final style = _resolvedStyle ?? _mapController?.style;
    if (style != null) {
      unawaited(_replayHeatmapLayer.remove(style).catchError((_) {}));
    }
    if (resetCamera) {
      final c = _mapController;
      if (c != null) {
        apply3dCamera(c, false);
      }
    }
  }

  void _onReplayEngineChanged() {
    if (!mounted || !_isReplayOpen) return;
    final engine = _replayEngine;
    if (engine == null) return;
    unawaited(_syncReplayLayer());
    _updateReplayCamera(engine.activePoint);
  }

  Future<void> _syncReplayLayer() async {
    final engine = _replayEngine;
    final style = _resolvedStyle ?? _mapController?.style;
    if (engine == null || style == null || !_isReplayOpen) return;
    try {
      await _replayHeatmapLayer.update(style, engine);
    } catch (_) {}
  }

  void _updateReplayCamera(TrackReplaySample? sample, {bool animate = false}) {
    final c = _mapController;
    final style = _resolvedStyle ?? c?.style;
    if (c == null || style == null || sample == null) return;
    final cam = sample.camera;
    final center = ml.Geographic(lat: cam.lat, lon: cam.lon);
    if (animate) {
      unawaited(
        c.safeAnimateCamera(
          center: center,
          zoom: cam.zoom,
          bearing: cam.bearingDeg,
          pitch: cam.pitchDeg,
          nativeDuration: const Duration(milliseconds: 400),
          tag: 'trail_replay_init',
        ),
      );
      return;
    }
    unawaited(
      c.safeMoveCamera(
        center: center,
        zoom: cam.zoom,
        bearing: cam.bearingDeg,
        pitch: cam.pitchDeg,
        tag: 'trail_replay',
      ),
    );
  }

  void _toggleTrailView(Trail trail) {
    final next = !_showTrailView;
    setState(() => _showTrailView = next);
    if (!next) {
      _syncedTrailViewStyle = null;
      final style = _resolvedStyle ?? _mapController?.style;
      if (style != null) {
        unawaited(_trailViewLayer.remove(style).catchError((_) {}));
      }
    }
  }

  bool _needsTrailViewSync(
    Trail trail,
    List<TrailViewPhoto> photos,
    List<TrailHighlight> highlights,
  ) {
    final style = _resolvedStyle ?? _mapController?.style;
    if (style == null) return false;
    return !identical(_syncedTrailViewStyle, style) ||
        _syncedTrailViewTrailId != trail.id ||
        !identical(_syncedTrailViewGpx, trail.expand?.gpx) ||
        !identical(_syncedTrailViewPhotos, photos) ||
        !identical(_syncedTrailViewHighlights, highlights);
  }

  Future<void> _syncTrailViewLayer(
    Trail trail,
    List<TrailViewPhoto> photos,
    List<TrailHighlight> highlights,
  ) async {
    _lastTrailViewPhotos = photos;
    _lastHighlights = highlights;
    final style = _resolvedStyle ?? _mapController?.style;
    if (style == null || !_showTrailView) return;
    _syncedTrailViewStyle = style;
    _syncedTrailViewTrailId = trail.id;
    _syncedTrailViewGpx = trail.expand?.gpx;
    _syncedTrailViewPhotos = photos;
    _syncedTrailViewHighlights = highlights;
    try {
      await _trailViewLayer.update(
        style,
        photos: photos,
        highlights: highlights,
        trackGpx: trail.expand?.gpx,
      );
    } catch (_) {
      if (identical(_syncedTrailViewStyle, style)) {
        _syncedTrailViewStyle = null;
      }
    }
  }

  void _handleTrailViewTap(Trail trail, TrailViewTapResult hit) {
    final repo = ref.read(trailHighlightsRepositoryProvider);
    if (hit.photo != null) {
      final pool = _lastTrailViewPhotos.isNotEmpty
          ? _lastTrailViewPhotos
          : <TrailViewPhoto>[hit.photo!];
      unawaited(
        showTrailViewViewerSheet(
          context,
          photos: pool,
          initialPhotoId: hit.photo!.id,
          onUpvote: (photo) => repo.vote(
            targetType: 'photo',
            targetId: photo.id,
            vote: 'up',
            trailId: trail.id,
          ),
          onReport: (photo, reason) => repo.vote(
            targetType: 'photo',
            targetId: photo.id,
            vote: 'report',
            reason: reason.wireValue,
            trailId: trail.id,
          ),
        ),
      );
      return;
    }
    final hl = hit.highlight;
    if (hl == null) return;
    final tokens = OutdoorTokens.of(context);
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: tokens.surfaceElevated,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (sheetCtx) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: TrailHighlightsSection(
              trailId: trail.id,
              highlights: [hl],
              trailViewCountOverride: _lastTrailViewPhotos.length,
              onOpenTrailView: _lastTrailViewPhotos.isNotEmpty
                  ? () {
                      Navigator.of(sheetCtx).pop();
                      unawaited(
                        showTrailViewViewerSheet(
                          context,
                          photos: _lastTrailViewPhotos,
                          onUpvote: (photo) => repo.vote(
                            targetType: 'photo',
                            targetId: photo.id,
                            vote: 'up',
                            trailId: trail.id,
                          ),
                          onReport: (photo, reason) => repo.vote(
                            targetType: 'photo',
                            targetId: photo.id,
                            vote: 'report',
                            reason: reason.wireValue,
                            trailId: trail.id,
                          ),
                        ),
                      );
                    }
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _replayEngine?.removeListener(_onReplayEngineChanged);
    _replayEngine?.dispose();
    _replayEngine = null;
    _flyoverController?.dispose();
    _sheetController.dispose();
    _trackingMode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final localId = widget.localId;
    final Trail? localTrailValue = localId != null
        ? ref.watch(localTrailProvider(localId))
        : null;
    final AsyncValue<Trail>? trailAsync = localId == null
        ? ref.watch(trailProvider(widget.id))
        : null;

    return Scaffold(
      appBar: HiikoPageHeader(
        titleText: localTrailValue?.name ?? trailAsync?.value?.name,
      ),
      body: SafeArea(
        child: localId != null
            ? (localTrailValue != null
                  ? _buildMap(context, localTrailValue)
                  : Center(
                      child: Text(
                        AppLocalizations.of(context)!.trail_not_on_this_device,
                      ),
                    ))
            : trailAsync!.when(
                data: (trail) => _buildMap(context, trail),
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (err, stack) => HiikoError(err: err, stack: stack),
              ),
      ),
    );
  }

  Widget _buildMap(BuildContext context, Trail trail) {
    // `.value`, not `.requireValue` — see the note in navigation_screen.
    final user = ref.watch(authProvider).value;
    final navHostState = ref.watch(activeNavigationHostProvider);
    final navAction = trailPageNavAction(
      hostState: navHostState,
      session: ref.read(activeNavigationHostProvider.notifier).session,
      trailId: trail.id,
    );
    final canShowTrailView =
        !isUnsyncedState(trail.syncState) && isLiveSummaryTrailId(trail.id);
    final trailViewPhotos = (canShowTrailView && _showTrailView)
        ? (ref
                  .watch(
                    trailViewPhotosProvider((
                      trailId: trail.id,
                      season: TrailSeasonFilter.all,
                    )),
                  )
                  .value ??
              const <TrailViewPhoto>[])
        : const <TrailViewPhoto>[];
    final trailHighlights = (canShowTrailView && _showTrailView)
        ? (ref.watch(trailHighlightsProvider(trail.id)).value?.highlights ??
              const <TrailHighlight>[])
        : const <TrailHighlight>[];
    if (canShowTrailView &&
        _showTrailView &&
        _needsTrailViewSync(trail, trailViewPhotos, trailHighlights)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_showTrailView) return;
        if (!_needsTrailViewSync(trail, trailViewPhotos, trailHighlights)) {
          return;
        }
        unawaited(
          _syncTrailViewLayer(trail, trailViewPhotos, trailHighlights),
        );
      });
    }
    final gpx = trail.expand?.gpx;
    final sportMode = ref.watch(preferredSportModeProvider);
    final replayTrack =
        gpx != null ? _resolveReplayTrack(gpx, sportMode) : null;
    final canReplay = replayTrack != null && replayTrack.points.length >= 2;
    final pillTop = MediaQuery.paddingOf(context).top + 120;
    const pillHeight = 89.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          children: [
            Positioned.fill(
              child: TrailMap(
                trail: trail,
                showTrail: showTrail,
                elevationMarkerPosition: elevationMarkerPosition,
                onTap: (point) {
                  if (_suppressNextMapTap) {
                    _suppressNextMapTap = false;
                    return;
                  }
                  final gpx = trail.expand?.gpx;
                  if (gpx == null) return;
                  final rawPoints = _rawTrackCache.get(gpx);
                  final hit = nearestPointAlongTrack(
                    rawPoints,
                    lat: point.lat,
                    lon: point.lon,
                  );
                  if (hit != null) {
                    setState(() {
                      showElevationProfile = true;
                      selectedWaypoint = null;
                      _highlightedDistanceM = hit.distanceM;
                      elevationMarkerPosition = ml.Geographic(
                        lat: hit.lat,
                        lon: hit.lon,
                      );
                    });
                  } else if (_highlightedDistanceM != null) {
                    setState(() {
                      _highlightedDistanceM = null;
                      elevationMarkerPosition = null;
                    });
                  }
                },
                onWaypointTap: _onWaypointSelected,
                selectedWaypoint: selectedWaypoint,
                showLocation: true,
                trackingMode: _trackingMode,
                initialCameraFitPadding: EdgeInsets.only(
                  bottom: 300,
                  left: 40,
                  right: 40,
                  top: 40,
                ),
                controls: [
                  _buildMapControls(context, trail),
                  Padding(
                    padding: const EdgeInsets.only(right: 8, bottom: 8),
                    child: CenterOnLocationButton(
                      trackingMode: _trackingMode,
                      onPressed: (_) {},
                    ),
                  ),
                  HiikoMapCompass(
                    hideIfRotatedNorth: true,
                    onPressed: () {
                      if (_trackingMode.value ==
                          LocationTrackingMode.followHeadingUp) {
                        _trackingMode.value =
                            LocationTrackingMode.followNorthUp;
                      }
                    },
                  ),
                ],
                onMapEvent: (event) {
                  if (event is ml.MapEventStyleLoaded) {
                    _resolvedStyle = event.style;
                    if (_showTrailView) {
                      unawaited(
                        _syncTrailViewLayer(
                          trail,
                          trailViewPhotos,
                          trailHighlights,
                        ),
                      );
                    }
                    if (_isReplayOpen && _replayEngine != null) {
                      unawaited(_syncReplayLayer());
                    }
                  }
                  if (event is ml.MapEventClick && _showTrailView) {
                    final hit = _trailViewLayer.handleTap(
                      _mapController,
                      event.screenPoint,
                      photos: _lastTrailViewPhotos,
                      highlights: _lastHighlights,
                    );
                    if (hit != null && !hit.isEmpty) {
                      _suppressNextMapTap = true;
                      _handleTrailViewTap(trail, hit);
                    }
                  }
                  if (event is ml.MapEventStartMoveCamera) {
                    _flyoverController?.handleCameraMoveReason(event.reason);
                    if (event.reason == ml.CameraChangeReason.apiGesture &&
                        _isFlyoverPlaying) {
                      setState(() => _isFlyoverPlaying = false);
                    }
                  }
                  if (event is ml.MapEventCameraIdle) {
                    _zoomTarget = null;
                  }
                },
                onMapCreated: (controller) {
                  _mapController = controller;
                  if (_isReplayOpen && _replayEngine != null) {
                    unawaited(_syncReplayLayer());
                    _updateReplayCamera(
                      _replayEngine!.activePoint,
                      animate: true,
                    );
                  }
                },
              ),
            ),
            if (trail.expand?.gpx != null || canShowTrailView)
              Positioned(
                top: 12,
                left: 16,
                right: 64,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (trail.expand?.gpx != null)
                      FilledButton.tonalIcon(
                        key: const ValueKey('trail-flyover-btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: OutdoorTokens.of(
                            context,
                          ).surfaceElevated,
                          foregroundColor: OutdoorTokens.of(context).inkPrimary,
                          visualDensity: VisualDensity.compact,
                          side: BorderSide(
                            color: OutdoorTokens.of(context).hairlineBorder,
                            width: OutdoorTokens.of(context).borderWidth,
                          ),
                        ),
                        onPressed: () => _toggleFlyover(trail),
                        icon: Icon(
                          _isFlyoverPlaying
                              ? Icons.stop_circle_outlined
                              : Icons.flight_takeoff,
                          size: 17,
                        ),
                        label: Text(
                          _isFlyoverPlaying
                              ? AppLocalizations.of(context)!.flyoverStopButton
                              : AppLocalizations.of(
                                  context,
                                )!.flyoverStartButton,
                        ),
                      ),
                    if (canReplay)
                      FilledButton.tonalIcon(
                        key: const ValueKey('trail-replay-btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: _isReplayOpen
                              ? OutdoorTokens.of(
                                  context,
                                ).actionPrimary.withValues(alpha: 0.16)
                              : OutdoorTokens.of(context).surfaceElevated,
                          foregroundColor: _isReplayOpen
                              ? OutdoorTokens.of(context).actionPrimary
                              : OutdoorTokens.of(context).inkPrimary,
                          visualDensity: VisualDensity.compact,
                          side: BorderSide(
                            color: _isReplayOpen
                                ? OutdoorTokens.of(context).actionPrimary
                                : OutdoorTokens.of(context).hairlineBorder,
                            width: OutdoorTokens.of(context).borderWidth,
                          ),
                        ),
                        onPressed: () => _toggleReplay(trail),
                        icon: Icon(
                          _isReplayOpen
                              ? Icons.close_rounded
                              : Icons.route_rounded,
                          size: 17,
                        ),
                        label: Text(
                          AppLocalizations.of(context)!.replayTitle,
                        ),
                      ),
                    if (canShowTrailView)
                      FilterChip(
                        key: const ValueKey('trail-detail-trailview-toggle'),
                        selected: _showTrailView,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: OutdoorTokens.of(
                          context,
                        ).surfaceElevated,
                        selectedColor: OutdoorTokens.of(
                          context,
                        ).statusSafe.withValues(alpha: 0.18),
                        checkmarkColor: OutdoorTokens.of(context).statusSafe,
                        side: BorderSide(
                          color: _showTrailView
                              ? OutdoorTokens.of(context).statusSafe
                              : OutdoorTokens.of(context).hairlineBorder,
                          width: OutdoorTokens.of(context).borderWidth,
                        ),
                        avatar: _showTrailView
                            ? null
                            : Icon(
                                Icons.photo_camera_outlined,
                                size: 15,
                                color: OutdoorTokens.of(context).statusSafe,
                              ),
                        label: Text(
                          'Trail View',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: _showTrailView
                                    ? OutdoorTokens.of(context).statusSafe
                                    : OutdoorTokens.of(context).inkPrimary,
                              ),
                        ),
                        onSelected: (_) => _toggleTrailView(trail),
                      ),
                  ],
                ),
              ),
            Positioned(
              left: 16,
              top: pillTop,
              child: ListenableBuilder(
                listenable: _sheetController,
                builder: (context, _) {
                  final elevationHeight =
                      (trail.expand?.gpx != null &&
                          showElevationProfile &&
                          !_isReplayOpen)
                      ? 250.0
                      : 0.0;
                  final replayHeight = _isReplayOpen ? 260.0 : 0.0;
                  final waypointHeight = selectedWaypoint == null
                      ? 0.0
                      : (_sheetController.isAttached
                            ? _sheetController.size * constraints.maxHeight
                            : 0.35 * constraints.maxHeight);
                  final sheetHeight = math.max(
                    math.max(elevationHeight, waypointHeight),
                    replayHeight,
                  );
                  // The Navigate button floats above the open sheet; its top
                  // edge is where the pill must not reach.
                  final hasNavButton =
                      !isUnsyncedState(trail.syncState) && !_isReplayOpen;
                  final navBottom =
                      trail.expand?.gpx != null &&
                          (showElevationProfile || selectedWaypoint != null)
                      ? (showElevationProfile ? 258.0 : 286.0)
                      : 16.0;
                  final navTop = constraints.maxHeight - navBottom - 48;
                  final covered =
                      constraints.maxHeight.isFinite &&
                      ((constraints.maxHeight - sheetHeight) <
                              (pillTop + pillHeight) ||
                          (hasNavButton && navTop < (pillTop + pillHeight)));
                  if (covered) return const SizedBox.shrink();
                  return MapZoomButtons(
                    onZoomIn: () => _zoomBy(zoomIn: true),
                    onZoomOut: () => _zoomBy(zoomIn: false),
                  );
                },
              ),
            ),
            // Floating full-width Navigate button — floats above elevation
            // profile when it is visible, or at the very bottom otherwise.
            // Hidden for an unsynced trail: launchNavigation pushes
            // '/trail/${trail.id}/navigate', which for an unsynced trail is
            // '/trail//navigate' -- the same canonicalisation failure that made
            // the detail screen unreachable -- and its Valhalla request plus
            // readCachedNav/_recacheNav are all keyed on the server id.
            if (!isUnsyncedState(trail.syncState) && !_isReplayOpen)
              Positioned(
                left: 16,
                right: 16,
                bottom:
                    trail.expand?.gpx != null &&
                        (showElevationProfile || selectedWaypoint != null)
                    ? showElevationProfile
                          ? 258
                          : 286
                    : 16,
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isLaunching
                        ? null
                        : () async {
                            setState(() => _isLaunching = true);
                            try {
                              switch (navAction) {
                                case TrailPageNavAction.start:
                                  await launchNavigation(
                                    context: context,
                                    ref: ref,
                                    trail: trail,
                                  );
                                case TrailPageNavAction.returnToHike:
                                  ref
                                      .read(
                                        activeNavigationHostProvider.notifier,
                                      )
                                      .show();
                                case TrailPageNavAction.switchTrail:
                                  await switchActiveNavigationToTrail(
                                    context: context,
                                    ref: ref,
                                    trail: trail,
                                  );
                              }
                            } finally {
                              if (mounted) {
                                setState(() => _isLaunching = false);
                              }
                            }
                          },
                    icon: _isLaunching
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : switch (navAction) {
                            TrailPageNavAction.start => const FaIcon(
                              FontAwesomeIcons.locationArrow,
                            ),
                            TrailPageNavAction.returnToHike => const Icon(
                              Icons.hiking,
                            ),
                            TrailPageNavAction.switchTrail => const Icon(
                              Icons.swap_horiz,
                            ),
                          },
                    label: Text(switch (navAction) {
                      TrailPageNavAction.start =>
                        AppLocalizations.of(context)!.navigate,
                      TrailPageNavAction.returnToHike =>
                        AppLocalizations.of(context)!.nav_mini_bar_return,
                      TrailPageNavAction.switchTrail =>
                        AppLocalizations.of(context)!.trail_switch_to_this,
                    }),
                  ),
                ),
              ),

            if (trail.expand?.gpx != null &&
                showElevationProfile &&
                !_isReplayOpen)
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  height: 250,
                  decoration: BoxDecoration(
                    color: Theme.of(context).canvasColor,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(16),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 10,
                        offset: const Offset(0, -2),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            AppLocalizations.of(context)!.elevation_profile,
                            style: Theme.of(context).textTheme.titleMedium!
                                .copyWith(fontWeight: FontWeight.bold),
                          ),
                          IconButton(
                            onPressed: () =>
                                setState(() => showElevationProfile = false),
                            icon: const FaIcon(
                              FontAwesomeIcons.xmark,
                              size: 16,
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainer,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ElevationProfile(
                        trail: trail,
                        gpx: trail.expand!.gpx!,
                        externalHighlightedDistanceM: _highlightedDistanceM,
                        onScrubChanged: (sample) {
                          setState(() {
                            if (sample != null) {
                              _highlightedDistanceM = null;
                              elevationMarkerPosition = ml.Geographic(
                                lat: sample.lat,
                                lon: sample.lon,
                              );
                            } else if (_highlightedDistanceM == null) {
                              elevationMarkerPosition = null;
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ),
              ),

            if (selectedWaypoint != null)
              WaypointSheet(
                waypoint: selectedWaypoint!,
                user: user,
                controller: _sheetController,
                onClose: () => setState(() => selectedWaypoint = null),
              ),

            if (_isReplayOpen && _replayEngine != null)
              Align(
                alignment: Alignment.bottomCenter,
                child: TrackReplayPlayerSheet(
                  engine: _replayEngine!,
                  onClose: _closeReplay,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildMapControls(BuildContext context, Trail trail) {
    final bounds = trail.bounds;

    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).canvasColor,
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: FaIcon(
                showTrail ? FontAwesomeIcons.eye : FontAwesomeIcons.eyeSlash,
                size: 18,
              ),
              visualDensity: VisualDensity.compact,
              onPressed: () {
                setState(() {
                  showTrail = !showTrail;
                });
              },
            ),
            IconButton(
              icon: FaIcon(FontAwesomeIcons.expand, size: 18),
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final padding =
                    !showElevationProfile && selectedWaypoint == null
                    ? EdgeInsets.all(40)
                    : EdgeInsets.only(
                        bottom: 300,
                        left: 40,
                        right: 40,
                        top: 40,
                      );
                _mapController?.fitBoundsKeepingRotation(
                  bounds: bounds,
                  padding: padding,
                );
              },
            ),
            IconButton(
              icon: FaIcon(FontAwesomeIcons.mountain, size: 18),
              visualDensity: VisualDensity.compact,
              onPressed: () {
                setState(() {
                  showElevationProfile = !showElevationProfile;
                  selectedWaypoint = null;
                });
              },
            ),
            IconButton(
              key: const ValueKey('trail-detail-map-layers-btn'),
              icon: const FaIcon(FontAwesomeIcons.layerGroup, size: 17),
              visualDensity: VisualDensity.compact,
              onPressed: () => showMapLayersSheet(context),
            ),
          ],
        ),
      ),
    );
  }
}
