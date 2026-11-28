import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:gpx/gpx.dart' hide GpxReader;
import 'package:image_picker/image_picker.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/navigation/activity_type_sheet.dart'
    show activityTypeIcon, activityTypeLabel;
import 'package:hiiko/components/navigation/ski_touring_stats_strip.dart';
import 'package:hiiko/components/tour/post_tour_highlight_wizard_sheet.dart';
import 'package:hiiko/components/tour/tour_photo_selector.dart';
import 'package:hiiko/components/trail/comment_card.dart'
    show VerifiedBadgePill;
import 'package:hiiko/components/trail/hike_recap_card.dart';
import 'package:hiiko/components/trail/page/review_fields.dart';
import 'package:hiiko/components/trail/track_crop_sheet.dart';
import 'package:hiiko/components/trail/track_timeline_editor_sheet.dart';
import 'package:hiiko/components/trail/trail_how_it_rides_card.dart'
    show kSnowSurfaceFirmnessOrder, surfaceFirmnessLabel;
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/surface_verdict.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show preferredSportModeProvider, smartOutdoorPrefsProvider;
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart'
    show isLiveSummaryTrailId;
import 'package:hiiko/services/health/health_sync_service.dart';
import 'package:hiiko/services/surface_verdict_repository.dart';
import 'package:hiiko/store/current_account.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/gpx/conversion.dart'
    show parseGpxSafely, serializeGpxToXml, trailFromGpx;
import 'package:hiiko/util/gpx/gps_track_cropper.dart';
import 'package:hiiko/util/gpx/gpx.dart';
import 'package:hiiko/util/gpx/track_timeline_editor.dart';
import 'package:hiiko/util/health/calorie_estimator.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ActivitySportMode, SmartOutdoorPrefs;
import 'package:hiiko/util/route/trail_auto_matcher.dart';
import 'package:hiiko/util/route/trail_completion_verifier.dart'
    show TrailCompletionVerification;
import 'package:hiiko/util/tour/photo_window.dart';
import 'package:hiiko/util/tour/post_tour_highlight_scanner.dart';
import 'package:hiiko/util/tour/tour_peak.dart';

typedef _AutoMatchIsolateInput = ({
  List<({double lat, double lon})> recordedPoints,
  List<({String id, String gpxData})> rawCandidates,
});

typedef _AutoMatchIsolateOutput = ({
  String trailId,
  TrailCompletionVerification verification,
})?;

_AutoMatchIsolateOutput _runAutoMatchInIsolate(_AutoMatchIsolateInput input) {
  final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  final candidates = <TrailMatchCandidate>[];
  for (final raw in input.rawCandidates) {
    try {
      final gpx = parseGpxSafely(raw.gpxData);
      final pts = gpx.allPoints
          .map((p) => (lat: p.lat, lon: p.lon))
          .toList(growable: false);
      if (pts.length < 2) continue;
      candidates.add(
        TrailMatchCandidate(
          trail: Trail(
            id: raw.id,
            name: '',
            created: epoch,
            updated: epoch,
          ),
          trailPoints: pts,
        ),
      );
    } catch (_) {
      // Skip malformed cached GPX without failing auto-match.
    }
  }
  if (candidates.isEmpty) return null;
  final match = TrailAutoMatcher.findBestMatch(
    recordedPoints: input.recordedPoints,
    candidates: candidates,
  );
  if (match == null) return null;
  return (trailId: match.trail.id, verification: match.verification);
}

/// Injectable async byte reader for picked tour photos (defaults to
/// [XFile.readAsBytes], avoiding synchronous `dart:io` reads on the UI isolate;
/// overridable in `FakeAsync` widget tests).
final tourPhotoReadBytesProvider =
    Provider<Future<Uint8List> Function(XFile file)>((ref) {
      return (file) => file.readAsBytes();
    });

/// Optional auto-matcher seam for free-hike recordings on [TourDoneScreen].
final tourAutoMatchProvider =
    Provider<
      Future<TrailAutoMatchResult?> Function(
        List<({double lat, double lon})> recordedPoints,
        String currentLocalId,
      )
    >((ref) {
      return (recordedPoints, currentLocalId) async {
        if (recordedPoints.length < 2) return null;
        try {
          final store = ref.read(objectBoxProvider);
          final allRows = store.box<TrailEntity>().getAll();
          if (allRows.isEmpty) return null;

          var minLat = double.infinity;
          var maxLat = double.negativeInfinity;
          var minLon = double.infinity;
          var maxLon = double.negativeInfinity;
          for (final p in recordedPoints) {
            if (!p.lat.isFinite || !p.lon.isFinite) continue;
            if (p.lat < minLat) minLat = p.lat;
            if (p.lat > maxLat) maxLat = p.lat;
            if (p.lon < minLon) minLon = p.lon;
            if (p.lon > maxLon) maxLon = p.lon;
          }
          if (!minLat.isFinite) return null;

          const metersPerDegLat = 111320.0;
          final midLat = (minLat + maxLat) / 2.0;
          final cosLat = math.max(0.1, math.cos(midLat * math.pi / 180.0));
          final bufLat = TrailAutoMatcher.defaultBboxBufferM / metersPerDegLat;
          final bufLon =
              TrailAutoMatcher.defaultBboxBufferM / (metersPerDegLat * cosLat);

          final rawCandidates = <({String id, String gpxData})>[];
          final entityById = <String, TrailEntity>{};
          for (final entity in allRows) {
            if (entity.id.isEmpty) continue;
            if (entity.localId == currentLocalId) continue;
            if (entity.gpxData == null || entity.gpxData!.trim().isEmpty) {
              continue;
            }
            final hasBbox =
                entity.maxLat >= entity.minLat &&
                entity.maxLon >= entity.minLon &&
                (entity.minLat != 0.0 ||
                    entity.maxLat != 0.0 ||
                    entity.minLon != 0.0 ||
                    entity.maxLon != 0.0);
            if (hasBbox) {
              final overlaps =
                  entity.maxLat >= minLat - bufLat &&
                  entity.minLat <= maxLat + bufLat &&
                  entity.maxLon >= minLon - bufLon &&
                  entity.minLon <= maxLon + bufLon;
              if (!overlaps) continue;
            }
            rawCandidates.add((id: entity.id, gpxData: entity.gpxData!));
            entityById[entity.id] = entity;
          }
          if (rawCandidates.isEmpty) return null;

          final matched = await compute(_runAutoMatchInIsolate, (
            recordedPoints: recordedPoints,
            rawCandidates: rawCandidates,
          ));
          if (matched == null) return null;
          final matchedEntity = entityById[matched.trailId];
          if (matchedEntity == null) return null;
          return TrailAutoMatchResult(
            trail: matchedEntity.toModel(includeGpx: false),
            verification: matched.verification,
          );
        } catch (_) {
          // No ObjectBox store initialized in headless tests.
          return null;
        }
      };
    });

/// Optional test seam for [OfflinePeakFinder] on [TourDoneScreen]. When `null`,
/// [findTourPeakForGpxData] loads `assets/data/romania_peaks_v1.json`.
final tourPeakFinderProvider = Provider<OfflinePeakFinder?>((ref) => null);

/// Multi-photo picker seam defaulting to `ImagePicker().pickMultiImage()`
/// (DD-2-4 Option A).
final tourPhotoPickerProvider = Provider<Future<List<XFile>> Function()>(
  (ref) => () => ImagePicker().pickMultiImage(),
);

/// Optional recap card PNG share driver seam for tests (`I4-3`).
final tourRecapShareProvider =
    Provider<Future<void> Function(Uint8List pngBytes, String fileName)?>(
      (ref) => null,
    );

class TourDoneArgs {
  final String localId;
  final String? originalTrailId;
  final String trailName;
  final NavigationStats stats;
  final DateTime startedAt;
  final DateTime endedAt;
  final String? gpxData;

