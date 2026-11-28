import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:hiiko/actions/confirm_discard_trail.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/map/map_ui_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/components/map/center_on_location_button.dart';
import 'package:hiiko/components/map/location_marker_layer.dart';
import 'package:hiiko/components/map/route_anchor_layer.dart';
import 'package:hiiko/components/map/route_segment_layer.dart';
import 'package:hiiko/components/map/trail_view_layer.dart';
import 'package:hiiko/components/route_planner/off_grid_segment_sheet.dart';
import 'package:hiiko/components/route_planner/planner_poi_overlay.dart';
import 'package:hiiko/components/route_planner/route_alerts_banner.dart';
import 'package:hiiko/components/route_planner/route_anchor_sheet.dart';
import 'package:hiiko/components/route_planner/settings_tab.dart';
import 'package:hiiko/components/trail/avalanche_exposure_summary_banner.dart';
import 'package:hiiko/components/trail/route_weather_strip.dart';
import 'package:hiiko/components/trail/surface_breakdown_bar.dart';
import 'package:hiiko/components/trail/trail_highlights_section.dart';
import 'package:hiiko/components/trail/trail_view_viewer_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/route_anchor_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/services/planner_poi_service.dart';
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/geo/reverse_geocode.dart';
import 'package:hiiko/util/map/reliable_fit_bounds.dart';
import 'package:hiiko/util/map/romania_bounds.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/route_avalanche_exposure_analyzer.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/multi_day_stage_splitter.dart';
import 'package:hiiko/util/route/planner_handoff.dart';
import 'package:hiiko/util/route/route_intelligence_analyzer.dart';
import 'package:hiiko/util/route/route_surface_waytype_analyzer.dart';
import 'package:hiiko/util/route/segment.dart';

/// Route Planner screen — hosts the native map and wires anchor/segment
/// gestures to the UI: tap-to-add, drag-to-reposition (handled inside
/// [RouteAnchorLayer]), and tap-to-insert/tap-to-retry on a segment.
///
/// The app-bar title slot is a fake search bar (opens [LocationSearchScreen]
/// via `/location-search`), analogous to `map_screen.dart`'s search pill.
class RoutePlannerScreen extends ConsumerStatefulWidget {
  /// `'pedestrian'` or `'bicycle'` — the initial travel profile for this
  /// planning session. Applied via [RouteAnchors.resetForSession] at mount;
  /// may change mid-session via the Settings tab's [RouteAnchors.switchProfile].
  final String travelProfile;

  /// The initial Valhalla `costing_options` payload matching [travelProfile],
  /// threaded through the router's `extra['costingOptions']`. `null` when the
  /// caller didn't supply one.
  final Map<String, dynamic>? initialCostingOptions;

  /// The map's initial camera center. Required with no fallback default —
  /// inventing a hardcoded center here would silently mask a caller bug.
  final ml.Geographic initialCenter;

  /// Segment-boundary anchors seeded from an existing trail's track —
  /// non-null and non-empty means this session is editing an existing route
  /// rather than planning a new one. When present, [RouteAnchors.seedFromTrack]
  /// replaces the usual [RouteAnchors.resetForSession] empty-session reset,
  /// and Finish pops the final [Gpx] back to the caller instead of
  /// forward-pushing a draft trail via [finishPlanning].
  final List<ml.Geographic>? seedAnchors;

  /// Per-segment full-resolution polylines aligned with [seedAnchors] (from
  /// `segmentPolylinesFromTrack`) — the original recorded points between each
  /// anchor pair, so the map shows the exact prior route rather than a
  /// straight line or a Valhalla-recomputed one until the user actually edits
  /// a segment. `null`/short falls back to a straight line for the affected
  /// pair(s) in [RouteAnchors.seedFromTrack].
  final List<List<ml.Geographic>>? seedSegmentPolylines;

  /// When true, a new (non-edit) session starts with an anchor at
  /// [initialCenter] — the map screen's "Plan route from here".
  final bool anchorAtCenter;

  const RoutePlannerScreen({
    super.key,
    required this.travelProfile,
    this.initialCostingOptions,
    required this.initialCenter,
    this.seedAnchors,
    this.seedSegmentPolylines,
    this.anchorAtCenter = false,
  });

  @override
  ConsumerState<RoutePlannerScreen> createState() => _RoutePlannerScreenState();
}

class _RoutePlannerScreenState extends ConsumerState<RoutePlannerScreen> {
  // Instance field, not static: RouteSegmentLayer tracks whether its layers
  // were added to the CURRENT native style via its own `_added` flag. A
  // static field would go stale across remounts — the second time this
  // screen opens there's a fresh style with no layers yet, but a stale
  // `_added == true` would silently skip re-adding them, leaving segments
  // permanently unrendered.
  final _segmentLayer = RouteSegmentLayer();

  ml.MapController? _mapController;

  /// Buffers a style-loaded event that arrives before [_mapController] is
  /// set (mirrors `TrailMap`'s pattern).
  ml.StyleController? _pendingStyle;

  /// The last resolved style, cached so [ref.listen] can push segment
  /// updates without waiting for another `onStyleLoaded` call.
  ml.StyleController? _resolvedStyle;

  /// Segment keys a retry was just dispatched for. Consumed by the
  /// blocked-segment listener to distinguish a first-time failure from a
  /// second consecutive failed retry.
  final Set<String> _retryAttempted = {};

  /// Segment keys currently notified for blocked state, so the off-grid sheet
  /// fires once per transition into [SegmentState.blocked].
  final Set<String> _blockedNotified = {};

  /// Guards against stacking multiple [OffGridSegmentSheet] modals when
  /// several segments fail simultaneously.
  bool _offGridSheetOpen = false;

  /// Anchor highlighted after choosing [OffGridResolutionChoice.moveAnchor].
  String? _selectedAnchorId;

  static const String _kPlannerPoiSourceId = 'planner-pois';
  static const String _kPlannerPoiLayerId = 'planner-pois';
  static const Duration _kPoiQueryDebounce = Duration(milliseconds: 500);
  static const int _kMaxDiscoveredWaterPoints = 500;

  Timer? _poiDebounceTimer;
  int _poiQuerySeq = 0;
  bool _poiLayerAdded = false;
  ml.StyleController? _poiLayerStyle;
  String? _lastPoiGeoJson;
  Set<PlannerPoiCategory> _selectedPoiCategories = const {};
  List<PlannerPoiItem> _allViewportPois = const [];
  List<PlannerPoiItem> _visiblePois = const [];
  PlannerPoiItem? _selectedPoi;
  final Map<String, ({double lat, double lon})> _discoveredWaterById = {};
  int _discoveredWaterVersion = 0;
  int _memoWaterVersion = -1;
  List<({double lat, double lon})> _memoWaterPoints = const [];

  // Memoized route analytics (`PLAN-13`) so unrelated rebuilds (POI tap,
  // TrailView toggle, map style change) avoid re-analyzing segments/spans.
  List<RouteSegment>? _memoAnalyticsSegments;
  List<RouteAnchor>? _memoAnalyticsAnchors;
  String? _memoAnalyticsProfile;
  FitnessPaceLevel? _memoAnalyticsPace;
  DemTileGrid? _memoAnalyticsDemGrid;
  RouteIntelligenceReport? _memoIntelligenceReport;
  List<RouteTypedSpan> _memoOrderedSpans = const [];
  DualRouteDifficulty? _memoDualDifficulty;
  int _memoOffGridCount = 0;
  List<List<ml.Geographic>> _memoOrderedPolylines = const [];
  RouteAvalancheExposureReport? _memoAvalancheReport;

