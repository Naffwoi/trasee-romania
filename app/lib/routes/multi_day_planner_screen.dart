import 'dart:async' show unawaited;
import 'dart:io';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/route_planner/settings_tab.dart'
    show fitnessPaceProvider;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/route_anchor_provider.dart';
import 'package:hiiko/services/planner_poi_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart'
    show stripRomanianDiacritics;
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/geo/geo_math.dart' show kEarthRadiusM;
import 'package:hiiko/util/gpx/watch_gpx_exporter.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/multi_day_plan_store.dart';
import 'package:hiiko/util/route/multi_day_stage_splitter.dart';

/// Computes a padded geographic bounding box around [trackPoints] suitable for
/// querying nearby huts/shelters and water points for multi-day stage snapping.
({double minLat, double minLon, double maxLat, double maxLon})?
computeMultiDayPoiBbox(
  List<MultiDayTrackPoint> trackPoints, {
  double paddingMeters = 1500.0,
}) {
  var minLat = double.infinity;
  var maxLat = double.negativeInfinity;
  var minLon = double.infinity;
  var maxLon = double.negativeInfinity;

  for (final pt in trackPoints) {
    if (!pt.lat.isFinite || !pt.lon.isFinite) continue;
    if (pt.lat < minLat) minLat = pt.lat;
    if (pt.lat > maxLat) maxLat = pt.lat;
    if (pt.lon < minLon) minLon = pt.lon;
    if (pt.lon > maxLon) maxLon = pt.lon;
  }

  if (!minLat.isFinite || !minLon.isFinite) return null;

  final midLat = (minLat + maxLat) * 0.5;
  final dLat = (paddingMeters / kEarthRadiusM) * (180.0 / math.pi);
  final cosMidLat = math.max(0.05, math.cos(midLat * math.pi / 180.0));
  final dLon =
      (paddingMeters / (kEarthRadiusM * cosMidLat)) * (180.0 / math.pi);

  return (
    minLat: (minLat - dLat).clamp(-90.0, 90.0),
    minLon: (minLon - dLon).clamp(-180.0, 180.0),
    maxLat: (maxLat + dLat).clamp(-90.0, 90.0),
    maxLon: (maxLon + dLon).clamp(-180.0, 180.0),
  );
}

/// Converts a [PlannerPoiItem] into a [StagePoiAnchor] when it represents
/// accommodation (`hutRefuge`) or water (`water`), returning `null` otherwise.
StagePoiAnchor? plannerPoiToStageAnchor(PlannerPoiItem item) {
  switch (item.category) {
    case PlannerPoiCategory.hutRefuge:
      return StagePoiAnchor(
        id: item.id,
        name: item.name,
        lat: item.lat,
        lon: item.lon,
        isOpenHut: item.openNow == true,
        isShelter: item.openNow != true,
        elevationM: item.elevationM,
      );
    case PlannerPoiCategory.water:
      return StagePoiAnchor(
        id: item.id,
        name: item.name,
        lat: item.lat,
        lon: item.lon,
        isWater: true,
        elevationM: item.elevationM,
      );
    case PlannerPoiCategory.trainBus:
    case PlannerPoiCategory.parking:
    case PlannerPoiCategory.salvamont:
    case PlannerPoiCategory.peakPass:
      return null;
  }
}