  const TourDoneArgs({
    required this.localId,
    this.originalTrailId,
    required this.trailName,
    required this.stats,
    required this.startedAt,
    required this.endedAt,
    this.gpxData,
  });
}

class TourDoneScreen extends ConsumerStatefulWidget {
  final TourDoneArgs args;

  const TourDoneScreen({super.key, required this.args});

  @override
  ConsumerState<TourDoneScreen> createState() => _TourDoneScreenState();
}

class _TourDoneScreenState extends ConsumerState<TourDoneScreen> {
  TourPeak? _matchedPeak;
  List<Geographic> _trackPoints = const <Geographic>[];
  final List<TourPhotoCandidate> _photos = <TourPhotoCandidate>[];
  final Map<String, XFile> _pickedXFilesByPath = <String, XFile>{};
  final Map<String, Uint8List> _photoBytesByPath = <String, Uint8List>{};
  int _matchedPhotosCount = 0;
  List<PostTourHighlightProposal> _highlightProposals =
      const <PostTourHighlightProposal>[];
  int _highlightScanEpoch = 0;
  int _publishedHighlightsCount = 0;

  Gpx? _sourceGpx;
  Gpx? _croppedGpx;
  List<TimedNavTrackPoint> _cropPoints = const <TimedNavTrackPoint>[];
  VehicleTailSuggestion? _vehicleSuggestion;
  int _cropStartIndex = 0;
  int _cropEndIndex = 0;
  bool _hasAppliedCrop = false;

  List<TimelineSegmentOverride> _timelineOverrides =
      const <TimelineSegmentOverride>[];
  TrackTimelineEditResult? _timelineEditedResult;
  ActivitySegmentSummary? _cachedBaseClassification;
  ActivitySportMode? _cachedClassificationSportMode;
  bool _hasComputedBaseClassification = false;
  ActivitySegmentSummary? _cachedCroppedClassification;
  Gpx? _cachedCroppedGpxForClassification;
  ActivitySportMode? _cachedCroppedSportMode;

  late NavigationStats _effectiveStats;
  String? _effectiveGpxData;
  late DateTime _effectiveStartedAt;
  late DateTime _effectiveEndedAt;

  int? _rating;
  Set<TrailCondition> _conditions = <TrailCondition>{};
  SurfaceFirmness? _selectedSnowFirmness;
  final TextEditingController _tipController = TextEditingController();

  TrailAutoMatchResult? _autoMatch;
  String? _associatedTrailId;
  String? _associatedTrailName;

  double _userWeightKg = 75.0;
  double _packWeightKg = 6.0;
  bool _syncingHealth = false;
  bool _syncedToHealth = false;

  bool _showStart = true;
  bool _submitting = false;
  bool _savedOrExited = false;

  String? get _effectiveOriginalTrailId {
    final argId = widget.args.originalTrailId?.trim();
    if (argId != null && argId.isNotEmpty) return argId;
    final assocId = _associatedTrailId?.trim();
    if (assocId != null && assocId.isNotEmpty) return assocId;
    return null;
  }

  bool get _isNavigatedTrail => _effectiveOriginalTrailId != null;

  String? get _highlightServerTrailId {
    final id = _effectiveOriginalTrailId;
    if (id == null || !isLiveSummaryTrailId(id)) return null;
    return id;
  }

  bool get _showVehicleTailBanner =>
      _vehicleSuggestion != null &&
      (!_hasAppliedCrop || _cropEndIndex > _vehicleSuggestion!.suggestedEndIndex);

  @override
  void initState() {
    super.initState();
    _effectiveStats = widget.args.stats;
    _effectiveGpxData = widget.args.gpxData;
    _effectiveStartedAt = widget.args.startedAt;
    _effectiveEndedAt = widget.args.endedAt;
    _parseTrackPoints();
    _applyWeightPrefs(ref.read(smartOutdoorPrefsProvider), notify: false);
    ref.listenManual<SmartOutdoorPrefs>(
      smartOutdoorPrefsProvider,
      (_, next) => _applyWeightPrefs(next),
    );
    unawaited(_resolvePeak());
    unawaited(_resolveAutoMatch());
  }

  void _applyWeightPrefs(SmartOutdoorPrefs prefs, {bool notify = true}) {
    final nextUser = prefs.userWeightKg ?? 75.0;
    final nextPack = prefs.packWeightKg ?? 6.0;
    if (nextUser == _userWeightKg && nextPack == _packWeightKg) return;
    if (!notify) {
      _userWeightKg = nextUser;
      _packWeightKg = nextPack;
      return;
    }
    if (!mounted) return;
    setState(() {
      _userWeightKg = nextUser;
      _packWeightKg = nextPack;
    });
  }

  ActivitySegmentSummary _getOrComputeBaseClassification(
    ActivitySportMode sportMode,
  ) {
    if (_hasComputedBaseClassification &&
        _cachedClassificationSportMode == sportMode &&
        _cachedBaseClassification != null) {
      return _cachedBaseClassification!;
    }
    final source = _sourceGpx;
    if (source == null || _cropPoints.length < 2) {
      _cachedBaseClassification = ActivitySegmentSummary.empty;
      _cachedClassificationSportMode = sportMode;
      _hasComputedBaseClassification = true;
      return ActivitySegmentSummary.empty;
    }
    final summary = ActivitySegmentClassifier.classifyFromGpx(
      source,
      sportMode: sportMode,
    );
    _cachedBaseClassification = summary;
    _cachedClassificationSportMode = sportMode;
    _hasComputedBaseClassification = true;
    return summary;
  }

  ActivitySegmentSummary _effectiveSegmentSummary(ActivitySportMode sportMode) {
    if (_timelineEditedResult != null) {
      return _timelineEditedResult!.editedSummary;
    }
    if (_hasAppliedCrop && _croppedGpx != null) {
      if (_cachedCroppedClassification != null &&
          identical(_cachedCroppedGpxForClassification, _croppedGpx) &&
          _cachedCroppedSportMode == sportMode) {
        return _cachedCroppedClassification!;
      }
      final summary = ActivitySegmentClassifier.classifyFromGpx(
        _croppedGpx!,
        sportMode: sportMode,
      );
      _cachedCroppedClassification = summary;
      _cachedCroppedGpxForClassification = _croppedGpx;
      _cachedCroppedSportMode = sportMode;
      return summary;
    }
    return _getOrComputeBaseClassification(sportMode);
  }

  CalorieEstimateResult? _cachedCalorieEstimate;
  Object? _cachedCalorieKey;

  CalorieEstimateResult _computeCalorieEstimate(ActivitySportMode sportMode) {
    final key = Object.hash(
      _cropStartIndex,
      _cropEndIndex,
      _cropPoints.length,
      _userWeightKg,
      _packWeightKg,
      sportMode,
      _timelineOverrides.length,
      _effectiveGpxData.hashCode,
      _effectiveStats.distanceMeters,
      _effectiveStats.elevationGainMeters,
      _effectiveStats.elapsed,
    );
    if (_cachedCalorieEstimate != null && _cachedCalorieKey == key) {
      return _cachedCalorieEstimate!;
    }
    final result = _computeCalorieEstimateUncached(sportMode);
    _cachedCalorieEstimate = result;
    _cachedCalorieKey = key;
    return result;
  }

