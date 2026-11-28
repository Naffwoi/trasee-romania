import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/components/map/cluster_layer.dart';
import 'package:hiiko/components/map/map_explore_canvas.dart';
import 'package:hiiko/components/map/map_screen_controls.dart';
import 'package:hiiko/components/map/map_search_and_filters_bar.dart';
import 'package:hiiko/components/map/map_trails_sheet.dart';
import 'package:hiiko/components/map/trail_markers.dart';
import 'package:hiiko/components/navigation/my_sos_overlay.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/provider/location_tracking_mode_provider.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/provider/map_camera_provider.dart';
import 'package:hiiko/provider/nav_session_hibernation_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_deletion_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/services/sos/sos_flow.dart';
import 'package:hiiko/util/map/map_screen_tap_handler.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/map/terrain_3d.dart';
import 'package:hiiko/util/trail/nearby_sort.dart';

class MapScreen extends ConsumerStatefulWidget {
  final ml.Geographic? initialCenter;
  final double? initialZoom;

  /// The navigation that asked for [initialCenter]; a different object means
  /// a new request to fly there. Compared by identity, not by coordinates:
  /// picking the same place again after the camera moved away (own-location
  /// button, panning) must still fly, while a plain rebuild of the same
  /// route must not.
  final Object? focusRequest;