/// Queries [poiService] for huts/shelters and water points within the padded
/// route bounding box of [trackPoints].
Future<({List<StagePoiAnchor> huts, List<StagePoiAnchor> waters})>
loadMultiDayStagePois({
  required PlannerPoiService poiService,
  required List<MultiDayTrackPoint> trackPoints,
  double paddingMeters = 1500.0,
}) async {
  final bbox = computeMultiDayPoiBbox(
    trackPoints,
    paddingMeters: paddingMeters,
  );
  if (bbox == null) {
    return (
      huts: const <StagePoiAnchor>[],
      waters: const <StagePoiAnchor>[],
    );
  }

  final items = await poiService.queryViewport(
    minLat: bbox.minLat,
    minLon: bbox.minLon,
    maxLat: bbox.maxLat,
    maxLon: bbox.maxLon,
    categories: const {
      PlannerPoiCategory.hutRefuge,
      PlannerPoiCategory.water,
    },
  );

  final huts = <StagePoiAnchor>[];
  final waters = <StagePoiAnchor>[];
  for (final item in items) {
    final anchor = plannerPoiToStageAnchor(item);
    if (anchor == null) continue;
    if (anchor.isAccommodation) {
      huts.add(anchor);
    } else if (anchor.isWater) {
      waters.add(anchor);
    }
  }
  return (
    huts: List<StagePoiAnchor>.unmodifiable(huts),
    waters: List<StagePoiAnchor>.unmodifiable(waters),
  );
}

/// Route arguments passed when opening [MultiDayPlannerScreen] via `/planner/multi-day`.
class MultiDayItinerarySeed {
  const MultiDayItinerarySeed({
    required this.title,
    required this.segments,
    this.fitnessPace = FitnessPaceLevel.moderate,
    this.departureDate,
    this.hutsAndShelters = const [],
    this.waterPoints = const [],
  });

  final String title;
  final List<RouteSegment> segments;
  final FitnessPaceLevel fitnessPace;
  final DateTime? departureDate;
  final List<StagePoiAnchor> hutsAndShelters;
  final List<StagePoiAnchor> waterPoints;
}

/// Multi-day stage planning screen (`J2-3`).
class MultiDayPlannerScreen extends ConsumerStatefulWidget {
  const MultiDayPlannerScreen({
    super.key,
    this.seed,
    this.tempDirectory,
    this.onShareFiles,
  });

  final MultiDayItinerarySeed? seed;
  final Future<Directory> Function()? tempDirectory;
  final Future<void> Function(List<String> filePaths, {String? subject})?
  onShareFiles;

  @override
  ConsumerState<MultiDayPlannerScreen> createState() =>
      _MultiDayPlannerScreenState();
}

class _MultiDayPlannerScreenState extends ConsumerState<MultiDayPlannerScreen> {
  bool _useDaysMode = true;
  int _targetDays = 2;
  double _targetHoursPerDay = 6.0;
  bool _snapToHuts = true;
  bool _exporting = false;
  List<StagePoiAnchor> _loadedHuts = const [];
  List<StagePoiAnchor> _loadedWaters = const [];
  String? _poiQueryKey;
  int _poiQuerySeq = 0;

  // Memoized track extraction, sunset calculator, and DP itinerary split
  // (`PLAN-12`) so unrelated rebuilds and slider ticks avoid redundant work.
  List<RouteSegment>? _memoSegments;
  List<MultiDayTrackPoint> _memoTrackPoints = const [];
  DemTileGrid? _memoDemGrid;
  RidgeSunsetCalculator? _memoSunsetCalculator;
  MultiDayItinerary? _memoItinerary;
  List<MultiDayTrackPoint>? _memoItineraryTrackPoints;
  String? _memoRouteTitle;
  int? _memoTargetDays;
  double? _memoTargetHoursPerDay;
  FitnessPaceLevel? _memoPace;
  bool? _memoSnapToHuts;
  DateTime? _memoDepartureDate;
  List<StagePoiAnchor>? _memoHuts;
  List<StagePoiAnchor>? _memoWaters;
  DemTileGrid? _memoItineraryDemGrid;