  CalorieEstimateResult _computeCalorieEstimateUncached(
    ActivitySportMode sportMode,
  ) {
    final edited = _timelineEditedResult;
    if (edited != null) {
      var totalKcal = 0.0;
      var activeMs = 0;
      var restMs = 0;
      var usedSamples = false;

      for (final trk in edited.editedGpx.trks) {
        for (final seg in trk.trksegs) {
          if (seg.trkpts.length < 2) continue;
          final samples = <CalorieTrackSample>[
            for (final w in seg.trkpts)
              if (w.lat != null && w.lon != null)
                CalorieTrackSample(
                  lat: w.lat!,
                  lon: w.lon!,
                  elevationM: w.ele,
                  time: w.time,
                ),
          ];
          if (samples.length < 2) continue;
          usedSamples = true;
          final segEstimate = CalorieEstimator.estimateFromSamples(
            samples,
            bodyWeightKg: _userWeightKg,
            packWeightKg: _packWeightKg,
            sportMode: sportMode,
          );
          totalKcal += segEstimate.totalKcal;
          activeMs += segEstimate.activeDuration.inMilliseconds;
          restMs += segEstimate.restDuration.inMilliseconds;
        }
      }

      if (usedSamples) {
        return CalorieEstimateResult(
          totalKcal: totalKcal,
          activeDuration: Duration(milliseconds: activeMs),
          restDuration: Duration(milliseconds: restMs),
        );
      }
    }

    if (_cropPoints.length >= 2 &&
        _cropStartIndex >= 0 &&
        _cropEndIndex > _cropStartIndex &&
        _cropEndIndex < _cropPoints.length) {
      final slice = _cropPoints.sublist(_cropStartIndex, _cropEndIndex + 1);
      final samples = <CalorieTrackSample>[
        for (final pt in slice)
          CalorieTrackSample(
            lat: pt.lat,
            lon: pt.lon,
            elevationM: pt.ele,
            time: pt.time,
          ),
      ];
      return CalorieEstimator.estimateFromSamples(
        samples,
        bodyWeightKg: _userWeightKg,
        packWeightKg: _packWeightKg,
        fallbackTotalDuration: _effectiveStats.elapsed,
        sportMode: sportMode,
      );
    }

    return CalorieEstimator.estimateFromSummary(
      distanceMeters: _effectiveStats.distanceMeters,
      elevationGainMeters: _effectiveStats.elevationGainMeters,
      elevationLossMeters: _effectiveStats.elevationLossMeters,
      duration: _effectiveStats.elapsed,
      bodyWeightKg: _userWeightKg,
      packWeightKg: _packWeightKg,
      sportMode: sportMode,
    );
  }

  Future<void> _onSyncToHealth(
    HealthSyncService healthService, {
    required String displayTrailName,
    required double caloriesKcal,
  }) async {
    if (_syncingHealth || _syncedToHealth || _submitting) return;
    setState(() => _syncingHealth = true);
    final ok = await healthService.writeHikingWorkout(
      HealthWorkoutWriteRequest(
        start: _effectiveStartedAt,
        end: _effectiveEndedAt,
        distanceM: _effectiveStats.distanceMeters,
        elevationGainM: _effectiveStats.elevationGainMeters,
        caloriesKcal: caloriesKcal,
        title: displayTrailName,
      ),
    );
    if (!mounted) return;
    setState(() {
      _syncingHealth = false;
      _syncedToHealth = ok;
    });
  }

  @override
  void dispose() {
    _tipController.dispose();
    _photoBytesByPath.clear();
    super.dispose();
  }

  void _parseTrackPoints() {
    final xml = widget.args.gpxData;
    if (xml == null || xml.trim().isEmpty) return;
    try {
      final gpx = parseGpxSafely(xml);
      _sourceGpx = gpx;
      _trackPoints = gpx.allPoints;
      _cropPoints = GpsTrackCropper.extractTrackPoints(gpx);
      _cropStartIndex = 0;
      _cropEndIndex = _cropPoints.isEmpty ? 0 : _cropPoints.length - 1;
      _vehicleSuggestion = GpsTrackCropper.detectVehicleTail(_cropPoints);
    } catch (_) {
      _sourceGpx = null;
      _trackPoints = const <Geographic>[];
      _cropPoints = const <TimedNavTrackPoint>[];
      _vehicleSuggestion = null;
    }
  }

  Future<void> _resolvePeak() async {
    final finder = ref.read(tourPeakFinderProvider);
    final peak = (!_hasAppliedCrop && _sourceGpx != null)
        ? await findTourPeakForGpx(_sourceGpx, finder: finder)
        : await findTourPeakForGpxData(_effectiveGpxData, finder: finder);
    if (!mounted) return;
    if (peak == null && !_hasAppliedCrop) return;
    setState(() => _matchedPeak = peak);
  }

  Future<void> _resolveAutoMatch() async {
    if (_isNavigatedTrail || _trackPoints.length < 2) {
      if (_autoMatch != null && mounted) {
        setState(() => _autoMatch = null);
      }
      return;
    }
    final matcher = ref.read(tourAutoMatchProvider);
    final pts = _trackPoints
        .map((p) => (lat: p.lat, lon: p.lon))
        .toList(growable: false);
    final match = await matcher(pts, widget.args.localId);
    if (!mounted || _isNavigatedTrail) return;
    if (match == null && _autoMatch == null) return;
    setState(() => _autoMatch = match);
  }

  void _associateMatchedTrail(TrailAutoMatchResult match) {
    setState(() {
      _associatedTrailId = match.trail.id;
      _associatedTrailName = match.trail.name;
    });
  }

  void _applyCrop(int startIndex, int endIndex) {
    final source = _sourceGpx;
    if (source == null || _cropPoints.length < 2) return;

    final preview = GpsTrackCropper.preview(_cropPoints, startIndex, endIndex);
    final isFullRange =
        preview.startIndex == 0 && preview.endIndex == _cropPoints.length - 1;

    if (isFullRange) {
      setState(() {
        _hasAppliedCrop = false;
        _croppedGpx = null;
        _timelineOverrides = const <TimelineSegmentOverride>[];
        _timelineEditedResult = null;
        _cachedCroppedClassification = null;
        _cropStartIndex = 0;
        _cropEndIndex = _cropPoints.length - 1;
        _effectiveGpxData = widget.args.gpxData;
        _effectiveStats = widget.args.stats;
        _effectiveStartedAt = widget.args.startedAt;
        _effectiveEndedAt = widget.args.endedAt;
        _trackPoints = source.allPoints;
      });
      unawaited(_resolvePeak());
      unawaited(_resolveAutoMatch());
      unawaited(_scanHighlightProposals());
      return;
    }

    final croppedGpx = GpsTrackCropper.cropGpx(
      source,
      preview.startIndex,
      preview.endIndex,
    );
    final croppedXml = serializeGpxToXml(croppedGpx);
    final elapsed = preview.duration > Duration.zero
        ? preview.duration
        : widget.args.stats.elapsed;
    final avgSpeedKmh = elapsed.inSeconds > 0
        ? (preview.distanceM / 1000.0) / (elapsed.inSeconds / 3600.0)
        : 0.0;

    setState(() {
      _hasAppliedCrop = true;
      _croppedGpx = croppedGpx;
      _timelineOverrides = const <TimelineSegmentOverride>[];
      _timelineEditedResult = null;
      _cachedCroppedClassification = null;
      _cropStartIndex = preview.startIndex;
      _cropEndIndex = preview.endIndex;
      _effectiveGpxData = croppedXml;
      _trackPoints = croppedGpx.allPoints;
      _effectiveStartedAt =
          _cropPoints[preview.startIndex].time ?? widget.args.startedAt;
      _effectiveEndedAt =
          _cropPoints[preview.endIndex].time ?? widget.args.endedAt;
      _effectiveStats = widget.args.stats.copyWith(
        distanceMeters: preview.distanceM,
        elevationGainMeters: preview.elevationGainM,
        elevationLossMeters: preview.elevationLossM,
        elapsed: elapsed,
        averageSpeedKmh: avgSpeedKmh,
      );
    });
    unawaited(_resolvePeak());
    unawaited(_resolveAutoMatch());
    unawaited(_scanHighlightProposals());
  }