  void _refreshRouteAnalyticsIfNeeded(
    RouteAnchorsState state,
    FitnessPaceLevel fitnessPace,
    DemTileGrid? demGrid,
  ) {
    if (identical(_memoAnalyticsSegments, state.segments) &&
        identical(_memoAnalyticsAnchors, state.anchors) &&
        _memoAnalyticsProfile == state.travelProfile &&
        _memoAnalyticsPace == fitnessPace &&
        identical(_memoAnalyticsDemGrid, demGrid)) {
      return;
    }
    _memoAnalyticsSegments = state.segments;
    _memoAnalyticsAnchors = state.anchors;
    _memoAnalyticsProfile = state.travelProfile;
    _memoAnalyticsPace = fitnessPace;
    _memoAnalyticsDemGrid = demGrid;

    if (state.segments.isEmpty) {
      _memoIntelligenceReport = null;
      _memoOrderedSpans = const [];
      _memoDualDifficulty = null;
      _memoOffGridCount = 0;
      _memoOrderedPolylines = const [];
      _memoAvalancheReport = null;
      return;
    }

    final report = RouteIntelligenceAnalyzer.analyzeSegments(
      state.segments,
      travelProfile: state.travelProfile,
      paceLevel: fitnessPace,
    );
    final ordered = state.orderedSegments;
    final spans = _collectOrderedSpans(ordered);
    final dual = spans.isNotEmpty
        ? RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty(
            distanceM: report.totalDistanceM,
            elevationGainM: report.elevationGainM,
            spans: spans,
            isCycling: state.travelProfile == 'bicycle',
          )
        : null;
    var offGridCount = 0;
    final polylines = <List<ml.Geographic>>[];
    final allPoints = <ml.Geographic>[];
    for (final seg in ordered) {
      if (seg.state == SegmentState.offGrid) offGridCount++;
      polylines.add(seg.polyline);
      if (demGrid != null) {
        allPoints.addAll(seg.polyline);
      }
    }

    _memoIntelligenceReport = report;
    _memoOrderedSpans = spans;
    _memoDualDifficulty = dual;
    _memoOffGridCount = offGridCount;
    _memoOrderedPolylines = List<List<ml.Geographic>>.unmodifiable(polylines);
    _memoAvalancheReport = (demGrid != null && allPoints.length >= 2)
        ? RouteAvalancheExposureAnalyzer.analyze(
            allPoints,
            demTileGrid: demGrid,
          )
        : null;
  }

  List<({double lat, double lon})> _getWaterPointsList() {
    if (_memoWaterVersion != _discoveredWaterVersion) {
      _memoWaterVersion = _discoveredWaterVersion;
      _memoWaterPoints = List<({double lat, double lon})>.unmodifiable(
        _discoveredWaterById.values,
      );
    }
    return _memoWaterPoints;
  }

  final _trailViewLayer = TrailViewLayer();
  bool _showTrailView = false;
  Timer? _trailViewDebounceTimer;
  int _trailViewQuerySeq = 0;
  List<TrailViewPhoto> _plannerTrailViewPhotos = const [];
  List<TrailHighlight> _plannerHighlights = const [];

  /// Re-entrancy guard for [_onFinish]. Instance field so it resets
  /// correctly per screen mount rather than leaking across remounts.
  bool _finishing = false;

  /// True once the post-frame session reset has run. Riverpod forbids
  /// modifying a provider synchronously inside `initState`, so `build()`
  /// gates on this flag until the reset lands via `addPostFrameCallback` —
  /// avoids ever rendering the prior session's stale anchors for a frame, at
  /// the cost of one blank frame on mount.
  bool _sessionReady = false;

  /// Edit mode is inferred from a non-empty [RoutePlannerScreen.seedAnchors]
  /// — no separate boolean/mode flag needed.
  bool get _editMode =>
      widget.seedAnchors != null && widget.seedAnchors!.isNotEmpty;

  /// The route as seeded in edit mode, the baseline [_hasUnsavedRoute]
  /// compares against.
  RouteAnchorsState? _seedState;

  /// Whether leaving would lose work. A new route counts as soon as it has an
  /// anchor; an edited one only once its geometry differs from the seed, so
  /// opening an existing trail and backing out (or undoing back to the
  /// original) never asks.
  bool _hasUnsavedRoute(RouteAnchorsState state) {
    if (!_editMode) return state.anchors.isNotEmpty;
    final seed = _seedState;
    return seed != null && !_sameGeometry(state, seed);
  }