  static bool _sameSegmentList(List<RouteSegment>? a, List<RouteSegment> b) {
    if (a == null || a.length != b.length) return false;
    if (identical(a, b)) return true;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  List<MultiDayTrackPoint> _getTrackPoints(List<RouteSegment> segments) {
    if (_sameSegmentList(_memoSegments, segments)) {
      return _memoTrackPoints;
    }
    _memoSegments = List<RouteSegment>.of(segments, growable: false);
    _memoTrackPoints = MultiDayStageSplitter.extractTrackPointsFromSegments(
      segments,
    );
    return _memoTrackPoints;
  }

  RidgeSunsetCalculator? _getSunsetCalculator(DemTileGrid? demGrid) {
    if (identical(demGrid, _memoDemGrid)) {
      return _memoSunsetCalculator;
    }
    _memoDemGrid = demGrid;
    _memoSunsetCalculator = demGrid != null
        ? RidgeSunsetCalculator(dem: demGrid)
        : null;
    return _memoSunsetCalculator;
  }

  MultiDayItinerary _getItinerary({
    required String routeTitle,
    required List<MultiDayTrackPoint> trackPoints,
    required int? targetDays,
    required double targetHoursPerDay,
    required FitnessPaceLevel pace,
    required bool snapToHuts,
    required DateTime? departureDate,
    required List<StagePoiAnchor> huts,
    required List<StagePoiAnchor> waters,
    required DemTileGrid? demGrid,
  }) {
    if (_memoItinerary != null &&
        identical(_memoItineraryTrackPoints, trackPoints) &&
        _memoRouteTitle == routeTitle &&
        _memoTargetDays == targetDays &&
        _memoTargetHoursPerDay == targetHoursPerDay &&
        _memoPace == pace &&
        _memoSnapToHuts == snapToHuts &&
        _memoDepartureDate == departureDate &&
        identical(_memoHuts, huts) &&
        identical(_memoWaters, waters) &&
        identical(_memoItineraryDemGrid, demGrid)) {
      return _memoItinerary!;
    }
    final itinerary = MultiDayStageSplitter.split(
      title: routeTitle,
      trackPoints: trackPoints,
      request: MultiDaySplitRequest(
        targetDays: targetDays,
        targetHoursPerDay: targetHoursPerDay,
        fitnessPace: pace,
        snapToHuts: snapToHuts,
        departureDate: departureDate,
      ),
      hutsAndShelters: huts,
      waterPoints: waters,
      sunsetCalculator: _getSunsetCalculator(demGrid),
    );
    _memoItinerary = itinerary;
    _memoItineraryTrackPoints = trackPoints;
    _memoRouteTitle = routeTitle;
    _memoTargetDays = targetDays;
    _memoTargetHoursPerDay = targetHoursPerDay;
    _memoPace = pace;
    _memoSnapToHuts = snapToHuts;
    _memoDepartureDate = departureDate;
    _memoHuts = huts;
    _memoWaters = waters;
    _memoItineraryDemGrid = demGrid;
    return itinerary;
  }

  @override
  void initState() {
    super.initState();
    final seed = widget.seed;
    if (seed != null && seed.segments.isNotEmpty) {
      final pts = _getTrackPoints(seed.segments);
      final demGrid = ref.read(tileProxyServerProvider)?.terrainDemGrid;
      final autoPlan = MultiDayStageSplitter.split(
        title: seed.title,
        trackPoints: pts,
        request: MultiDaySplitRequest(
          targetDays: null,
          targetHoursPerDay: _targetHoursPerDay,
          fitnessPace: seed.fitnessPace,
          snapToHuts: _snapToHuts,
          departureDate: seed.departureDate,
        ),
        hutsAndShelters: seed.hutsAndShelters,
        waterPoints: seed.waterPoints,
        sunsetCalculator: _getSunsetCalculator(demGrid),
      );
      if (autoPlan.stages.length >= 2) {
        _targetDays = autoPlan.stages.length.clamp(2, 14);
      }
      if (seed.hutsAndShelters.isEmpty && seed.waterPoints.isEmpty) {
        _schedulePoiLoadIfNeeded(pts);
      }
    }
  }

  String _trackQueryKey(List<MultiDayTrackPoint> trackPoints) {
    if (trackPoints.isEmpty) return '';
    final first = trackPoints.first;
    final last = trackPoints.last;
    return '${trackPoints.length}:'
        '${first.lat.toStringAsFixed(4)},${first.lon.toStringAsFixed(4)}:'
        '${last.lat.toStringAsFixed(4)},${last.lon.toStringAsFixed(4)}';
  }

  void _schedulePoiLoadIfNeeded(List<MultiDayTrackPoint> trackPoints) {
    if (trackPoints.isEmpty) return;
    final key = _trackQueryKey(trackPoints);
    if (key.isEmpty || key == _poiQueryKey) return;
    _poiQueryKey = key;
    final seq = ++_poiQuerySeq;
    unawaited(_loadPoisForTrack(trackPoints, seq));
  }

  Future<void> _loadPoisForTrack(
    List<MultiDayTrackPoint> trackPoints,
    int seq,
  ) async {
    PlannerPoiService poiService;
    try {
      poiService = ref.read(plannerPoiServiceProvider);
    } catch (_) {
      // Fall back to offline bundled catalogs when API/cookie providers are not
      // wired (e.g. isolated widget tests).
      poiService = PlannerPoiService();
    }

    try {
      final loaded = await loadMultiDayStagePois(
        poiService: poiService,
        trackPoints: trackPoints,
      );
      if (!mounted || seq != _poiQuerySeq) return;
      setState(() {
        _loadedHuts = loaded.huts;
        _loadedWaters = loaded.waters;
      });
    } catch (_) {
      // Degrade gracefully when POI lookup fails.
    }
  }

  String _formatHours(double hours, {String? locale}) {
    return formatDecimal(hours, maxDecimals: 1, locale: locale);
  }

  String _formatDuration(int totalSeconds) {
    final totalMin = math.max(0, (totalSeconds / 60).round());
    final h = totalMin ~/ 60;
    final m = totalMin % 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  String _slugify(String raw) {
    final ascii = stripRomanianDiacritics(
      WatchGpxExporter.sanitizeTrackName(raw),
    )
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (ascii.isEmpty) return 'multi_day';
    return ascii.length > 40 ? ascii.substring(0, 40) : ascii;
  }

  Future<void> _exportStages(
    MultiDayItinerary itinerary,
    AppLocalizations l10n,
  ) async {
    if (_exporting || itinerary.stages.isEmpty) return;
    setState(() => _exporting = true);
    try {
      await ref.read(multiDayPlanStoreProvider).save(itinerary);
      final dir = await (widget.tempDirectory ?? getTemporaryDirectory)();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final slug = _slugify(itinerary.title);
      final filePaths = <String>[];
      for (final stage in itinerary.stages) {
        final dayLabel = l10n.multiDayDayTab(stage.dayNumber);
        final xml = MultiDayStageSplitter.buildStageGpx(
          stage,
          '${itinerary.title} - $dayLabel',
        );
        final file = File(p.join(dir.path, '${slug}_day_${stage.dayNumber}.gpx'));
        await file.writeAsString(xml, flush: true);
        filePaths.add(file.path);
      }

      if (widget.onShareFiles != null) {
        await widget.onShareFiles!(filePaths, subject: itinerary.title);
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              for (final path in filePaths)
                XFile(path, mimeType: 'application/gpx+xml'),
            ],
            subject: itinerary.title,
          ),
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${l10n.multiDayExportBundleButton} (${itinerary.stages.length})',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final unit = ref.watch(unitProvider);

    final seed = widget.seed;
    final List<RouteSegment> segments;
    final String routeTitle;
    final FitnessPaceLevel pace;
    final DateTime? departureDate;
    final List<StagePoiAnchor> huts;
    final List<StagePoiAnchor> waters;
    final bool needsPoiLookup;

    if (seed != null) {
      segments = seed.segments;
      routeTitle = seed.title;
      pace = seed.fitnessPace;
      departureDate = seed.departureDate;
      final seedHasPois =
          seed.hutsAndShelters.isNotEmpty || seed.waterPoints.isNotEmpty;
      huts = seedHasPois ? seed.hutsAndShelters : _loadedHuts;
      waters = seedHasPois ? seed.waterPoints : _loadedWaters;
      needsPoiLookup = !seedHasPois;
    } else {
      segments = ref.watch(routeAnchorsProvider).orderedSegments;
      routeTitle = l10n.multiDayTitle;
      pace = ref.watch(fitnessPaceProvider);
      departureDate = null;
      huts = _loadedHuts;
      waters = _loadedWaters;
      needsPoiLookup = true;
    }

    final trackPoints = _getTrackPoints(segments);
    if (needsPoiLookup && trackPoints.isNotEmpty) {
      _schedulePoiLoadIfNeeded(trackPoints);
    }

    final demGrid = ref.watch(tileProxyServerProvider)?.terrainDemGrid;
    final itinerary = _getItinerary(
      routeTitle: routeTitle,
      trackPoints: trackPoints,
      targetDays: _useDaysMode ? _targetDays : null,
      targetHoursPerDay: _targetHoursPerDay,
      pace: pace,
      snapToHuts: _snapToHuts,
      departureDate: departureDate,
      huts: huts,
      waters: waters,
      demGrid: demGrid,
    );

    final tabCount = 1 + itinerary.stages.length;

    return DefaultTabController(
      key: ValueKey(tabCount),
      length: tabCount,
      child: Scaffold(
        backgroundColor: tokens.canvas,
        appBar: HiikoPageHeader(
          titleText: l10n.multiDayTitle,
          backgroundColor: tokens.canvas,
        ),
        body: Column(
          children: [
            _SplitControlsHeader(
              l10n: l10n,
              tokens: tokens,
              useDaysMode: _useDaysMode,
              targetDays: _targetDays,
              targetHoursPerDay: _targetHoursPerDay,
              snapToHuts: _snapToHuts,
              hoursText: _formatHours(_targetHoursPerDay, locale: Localizations.maybeLocaleOf(context)?.languageCode),
              onModeChanged: (useDays) => setState(() => _useDaysMode = useDays),
              onDaysChanged: (days) => setState(() => _targetDays = days),
              onHoursChanged: (hours) =>
                  setState(() => _targetHoursPerDay = hours),
              onSnapChanged: (snap) => setState(() => _snapToHuts = snap),
            ),
            Material(
              color: tokens.canvas,
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelColor: tokens.actionPrimary,
                unselectedLabelColor: tokens.inkSecondary,
                indicatorColor: tokens.actionPrimary,
                tabs: [
                  Tab(text: l10n.multiDaySummaryTab),
                  for (final stage in itinerary.stages)
                    Tab(text: l10n.multiDayDayTab(stage.dayNumber)),
                ],
              ),
            ),
            Divider(height: 1, color: tokens.hairlineBorder),
            Expanded(
              child: TabBarView(
                children: [
                  _ItinerarySummaryTab(
                    itinerary: itinerary,
                    unit: unit,
                    tokens: tokens,
                    l10n: l10n,
                    formatDuration: _formatDuration,
                  ),
                  for (final stage in itinerary.stages)
                    _StageDetailTab(
                      stage: stage,
                      unit: unit,
                      tokens: tokens,
                      l10n: l10n,
                      formatDuration: _formatDuration,
                    ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(
              color: tokens.surfaceElevated,
              border: Border(
                top: BorderSide(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
            ),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: tokens.actionPrimary,
                foregroundColor: tokens.onActionPrimary,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _exporting || itinerary.stages.isEmpty
                  ? null
                  : () => _exportStages(itinerary, l10n),
              icon: _exporting
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.onActionPrimary,
                      ),
                    )
                  : const FaIcon(FontAwesomeIcons.fileExport, size: 15),
              label: Text(l10n.multiDayExportBundleButton),
            ),
          ),
        ),
      ),
    );
  }
}

class _SplitControlsHeader extends StatelessWidget {
  const _SplitControlsHeader({
    required this.l10n,
    required this.tokens,
    required this.useDaysMode,
    required this.targetDays,
    required this.targetHoursPerDay,
    required this.snapToHuts,
    required this.hoursText,
    required this.onModeChanged,
    required this.onDaysChanged,
    required this.onHoursChanged,
    required this.onSnapChanged,
  });

  final AppLocalizations l10n;
  final OutdoorTokens tokens;
  final bool useDaysMode;
  final int targetDays;
  final double targetHoursPerDay;
  final bool snapToHuts;
  final String hoursText;
  final ValueChanged<bool> onModeChanged;
  final ValueChanged<int> onDaysChanged;
  final ValueChanged<double> onHoursChanged;
  final ValueChanged<bool> onSnapChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Material(
        color: tokens.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    selected: useDaysMode,
                    label: Text(l10n.multiDayDaysLabel(targetDays)),
                    onSelected: (_) => onModeChanged(true),
                  ),
                  ChoiceChip(
                    selected: !useDaysMode,
                    label: Text(l10n.multiDayHoursPerDayLabel(hoursText)),
                    onSelected: (_) => onModeChanged(false),
                  ),
                ],
              ),
              Slider(
                value: useDaysMode ? targetDays.toDouble() : targetHoursPerDay,
                min: useDaysMode ? 2.0 : 3.0,
                max: useDaysMode ? 14.0 : 10.0,
                divisions: useDaysMode ? 12 : 14,
                activeColor: tokens.actionPrimary,
                label: useDaysMode
                    ? l10n.multiDayDaysLabel(targetDays)
                    : l10n.multiDayHoursPerDayLabel(hoursText),
                onChanged: (val) {
                  if (useDaysMode) {
                    onDaysChanged(val.round().clamp(2, 14));
                  } else {
                    onHoursChanged(((val * 2).round() / 2.0).clamp(3.0, 10.0));
                  }
                },
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  l10n.multiDaySnapToHutsLabel,
                  style: TextStyle(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w500,
                    fontSize: 13.5,
                  ),
                ),
                value: snapToHuts,
                activeTrackColor: tokens.actionPrimary,
                onChanged: onSnapChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItinerarySummaryTab extends StatelessWidget {
  const _ItinerarySummaryTab({
    required this.itinerary,
    required this.unit,
    required this.tokens,
    required this.l10n,
    required this.formatDuration,
  });

  final MultiDayItinerary itinerary;
  final String unit;
  final OutdoorTokens tokens;
  final AppLocalizations l10n;
  final String Function(int seconds) formatDuration;

  @override
  Widget build(BuildContext context) {
    if (itinerary.stages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.multiDayTitle,
            style: TextStyle(color: tokens.inkSecondary),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      itemCount: itinerary.stages.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  itinerary.title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                _MetricsRow(
                  distanceText: formatDistance(
                    itinerary.totalDistanceM,
                    unit: unit,
                  ),
                  gainText:
                      '+${formatElevation(itinerary.totalGainM, unit: unit)}',
                  lossText:
                      '-${formatElevation(itinerary.totalLossM, unit: unit)}',
                  durationText: formatDuration(itinerary.totalDurationSeconds),
                  tokens: tokens,
                ),
              ],
            ),
          );
        }

        final stage = itinerary.stages[index - 1];
        return _StageCard(
          stage: stage,
          unit: unit,
          tokens: tokens,
          l10n: l10n,
          formatDuration: formatDuration,
          showSparkline: false,
          onTap: () {
            final controller = DefaultTabController.maybeOf(context);
            controller?.animateTo(stage.dayNumber);
          },
        );
      },
    );
  }
}