  void _applyTimelineEdit(TrackTimelineEditResult result) {
    final source = _sourceGpx;
    if (source == null || _cropPoints.length < 2) return;

    if (result.overrides.isEmpty) {
      setState(() {
        _timelineOverrides = const <TimelineSegmentOverride>[];
        _timelineEditedResult = null;
        _hasAppliedCrop = false;
        _croppedGpx = null;
        _cachedCroppedClassification = null;
        _cropStartIndex = 0;
        _cropEndIndex = _cropPoints.length - 1;
        _effectiveGpxData = widget.args.gpxData;
        _effectiveStats = widget.args.stats;
        _effectiveStartedAt = widget.args.startedAt;
        _effectiveEndedAt = widget.args.endedAt;
        _trackPoints = source.allPoints;
      });
      unawaited(_resolvePeak());
      unawaited(_resolveAutoMatch());
      unawaited(_scanHighlightProposals());
      return;
    }

    final editedXml = serializeGpxToXml(result.editedGpx);
    final keptWpts = result.editedGpx.allWaypoints;
    final firstTime = keptWpts.isNotEmpty ? keptWpts.first.time : null;
    final lastTime = keptWpts.isNotEmpty ? keptWpts.last.time : null;
    final elapsed = result.metrics.duration > Duration.zero
        ? result.metrics.duration
        : widget.args.stats.elapsed;
    final avgSpeedKmh = elapsed.inSeconds > 0
        ? (result.metrics.distanceM / 1000.0) / (elapsed.inSeconds / 3600.0)
        : 0.0;

    setState(() {
      _timelineOverrides = result.overrides;
      _timelineEditedResult = result;
      _hasAppliedCrop = false;
      _croppedGpx = result.editedGpx;
      _cachedCroppedClassification = null;
      _cropStartIndex = 0;
      _cropEndIndex = _cropPoints.length - 1;
      _effectiveGpxData = editedXml;
      _trackPoints = result.editedGpx.allPoints;
      _effectiveStartedAt = firstTime ?? widget.args.startedAt;
      _effectiveEndedAt = lastTime ?? widget.args.endedAt;
      _effectiveStats = widget.args.stats.copyWith(
        distanceMeters: result.metrics.distanceM,
        elevationGainMeters: result.metrics.elevationGainM,
        elevationLossMeters: result.metrics.elevationLossM,
        elapsed: elapsed,
        averageSpeedKmh: avgSpeedKmh,
      );
    });
    unawaited(_resolvePeak());
    unawaited(_resolveAutoMatch());
    unawaited(_scanHighlightProposals());
  }

  Future<void> _scanHighlightProposals() async {
    final epoch = ++_highlightScanEpoch;
    if (_photos.isEmpty || _trackPoints.isEmpty) {
      if (mounted && _highlightProposals.isNotEmpty) {
        setState(
          () => _highlightProposals = const <PostTourHighlightProposal>[],
        );
      }
      return;
    }

    List<Geographic> scanTrackPoints = _trackPoints;
    List<double?>? scanElevations;
    final edited = _timelineEditedResult;
    if (edited != null) {
      final wpts = edited.editedGpx.allWaypoints;
      if (wpts.isNotEmpty) {
        scanTrackPoints = <Geographic>[
          for (final w in wpts) Geographic(lat: w.lat!, lon: w.lon!),
        ];
        scanElevations = <double?>[for (final w in wpts) w.ele];
      }
    } else if (_cropPoints.length >= 2 &&
        _cropStartIndex >= 0 &&
        _cropEndIndex >= _cropStartIndex &&
        _cropEndIndex < _cropPoints.length) {
      final slice = _cropPoints.sublist(_cropStartIndex, _cropEndIndex + 1);
      scanTrackPoints = <Geographic>[
        for (final p in slice) Geographic(lat: p.lat, lon: p.lon),
      ];
      scanElevations = <double?>[for (final p in slice) p.ele];
    }

    final proposals = await PostTourHighlightScanner.scan<TourPhotoCandidate>(
      candidates: List<TourPhotoCandidate>.of(_photos),
      readBytes: (candidate) async {
        final cached = _photoBytesByPath[candidate.path];
        if (cached != null) return cached;
        final xf = _pickedXFilesByPath[candidate.path];
        if (xf != null) {
          final bytes = await ref.read(tourPhotoReadBytesProvider)(xf);
          _photoBytesByPath[candidate.path] = bytes;
          return bytes;
        }
        final ioFile = File(candidate.path);
        if (await ioFile.exists()) {
          return ioFile.readAsBytes();
        }
        return Uint8List(0);
      },
      pathOf: (candidate) => candidate.path,
      startedAt: _effectiveStartedAt,
      endedAt: _effectiveEndedAt,
      trackPoints: scanTrackPoints,
      trackElevations: scanElevations,
      maxDistanceM: PostTourHighlightScanner.defaultMaxDistanceM,
    );

    if (!mounted || epoch != _highlightScanEpoch) return;
    setState(() {
      _highlightProposals = proposals;
      _publishedHighlightsCount = 0;
    });
  }

  Future<void> _openHighlightWizard() async {
    final targetTrailId = _highlightServerTrailId;
    if (_submitting || _highlightProposals.isEmpty || targetTrailId == null) {
      return;
    }
    final published = await PostTourHighlightWizardSheet.show(
      context,
      trailId: targetTrailId,
      proposals: _highlightProposals,
    );
    if (!mounted || published == null || published <= 0) return;
    setState(() {
      _publishedHighlightsCount += published;
    });
  }

  Future<void> _onOpenCropSheet() async {
    if (_submitting || _cropPoints.length < 2) return;
    var openTimelineAfter = false;
    final selection = await TrackCropSheet.show(
      context,
      points: _cropPoints,
      initialStartIndex: _cropStartIndex,
      initialEndIndex: _cropEndIndex,
      vehicleSuggestion: _vehicleSuggestion,
      onOpenTimelineEditor: _sourceGpx != null
          ? () => openTimelineAfter = true
          : null,
    );
    if (!mounted) return;
    if (openTimelineAfter) {
      await _onOpenTimelineEditorSheet();
      return;
    }
    if (selection == null) return;
    _applyCrop(selection.startIndex, selection.endIndex);
  }

  Future<void> _onOpenTimelineEditorSheet() async {
    final source = _sourceGpx;
    if (_submitting || source == null || _cropPoints.length < 2) return;
    final sportMode = ref.read(preferredSportModeProvider);
    final baseSummary = _getOrComputeBaseClassification(sportMode);
    if (baseSummary.segments.isEmpty) return;

    final result = await showTrackTimelineEditorSheet(
      context,
      sourceGpx: source,
      points: _cropPoints,
      baseSegments: baseSummary.segments,
      initialOverrides: _timelineOverrides,
    );
    if (!mounted || result == null) return;
    _applyTimelineEdit(result);
  }

  Future<void> _onOpenRecapSheet(String displayTrailName) async {
    if (_submitting) return;
    final edited = _timelineEditedResult;
    final List<(double lat, double lon, double? ele)> recapPoints;
    if (edited != null) {
      final wpts = edited.editedGpx.allWaypoints;
      recapPoints = <(double lat, double lon, double? ele)>[
        for (final w in wpts) (w.lat!, w.lon!, w.ele),
      ];
    } else {
      final activeCropSlice = (_cropPoints.length >= 2 &&
              _cropStartIndex >= 0 &&
              _cropEndIndex >= _cropStartIndex &&
              _cropEndIndex < _cropPoints.length)
          ? _cropPoints.sublist(_cropStartIndex, _cropEndIndex + 1)
          : const <TimedNavTrackPoint>[];

      recapPoints = activeCropSlice.isNotEmpty
          ? <(double lat, double lon, double? ele)>[
              for (final p in activeCropSlice) (p.lat, p.lon, p.ele),
            ]
          : <(double lat, double lon, double? ele)>[
              for (final p in _trackPoints) (p.lat, p.lon, null),
            ];
    }

    await HikeRecapSheet.show(
      context,
      data: HikeRecapData(
        trailName: displayTrailName,
        date: _effectiveEndedAt,
        distanceM: _effectiveStats.distanceMeters,
        elevationGainM: _effectiveStats.elevationGainMeters,
        duration: _effectiveStats.elapsed,
        trackPoints: recapPoints,
        isOfficialTrail: _isNavigatedTrail,
      ),
      onShareRecap: ref.read(tourRecapShareProvider),
    );
  }