  /// Compares anchor positions and segment lines. Not `==`: a reverse-geocoded
  /// label filling in later is not an edit.
  static bool _sameGeometry(RouteAnchorsState a, RouteAnchorsState b) {
    if (identical(a.anchors, b.anchors) && identical(a.segments, b.segments)) {
      return true;
    }
    if (a.anchors.length != b.anchors.length ||
        a.segments.length != b.segments.length) {
      return false;
    }
    for (var i = 0; i < a.anchors.length; i++) {
      if (a.anchors[i].lat != b.anchors[i].lat ||
          a.anchors[i].lon != b.anchors[i].lon) {
        return false;
      }
    }
    final seeded = {for (final s in b.segments) s.beforeAnchorId: s.polyline};
    for (final segment in a.segments) {
      final other = seeded[segment.beforeAnchorId];
      if (other == null || other.length != segment.polyline.length) {
        return false;
      }
      for (var i = 0; i < other.length; i++) {
        if (other[i].lat != segment.polyline[i].lat ||
            other[i].lon != segment.polyline[i].lon) {
          return false;
        }
      }
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_editMode) {
        ref
            .read(routeAnchorsProvider.notifier)
            .seedFromTrack(
              widget.seedAnchors!,
              widget.travelProfile,
              widget.initialCostingOptions,
              segmentPolylines: widget.seedSegmentPolylines,
            );
        _seedState = ref.read(routeAnchorsProvider);
      } else {
        ref
            .read(routeAnchorsProvider.notifier)
            .resetForSession(
              widget.travelProfile,
              widget.initialCostingOptions,
              startAnchor: widget.anchorAtCenter ? widget.initialCenter : null,
            );
      }
      final maxSac = ref.read(maxSacGradeProvider);
      final avoidSteep = ref.read(avoidSteepHillsProvider);
      if (maxSac != null || avoidSteep) {
        ref
            .read(routeAnchorsProvider.notifier)
            .updateRoutingConstraints(
              maxSacGrade: maxSac,
              avoidSteepHills: avoidSteep,
              reResolveExisting: false,
            );
      }
      setState(() => _sessionReady = true);
    });
  }

  @override
  void dispose() {
    _poiDebounceTimer?.cancel();
    _trailViewDebounceTimer?.cancel();
    super.dispose();
  }

  static List<RouteTypedSpan> _collectOrderedSpans(
    List<RouteSegment> segments,
  ) {
    final merged = <RouteTypedSpan>[];
    var offsetM = 0.0;
    for (final seg in segments) {
      final spans = seg.typedSpans;
      if (spans == null || spans.isEmpty) {
        offsetM += seg.distanceMeters;
        continue;
      }
      var segSpanEnd = 0.0;
      for (final span in spans) {
        if (span.endDistanceM > segSpanEnd) segSpanEnd = span.endDistanceM;
        merged.add(
          RouteTypedSpan(
            startDistanceM: offsetM + span.startDistanceM,
            endDistanceM: offsetM + span.endDistanceM,
            surface: span.surface,
            wayType: span.wayType,
            sacGrade: span.sacGrade,
            mtbGrade: span.mtbGrade,
          ),
        );
      }
      offsetM += segSpanEnd > 0 ? segSpanEnd : seg.distanceMeters;
    }
    return merged;
  }

  Future<void> _openOffGridSheetForSegment(
    String beforeAnchorId,
    String afterAnchorId,
  ) async {
    if (_offGridSheetOpen || !mounted) return;
    final key = segmentKey(beforeAnchorId, afterAnchorId);
    final currentSeg = ref
        .read(routeAnchorsProvider)
        .segments
        .firstWhereOrNull(
          (s) => segmentKey(s.beforeAnchorId, s.afterAnchorId) == key,
        );
    if (currentSeg == null) return;

    _offGridSheetOpen = true;
    final l10n = AppLocalizations.of(context)!;
    OffGridResolutionChoice? choice;
    try {
      choice = await showOffGridSegmentSheet(
        context,
        onRetry: () {
          _blockedNotified.remove(key);
          _retryAttempted.add(key);
          ref
              .read(toastProvider.notifier)
              .add(
                ToastMessage(
                  type: ToastType.info,
                  icon: FontAwesomeIcons.route,
                  text: l10n.plannerOffGridRetryingToast,
                ),
              );
          ref
              .read(routeAnchorsProvider.notifier)
              .retrySegment(beforeAnchorId, afterAnchorId);
        },
      );
    } finally {
      _offGridSheetOpen = false;
    }
    if (!mounted || choice == null) return;

    final notifier = ref.read(routeAnchorsProvider.notifier);
    switch (choice) {
      case OffGridResolutionChoice.routeToNearest:
        final routed = await notifier.routeSegmentToNearestTrail(
          beforeAnchorId,
          afterAnchorId,
        );
        if (!mounted || routed) return;
        ref
            .read(toastProvider.notifier)
            .add(
              ToastMessage(
                type: ToastType.warning,
                icon: FontAwesomeIcons.triangleExclamation,
                text: '${l10n.plannerOffGridTitle} · ${l10n.plannerOffGridMoveAnchor}',
              ),
            );
      case OffGridResolutionChoice.continueOffGrid:
        notifier.acceptOffGridSegment(beforeAnchorId, afterAnchorId);
      case OffGridResolutionChoice.moveAnchor:
        final targetAnchor = ref
            .read(routeAnchorsProvider)
            .anchors
            .firstWhereOrNull((a) => a.id == afterAnchorId);
        if (targetAnchor == null) return;
        setState(() => _selectedAnchorId = afterAnchorId);
        _mapController?.safeAnimateCamera(
          center: targetAnchor.point,
          zoom: 15,
          nativeDuration: const Duration(milliseconds: 500),
          tag: 'planner_move_anchor',
        );
        ref
            .read(toastProvider.notifier)
            .add(
              ToastMessage(
                type: ToastType.info,
                icon: FontAwesomeIcons.upDownLeftRight,
                text: l10n.plannerOffGridMoveAnchor,
              ),
            );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_sessionReady) {
      // Pre-reset frame: render nothing so the prior session's state is
      // never painted.
      return const Scaffold(body: SizedBox.shrink());
    }

    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(routeAnchorsProvider);
    final fitnessPace = ref.watch(fitnessPaceProvider);

    ref.listen<SacHikingGrade?>(maxSacGradeProvider, (prev, next) {
      if (prev == next) return;
      final currentSegments = ref.read(routeAnchorsProvider).segments;
      ref
          .read(routeAnchorsProvider.notifier)
          .updateRoutingConstraints(
            maxSacGrade: next,
            avoidSteepHills: ref.read(avoidSteepHillsProvider),
            reResolveExisting:
                !_editMode ||
                currentSegments.any((s) => s.state == SegmentState.routed),
          );
    });

    ref.listen<bool>(avoidSteepHillsProvider, (prev, next) {
      if (prev == next) return;
      final currentSegments = ref.read(routeAnchorsProvider).segments;
      ref
          .read(routeAnchorsProvider.notifier)
          .updateRoutingConstraints(
            maxSacGrade: ref.read(maxSacGradeProvider),
            avoidSteepHills: next,
            reResolveExisting:
                !_editMode ||
                currentSegments.any((s) => s.state == SegmentState.routed),
          );
    });

    ref.listen(routeAnchorsProvider, (prev, next) {
      final style = _resolvedStyle;
      if (style != null && !identical(prev?.segments, next.segments)) {
        // Keeps the native layer in sync via updateGeoJsonSource — no
        // remove/re-add flicker.
        _segmentLayer.update(style, next.segments).ignore();
      }

      if (_selectedAnchorId != null &&
          next.anchors.every((a) => a.id != _selectedAnchorId)) {
        _selectedAnchorId = null;
      }

      final activeBlockedKeys = <String>{
        for (final segment in next.segments)
          if (segment.state == SegmentState.blocked)
            segmentKey(segment.beforeAnchorId, segment.afterAnchorId),
      };
      _blockedNotified.removeWhere((k) => !activeBlockedKeys.contains(k));

      RouteSegment? newlyBlocked;
      for (final segment in next.segments) {
        if (segment.state != SegmentState.blocked) continue;
        final key = segmentKey(segment.beforeAnchorId, segment.afterAnchorId);
        if (_blockedNotified.contains(key)) continue;
        _blockedNotified.add(key);
        newlyBlocked ??= segment;
      }

      if (newlyBlocked != null && !_offGridSheetOpen) {
        final target = newlyBlocked;
        final key = segmentKey(target.beforeAnchorId, target.afterAnchorId);
        final isRetryFailure = _retryAttempted.remove(key);
        if (isRetryFailure) {
          ref
              .read(toastProvider.notifier)
              .add(
                ToastMessage(
                  type: ToastType.warning,
                  icon: FontAwesomeIcons.triangleExclamation,
                  text: l10n.plannerOffGridTitle,
                ),
              );
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          unawaited(
            _openOffGridSheetForSegment(
              target.beforeAnchorId,
              target.afterAnchorId,
            ),
          );
        });
      }
    });

    final styleJson = ref.watch(mapStyleJsonProvider).value;
    final demGrid = ref.watch(
      tileProxyServerProvider.select((p) => p?.terrainDemGrid),
    );

    final hasUnsavedRoute = _hasUnsavedRoute(state);
    _refreshRouteAnalyticsIfNeeded(state, fitnessPace, demGrid);
    final intelligenceReport = _memoIntelligenceReport;
    final orderedSpans = _memoOrderedSpans;
    final dualDifficulty = _memoDualDifficulty;
    final avalancheReport = _memoAvalancheReport;

    // Finishing leaves via `context.pop(result)` / `pushReplacement`, neither
    // of which consults this scope, so only the back gesture and the back
    // button below ever reach the dialog.
    return PopScope(
      canPop: !hasUnsavedRoute,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) confirmDiscardTrail(context);
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: HiikoPageHeader(
          backgroundColor: Colors.transparent,
          onBack: () => hasUnsavedRoute
              ? confirmDiscardTrail(context)
              : (context.canPop()
                    ? context.pop()
                    : context.pushReplacement('/map')),
          title: _buildSearchBar(context),
          actions: [_buildFinishAction(state, l10n)],
        ),
        body: Stack(
          children: [
            Positioned.fill(child: _buildMap(context, state, styleJson)),
            // Rides above RouteAnchorSheet's 164px docked peek, like the map
            // screen's button above its result sheet; the sheet covers it when
            // dragged open.
            Positioned(
              bottom: state.anchors.isNotEmpty
                  ? 164 + 12
                  : MediaQuery.paddingOf(context).bottom + 16,
              right: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.anchors.length >= 2) ...[
                    _buildFitRouteButton(state),
                    const SizedBox(height: 12),
                  ],
                  CenterOnLocationButton(
                    onPressed: (center) => _mapController?.safeAnimateCamera(
                      center: center,
                      zoom: 14,
                      nativeDuration: const Duration(milliseconds: 750),
                      tag: 'planner_gps',
                    ),
                  ),
                ],
              ),
            ),
            // Live route intelligence summary bar (or POI mini-card when a
            // mountain POI marker is selected) above the docked peek sheet.
            if (_selectedPoi != null)
              Positioned(
                bottom: state.anchors.isNotEmpty
                    ? 164 + 12
                    : MediaQuery.paddingOf(context).bottom + 16,
                left: 16,
                right: 76,
                child: PlannerPoiMiniCard(
                  poi: _selectedPoi!,
                  onInclude: () => _includePoiOnRoute(_selectedPoi!),
                  onClose: () => setState(() => _selectedPoi = null),
                ),
              )
            else if (intelligenceReport != null &&
                intelligenceReport.totalDistanceM > 0)
              Positioned(
                bottom: state.anchors.isNotEmpty
                    ? 164 + 12
                    : MediaQuery.paddingOf(context).bottom + 16,
                left: 16,
                right: 76,
                child: _RouteIntelligenceBar(
                  report: intelligenceReport,
                  l10n: l10n,
                  spans: orderedSpans,
                  dualDifficulty: dualDifficulty,
                  avalancheReport: avalancheReport,
                  isCycling: state.travelProfile == 'bicycle',
                  onOpenWeather: () => _openWeatherSheet(
                    context,
                    state,
                    intelligenceReport,
                    fitnessPace,
                  ),
                ),
              ),
            // Mountain POI filter bar and collapsible route safety alerts below
            // the AppBar (leaving the top-right undo/redo column unobstructed).
            Positioned(
              top: MediaQuery.paddingOf(context).top + kToolbarHeight + 8,
              left: 0,
              right: 64,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PlannerPoiFilterBar(
                    selectedCategories: _selectedPoiCategories,
                    onCategoriesChanged: _onPoiCategoriesChanged,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 8, 0),
                    child: _buildTrailViewToggle(context),
                  ),
                  if (state.segments.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                      child: RouteAlertsBanner(
                        report: intelligenceReport,
                        offGridSegmentCount: _memoOffGridCount,
                        polylines: _memoOrderedPolylines,
                        waterPoints: _getWaterPointsList(),
                      ),
                    ),
                ],
              ),
            ),
            // The tabbed sheet mounts only once the route has >=1 anchor, and
            // unmounts entirely when it returns to empty — no empty state.
            if (state.anchors.isNotEmpty) RouteAnchorSheet(),
          ],
        ),
      ),
    );
  }

  /// Frames the whole seeded route on open in edit mode.
  ///
  /// [ml.MapOptions.initCenter]/`initZoom` alone can't do this: the caller
  /// only has a single point (the trail's bbox centroid) to hand over, so a
  /// long route would open zoomed into its middle with both ends off-screen.
  /// No-ops for a fresh session, where `initCenter` is already correct.
  ///
  /// Fits the seeded *polylines* rather than the anchors, since a leg can
  /// bulge well outside the box its two anchors describe.
  Future<void> _fitInitialCamera() async {
    final controller = _mapController;
    if (controller == null || !_editMode) return;

    final bounds = _routeBounds([
      for (final polyline
          in widget.seedSegmentPolylines ?? const <List<ml.Geographic>>[])
        ...polyline,
      // A seeded session with no polylines still has anchors to frame.
      ...?widget.seedAnchors,
    ]);
    // initCenter/initZoom already frame a single point.
    if (bounds == null) return;

    // Read before the await, while the frame's MediaQuery is still current.
    final padding = _routePadding(context);

    // Duration.zero is avoided: the Android binding passes it to
    // `animateCamera` as null, which throws. Mirrors TrailMap's fit.
    // fitBoundsReliably: the first fit after style load silently no-ops on iOS.
    await fitBoundsReliably(
      controller,
      bounds: bounds,
      padding: padding,
      nativeDuration: const Duration(milliseconds: 1),
    );
  }

  /// Frames the route as currently planned, from the fit-to-route button.
  void _fitCurrentRoute(RouteAnchorsState state) {
    final bounds = _routeBounds([
      for (final segment in state.segments) ...segment.polyline,
      for (final anchor in state.anchors) anchor.point,
    ]);
    if (bounds == null) return;
    _mapController?.fitBoundsKeepingRotation(
      bounds: bounds,
      padding: _routePadding(context),
    );
  }

  /// Bounds of [points], or `null` when they don't span an area to fit.
  ml.LngLatBounds? _routeBounds(List<ml.Geographic> points) {
    if (points.isEmpty) return null;
    final bounds = ml.LngLatBounds.fromPoints(points);
    final hasExtent =
        bounds.latitudeNorth != bounds.latitudeSouth ||
        bounds.longitudeEast != bounds.longitudeWest;
    return hasExtent ? bounds : null;
  }

  /// The map fills the whole screen (extendBodyBehindAppBar), so inset for
  /// the two things floating over it: the transparent app bar up top and
  /// RouteAnchorSheet's 164px docked peek at the bottom.
  EdgeInsets _routePadding(BuildContext context) => EdgeInsets.fromLTRB(
    32,
    MediaQuery.paddingOf(context).top + kToolbarHeight + 16,
    32,
    164 + 16,
  );

  Widget _buildMap(
    BuildContext context,
    RouteAnchorsState state,
    String? styleJson,
  ) {
    if (styleJson == null) {
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }

    return ml.MapLibreMap(
      options: ml.MapOptions(
        initStyle: styleJson,
        initCenter: safeInitCenter(
          [
            widget.initialCenter.lat == 0 && widget.initialCenter.lon == 0
                ? const ml.Geographic(lat: 45.9, lon: 25.0)
                : widget.initialCenter,
          ],
          fallback: const ml.Geographic(lat: 45.9, lon: 25.0),
        ),
        initZoom: widget.initialCenter.lat == 0 && widget.initialCenter.lon == 0
            ? 6.5
            : 14,
        minZoom: kRomaniaMinZoom,
        maxBounds: romaniaCameraBounds(),
        gestures: const ml.MapGestures.all(),
        androidForegroundLoadColor: Theme.of(context).colorScheme.surface,
        // See TrailMap for why texture mode is off and `hc` is pinned.
        androidTextureMode: false,
        androidMode: ml.AndroidPlatformViewMode.hc,
      ),
      onMapCreated: (controller) {
        _mapController = controller;
        _fitInitialCamera().ignore();
        final pending = _pendingStyle;
        if (pending != null) {
          _pendingStyle = null;
          _onStyleLoaded(pending);
        }
      },
      onStyleLoaded: (style) {
        if (_mapController == null) {
          _pendingStyle = style;
          return;
        }
        _onStyleLoaded(style);
      },
      onEvent: (event) {
        if (event is ml.MapEventStartMoveCamera) {
          _poiDebounceTimer?.cancel();
          _trailViewDebounceTimer?.cancel();
          return;
        }
        if (event is ml.MapEventMoveCamera) {
          _handleCameraChange(zoomHint: event.camera.zoom);
          return;
        }
        if (event is ml.MapEventCameraIdle) {
          _handleCameraChange();
          return;
        }
        if (event is! ml.MapEventClick) return;

        if (_showTrailView) {
          final tvHit = _trailViewLayer.handleTap(
            _mapController,
            event.screenPoint,
            photos: _plannerTrailViewPhotos,
            highlights: _plannerHighlights,
          );
          if (tvHit != null && !tvHit.isEmpty) {
            _openPlannerTrailViewHit(tvHit);
            return;
          }
        }

        // A marker tap never reaches here — RouteAnchorLayer's own
        // GestureDetector.onTap consumes it first. Check mountain POI markers
        // next before route-segment hit-testing or empty-map append.
        final poiHits =
            _mapController?.featuresAtPoint(
              event.screenPoint,
              layerIds: const [_kPlannerPoiLayerId],
            ) ??
            const [];
        if (poiHits.isNotEmpty) {
          final tappedId = poiHits.first.properties['id'] as String?;
          final matchedPoi = tappedId != null
              ? (_visiblePois.firstWhereOrNull((p) => p.id == tappedId) ??
                    _allViewportPois.firstWhereOrNull((p) => p.id == tappedId))
              : null;
          if (matchedPoi != null) {
            setState(() {
              _selectedPoi = matchedPoi;
              _selectedAnchorId = null;
            });
            return;
          }
        }

        final hits =
            _mapController?.featuresAtPoint(
              event.screenPoint,
              layerIds: const ['route-segments-hit'],
            ) ??
            const [];
        final notifier = ref.read(routeAnchorsProvider.notifier);

        if (hits.isNotEmpty) {
          final props = hits.first.properties;
          final before = props['beforeAnchorId'] as String;
          final after = props['afterAnchorId'] as String;
          final segState = props['state'] as String;

          if (segState == 'blocked') {
            unawaited(_openOffGridSheetForSegment(before, after));
          } else {
            notifier.insertAnchorOnSegment(before, after, event.point);
          }
          return;
        }

        // Empty-map tap always appends — no add-mode toggle exists.
        if (_selectedAnchorId != null || _selectedPoi != null) {
          setState(() {
            _selectedAnchorId = null;
            _selectedPoi = null;
          });
        }
        notifier.appendAnchor(event.point);
      },
      children: [
        // First, so anchors stay on top of the dot when they overlap.
        const LocationMarkerLayer(),
        RouteAnchorLayer(
          selectedAnchorId: _selectedAnchorId,
          onAnchorTap: (id) => setState(
            () => _selectedAnchorId = _selectedAnchorId == id ? null : id,
          ),
        ),
        // Top-right controls column hosts undo/redo; the search control
        // lives in the app-bar title (see _buildSearchBar) and the
        // auto-routing toggle lives in the Settings tab.
        HiikoMapCompass(
          hideIfRotatedNorth: true,

          padding: EdgeInsets.only(
            top: MediaQuery.paddingOf(context).top + kToolbarHeight + 132,
            right: 4,
          ),
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight + 8,
          right: 0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [_buildUndoButton(state), _buildRedoButton(state)],
          ),
        ),
      ],
    );
  }

  /// (Re)runs the style-loaded work: caches the resolved style and adds all
  /// native segment layers for the first time. Buffered/replayed via
  /// [_pendingStyle] if `onStyleLoaded` fires before `onMapCreated`.
  void _onStyleLoaded(ml.StyleController style) {
    if (!identical(style, _poiLayerStyle)) {
      _poiLayerAdded = false;
      _poiLayerStyle = null;
      _lastPoiGeoJson = null;
    }
    _resolvedStyle = style;
    _segmentLayer
        .update(style, ref.read(routeAnchorsProvider).segments)
        .ignore();
    if (_visiblePois.isNotEmpty) {
      _syncPoiLayer(style).ignore();
    }
    if (_showTrailView &&
        (_plannerTrailViewPhotos.isNotEmpty ||
            _plannerHighlights.isNotEmpty)) {
      _trailViewLayer
          .update(
            style,
            photos: _plannerTrailViewPhotos,
            highlights: _plannerHighlights,
          )
          .ignore();
    }
    _handleCameraChange();
  }

  double? _currentCameraZoom() {
    try {
      return _mapController?.getCamera().zoom;
    } catch (_) {
      return null;
    }
  }

  ml.LngLatBounds? _resolveVisibleBounds(
    ml.MapController controller,
    ml.MapCamera camera,
  ) {
    try {
      return controller.getVisibleRegion();
    } catch (_) {
      final center = camera.center;
      if (!center.lat.isFinite || !center.lon.isFinite) return null;
      final halfSpanDeg =
          (180.0 / math.pow(2.0, camera.zoom.clamp(1.0, 20.0))) * 0.8;
      return ml.LngLatBounds(
        latitudeSouth: (center.lat - halfSpanDeg).clamp(-85.0, 85.0),
        latitudeNorth: (center.lat + halfSpanDeg).clamp(-85.0, 85.0),
        longitudeWest: (center.lon - halfSpanDeg).clamp(-180.0, 180.0),
        longitudeEast: (center.lon + halfSpanDeg).clamp(-180.0, 180.0),
      );
    }
  }

  void _handleCameraChange({double? zoomHint}) {
    final zoom = zoomHint ?? _currentCameraZoom();
    if (zoom == null) return;
    if (_showTrailView) {
      _scheduleTrailViewQuery();
    }
    _schedulePoiQuery();
  }

  void _schedulePoiQuery() {
    _poiDebounceTimer?.cancel();
    _poiDebounceTimer = Timer(_kPoiQueryDebounce, () {
      if (!mounted) return;
      unawaited(_queryPoisForCurrentViewport());
    });
  }

  Future<void> _queryPoisForCurrentViewport() async {
    final controller = _mapController;
    if (!mounted || controller == null) return;

    ml.MapCamera camera;
    try {
      camera = controller.getCamera();
    } catch (_) {
      return;
    }

    final bounds = _resolveVisibleBounds(controller, camera);
    if (bounds == null) return;

    final seq = ++_poiQuerySeq;
    final pois = await ref.read(plannerPoiServiceProvider).queryViewport(
      minLat: bounds.latitudeSouth,
      minLon: bounds.longitudeWest,
      maxLat: bounds.latitudeNorth,
      maxLon: bounds.longitudeEast,
      zoom: camera.zoom,
      categories: _selectedPoiCategories.isEmpty
          ? null
          : _selectedPoiCategories,
    );
    if (!mounted || seq != _poiQuerySeq) return;

    final filtered = _filterPoisByCategories(pois, _selectedPoiCategories);
    var waterChanged = false;
    for (final poi in pois) {
      if (poi.category == PlannerPoiCategory.water) {
        final existing = _discoveredWaterById.remove(poi.id);
        _discoveredWaterById[poi.id] = (lat: poi.lat, lon: poi.lon);
        if (existing == null) {
          waterChanged = true;
        }
        while (_discoveredWaterById.length > _kMaxDiscoveredWaterPoints) {
          _discoveredWaterById.remove(_discoveredWaterById.keys.first);
          waterChanged = true;
        }
      }
    }
    if (waterChanged) {
      _discoveredWaterVersion++;
    }

    final selectedStillVisible =
        _selectedPoi == null ||
        filtered.any((p) => p.id == _selectedPoi!.id);
    final poisChanged =
        !const ListEquality<PlannerPoiItem>().equals(_visiblePois, filtered);

    _allViewportPois = pois;
    if (poisChanged || waterChanged || !selectedStillVisible) {
      setState(() {
        _visiblePois = filtered;
        if (!selectedStillVisible) {
          _selectedPoi = null;
        }
      });
    }

    final style = _resolvedStyle;
    if (style != null) {
      _syncPoiLayer(style).ignore();
    }
  }

  static List<PlannerPoiItem> _filterPoisByCategories(
    List<PlannerPoiItem> items,
    Set<PlannerPoiCategory> selectedCategories,
  ) {
    if (selectedCategories.isEmpty) return items;
    return [
      for (final item in items)
        if (selectedCategories.contains(item.category)) item,
    ];
  }

  void _onPoiCategoriesChanged(Set<PlannerPoiCategory> next) {
    final nextSet = Set<PlannerPoiCategory>.unmodifiable(next);
    final filtered = _filterPoisByCategories(_allViewportPois, nextSet);
    final selectedStillVisible =
        _selectedPoi == null ||
        filtered.any((p) => p.id == _selectedPoi!.id);
    setState(() {
      _selectedPoiCategories = nextSet;
      _visiblePois = filtered;
      if (!selectedStillVisible) {
        _selectedPoi = null;
      }
    });
    final style = _resolvedStyle;
    if (style != null) {
      _syncPoiLayer(style).ignore();
    }
    _schedulePoiQuery();
  }

  static String _buildPoisGeoJson(List<PlannerPoiItem> pois) {
    return jsonEncode(<String, Object?>{
      'type': 'FeatureCollection',
      'features': <Map<String, Object?>>[
        for (final poi in pois)
          <String, Object?>{
            'type': 'Feature',
            'properties': <String, Object?>{
              'id': poi.id,
              'name': poi.name,
              'category': poi.category.name,
              'lat': poi.lat,
              'lon': poi.lon,
              if (poi.elevationM != null) 'ele': poi.elevationM,
            },
            'geometry': <String, Object?>{
              'type': 'Point',
              'coordinates': <double>[poi.lon, poi.lat],
            },
          },
      ],
    });
  }

  Future<void> _syncPoiLayer(ml.StyleController style) async {
    final isInitializedForStyle =
        _poiLayerAdded && identical(style, _poiLayerStyle);
    if (!isInitializedForStyle && _visiblePois.isEmpty) {
      return;
    }

    final geoJson = _buildPoisGeoJson(_visiblePois);
    if (isInitializedForStyle && geoJson == _lastPoiGeoJson) {
      return;
    }

    if (!isInitializedForStyle) {
      _poiLayerAdded = true;
      _poiLayerStyle = style;
      _lastPoiGeoJson = geoJson;
      try {
        await style.addSource(
          ml.GeoJsonSource(id: _kPlannerPoiSourceId, data: geoJson),
        );
        await style.addLayer(
          const ml.CircleStyleLayer(
            id: _kPlannerPoiLayerId,
            sourceId: _kPlannerPoiSourceId,
            paint: <String, Object>{
              'circle-radius': 7.5,
              'circle-color': <Object>[
                'match',
                <Object>['get', 'category'],
                'hutRefuge',
                '#D97706',
                'water',
                '#0284C7',
                'trainBus',
                '#155E34',
                'parking',
                '#475569',
                'salvamont',
                '#DC2626',
                'peakPass',
                '#334155',
                '#155E34',
              ],
              'circle-stroke-color': '#FFFFFF',
              'circle-stroke-width': 2.0,
            },
          ),
        );
      } catch (_) {
        _poiLayerAdded = false;
        _poiLayerStyle = null;
        _lastPoiGeoJson = null;
      }
      return;
    }

    _lastPoiGeoJson = geoJson;
    try {
      await style.updateGeoJsonSource(
        id: _kPlannerPoiSourceId,
        data: geoJson,
      );
    } catch (_) {
      _poiLayerAdded = false;
      _poiLayerStyle = null;
      _lastPoiGeoJson = null;
    }
  }

  void _includePoiOnRoute(PlannerPoiItem poi) {
    final l10n = AppLocalizations.of(context)!;
    final anchors = ref.read(routeAnchorsProvider).anchors;
    final insertIndex = insertAnchorOptimalDetourIndex(
      anchors,
      poi.lat,
      poi.lon,
    );
    final preset = ReverseLocationResult(
      label: poi.name,
      fullLabel: poi.name,
      country: '',
    );

    unawaited(
      ref.read(routeAnchorsProvider.notifier).insertAnchorAtIndex(
        insertIndex,
        ml.Geographic(lat: poi.lat, lon: poi.lon),
        presetLocation: preset,
      ),
    );

    setState(() => _selectedPoi = null);

    ref.read(toastProvider.notifier).add(
      ToastMessage(
        type: ToastType.success,
        icon: FontAwesomeIcons.locationDot,
        text: l10n.plannerPoiAddedToast(poi.name),
      ),
    );
  }

  Widget _buildTrailViewToggle(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return FilterChip(
      key: const ValueKey('planner-trail-view-toggle'),
      selected: _showTrailView,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: tokens.surfaceElevated.withValues(alpha: 0.94),
      selectedColor: tokens.statusSafe.withValues(alpha: 0.16),
      checkmarkColor: tokens.statusSafe,
      side: BorderSide(
        color: _showTrailView ? tokens.statusSafe : tokens.hairlineBorder,
        width: tokens.borderWidth,
      ),
      avatar: _showTrailView
          ? null
          : Icon(
              Icons.photo_camera_outlined,
              size: 14,
              color: tokens.statusSafe,
            ),
      label: Text(
        'Trail View',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: _showTrailView ? tokens.statusSafe : tokens.inkPrimary,
        ),
      ),
      onSelected: (_) => _toggleTrailView(),
    );
  }

  void _toggleTrailView() {
    final next = !_showTrailView;
    setState(() {
      _showTrailView = next;
      if (!next) {
        _plannerTrailViewPhotos = const [];
        _plannerHighlights = const [];
      }
    });
    if (!next) {
      _trailViewDebounceTimer?.cancel();
      _trailViewDebounceTimer = null;
      _trailViewQuerySeq++;
      final style = _resolvedStyle;
      if (style != null) {
        unawaited(_trailViewLayer.remove(style).catchError((_) {}));
      }
      return;
    }
    unawaited(_queryTrailViewForCurrentViewport());
  }

  void _scheduleTrailViewQuery() {
    _trailViewDebounceTimer?.cancel();
    _trailViewDebounceTimer = Timer(_kPoiQueryDebounce, () {
      if (!mounted || !_showTrailView) return;
      unawaited(_queryTrailViewForCurrentViewport());
    });
  }

  Future<void> _queryTrailViewForCurrentViewport() async {
    final controller = _mapController;
    if (!mounted || !_showTrailView || controller == null) return;

    ml.MapCamera camera;
    try {
      camera = controller.getCamera();
    } catch (_) {
      return;
    }
    final bounds = _resolveVisibleBounds(controller, camera);
    if (bounds == null) return;

    final seq = ++_trailViewQuerySeq;
    final repo = ref.read(trailHighlightsRepositoryProvider);
    final cached = await repo.loadCachedInBounds(
      minLat: bounds.latitudeSouth,
      minLon: bounds.longitudeWest,
      maxLat: bounds.latitudeNorth,
      maxLon: bounds.longitudeEast,
    );
    if (!mounted || !_showTrailView || seq != _trailViewQuerySeq) return;

    final photosById = <String, TrailViewPhoto>{
      for (final p in cached.photos) p.id: p,
    };
    final highlightsById = <String, TrailHighlight>{
      for (final h in cached.highlights) h.id: h,
    };

    try {
      final res = await ref.read(apiProvider).post<Object?>(
        '/search/trails',
        queryParameters: const {'map': '1'},
        data: <String, Object?>{
          'q': '',
          'options': <String, Object?>{
            'filter': <String>[
              '_geoBoundingBox([${bounds.latitudeNorth}, ${bounds.longitudeEast}], [${bounds.latitudeSouth}, ${bounds.longitudeWest}])',
            ],
            'attributesToRetrieve': const ['id'],
            'hitsPerPage': 5,
            'page': 1,
          },
        },
      );
      final body = res.data is Map ? res.data as Map : const {};
      final hits = body['hits'] is List ? body['hits'] as List : const [];
      final trailIds = <String>[
        for (final h in hits)
          if (h is Map && (h['id']?.toString().trim() ?? '').isNotEmpty)
            h['id'].toString().trim(),
      ];
      final boundedIds = trailIds.take(5).toList(growable: false);
      if (boundedIds.isNotEmpty &&
          mounted &&
          _showTrailView &&
          seq == _trailViewQuerySeq) {
        final fetchedPerTrail = await Future.wait(
          boundedIds.map((trailId) async {
            try {
              final results = await Future.wait<Object>([
                repo.fetchHighlights(trailId),
                repo.fetchTrailView(trailId),
              ]);
              return (
                highlights:
                    (results[0] as TrailHighlightsResponse).highlights,
                photos: results[1] as List<TrailViewPhoto>,
              );
            } catch (_) {
              return (
                highlights: const <TrailHighlight>[],
                photos: const <TrailViewPhoto>[],
              );
            }
          }),
        );
        if (!mounted || !_showTrailView || seq != _trailViewQuerySeq) return;
        for (final entry in fetchedPerTrail) {
          for (final hl in entry.highlights) {
            highlightsById[hl.id] = hl;
          }
          for (final ph in entry.photos) {
            photosById[ph.id] = ph;
          }
        }
      }
    } catch (_) {
      // Offline: keep cached in-bounds highlights & Trail View photos.
    }

    if (!mounted || !_showTrailView || seq != _trailViewQuerySeq) return;
    final nextPhotos = photosById.values.toList(growable: false);
    final nextHighlights = highlightsById.values.toList(growable: false);
    setState(() {
      _plannerTrailViewPhotos = nextPhotos;
      _plannerHighlights = nextHighlights;
    });
    final style = _resolvedStyle;
    if (style != null) {
      unawaited(
        _trailViewLayer
            .update(
              style,
              photos: nextPhotos,
              highlights: nextHighlights,
            )
            .catchError((_) {}),
      );
    }
  }

  void _openPlannerTrailViewHit(TrailViewTapResult hit) {
    final repo = ref.read(trailHighlightsRepositoryProvider);
    if (hit.photo != null) {
      final pool = _plannerTrailViewPhotos.isNotEmpty
          ? _plannerTrailViewPhotos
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
            trailId: photo.trailId,
          ),
          onReport: (photo, reason) => repo.vote(
            targetType: 'photo',
            targetId: photo.id,
            vote: 'report',
            reason: reason.wireValue,
            trailId: photo.trailId,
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
              trailId: hl.trailId,
              highlights: [hl],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openWeatherSheet(
    BuildContext context,
    RouteAnchorsState state,
    RouteIntelligenceReport report,
    FitnessPaceLevel fitnessPace,
  ) async {
    final activeSegments = state.orderedSegments.isNotEmpty
        ? state.orderedSegments
        : state.segments;
    final points = MultiDayStageSplitter.extractTrackPointsFromSegments(
      activeSegments,
    );
    if (points.length < 2) return;

    final baseDurationSec = fitnessPace.durationMultiplier > 0
        ? (report.estimatedDurationSeconds / fitnessPace.durationMultiplier)
            .round()
        : report.estimatedDurationSeconds;
    final demGrid = ref.read(tileProxyServerProvider)?.terrainDemGrid;
    final tokens = OutdoorTokens.of(context);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: tokens.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: tokens.hairlineBorder,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  RouteWeatherStrip(
                    points: points,
                    baseDuration: baseDurationSec > 0
                        ? Duration(seconds: baseDurationSec)
                        : null,
                    isCycling: state.travelProfile == 'bicycle',
                    demGrid: demGrid,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Fake search bar hosted in the app-bar title slot — a button styled like
  /// a search field that opens the real [LocationSearchResult]-returning
  /// search screen on tap. Not an inline `TextField`; typing happens on the
  /// dedicated `/location-search` screen.
  Widget _buildSearchBar(BuildContext context) {
    return GestureDetector(
      onTap: _openLocationSearch,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              FaIcon(
                FontAwesomeIcons.magnifyingGlass,
                size: 16,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  AppLocalizations.of(context)!.search_location,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.grey, fontSize: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Pushes the location-search screen, awaits the selected
  /// [LocationSearchResult], then pans the map to it at zoom 13 with an
  /// animated camera move.
  Future<void> _openLocationSearch() async {
    final result = await context.push<LocationSearchResult>('/location-search');
    if (!mounted || result == null || _mapController == null) return;

    _mapController!.safeAnimateCamera(
      center: ml.Geographic(lat: result.lat, lon: result.lon),
      zoom: 13,
      nativeDuration: const Duration(milliseconds: 750),
      tag: 'planner_search',
    );
  }

  /// Undo pill, positioned in the top-right controls column.
  Widget _buildUndoButton(RouteAnchorsState state) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).canvasColor,
          borderRadius: BorderRadius.circular(24),
        ),
        child: IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: AppLocalizations.of(context)!.undo,
          icon: FaIcon(
            FontAwesomeIcons.arrowRotateLeft,
            size: 18,
            color: state.undoStack.isNotEmpty
                ? Theme.of(context).colorScheme.onSurface
                : Theme.of(context).colorScheme.onSurface.withValues(alpha: .4),
          ),
          onPressed: state.undoStack.isNotEmpty
              ? ref.read(routeAnchorsProvider.notifier).undo
              : null,
        ),
      ),
    );
  }

  /// Redo pill, positioned in the top-right controls column.
  Widget _buildRedoButton(RouteAnchorsState state) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).canvasColor,
          borderRadius: BorderRadius.circular(24),
        ),
        child: IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: AppLocalizations.of(context)!.redo,
          icon: FaIcon(
            FontAwesomeIcons.arrowRotateRight,
            size: 18,
            color: state.redoStack.isNotEmpty
                ? Theme.of(context).colorScheme.onSurface
                : Theme.of(context).colorScheme.onSurface.withValues(alpha: .4),
          ),
          onPressed: state.redoStack.isNotEmpty
              ? ref.read(routeAnchorsProvider.notifier).redo
              : null,
        ),
      ),
    );
  }

  /// Fit-to-route button, stacked above [CenterOnLocationButton] and styled
  /// to match it. Uses the trail detail map's expand icon.
  Widget _buildFitRouteButton(RouteAnchorsState state) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 4,
      shadowColor: Colors.black26,
      shape: const CircleBorder(),
      child: IconButton(
        icon: const FaIcon(FontAwesomeIcons.expand, size: 18),
        onPressed: () => _fitCurrentRoute(state),
      ),
    );
  }

  /// App-bar "Finish planning" action. Gated on >=2 route anchors; disabled
  /// state uses Flutter's standard opacity treatment via `onPressed: null`,
  /// with explanatory copy available on long-press through
  /// [AppLocalizations.finish_disabled_hint] even while disabled — no toast.
  Widget _buildFinishAction(RouteAnchorsState state, AppLocalizations l10n) {
    return IconButton(
      icon: const FaIcon(FontAwesomeIcons.check, size: 18),
      tooltip: state.anchors.length >= 2
          ? l10n.finish
          : l10n.finish_disabled_hint,
      onPressed: (state.anchors.length >= 2 && !_finishing) ? _onFinish : null,
      style: IconButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.surface,
        disabledBackgroundColor: Theme.of(context).colorScheme.surface,
      ),
    );
  }

  /// Hands the finished route off: in edit mode pops the ele-merged [Gpx]
  /// back to the awaiting `trail_create_screen`; otherwise invokes
  /// [finishPlanning] to forward-push a draft Trail (built entirely on-device
  /// — see `buildDraftTrail`).
  ///
  /// Neither branch offers the post-capture track transforms: neither could
  /// change a planned route's output — see [finishPlanning].
  ///
  /// [_finishing] guards against a double-tap firing two concurrent
  /// conversions/navigations, and the guard is sound only because nothing is
  /// awaited between the `if (_finishing) return;` below and the `setState`
  /// that raises the flag. The removed gate WAS such an await, which is why
  /// this used to need a second post-await re-check. Do not reintroduce an
  /// await ahead of the flag without restoring that re-check — the finish
  /// action stays enabled while the flag is down (`_buildFinishAction` reads
  /// `!_finishing`).
  ///
  /// With the local conversion, an offline finish reaches the
  /// create screen instead of throwing — the `catch` below is not deleted, it
  /// remains a genuine last-resort guard for anything else that could still
  /// fail (e.g. an unexpected local error), matching `import_trail_file.dart`'s
  /// `importTrailFile` precedent for toast-and-stay on failure.
  Future<void> _onFinish() async {
    if (_finishing) return;
    try {
      if (_editMode) {
        setState(() => _finishing = true);
        final finalGpx = await buildFinalPlannedGpx(ref);
        if (!mounted) return;
        context.pop(finalGpx);
      } else {
        setState(() => _finishing = true);
        await finishPlanning(ref: ref, navContext: context);
      }
    } catch (_) {
      if (!mounted) return;
      ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.circleExclamation,
              text: AppLocalizations.of(context)!.error_saving_trail,
            ),
          );
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }
}