class _StageDetailTab extends StatelessWidget {
  const _StageDetailTab({
    required this.stage,
    required this.unit,
    required this.tokens,
    required this.l10n,
    required this.formatDuration,
  });

  final MultiDayStage stage;
  final String unit;
  final OutdoorTokens tokens;
  final AppLocalizations l10n;
  final String Function(int seconds) formatDuration;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      children: [
        _StageCard(
          stage: stage,
          unit: unit,
          tokens: tokens,
          l10n: l10n,
          formatDuration: formatDuration,
          showSparkline: true,
        ),
      ],
    );
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.stage,
    required this.unit,
    required this.tokens,
    required this.l10n,
    required this.formatDuration,
    required this.showSparkline,
    this.onTap,
  });

  final MultiDayStage stage;
  final String unit;
  final OutdoorTokens tokens;
  final AppLocalizations l10n;
  final String Function(int seconds) formatDuration;
  final bool showSparkline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accommodation = stage.endAccommodation;
    return Material(
      color: tokens.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.multiDayDayTab(stage.dayNumber),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              Text(
                '${formatDistance(stage.startDistanceM, unit: unit, fractionDigits: 1, locale: Localizations.maybeLocaleOf(context)?.languageCode)} → '
                '${formatDistance(stage.endDistanceM, unit: unit, fractionDigits: 1, locale: Localizations.maybeLocaleOf(context)?.languageCode)}',
                style: tabularMetricStyle(
                  TextStyle(fontSize: 12, color: tokens.inkSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _MetricsRow(
            distanceText: formatDistance(stage.distanceM, unit: unit),
            gainText: '+${formatElevation(stage.elevationGainM, unit: unit)}',
            lossText: '-${formatElevation(stage.elevationLossM, unit: unit)}',
            durationText: formatDuration(stage.estimatedDurationSeconds),
            tokens: tokens,
          ),
          if (accommodation != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: tokens.actionPrimary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: tokens.actionPrimary.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FaIcon(
                    FontAwesomeIcons.house,
                    size: 13,
                    color: tokens.actionPrimary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      accommodation.name,
                      style: TextStyle(
                        color: tokens.inkPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  if (accommodation.elevationM != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      formatElevation(accommodation.elevationM, unit: unit),
                      style: tabularMetricStyle(
                        TextStyle(fontSize: 12, color: tokens.inkSecondary),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (stage.hasDailyClimbWarning || stage.hasSunsetRisk) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (stage.hasDailyClimbWarning)
                  _WarningPill(
                    icon: FontAwesomeIcons.mountain,
                    text: l10n.multiDayClimbWarning(
                      MultiDayStageSplitter.heavyClimbThresholdM.round(),
                    ),
                    color: tokens.statusWarning,
                  ),
                if (stage.hasSunsetRisk)
                  _WarningPill(
                    icon: FontAwesomeIcons.moon,
                    text: l10n.multiDaySunsetWarning(
                      stage.sunsetTimeFormatted ?? '--:--',
                    ),
                    color: tokens.statusDanger,
                  ),
              ],
            ),
          ],
          if (showSparkline) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 140,
              child: _StageElevationSparkline(
                points: stage.points,
                tokens: tokens,
              ),
            ),
          ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricsRow extends StatelessWidget {
  const _MetricsRow({
    required this.distanceText,
    required this.gainText,
    required this.lossText,
    required this.durationText,
    required this.tokens,
  });

  final String distanceText;
  final String gainText;
  final String lossText;
  final String durationText;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    final style = tabularMetricStyle(
      TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: tokens.inkPrimary,
      ),
    );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        _MetricItem(
          icon: FontAwesomeIcons.route,
          text: distanceText,
          style: style,
          iconColor: tokens.inkSecondary,
        ),
        _MetricItem(
          icon: FontAwesomeIcons.arrowTrendUp,
          text: gainText,
          style: style,
          iconColor: tokens.statusSafe,
        ),
        _MetricItem(
          icon: FontAwesomeIcons.arrowTrendDown,
          text: lossText,
          style: style,
          iconColor: tokens.inkSecondary,
        ),
        _MetricItem(
          icon: FontAwesomeIcons.clock,
          text: durationText,
          style: style,
          iconColor: tokens.statusInfo,
        ),
      ],
    );
  }
}

class _MetricItem extends StatelessWidget {
  const _MetricItem({
    required this.icon,
    required this.text,
    required this.style,
    required this.iconColor,
  });

  final FaIconData icon;
  final String text;
  final TextStyle style;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FaIcon(icon, size: 12, color: iconColor),
        const SizedBox(width: 5),
        Text(text, style: style),
      ],
    );
  }
}