  void _persistCroppedDraftToLocalStore() {
    final croppedGpx = _croppedGpx;
    final croppedXml = _effectiveGpxData;
    if ((!_hasAppliedCrop && _timelineEditedResult == null) ||
        croppedGpx == null ||
        croppedXml == null) {
      return;
    }

    try {
      final store = ref.read(objectBoxProvider);
      final accountId = currentAccountId(store);
      final existing = accountId != null
          ? (readOwnLocalTrail(
                  store,
                  localId: widget.args.localId,
                  accountId: accountId,
                ) ??
                readGuestLocalTrail(store, widget.args.localId))
          : readGuestLocalTrail(store, widget.args.localId);
      if (existing == null) return;

      final recomputed = trailFromGpx(
        croppedGpx,
        fallbackName: existing.name,
        movingDuration: _effectiveStats.elapsed,
        gpxData: croppedXml,
      );

      final updatedTrail = existing.copyWith(
        lat: recomputed.lat ?? existing.lat,
        lon: recomputed.lon ?? existing.lon,
        date: recomputed.date ?? existing.date,
        distance: _effectiveStats.distanceMeters,
        elevationGain: _effectiveStats.elevationGainMeters,
        elevationLoss: _effectiveStats.elevationLossMeters,
        duration: _effectiveStats.elapsed.inSeconds.toDouble(),
        movingDuration: recomputed.movingDuration,
        minLat: recomputed.minLat,
        maxLat: recomputed.maxLat,
        minLon: recomputed.minLon,
        maxLon: recomputed.maxLon,
        expand: (existing.expand ?? const TrailExpand()).copyWith(
          gpx: croppedGpx,
          gpxData: croppedXml,
        ),
      );

      final waypointPhotosByKey = <String, List<String>>{
        for (final w in existing.expand?.waypointsViaTrail ?? const [])
          if (w.localKey != null && w.localPhotos.isNotEmpty)
            w.localKey!: w.localPhotos,
      };

      updateLocalTrail(
        store,
        trail: updatedTrail,
        localId: widget.args.localId,
        trailLocalPhotos: existing.localPhotos,
        waypointLocalPhotosByKey: waypointPhotosByKey,
      );
    } catch (_) {
      // No ObjectBox store initialized in headless tests — request carries cropped data.
    }
  }

  Future<void> _onAddPhotos() async {
    if (_submitting) return;
    final pickMulti = ref.read(tourPhotoPickerProvider);
    List<XFile> picked;
    try {
      picked = await pickMulti();
    } catch (_) {
      return;
    }
    if (!mounted || picked.isEmpty) return;

    final existingPaths = _photos.map((p) => p.path).toSet();
    final freshFiles = picked
        .where((x) => x.path.isNotEmpty && !existingPaths.contains(x.path))
        .toList();
    if (freshFiles.isEmpty) return;

    var batchHasAnyExif = false;
    final exifByPath = <String, TourPhotoExif>{};
    final readPhotoBytes = ref.read(tourPhotoReadBytesProvider);
    for (final file in freshFiles) {
      try {
        final Uint8List bytes = await readPhotoBytes(file);
        _photoBytesByPath[file.path] = bytes;
        final exif = await extractTourPhotoExif(bytes);
        exifByPath[file.path] = exif;
        if (exif.hasAnyMetadata) batchHasAnyExif = true;
      } catch (_) {
        exifByPath[file.path] = const TourPhotoExif();
      }
    }
    if (!mounted) return;

    var newlyMatched = 0;
    final additions = <TourPhotoCandidate>[];
    for (final file in freshFiles) {
      final exif = exifByPath[file.path] ?? const TourPhotoExif();
      final bool selected;
      if (batchHasAnyExif && _trackPoints.isNotEmpty) {
        final inWindow = isExifInTourWindow(
          exif,
          startedAt: _effectiveStartedAt,
          endedAt: _effectiveEndedAt,
          trackPoints: _trackPoints,
        );
        if (inWindow) newlyMatched++;
        selected = inWindow;
      } else {
        selected = true;
      }
      additions.add(TourPhotoCandidate(path: file.path, selected: selected));
    }

    setState(() {
      for (final file in freshFiles) {
        _pickedXFilesByPath[file.path] = file;
      }
      _photos.addAll(additions);
      _matchedPhotosCount += newlyMatched;
    });
    unawaited(_scanHighlightProposals());
  }

  void _onTogglePhoto(int index) {
    if (_submitting || index < 0 || index >= _photos.length) return;
    setState(() {
      final cur = _photos[index];
      _photos[index] = cur.copyWith(selected: !cur.selected);
    });
  }

  TourPublishRequest _buildRequest({required bool isPublic}) {
    final selectedPhotos = _photos
        .where((p) => p.selected)
        .map((p) => p.path)
        .toList(growable: false);
    final sportMode = ref.read(preferredSportModeProvider);
    return TourPublishRequest(
      localId: widget.args.localId,
      originalTrailId: _effectiveOriginalTrailId,
      trailName: _associatedTrailName ?? widget.args.trailName,
      date: _effectiveEndedAt,
      distanceM: _effectiveStats.distanceMeters,
      elevationGainM: _effectiveStats.elevationGainMeters,
      elevationLossM: _effectiveStats.elevationLossMeters,
      durationS: _effectiveStats.elapsed.inSeconds,
      gpxData: _effectiveGpxData,
      photos: selectedPhotos,
      rating: _isNavigatedTrail ? _rating : null,
      conditions: _isNavigatedTrail ? _conditions : const <TrailCondition>{},
      tip: _isNavigatedTrail ? _tipController.text.trim() : '',
      isPublic: isPublic,
      showStart: _showStart,
      activityType: sportMode.apiActivityType,
    );
  }

  void _onSelectSnowFirmness(SurfaceFirmness firmness) {
    final trailId = _highlightServerTrailId;
    if (trailId == null || _submitting) return;
    setState(() => _selectedSnowFirmness = firmness);
    unawaited(_dispatchSnowFirmnessVote(trailId, firmness));
  }

  Future<void> _dispatchSnowFirmnessVote(
    String trailId,
    SurfaceFirmness firmness,
  ) async {
    try {
      await ref.read(surfaceVerdictRepositoryProvider).submitVote(
        trailId,
        firmness: firmness,
        cramponsNeeded:
            firmness == SurfaceFirmness.icy ||
            _conditions.contains(TrailCondition.ice),
      );
      if (mounted) {
        ref.invalidate(trailRideVerdictProvider(trailId));
      }
    } catch (_) {
      // Non-blocking best-effort vote; offline queue/test failures never block tour save.
    }
  }

  Future<void> _onPublish() async {
    if (_submitting || _savedOrExited) return;

    final gate = ref.read(accountGateProvider);
    final signedIn = await gate(context, ref, AccountReason.publish);
    if (!signedIn || !mounted) return;

    await _submit(isPublic: true);
  }

  Future<void> _savePrivateAndExit() async {
    if (_submitting || _savedOrExited) return;
    await _submit(isPublic: false);
  }