  const MapScreen({
    super.key,
    this.initialCenter,
    this.initialZoom,
    this.focusRequest,
  });

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen>
    with TickerProviderStateMixin {
  ml.MapController? _controller;
  ml.StyleController? _style;
  Future<void> _lineSync = Future<void>.value();
  bool _initialSearchDone = false;

  TrailSearchResult? _selectedTrail;
  String? _selectingTrailId;
  List<String> _selectedTrailGroupIds = const [];
  int _selectedTrailIndex = 0;
  List<ml.Geographic>? _selectedPolyline;
  final MapCameraGestureState _gestureState = MapCameraGestureState();
  final MapViewportSearchCoordinator _searchCoordinator =
      MapViewportSearchCoordinator();

  void _syncSelectedLine() {
    final style = _style;
    final pts = _selectedPolyline;
    _lineSync = syncExploreTrailLine(
      previousSync: _lineSync,
      style: style,
      points: pts,
      isStillValid: () => mounted && identical(_style, style),
      isSamePoints: () => identical(_selectedPolyline, pts),
    );
  }

  /// A tapped empty spot on the map, marked with a pin and offered as a
  /// route planner starting point. Mutually exclusive with [_selectedTrail].
  ml.Geographic? _selectedLocation;

  bool get _hasSelection => _selectedTrail != null || _selectedLocation != null;

  /// A GPS fix resolved after first build, used to re-center the camera once
  /// available. Only takes effect when there is neither an explicit
  /// [MapScreen.initialCenter] nor a [mapCameraProvider] save to defer to.
  ml.Geographic? _resolvedGpsCenter;
  // When and how accurately the first fix was measured: the SOS dialog only
  // uses it as a seed and prefers anything fresher.
  DateTime? _resolvedGpsAt;
  double _resolvedGpsAccuracy = 0;
  final MapGpsSeedHandle _gpsSeedHandle = MapGpsSeedHandle();

  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  late final ValueNotifier<double> _sheetSize;

  /// True while the sheet is fully expanded and hides the map completely.
  /// The map is then kept mounted but [Offstage], which takes the `hc`
  /// platform view out of the frame: no overlay surfaces and no raster/
  /// platform-thread merge while the sheet's list scrolls.
  final ValueNotifier<bool> _mapCovered = ValueNotifier<bool>(false);
  final ValueNotifier<LocationTrackingMode> _trackingMode = ValueNotifier(
    LocationTrackingMode.freeTracking,
  );

  late final AnimationController _mapButtonController;
  late final Animation<double> _mapButtonScale;
  ScrollController? _sheetScrollController;

  double sheetMinSize = 0.20;
  final UnclusteredTrailMarkersCache _unclusteredMarkersCache =
      UnclusteredTrailMarkersCache();
  double sheetMediumsize = 0.36;
  final sheetMaxSize = 1.0;
  static const double _kSheetPeekEpsilon = 0.02;
  bool _wasSheetOpen = true;

  bool _isSheetOpenSize(double size) => size > sheetMinSize + _kSheetPeekEpsilon;

  bool get _isSheetOpen {
    final size = _sheetController.isAttached
        ? _sheetController.size
        : _sheetSize.value;
    return _isSheetOpenSize(size);
  }

  void _triggerSheetSearch(ml.LngLatBounds bounds) {
    _searchCoordinator.triggerSheetSearch(
      ref: ref,
      bounds: bounds,
      resolvedGpsCenter: _resolvedGpsCenter,
      controller: _controller,
    );
  }

  void _searchVisibleRegion({bool force = false}) {
    _searchCoordinator.searchVisibleRegion(
      isMounted: mounted,
      ref: ref,
      controller: _controller,
      resolvedGpsCenter: _resolvedGpsCenter,
      isSheetOpen: _isSheetOpen,
      force: force,
    );
  }

  @override
  void initState() {
    super.initState();
    _sheetController.addListener(_onSheetSizeChanged);
    _sheetSize = ValueNotifier<double>(sheetMinSize);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final code = ref.read(pendingGroupJoinCodeProvider.notifier).take();
      if (code != null) {
        unawaited(openGlobalGroupSheet(context, ref, initialJoinCode: code));
      }
    });
    _mapButtonController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
      reverseDuration: const Duration(milliseconds: 0),
    );
    _mapButtonScale = CurvedAnimation(
      parent: _mapButtonController,
      curve: Curves.elasticOut,
      reverseCurve: Curves.easeOut,
    );

    // Only chase a GPS fix when neither an explicit route target nor a
    // saved camera already decides the initial focus.
    if (widget.initialCenter == null && ref.read(mapCameraProvider) == null) {
      _gpsSeedHandle.start(
        ref: ref,
        getResolvedGpsCenter: () => _resolvedGpsCenter,
        getController: () => _controller,
        onSeedResolved: (center, at, accuracy) {
          _resolvedGpsAt = at;
          _resolvedGpsAccuracy = accuracy;
          setState(() => _resolvedGpsCenter = center);
        },
      );
    }
  }

  @override
  void didUpdateWidget(MapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newCenter = widget.initialCenter;
    if (newCenter != null &&
        !identical(widget.focusRequest, oldWidget.focusRequest)) {
      final controller = _controller;
      if (controller == null) return;
      unawaited(
        controller.safeAnimateCamera(
          center: newCenter,
          zoom: widget.initialZoom ?? 13.0,
          nativeDuration: const Duration(milliseconds: 750),
          tag: 'map_focus',
        ),
      );
    }
  }

  void _onSheetSizeChanged() {
    _wasSheetOpen = handleMapSheetSizeChanged(
      sheetController: _sheetController,
      sheetSize: _sheetSize,
      mapCovered: _mapCovered,
      mapButtonController: _mapButtonController,
      sheetMinSize: sheetMinSize,
      sheetMaxSize: sheetMaxSize,
      peekEpsilon: _kSheetPeekEpsilon,
      wasSheetOpen: _wasSheetOpen,
      onBecameOpen: () {
        final bounds =
            _controller?.getVisibleRegion() ??
            _searchCoordinator.lastSearchedBounds;
        if (bounds != null && mounted) {
          _triggerSheetSearch(bounds);
        }
      },
    );
  }

  void _openSheetToMedium() {
    openMapSheetToMedium(
      sheetController: _sheetController,
      scrollController: _sheetScrollController,
      sheetMediumSize: sheetMediumsize,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.paddingOf(context);
    final shellBottom = navClearance(context);
    final topInset = media.top;
    final screenHeight = MediaQuery.sizeOf(context).height;
    if (screenHeight > 0) {
      final sizes = computeMapSheetSizes(
        screenHeight: screenHeight,
        shellBottom: shellBottom,
        topInset: topInset,
      );
      sheetMinSize = sizes.minSize;
      sheetMediumsize = sizes.mediumSize;
      if (!_sheetController.isAttached) {
        _sheetSize.value = sheetMediumsize;
      }
    }
  }

  @override
  void dispose() {
    _gpsSeedHandle.cancel();
    _sheetController.removeListener(_onSheetSizeChanged);
    _sheetController.dispose();
    _sheetSize.dispose();
    _mapCovered.dispose();
    _trackingMode.dispose();
    _mapButtonController.dispose();
    super.dispose();
  }

  void _clearSelectedTrail({bool clearLocation = false}) {
    _selectingTrailId = null;
    setState(() {
      _selectedTrail = null;
      _selectedPolyline = null;
      _selectedTrailGroupIds = const [];
      _selectedTrailIndex = 0;
      if (clearLocation) {
        _selectedLocation = null;
      }
    });
    _syncSelectedLine();
  }

  void _selectTrail(String trailId) {
    final groupIds = collectOverlappingTrailIds(
      trailId: trailId,
      features: readMapClusterFeatures(ref),
      toScreenLocation: _controller?.toScreenLocation,
    );
    _activateSelectedTrail(trailId, groupIds: groupIds, index: 0);
  }

  void _selectTrailAtGroupIndex(int index) {
    if (index < 0 || index >= _selectedTrailGroupIds.length) return;
    _activateSelectedTrail(
      _selectedTrailGroupIds[index],
      groupIds: _selectedTrailGroupIds,
      index: index,
    );
  }

  void _activateSelectedTrail(
    String trailId, {
    required List<String> groupIds,
    required int index,
  }) {
    final trails =
        ref
            .read(mapTrailSearchProvider(authorId: null, filterId: 'map'))
            .value ??
        [];
    final matched = trails.firstWhereOrNull((t) => t.id == trailId);
    _selectingTrailId = trailId;
    setState(() {
      _selectedTrailGroupIds = groupIds;
      _selectedTrailIndex = index;
      _selectedTrail = matched;
      _selectedPolyline = null;
      _selectedLocation = null;
    });
    _syncSelectedLine();

    loadSelectedTrailDetails(
      ref: ref,
      context: context,
      trailId: trailId,
      hasMatchedTrail: matched != null,
      isStillSelected: () => mounted && _selectingTrailId == trailId,
      getController: () => _controller,
      onTrailLoaded: (loaded) => setState(() => _selectedTrail = loaded),
      onTrailLoadError: () => _selectingTrailId = null,
      onPolylineLoaded: (polyline) {
        setState(() => _selectedPolyline = polyline);
        _syncSelectedLine();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rawSavedCamera = ref.read(mapCameraProvider);
    final savedCamera =
        rawSavedCamera != null &&
            insideRomaniaCameraBounds(
              rawSavedCamera.center.lat,
              rawSavedCamera.center.lon,
            )
        ? rawSavedCamera
        : null;
    final isOnline = ref.watch(onlineStatusProvider);
    final hasDownloadedMap = !isOnline && safeHasDownloadedMap(ref);
    final offlineLocalTrails = !isOnline ? safeLocalTrails(ref) : const <Trail>[];
    ref.listen<bool>(onlineStatusProvider, (previous, next) {
      if (previous == false && next == true && mounted) {
        _searchCoordinator.onConnectivityRestored(
          isMounted: mounted,
          ref: ref,
          controller: _controller,
          resolvedGpsCenter: _resolvedGpsCenter,
          isSheetOpen: _isSheetOpen,
        );
      }
    });
    final nearMe = ref.watch(exploreNearMeProvider);
    final searchTotal = ref.watch(mapTrailSearchTotalProvider);

    final shellBottom = navClearance(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final screenHeight = MediaQuery.sizeOf(context).height;

    final settingsLocation = ref.watch(settingsProvider)?.location;
    final fallbackCamera = resolveExploreFallbackCamera(
      settingsLat: settingsLocation?.lat,
      settingsLon: settingsLocation?.lon,
      resolvedGpsCenter: _resolvedGpsCenter,
    );

    ref.listen<bool>(map3dProvider, (previous, next) {
      final ctrl = _controller;
      if (ctrl != null) {
        unawaited(apply3dCamera(ctrl, next));
      }
    });

    ref.listen(mapClusterSearchProvider(authorId: null, filterId: 'map'), (
      previous,
      next,
    ) {
      final style = _controller?.style;
      final data = next.value;
      if (style == null || data == null || next.isLoading) return;
      updateClusterSource(style, jsonEncode(data)).ignore();
    });

    ref.listen(trailDeletionsProvider, (previous, next) {
      if (next == null || _selectedTrail?.id != next.id) return;
      _clearSelectedTrail();
    });

    final filterAsync = ref.watch(trailFilterProvider('map'));
    final activeFilterCount = filterAsync.hasValue
        ? countActiveMapFilters(
            filterAsync.value!,
            ref.read(trailFilterProvider('map').notifier).defaultFilter,
          )
        : 0;

    final searchResultAsync = ref.watch(
      mapTrailSearchProvider(authorId: null, filterId: 'map'),
    );
    final trails = searchResultAsync.value ?? [];
    final allCategories = ref.watch(categoryProvider).value ?? [];
    final allSubcategories = ref.watch(subcategoryProvider);

    final clusterAsync = ref.watch(
      mapClusterSearchProvider(authorId: null, filterId: 'map'),
    );
    final featureCollection = clusterAsync.value;
    final features =
        (featureCollection?['features'] as List<dynamic>?) ?? const [];

    final unclusteredMarkers = _unclusteredMarkersCache.get(
      features: features,
      trails: trails,
      categories: allCategories,
      subcategories: allSubcategories,
      context: context,
      onTrailTap: _selectTrail,
      lookupTrailsBuilder: () => buildMarkerLookupTrails(
        features: features,
        trails: trails,
        categories: allCategories,
        subcategories: allSubcategories,
      ),
    );

    ref.listen<bool>(navScreenVisibleProvider, (_, next) {
      if (next && _controller != null) {
        _controller = null;
        _style = null;
        _initialSearchDone = false;
        _searchCoordinator.reset();
      }
    });
    final isNavHibernating = ref.watch(navScreenVisibleProvider);

    final activeGroup = ref.watch(globalGroupSessionProvider);

    ref.listen<String?>(pendingGroupJoinCodeProvider, (_, next) {
      if (next == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final code = ref.read(pendingGroupJoinCodeProvider.notifier).take();
        if (code != null) {
          unawaited(openGlobalGroupSheet(context, ref, initialJoinCode: code));
        }
      });
    });

    final overlays = buildSelectedTrailMapOverlays(
      context: context,
      ref: ref,
      selectedTrail: _selectedTrail,
      selectedPolyline: _selectedPolyline,
      isDark: theme.brightness == Brightness.dark,
    );

    return Stack(
      children: [
        MapExploreCanvas(
          isNavHibernating: isNavHibernating,
          mapCovered: _mapCovered,
          initialCenter: widget.initialCenter,
          initialZoom: widget.initialZoom,
          savedCamera: savedCamera,
          fallbackCenter: fallbackCamera.center,
          fallbackZoom: fallbackCamera.zoom,
          topInset: topInset,
          trackingMode: _trackingMode,
          unclusteredMarkers: unclusteredMarkers,
          mapLayers: overlays.mapLayers,
          overlayMarkers: overlays.overlayMarkers,
          selectedLocation: _selectedLocation,
          getController: () => _controller,
          onMapCreated: (controller) => _controller = controller,
          onStyleReady: (style) {
            _style = style;
            _syncSelectedLine();
          },
          onClustersAdded: () {
            if (!_initialSearchDone) {
              _initialSearchDone = true;
              _searchVisibleRegion(force: true);
            }
          },
          onMapEvent: (event) => handleMapScreenEvent(
            event: event,
            context: context,
            ref: ref,
            controller: _controller,
            gestureState: _gestureState,
            hasSelection: _hasSelection,
            hasSelectedTrail: _selectedTrail != null,
            onClearSelectionAndLocation: () =>
                _clearSelectedTrail(clearLocation: true),
            onClearSelectedTrail: _clearSelectedTrail,
            onSelectTrail: _selectTrail,
            onSelectLocation: (point) =>
                setState(() => _selectedLocation = point),
            onOpenSheetToMedium: _openSheetToMedium,
            onTriggerSheetSearch: _triggerSheetSearch,
            onSearchVisibleRegion: _searchVisibleRegion,
          ),
        ),

        MapTrailsSheet(
          hasSelection: _hasSelection,
          sheetController: _sheetController,
          sheetSize: _sheetSize,
          sheetMinSize: sheetMinSize,
          sheetMediumSize: sheetMediumsize,
          sheetMaxSize: sheetMaxSize,
          topInset: topInset,
          isOnline: isOnline,
          offlineLocalTrails: offlineLocalTrails,
          shellBottom: shellBottom,
          searchResultAsync: searchResultAsync,
          searchTotal: searchTotal,
          nearMe: nearMe,
          activeSort: filterAsync.value?.sort,
          onRetrySearch: () => _searchVisibleRegion(force: true),
          onExpandToList: () {
            if (_sheetController.isAttached) {
              _sheetController.animateTo(
                sheetMaxSize,
                curve: Curves.easeOutCubic,
                duration: const Duration(milliseconds: 300),
              );
            }
          },
          onTapSort: () => context.push('/trail/sort'),
          onScrollControllerReady: (scrollController) {
            _sheetScrollController = scrollController;
          },
        ),

        ...buildMapSearchAndFiltersOverlays(
          context: context,
          ref: ref,
          topInset: topInset,
          mapCovered: _mapCovered,
          activeFilterCount: activeFilterCount,
          isOnline: isOnline,
          hasDownloadedMap: hasDownloadedMap,
          activeGroupCode: activeGroup?.code,
          selectedTrail: _selectedTrail,
          onRetryOnline: () => _searchCoordinator.retryOnline(
            isMounted: () => mounted,
            ref: ref,
            controller: _controller,
            resolvedGpsCenter: _resolvedGpsCenter,
            isSheetOpen: _isSheetOpen,
          ),
        ),

        Positioned(
          bottom: shellBottom + 14,
          left: 0,
          right: 0,
          child: MapReturnToMapButton(
            scale: _mapButtonScale,
            onPressed: () {
              if (_sheetScrollController?.hasClients == true) {
                _sheetScrollController!.jumpTo(0);
              }
              _sheetController.animateTo(
                sheetMinSize,
                curve: Curves.easeOut,
                duration: const Duration(milliseconds: 300),
              );
            },
          ),
        ),

        // The phone's own SOS (banner + cancel, or the "call 112" message),
        // inset right: 76 so it never overlaps the fixed right control column.
        Positioned(
          top: topInset + 114,
          left: 16,
          right: 76,
          child: const MySosOverlay(),
        ),

        ...buildMapScreenControlOverlays(
          context: context,
          topInset: topInset,
          shellBottom: shellBottom,
          selectedTrail: _selectedTrail,
          selectedTrailGroupIds: _selectedTrailGroupIds,
          selectedTrailIndex: _selectedTrailIndex,
          selectedLocation: _selectedLocation,
          onClearSelectedTrail: _clearSelectedTrail,
          onSelectTrailAtGroupIndex: _selectTrailAtGroupIndex,
          onDismissSelectedLocation: () =>
              setState(() => _selectedLocation = null),
          isMounted: () => mounted,
        ),

        // Bottom map controls (VF2-1): dark Record pill on left + locate & SOS
        // stack on right above the peeking sheet. Both hide when the sheet
        // covers the map for B03 list view (VF0-2 follow-up) so SOS never
        // covers list rows. Painted last so nothing on the map can cover SOS.
        MapBottomControlsBar(
          mapCovered: _mapCovered,
          sheetSize: _sheetSize,
          sheetMediumSize: sheetMediumsize,
          screenHeight: screenHeight,
          shellBottom: shellBottom,
          hasSelection: _hasSelection,
          trackingMode: _trackingMode,
          onCenterOnLocation: (geo) {
            _resolvedGpsCenter = geo;
            ref
                .read(
                  mapTrailSearchProvider(
                    authorId: null,
                    filterId: 'map',
                  ).notifier,
                )
                .setNearestTo((lat: geo.lat, lon: geo.lon));
          },
          sosButton: _buildSosButton(),
        ),
      ],
    );
  }

  Widget _buildSosButton() {
    void onPressed() => startSosFromScreen(
      context,
      ref,
      trailId: _selectedTrail?.id,
      seedPosition: _resolvedGpsCenter,
      seedAccuracy: _resolvedGpsAccuracy,
      seedAt: _resolvedGpsAt,
    );
    return Semantics(
      label: 'SOS',
      button: true,
      enabled: true,
      onTap: onPressed,
      excludeSemantics: true,
      child: SizedBox.expand(child: SosFloatingButton(onPressed: onPressed)),
    );
  }
}