class _WarningPill extends StatelessWidget {
  const _WarningPill({
    required this.icon,
    required this.text,
    required this.color,
  });

  final FaIconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FaIcon(icon, size: 12, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StageElevationSparkline extends StatelessWidget {
  const _StageElevationSparkline({
    required this.points,
    required this.tokens,
  });

  final List<MultiDayTrackPoint> points;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    final spots = <FlSpot>[];
    var cumDistKm = 0.0;
    var minEle = double.infinity;
    var maxEle = double.negativeInfinity;

    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      if (i > 0) {
        final d = SphericalGreatCircle(
          Geographic(lat: points[i - 1].lat, lon: points[i - 1].lon),
        ).distanceTo(Geographic(lat: pt.lat, lon: pt.lon));
        if (d.isFinite && d > 0) cumDistKm += d / 1000.0;
      }
      final ele = pt.ele;
      if (ele != null && ele.isFinite) {
        spots.add(FlSpot(cumDistKm, ele));
        if (ele < minEle) minEle = ele;
        if (ele > maxEle) maxEle = ele;
      }
    }

    if (spots.length < 2 || cumDistKm <= 0) {
      return Container(
        decoration: BoxDecoration(
          color: tokens.canvas,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: tokens.hairlineBorder),
        ),
        alignment: Alignment.center,
        child: FaIcon(
          FontAwesomeIcons.chartArea,
          size: 20,
          color: tokens.inkSecondary.withValues(alpha: 0.4),
        ),
      );
    }