  Future<void> _submit({required bool isPublic}) async {
    setState(() => _submitting = true);
    try {
      final l10n =
          AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('ro'));
      _persistCroppedDraftToLocalStore();
      final outcome = await ref
          .read(tourPublishProvider.notifier)
          .publishTour(_buildRequest(isPublic: isPublic));

      if (!mounted) return;

      if (outcome == PublishOutcome.needsAccount) {
        setState(() => _submitting = false);
        return;
      }

      if (outcome == PublishOutcome.failed) {
        ref.read(toastProvider.notifier).add(
          ToastMessage(
            type: ToastType.error,
            icon: FontAwesomeIcons.circleExclamation,
            text: l10n.something_went_wrong,
          ),
        );
        setState(() => _submitting = false);
        return;
      }

      if (outcome == PublishOutcome.queued) {
        ref.read(toastProvider.notifier).add(
          ToastMessage(
            type: ToastType.info,
            icon: FontAwesomeIcons.cloudArrowUp,
            text: l10n.tour_done_queued,
          ),
        );
      }

      setState(() {
        _submitting = false;
        _savedOrExited = true;
      });
      _exitScreen(isPublic: isPublic);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
    }
  }

  void _exitScreen({required bool isPublic}) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
        return;
      }
      if (isPublic && _isNavigatedTrail) {
        context.go('/trail/$_effectiveOriginalTrailId');
        return;
      }
      context.go('/saved?tab=mine');
      return;
    }

    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    }
  }

  double? _computeMaxAltitudeM() {
    double? best;
    void consider(double? ele) {
      if (ele == null || !ele.isFinite || ele <= 0) return;
      if (best == null || ele > best!) best = ele;
    }

    final edited = _timelineEditedResult;
    if (edited != null) {
      for (final w in edited.editedGpx.allWaypoints) {
        consider(w.ele);
      }
      if (best != null) return best;
    }
    if (_cropPoints.isNotEmpty &&
        _cropStartIndex >= 0 &&
        _cropEndIndex >= _cropStartIndex &&
        _cropEndIndex < _cropPoints.length) {
      for (var i = _cropStartIndex; i <= _cropEndIndex; i++) {
        consider(_cropPoints[i].ele);
      }
      if (best != null) return best;
    }
    final source = _sourceGpx;
    if (source != null) {
      for (final w in source.allWaypoints) {
        consider(w.ele);
      }
      if (best != null) return best;
    }
    final peakEle = _matchedPeak?.ele;
    if (peakEle != null && peakEle > 0) {
      return peakEle.toDouble();
    }
    return null;
  }

  Uint8List? _heroPhotoBytes() {
    for (final photo in _photos) {
      if (!photo.selected) continue;
      final cached = _photoBytesByPath[photo.path];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final sportMode = ref.watch(preferredSportModeProvider);
    final segmentSummary = _cropPoints.length >= 2
        ? _effectiveSegmentSummary(sportMode)
        : ActivitySegmentSummary.empty;
    final vehicleDur = segmentSummary.vehicleDuration;
    final showTailBanner =
        _showVehicleTailBanner &&
        (_timelineEditedResult == null ||
            vehicleDur >= const Duration(seconds: 30));
    final showTimelineVehicleBanner =
        vehicleDur >= const Duration(seconds: 30) &&
        (!showTailBanner ||
            (vehicleDur - _vehicleSuggestion!.vehicleDuration) >=
                const Duration(seconds: 30));
    final peak = _matchedPeak;
    final trailName = (_associatedTrailName ?? widget.args.trailName).trim();
    final autoMatch = _autoMatch;
    final isWinterSeason =
        _effectiveStartedAt.month == 12 || _effectiveStartedAt.month <= 3;
    final hasSnowCondition =
        _conditions.contains(TrailCondition.snow) ||
        _conditions.contains(TrailCondition.ice);
    final showSnowFirmnessVote =
        _highlightServerTrailId != null &&
        (sportMode.isWinterSnow || isWinterSeason || hasSnowCondition);
    final maxAltitudeM = _computeMaxAltitudeM();
    final heroPhotoBytes = _heroPhotoBytes();

    return PopScope(
      canPop: _savedOrExited,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_savePrivateAndExit());
      },
      child: Scaffold(
        backgroundColor: tokens.canvas,
        appBar: HiikoPageHeader(
          backgroundColor: tokens.canvas,
          leading: HiikoHeaderIconButton(
            key: const ValueKey('tour-done-close'),
            tooltip: l10n.close,
            onPressed: _submitting ? null : _savePrivateAndExit,
            icon: Icons.close,
          ),
        ),
        bottomNavigationBar: _TourDoneStickyBottomBar(
          submitting: _submitting,
          publishLabel: l10n.tour_done_publish,
          keepPrivateLabel: l10n.tour_done_keep_private,
          onPublish: _onPublish,
          onKeepPrivate: _savePrivateAndExit,
        ),
        body: SingleChildScrollView(
          key: const ValueKey('tour-done-scroll-view'),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TourDoneHeroHeader(
                congrats: l10n.tour_done_congrats,
                finished: l10n.tour_done_finished,
                trailName: trailName,
                activityType: sportMode.apiActivityType,
                activityLabel: activityTypeLabel(l10n, sportMode.apiActivityType),
                peakLabel: peak != null
                    ? l10n.tour_done_peak(peak.name, peak.ele)
                    : null,
                photoBytes: heroPhotoBytes,
                trackPoints: _trackPoints,
              ),
              const SizedBox(height: 18),
              if (!_isNavigatedTrail && autoMatch != null) ...[
                Container(
                  key: const ValueKey('tour-done-auto-match-banner'),
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.statusSafe.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: tokens.statusSafe.withValues(alpha: 0.45),
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.verified_rounded,
                            size: 20,
                            color: tokens.statusSafe,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.matchedTrailBanner(
                                    autoMatch.trail.name,
                                    (autoMatch.verification.coverageRatio * 100)
                                        .round(),
                                  ),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                VerifiedBadgePill(
                                  label: l10n.verifiedCompletionBadge,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonal(
                          key: const ValueKey('tour-done-associate-match'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: _submitting
                              ? null
                              : () => _associateMatchedTrail(autoMatch),
                          child: Text(l10n.reviews_write),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (showTailBanner) ...[
                Container(
                  key: const ValueKey('tour-done-vehicle-banner'),
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.statusWarning.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: tokens.statusWarning.withValues(alpha: 0.45),
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.directions_car_filled_outlined,
                        size: 22,
                        color: tokens.inkPrimary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.cropTrackVehicleBanner(
                            math.max(
                              1,
                              (_vehicleSuggestion!.vehicleDuration.inSeconds /
                                      60)
                                  .round(),
                            ),
                          ),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        key: const ValueKey('tour-done-trim-vehicle-tail'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: _submitting
                            ? null
                            : () => _applyCrop(
                                _cropStartIndex,
                                _vehicleSuggestion!.suggestedEndIndex,
                              ),
                        child: Text(l10n.cropTrackTrimAction),
                      ),
                    ],
                  ),
                ),
              ],
              if (showTimelineVehicleBanner) ...[
                Container(
                  key: const ValueKey('tour-done-timeline-vehicle-banner'),
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.statusWarning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: tokens.statusWarning.withValues(alpha: 0.45),
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.directions_car_filled_outlined,
                        size: 22,
                        color: tokens.inkPrimary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.timelineEditorVehicleBanner(
                            math.max(1, (vehicleDur.inSeconds / 60).round()),
                          ),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        key: const ValueKey(
                          'tour-done-open-timeline-from-banner',
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: _submitting
                            ? null
                            : _onOpenTimelineEditorSheet,
                        child: Text(l10n.timelineEditorTitle),
                      ),
                    ],
                  ),
                ),
              ],
              _TourDoneStatsGrid(
                stats: _effectiveStats,
                maxAltitudeM: maxAltitudeM,
              ),
              if (sportMode.isWinterSnow && _cropPoints.length >= 2) ...[
                const SizedBox(height: 12),
                SkiTouringStatsStrip(
                  runCount: segmentSummary.runCount,
                  descentMeters: segmentSummary.totalRunDescentM,
                  topSpeedKmh: segmentSummary.topSpeedKmh,
                  onLiftDetected: false,
                ),
              ],
              const SizedBox(height: 12),
              Builder(
                builder: (context) {
                  final calorieEstimate = _computeCalorieEstimate(sportMode);
                  final healthService = ref.watch(healthSyncServiceProvider);
                  final isRo =
                      Localizations.maybeLocaleOf(context)?.languageCode ==
                      'ro';
                  final workoutTitle = trailName.isNotEmpty
                      ? trailName
                      : l10n.tour_done_finished;
                  return Container(
                    key: const ValueKey('tour-done-calories-card'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surfaceCard,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: tokens.hairlineBorder,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.local_fire_department_outlined,
                              size: 20,
                              color: tokens.actionPrimary,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                l10n.caloriesEstimatedLabel,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: tokens.inkSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '~${calorieEstimate.roundedKcal} kcal',
                              key: const ValueKey('tour-done-calories-value'),
                              style: tabularMetricStyle(
                                theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: tokens.inkPrimary,
                                    ) ??
                                    const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                            if (healthService.isConnected)
                              FilledButton.tonalIcon(
                                key: const ValueKey(
                                  'tour-done-health-sync-btn',
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(48, 48),
                                ),
                                onPressed:
                                    (_syncingHealth ||
                                        _syncedToHealth ||
                                        _submitting)
                                    ? null
                                    : () => _onSyncToHealth(
                                        healthService,
                                        displayTrailName: workoutTitle,
                                        caloriesKcal: calorieEstimate.totalKcal,
                                      ),
                                icon: Icon(
                                  _syncedToHealth
                                      ? Icons.check_circle_outline
                                      : Icons.favorite_border_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  _syncedToHealth
                                      ? (isRo ? 'Salvat' : 'Saved')
                                      : (isRo
                                            ? 'Salvează în Health'
                                            : 'Save to Health'),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('tour-done-recap-button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: tokens.inkPrimary,
                      backgroundColor: tokens.surfaceCard,
                      side: BorderSide(
                        color: tokens.hairlineBorder,
                        width: tokens.borderWidth,
                      ),
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: _submitting
                        ? null
                        : () => _onOpenRecapSheet(trailName),
                    icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                    label: Text(l10n.hikeRecapShareButton),
                  ),
                  if (_cropPoints.length >= 2)
                    OutlinedButton.icon(
                      key: const ValueKey('tour-done-crop-button'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: tokens.inkPrimary,
                        backgroundColor: tokens.surfaceCard,
                        side: BorderSide(
                          color: tokens.hairlineBorder,
                          width: tokens.borderWidth,
                        ),
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: _submitting ? null : _onOpenCropSheet,
                      icon: const Icon(Icons.content_cut, size: 18),
                      label: Text(l10n.cropTrackTitle),
                    ),
                  if (_cropPoints.length >= 2)
                    OutlinedButton.icon(
                      key: const ValueKey('tour-done-timeline-editor-button'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: tokens.inkPrimary,
                        backgroundColor: tokens.surfaceCard,
                        side: BorderSide(
                          color: tokens.hairlineBorder,
                          width: tokens.borderWidth,
                        ),
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: _submitting
                          ? null
                          : _onOpenTimelineEditorSheet,
                      icon: const Icon(
                        Icons.view_timeline_outlined,
                        size: 18,
                      ),
                      label: Text(l10n.timelineEditorTitle),
                    ),
                ],
              ),
              if (_highlightServerTrailId != null &&
                  _highlightProposals.isNotEmpty) ...[
                const SizedBox(height: 14),
                Builder(
                  builder: (context) {
                    final candidateCount = _highlightProposals.fold<int>(
                      0,
                      (sum, p) => sum + p.photos.length,
                    );
                    return Material(
                      key: const ValueKey('tour-done-highlights-card'),
                      color: tokens.surfaceCard,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: tokens.actionPrimary.withValues(alpha: 0.45),
                          width: tokens.borderWidth,
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _submitting ? null : _openHighlightWizard,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.add_location_alt_outlined,
                                size: 22,
                                color: tokens.actionPrimary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l10n.postTourHighlightsTitle,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            color: tokens.inkPrimary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      l10n.postTourHighlightsSubtitle(
                                        candidateCount,
                                      ),
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: tokens.inkSecondary,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                _publishedHighlightsCount > 0
                                    ? Icons.check_circle_rounded
                                    : Icons.chevron_right_rounded,
                                color: _publishedHighlightsCount > 0
                                    ? tokens.statusSafe
                                    : tokens.inkSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                ),
                child: TourPhotoSelector(
                  photos: _photos,
                  matchedCount: _matchedPhotosCount,
                  onAddPhotos: _onAddPhotos,
                  onTogglePhoto: _onTogglePhoto,
                ),
              ),
              if (_isNavigatedTrail) ...[
                const SizedBox(height: 20),
                if (_associatedTrailId != null) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: VerifiedBadgePill(
                      key: const ValueKey('tour-done-verified-badge'),
                      label: l10n.verifiedCompletionBadge,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: tokens.surfaceCard,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: ReviewFields(
                    rating: _rating,
                    conditions: _conditions,
                    onRating: (v) => setState(() => _rating = v),
                    onConditions: (v) => setState(() => _conditions = v),
                    tipController: _tipController,
                  ),
                ),
                if (showSnowFirmnessVote) ...[
                  const SizedBox(height: 16),
                  _SnowFirmnessQuickVoteCard(
                    key: const ValueKey('tour-done-snow-firmness-card'),
                    selectedFirmness: _selectedSnowFirmness,
                    enabled: !_submitting,
                    onSelected: _onSelectSnowFirmness,
                  ),
                ],
              ],
              const SizedBox(height: 16),
              Material(
                color: tokens.surfaceCard,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                ),
                child: SwitchListTile(
                  key: const Key('tour-done-show-start-toggle'),
                  value: _showStart,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  title: Text(
                    l10n.tour_publish_show_start_label,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: tokens.inkPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    l10n.tour_publish_show_start_hint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: tokens.inkSecondary,
                    ),
                  ),
                  onChanged: _submitting
                      ? null
                      : (value) => setState(() => _showStart = value),
                ),
              ),
              // Extra breathing clearance above sticky bottom publish bar.
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _TourDoneHeroHeader extends StatelessWidget {
  const _TourDoneHeroHeader({
    required this.congrats,
    required this.finished,
    required this.trailName,
    required this.activityType,
    required this.activityLabel,
    required this.peakLabel,
    required this.photoBytes,
    required this.trackPoints,
  });

  final String congrats;
  final String finished;
  final String trailName;
  final String activityType;
  final String activityLabel;
  final String? peakLabel;
  final Uint8List? photoBytes;
  final List<Geographic> trackPoints;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final heroVisualBg = isDark ? tokens.surfaceElevated : HiikoTokens.mint;

    return Container(
      key: const ValueKey('tour-done-hero-header'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 124,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (photoBytes != null)
                  Image.memory(
                    photoBytes!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  )
                else
                  ColoredBox(
                    color: heroVisualBg,
                    child: trackPoints.length >= 2
                        ? CustomPaint(
                            painter: _TourRouteHeroPainter(
                              points: trackPoints,
                              lineColor: tokens.actionPrimary,
                              dotColor: tokens.statusSafe,
                            ),
                          )
                        : null,
                  ),
                if (photoBytes != null)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.08),
                          Colors.black.withValues(alpha: 0.42),
                        ],
                      ),
                    ),
                  ),
                Center(
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: tokens.surfaceCard.withValues(alpha: 0.94),
                      border: Border.all(
                        color: tokens.actionPrimary.withValues(alpha: 0.28),
                        width: tokens.borderWidth,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.check_rounded,
                      size: 32,
                      color: tokens.actionPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              children: [
                Text(
                  congrats,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  finished,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: tokens.inkSecondary,
                  ),
                ),
                if (trailName.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    trailName,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Container(
                      key: const Key('tour-done-activity-pill'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: heroVisualBg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: tokens.hairlineBorder,
                          width: tokens.borderWidth,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            activityTypeIcon(activityType),
                            size: 15,
                            color: tokens.actionPrimary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              activityLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontFamily: HiikoTokens.fontFamily,
                                fontWeight: FontWeight.w700,
                                color: tokens.inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (peakLabel != null)
                      Container(
                        key: const ValueKey('tour-done-peak-chip'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: heroVisualBg,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: tokens.hairlineBorder,
                            width: tokens.borderWidth,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FaIcon(
                              FontAwesomeIcons.mountain,
                              size: 14,
                              color: tokens.actionPrimary,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                peakLabel!,
                                style: tabularMetricStyle(
                                  theme.textTheme.labelLarge?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: tokens.inkPrimary,
                                      ) ??
                                      TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: tokens.inkPrimary,
                                      ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TourRouteHeroPainter extends CustomPainter {
  const _TourRouteHeroPainter({
    required this.points,
    required this.lineColor,
    required this.dotColor,
  });

  final List<Geographic> points;
  final Color lineColor;
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    var minLat = double.infinity;
    var maxLat = double.negativeInfinity;
    var minLon = double.infinity;
    var maxLon = double.negativeInfinity;
    for (final p in points) {
      if (!p.lat.isFinite || !p.lon.isFinite) continue;
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    if (!minLat.isFinite) return;

    const pad = 20.0;
    final drawW = math.max(1.0, size.width - pad * 2);
    final drawH = math.max(1.0, size.height - pad * 2);
    final latSpan = math.max(1e-5, maxLat - minLat);
    final lonSpan = math.max(1e-5, maxLon - minLon);
    final scale = math.min(drawW / lonSpan, drawH / latSpan);
    final offsetX = pad + (drawW - lonSpan * scale) / 2.0;
    final offsetY = pad + (drawH - latSpan * scale) / 2.0;

    Offset project(Geographic p) => Offset(
      offsetX + (p.lon - minLon) * scale,
      offsetY + (maxLat - p.lat) * scale,
    );

    final path = Path();
    var started = false;
    Offset? firstPt;
    Offset? lastPt;
    for (final p in points) {
      if (!p.lat.isFinite || !p.lon.isFinite) continue;
      final o = project(p);
      if (!started) {
        path.moveTo(o.dx, o.dy);
        firstPt = o;
        started = true;
      } else {
        path.lineTo(o.dx, o.dy);
      }
      lastPt = o;
    }
    if (!started) return;

    final casing = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final stroke = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, casing);
    canvas.drawPath(path, stroke);

    final markerPaint = Paint()..color = dotColor;
    if (firstPt != null) {
      canvas.drawCircle(firstPt, 4.5, markerPaint);
    }
    if (lastPt != null) {
      canvas.drawCircle(lastPt, 4.5, Paint()..color = lineColor);
    }
  }

  @override
  bool shouldRepaint(covariant _TourRouteHeroPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.dotColor != dotColor;
}

class _TourDoneStatsGrid extends StatelessWidget {
  const _TourDoneStatsGrid({required this.stats, required this.maxAltitudeM});

  final NavigationStats stats;
  final double? maxAltitudeM;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final avgSpeedKmh = stats.averageSpeedKmh > 0
        ? stats.averageSpeedKmh
        : (stats.elapsed.inSeconds > 0
              ? (stats.distanceMeters / 1000.0) /
                    (stats.elapsed.inSeconds / 3600.0)
              : 0.0);

    final tiles = <_TourDoneStatItem>[
      _TourDoneStatItem(
        value: formatDistance(stats.distanceMeters),
        label: l10n.stat_distance,
      ),
      _TourDoneStatItem(
        value: formatElapsed(stats.elapsed),
        label: l10n.stat_time,
      ),
      _TourDoneStatItem(
        value: '${stats.elevationGainMeters.round()}',
        label: l10n.stat_meters_climbed,
      ),
      _TourDoneStatItem(
        value: formatElevation(stats.elevationLossMeters),
        label: l10n.elevation_loss,
      ),
      _TourDoneStatItem(
        value: avgSpeedKmh > 0
            ? '${formatDecimal(avgSpeedKmh, maxDecimals: 1, fixedDecimals: true, locale: Localizations.maybeLocaleOf(context)?.languageCode)} km/h'
            : '—',
        label: l10n.speed,
      ),
      if (maxAltitudeM != null && maxAltitudeM! > 0)
        _TourDoneStatItem(
          key: const ValueKey('tour-done-max-altitude-tile'),
          value: formatElevation(maxAltitudeM),
          label: l10n.tour_done_max_altitude,
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final columns = (constraints.maxWidth < 330 || textScale >= 1.2)
            ? 2
            : 3;
        const spacing = 10.0;
        final tileWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;

        return Wrap(
          key: const ValueKey('tour-done-stats-grid'),
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final item in tiles)
              SizedBox(
                width: tileWidth,
                child: _TourDoneStatTile(
                  key: item.key,
                  value: item.value,
                  label: item.label,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TourDoneStatItem {
  const _TourDoneStatItem({
    this.key,
    required this.value,
    required this.label,
  });

  final Key? key;
  final String value;
  final String label;
}

class _TourDoneStatTile extends StatelessWidget {
  const _TourDoneStatTile({
    super.key,
    required this.value,
    required this.label,
  });

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: tabularMetricStyle(
              theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ) ??
                  TextStyle(
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: tokens.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _TourDoneStickyBottomBar extends StatelessWidget {
  const _TourDoneStickyBottomBar({
    required this.submitting,
    required this.publishLabel,
    required this.keepPrivateLabel,
    required this.onPublish,
    required this.onKeepPrivate,
  });

  final bool submitting;
  final String publishLabel;
  final String keepPrivateLabel;
  final VoidCallback onPublish;
  final VoidCallback onKeepPrivate;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Material(
      key: const ValueKey('tour-done-sticky-bar'),
      color: tokens.surfaceCard,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: tokens.hairlineBorder,
              width: tokens.borderWidth,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  key: const ValueKey('tour-done-publish'),
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.actionPrimary,
                    foregroundColor: tokens.onActionPrimary,
                    minimumSize: const Size.fromHeight(48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: submitting ? null : onPublish,
                  child: submitting
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              tokens.onActionPrimary,
                            ),
                          ),
                        )
                      : Text(
                          publishLabel,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  key: const ValueKey('tour-done-keep-private'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.inkPrimary,
                    side: BorderSide(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                    minimumSize: const Size.fromHeight(48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: submitting ? null : onKeepPrivate,
                  child: Text(
                    keepPrivateLabel,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SnowFirmnessQuickVoteCard extends StatelessWidget {
  const _SnowFirmnessQuickVoteCard({
    super.key,
    required this.selectedFirmness,
    required this.enabled,
    required this.onSelected,
  });

  final SurfaceFirmness? selectedFirmness;
  final bool enabled;
  final ValueChanged<SurfaceFirmness> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n = AppLocalizations.of(context)!;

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
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.ac_unit_rounded,
                size: 16,
                color: tokens.actionPrimary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.rideVerdictVoteAction,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final firmness in kSnowSurfaceFirmnessOrder)
                ChoiceChip(
                  key: ValueKey('tour-done-snow-chip-${firmness.wireValue}'),
                  label: Text(surfaceFirmnessLabel(l10n, firmness)),
                  selected: selectedFirmness == firmness,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: enabled ? (_) => onSelected(firmness) : null,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