class _RouteIntelligenceBar extends StatelessWidget {
  const _RouteIntelligenceBar({
    required this.report,
    required this.l10n,
    this.spans = const [],
    this.dualDifficulty,
    this.avalancheReport,
    this.isCycling = false,
    this.onOpenWeather,
  });

  final RouteIntelligenceReport report;
  final AppLocalizations l10n;
  final List<RouteTypedSpan> spans;
  final DualRouteDifficulty? dualDifficulty;
  final RouteAvalancheExposureReport? avalancheReport;
  final bool isCycling;
  final VoidCallback? onOpenWeather;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode;
    final distStr = formatDistance(
      report.totalDistanceM,
      fractionDigits: 1,
      locale: localeCode,
    );
    final durStr = formatDurationSeconds(report.estimatedDurationSeconds);
    final gainStr = '${formatElevation(report.elevationGainM)} D+';
    final maxEleStr = report.maxElevationM != null
        ? ' · max ${formatElevation(report.maxElevationM)}'
        : '';

    final topWarning = report.steepWarnings.isNotEmpty
        ? report.steepWarnings.first
        : null;
    final surfaceBreakdown = spans.isNotEmpty
        ? SurfaceBreakdown.fromTypedSpans(spans)
        : SurfaceBreakdown.empty;
    final techCode = dualDifficulty == null
        ? null
        : ((isCycling
                  ? dualDifficulty!.maxMtbGrade?.code
                  : dualDifficulty!.maxSacGrade?.code) ??
              (spans.any((s) => s.surface == RouteSurfaceKind.offGrid)
                  ? 'Off-grid'
                  : '-'));
    final maxBarHeight = (MediaQuery.sizeOf(context).height * 0.32).clamp(
      96.0,
      240.0,
    );