    final sampled = spots.length > 160 ? _downsample(spots, 160) : spots;
    final spread = maxEle - minEle;
    final pad = math.max(25.0, spread * 0.15);
    final minY = minEle - pad;
    final maxY = maxEle + pad;

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 12, 8),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: LineChart(
        LineChartData(
          minX: sampled.first.x,
          maxX: sampled.last.x,
          minY: minY,
          maxY: maxY,
          lineTouchData: const LineTouchData(enabled: false),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: math.max(50.0, (maxY - minY) / 3),
            getDrawingHorizontalLine: (_) => FlLine(
              color: tokens.hairlineBorder.withValues(alpha: 0.5),
              strokeWidth: 1,
              dashArray: const [4, 4],
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            bottomTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 42,
                interval: math.max(50.0, (maxY - minY) / 2),
                getTitlesWidget: (value, meta) {
                  if (value == meta.min || value == meta.max) {
                    return const SizedBox.shrink();
                  }
                  return Text(
                    '${value.round()} m',
                    style: tabularMetricStyle(
                      TextStyle(fontSize: 10, color: tokens.inkSecondary),
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: sampled,
              isCurved: true,
              curveSmoothness: 0.18,
              color: tokens.actionPrimary,
              barWidth: 2.4,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: tokens.actionPrimary.withValues(alpha: 0.16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static List<FlSpot> _downsample(List<FlSpot> spots, int maxCount) {
    final step = (spots.length - 1) / (maxCount - 1);
    final result = <FlSpot>[spots.first];
    for (var i = 1; i < maxCount - 1; i++) {
      result.add(spots[(i * step).round().clamp(1, spots.length - 2)]);
    }
    result.add(spots.last);
    return result;
  }
}