    return Material(
      key: const ValueKey('route-intelligence-bar'),
      color: tokens.surfaceElevated.withValues(alpha: 0.96),
      elevation: 3,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxBarHeight),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$distStr · $durStr · +$gainStr$maxEleStr',
                style: tabularMetricStyle(
                  theme.textTheme.labelMedium!.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if ((dualDifficulty != null && techCode != null) ||
                  onOpenWeather != null) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (dualDifficulty != null && techCode != null)
                      Text(
                        l10n.plannerDifficultyDualBadge(
                          dualDifficulty!.fitnessLevel.code,
                          techCode,
                        ),
                        style: tabularMetricStyle(
                          theme.textTheme.labelSmall!.copyWith(
                            color: tokens.inkSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (onOpenWeather != null)
                      InkWell(
                        key: const ValueKey('planner-weather-button'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: onOpenWeather,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.statusInfo.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: tokens.statusInfo.withValues(alpha: 0.35),
                              width: tokens.borderWidth,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.wb_sunny_outlined,
                                size: 12,
                                color: tokens.statusInfo,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                l10n.routeWeatherTitle,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: tokens.statusInfo,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (!surfaceBreakdown.isEmpty) ...[
                const SizedBox(height: 6),
                SurfaceBreakdownBar(breakdown: surfaceBreakdown, compact: true),
              ],
              if (spans.isNotEmpty) ...[
                const SizedBox(height: 6),
                WaytypeBreakdownBar(spans: spans, compact: true),
              ],
              if (topWarning != null) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 14,
                      color: tokens.statusWarning,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        l10n.routeIntelligenceGradeWarning(
                          topWarning.avgGradePct.round(),
                          formatDecimal(topWarning.lengthM / 1000.0, maxDecimals: 1, fixedDecimals: true, locale: localeCode),
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: tokens.statusWarning,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
              if (report.hasAlpineExposure) ...[
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(
                      Icons.landscape_outlined,
                      size: 14,
                      color: tokens.statusWarning,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        l10n.routeIntelligenceExposureNote,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: tokens.statusWarning,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
              if (avalancheReport != null) ...[
                const SizedBox(height: 6),
                AvalancheExposureSummaryBanner(report: avalancheReport!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
