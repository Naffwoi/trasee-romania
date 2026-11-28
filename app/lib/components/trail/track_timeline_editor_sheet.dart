import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:gpx/gpx.dart' hide GpxReader;
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/gpx/gps_track_cropper.dart'
    show TimedNavTrackPoint;
import 'package:hiiko/util/gpx/track_timeline_editor.dart';

/// Terracotta accent for ski-lift timeline segments (hue ~21.6°, outside the
/// forbidden 35°–60° yellow/gold band).
const Color _kLiftTerracotta = Color(0xFFD98B5F);

/// Result returned when the user saves edits from [TrackTimelineEditorSheet].
class TrackTimelineEditResult {
  const TrackTimelineEditResult({
    required this.editedGpx,
    required this.overrides,
    required this.editedSummary,
    required this.metrics,
  });

  final Gpx editedGpx;
  final List<TimelineSegmentOverride> overrides;
  final ActivitySegmentSummary editedSummary;
  final TrackTimelineMetrics metrics;
}

/// Opens [TrackTimelineEditorSheet] as a modal bottom sheet (`K1-2`).
Future<TrackTimelineEditResult?> showTrackTimelineEditorSheet(
  BuildContext context, {
  required Gpx sourceGpx,
  required List<TimedNavTrackPoint> points,
  required List<ClassifiedActivitySegment> baseSegments,
  List<TimelineSegmentOverride> initialOverrides =
      const <TimelineSegmentOverride>[],
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<TrackTimelineEditResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: isDark ? HiikoTokens.darkSurface : HiikoTokens.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => TrackTimelineEditorSheet(
      sourceGpx: sourceGpx,
      points: points,
      baseSegments: baseSegments,
      initialOverrides: initialOverrides,
    ),
  );
}

/// Non-destructive modal timeline editor displaying semantic hiiko-calibrated
/// segments with split, reclassify, remove/restore, and reset actions (`K1-2`).
class TrackTimelineEditorSheet extends StatefulWidget {
  const TrackTimelineEditorSheet({
    super.key,
    required this.sourceGpx,
    required this.points,
    required this.baseSegments,
    this.initialOverrides = const <TimelineSegmentOverride>[],
  });

  final Gpx sourceGpx;
  final List<TimedNavTrackPoint> points;
  final List<ClassifiedActivitySegment> baseSegments;
  final List<TimelineSegmentOverride> initialOverrides;

  static Future<TrackTimelineEditResult?> show(
    BuildContext context, {
    required Gpx sourceGpx,
    required List<TimedNavTrackPoint> points,
    required List<ClassifiedActivitySegment> baseSegments,
    List<TimelineSegmentOverride> initialOverrides =
        const <TimelineSegmentOverride>[],
  }) {
    return showTrackTimelineEditorSheet(
      context,
      sourceGpx: sourceGpx,
      points: points,
      baseSegments: baseSegments,
      initialOverrides: initialOverrides,
    );
  }

  @override
  State<TrackTimelineEditorSheet> createState() =>
      _TrackTimelineEditorSheetState();
}

class _TrackTimelineEditorSheetState extends State<TrackTimelineEditorSheet> {
  late List<TimelineSegmentOverride> _overrides;
  String? _splittingSegmentId;
  int? _pendingSplitIndex;
  String? _selectedSegmentId;

  @override
  void initState() {
    super.initState();
    _overrides = List<TimelineSegmentOverride>.of(widget.initialOverrides);
  }

  List<EditableTimelineSegment> get _editableSegments =>
      TrackTimelineEditorEngine.applyOverrides(
        widget.baseSegments,
        widget.points,
        _overrides,
      );

  bool get _prefersSkinningKind => widget.baseSegments.any(
    (s) => s.kind == ActivitySegmentKind.ascentSkinning,
  );

  void _startSplit(EditableTimelineSegment item) {
    final seg = item.segment;
    if (seg.endIndex - seg.startIndex < 2) return;
    setState(() {
      _splittingSegmentId = seg.id;
      _pendingSplitIndex = (seg.startIndex + seg.endIndex) ~/ 2;
    });
  }

  void _confirmSplit(EditableTimelineSegment item) {
    final splitIdx = _pendingSplitIndex;
    if (splitIdx == null ||
        splitIdx <= item.startIndex ||
        splitIdx >= item.endIndex) {
      return;
    }
    setState(() {
      _overrides.add(
        TimelineSegmentOverride(
          targetSegmentId: item.id,
          action: TimelineOverrideAction.split,
          splitAtPointIndex: splitIdx,
        ),
      );
      _splittingSegmentId = null;
      _pendingSplitIndex = null;
      _selectedSegmentId = '${item.id}_a';
    });
  }

  void _cancelSplit() {
    setState(() {
      _splittingSegmentId = null;
      _pendingSplitIndex = null;
    });
  }

  void _reclassifySegment(String segmentId, ActivitySegmentKind newKind) {
    setState(() {
      _overrides.add(
        TimelineSegmentOverride(
          targetSegmentId: segmentId,
          action: TimelineOverrideAction.reclassify,
          newKind: newKind,
        ),
      );
      _splittingSegmentId = null;
      _pendingSplitIndex = null;
    });
  }

  void _excludeSegment(String segmentId) {
    setState(() {
      _overrides.add(
        TimelineSegmentOverride(
          targetSegmentId: segmentId,
          action: TimelineOverrideAction.exclude,
        ),
      );
      if (_splittingSegmentId == segmentId) {
        _splittingSegmentId = null;
        _pendingSplitIndex = null;
      }
    });
  }

  void _restoreSegment(String segmentId) {
    setState(() {
      _overrides.removeWhere(
        (o) =>
            o.targetSegmentId == segmentId &&
            o.action == TimelineOverrideAction.exclude,
      );
    });
  }

  void _resetAll() {
    setState(() {
      _overrides = <TimelineSegmentOverride>[];
      _splittingSegmentId = null;
      _pendingSplitIndex = null;
      _selectedSegmentId = null;
    });
  }

  void _saveAndClose() {
    final editable = _editableSegments;
    final keptCount = editable.where((e) => !e.isExcluded).length;
    if (keptCount == 0 || widget.points.length < 2) return;

    final built = TrackTimelineEditorEngine.buildEditedGpx(
      widget.sourceGpx,
      editable,
      widget.points,
    );
    Navigator.of(context).pop(
      TrackTimelineEditResult(
        editedGpx: built.gpx,
        overrides: List<TimelineSegmentOverride>.unmodifiable(_overrides),
        editedSummary: built.metrics.summary,
        metrics: built.metrics,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark && !tokens.isSunMode;

    final borderColor = tokens.isSunMode
        ? HiikoTokens.ink
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final inkPrimary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);
    final inkSecondary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textSecondary);
    final accentPrimary = tokens.isSunMode
        ? HiikoTokens.sunPrimary
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);

    final segments = _editableSegments;
    final keptSegments = segments.where((e) => !e.isExcluded).toList();
    final canBuild = keptSegments.isNotEmpty && widget.points.length >= 2;
    final builtPreview = canBuild
        ? TrackTimelineEditorEngine.buildEditedGpx(
            widget.sourceGpx,
            segments,
            widget.points,
          )
        : null;
    final metrics = builtPreview?.metrics;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.view_timeline_outlined,
                    size: 20,
                    color: accentPrimary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.timelineEditorTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w700,
                        color: inkPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('timeline-editor-close'),
                    tooltip: l10n.close,
                    color: inkSecondary,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _SegmentTimelineBar(
                key: const ValueKey('timeline-editor-segment-bar'),
                segments: segments,
                selectedSegmentId: _selectedSegmentId,
                tokens: tokens,
                isDark: isDark,
                onTapSegment: (id) {
                  setState(() => _selectedSegmentId = id);
                },
              ),
              if (metrics != null) ...[
                const SizedBox(height: 10),
                _MetricsSummaryStrip(
                  metrics: metrics,
                  tokens: tokens,
                  isDark: isDark,
                ),
              ],
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: segments.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = segments[index];
                    final seg = item.segment;
                    final isSplitting = _splittingSegmentId == seg.id;
                    final canRemove = !item.isExcluded && keptSegments.length > 1;
                    final canSplit =
                        !item.isExcluded && (seg.endIndex - seg.startIndex) >= 2;

                    return _SegmentTileCard(
                      item: item,
                      l10n: l10n,
                      tokens: tokens,
                      theme: theme,
                      isDark: isDark,
                      isSelected: _selectedSegmentId == seg.id,
                      isSplitting: isSplitting,
                      pendingSplitIndex: _pendingSplitIndex,
                      canSplit: canSplit,
                      canRemove: canRemove,
                      prefersSkinningKind: _prefersSkinningKind,
                      points: widget.points,
                      onStartSplit: () => _startSplit(item),
                      onSplitChanged: (val) {
                        setState(() => _pendingSplitIndex = val);
                      },
                      onConfirmSplit: () => _confirmSplit(item),
                      onCancelSplit: _cancelSplit,
                      onReclassify: (kind) => _reclassifySegment(seg.id, kind),
                      onRemove: () => _excludeSegment(seg.id),
                      onRestore: () => _restoreSegment(seg.id),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Flexible(
                    child: OutlinedButton(
                      key: const ValueKey('timeline-editor-reset'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _overrides.isEmpty
                            ? inkSecondary
                            : accentPrimary,
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        side: BorderSide(
                          color: _overrides.isEmpty
                              ? borderColor
                              : accentPrimary,
                          width: tokens.borderWidth,
                        ),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontFamily: HiikoTokens.fontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _overrides.isEmpty ? null : _resetAll,
                      child: Text(
                        l10n.reset,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: HiikoButton(
                      key: const ValueKey('timeline-editor-save'),
                      primary: true,
                      disabled: !canBuild,
                      onPressed: canBuild ? _saveAndClose : null,
                      child: Flexible(
                        child: Text(
                          l10n.save,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Color _colorForSegmentKind(
  ActivitySegmentKind kind,
  OutdoorTokens tokens, {
  required bool isDark,
}) {
  switch (kind) {
    case ActivitySegmentKind.ascentHike:
    case ActivitySegmentKind.ascentSkinning:
      return tokens.isSunMode
          ? HiikoTokens.sunPrimary
          : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);
    case ActivitySegmentKind.descentRun:
      return HiikoTokens.cabinet;
    case ActivitySegmentKind.lift:
      return _kLiftTerracotta;
    case ActivitySegmentKind.pause:
      return (isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textMuted)
          .withValues(alpha: 0.50);
    case ActivitySegmentKind.vehicleDrive:
      return HiikoTokens.dangerText;
  }
}

IconData _iconForSegmentKind(ActivitySegmentKind kind) {
  switch (kind) {
    case ActivitySegmentKind.ascentHike:
    case ActivitySegmentKind.ascentSkinning:
      return Icons.hiking_rounded;
    case ActivitySegmentKind.descentRun:
      return Icons.downhill_skiing_rounded;
    case ActivitySegmentKind.lift:
      return Icons.tram_rounded;
    case ActivitySegmentKind.pause:
      return Icons.pause_circle_outline_rounded;
    case ActivitySegmentKind.vehicleDrive:
      return Icons.directions_car_filled_outlined;
  }
}

String _labelForSegmentKind(ActivitySegmentKind kind, AppLocalizations l10n) {
  switch (kind) {
    case ActivitySegmentKind.ascentHike:
    case ActivitySegmentKind.ascentSkinning:
      return l10n.timelineEditorSegHike;
    case ActivitySegmentKind.descentRun:
      return l10n.timelineEditorSegSkiRun;
    case ActivitySegmentKind.lift:
      return l10n.timelineEditorSegLift;
    case ActivitySegmentKind.pause:
      return l10n.timelineEditorSegPause;
    case ActivitySegmentKind.vehicleDrive:
      return l10n.timelineEditorSegVehicle;
  }
}

class _SegmentTimelineBar extends StatelessWidget {
  const _SegmentTimelineBar({
    super.key,
    required this.segments,
    required this.selectedSegmentId,
    required this.tokens,
    required this.isDark,
    required this.onTapSegment,
  });

  final List<EditableTimelineSegment> segments;
  final String? selectedSegmentId;
  final OutdoorTokens tokens;
  final bool isDark;
  final ValueChanged<String> onTapSegment;

  @override
  Widget build(BuildContext context) {
    if (segments.isEmpty) {
      return const SizedBox.shrink();
    }
    final borderColor = tokens.isSunMode
        ? HiikoTokens.ink
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final inkPrimary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);

    final useDurationWeight = segments.any((s) => s.duration.inSeconds > 0);
    final useDistanceWeight =
        !useDurationWeight && segments.any((s) => s.distanceM > 0);

    return Container(
      height: 20,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: borderColor,
          width: tokens.borderWidth,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Row(
          children: [
            for (final item in segments)
              Expanded(
                flex: math.max(
                  1,
                  useDurationWeight
                      ? item.duration.inSeconds
                      : (useDistanceWeight
                            ? item.distanceM.round()
                            : (item.endIndex - item.startIndex)),
                ),
                child: GestureDetector(
                  onTap: () => onTapSegment(item.id),
                  child: Container(
                    decoration: BoxDecoration(
                      color: item.isExcluded
                          ? borderColor.withValues(alpha: 0.45)
                          : _colorForSegmentKind(
                              item.kind,
                              tokens,
                              isDark: isDark,
                            ),
                      border: selectedSegmentId == item.id
                          ? Border.all(color: inkPrimary, width: 1.5)
                          : null,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MetricsSummaryStrip extends StatelessWidget {
  const _MetricsSummaryStrip({
    required this.metrics,
    required this.tokens,
    required this.isDark,
  });

  final TrackTimelineMetrics metrics;
  final OutdoorTokens tokens;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final pillSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage);
    final borderColor = tokens.isSunMode
        ? HiikoTokens.ink
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final inkPrimary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);

    final textStyle = HiikoTokens.numbers.merge(
      (Theme.of(context).textTheme.labelMedium ?? const TextStyle(fontSize: 12))
          .copyWith(
            fontFamily: HiikoTokens.fontFamily,
            fontWeight: FontWeight.w700,
            color: inkPrimary,
          ),
    );

    return Container(
      key: const ValueKey('timeline-editor-summary-strip'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: pillSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: borderColor,
          width: tokens.borderWidth,
        ),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Text(formatDistance(metrics.distanceM), style: textStyle),
          Text(formatElapsed(metrics.duration), style: textStyle),
          Text('+${metrics.elevationGainM.round()} m', style: textStyle),
          Text('-${metrics.elevationLossM.round()} m', style: textStyle),
        ],
      ),
    );
  }
}

class _SegmentTileCard extends StatelessWidget {
  const _SegmentTileCard({
    required this.item,
    required this.l10n,
    required this.tokens,
    required this.theme,
    required this.isDark,
    required this.isSelected,
    required this.isSplitting,
    required this.pendingSplitIndex,
    required this.canSplit,
    required this.canRemove,
    required this.prefersSkinningKind,
    required this.points,
    required this.onStartSplit,
    required this.onSplitChanged,
    required this.onConfirmSplit,
    required this.onCancelSplit,
    required this.onReclassify,
    required this.onRemove,
    required this.onRestore,
  });

  final EditableTimelineSegment item;
  final AppLocalizations l10n;
  final OutdoorTokens tokens;
  final ThemeData theme;
  final bool isDark;
  final bool isSelected;
  final bool isSplitting;
  final int? pendingSplitIndex;
  final bool canSplit;
  final bool canRemove;
  final bool prefersSkinningKind;
  final List<TimedNavTrackPoint> points;
  final VoidCallback onStartSplit;
  final ValueChanged<int> onSplitChanged;
  final VoidCallback onConfirmSplit;
  final VoidCallback onCancelSplit;
  final ValueChanged<ActivitySegmentKind> onReclassify;
  final VoidCallback onRemove;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final seg = item.segment;
    final cardSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurface : HiikoTokens.surface);
    final excludedSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkBackground : HiikoTokens.sage);
    final pillSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage);
    final borderColor = tokens.isSunMode
        ? HiikoTokens.ink
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final inkPrimary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);
    final inkSecondary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textSecondary);
    final accentPrimary = tokens.isSunMode
        ? HiikoTokens.sunPrimary
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);
    final dangerColor = isDark
        ? HiikoTokens.darkDangerText
        : HiikoTokens.dangerText;

    final kindColor = _colorForSegmentKind(seg.kind, tokens, isDark: isDark);
    final kindLabel = _labelForSegmentKind(seg.kind, l10n);
    final hikeTargetKind =
        prefersSkinningKind || seg.kind == ActivitySegmentKind.ascentSkinning
        ? ActivitySegmentKind.ascentSkinning
        : ActivitySegmentKind.ascentHike;

    final reclassifyChoices = <ActivitySegmentKind>[
      hikeTargetKind,
      ActivitySegmentKind.descentRun,
      ActivitySegmentKind.lift,
      ActivitySegmentKind.pause,
      ActivitySegmentKind.vehicleDrive,
    ];

    final metricStyle = HiikoTokens.numbers.merge(
      (theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12)).copyWith(
        fontFamily: HiikoTokens.fontFamily,
        color: item.isExcluded
            ? inkSecondary.withValues(alpha: 0.65)
            : inkSecondary,
        fontWeight: FontWeight.w500,
      ),
    );

    final compactActionStyle = OutlinedButton.styleFrom(
      foregroundColor: inkPrimary,
      minimumSize: const Size(0, 34),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      side: BorderSide(color: borderColor, width: tokens.borderWidth),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      textStyle: const TextStyle(
        fontFamily: HiikoTokens.fontFamily,
        fontWeight: FontWeight.w600,
      ),
    );

    return Container(
      key: ValueKey('timeline-editor-segment-${seg.id}'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: item.isExcluded ? excludedSurface : cardSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected ? kindColor : borderColor,
          width: isSelected ? 1.5 : tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: item.isExcluded
                      ? inkSecondary.withValues(alpha: 0.4)
                      : kindColor,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                _iconForSegmentKind(seg.kind),
                size: 16,
                color: item.isExcluded ? inkSecondary : kindColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  kindLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w700,
                    color: item.isExcluded ? inkSecondary : inkPrimary,
                    decoration: item.isExcluded
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 2,
            children: [
              if (seg.duration > Duration.zero)
                Text(formatElapsed(seg.duration), style: metricStyle),
              Text(formatDistance(seg.distanceM), style: metricStyle),
              Text('+${seg.elevationGainM.round()} m', style: metricStyle),
              Text('-${seg.elevationLossM.round()} m', style: metricStyle),
            ],
          ),
          const SizedBox(height: 8),
          if (item.isExcluded)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: ValueKey('timeline-editor-restore-${seg.id}'),
                onPressed: onRestore,
                icon: const Icon(Icons.restore_rounded, size: 16),
                label: Text(l10n.reset),
                style: TextButton.styleFrom(
                  foregroundColor: accentPrimary,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: const TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (canSplit)
                  OutlinedButton.icon(
                    key: ValueKey('timeline-editor-split-${seg.id}'),
                    onPressed: isSplitting ? onCancelSplit : onStartSplit,
                    icon: const Icon(Icons.call_split_rounded, size: 15),
                    label: Text(
                      l10n.timelineEditorSplitAction,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: compactActionStyle,
                  ),
                PopupMenuButton<ActivitySegmentKind>(
                  key: ValueKey('timeline-editor-reclassify-${seg.id}'),
                  onSelected: onReclassify,
                  itemBuilder: (_) => [
                    for (final kind in reclassifyChoices)
                      PopupMenuItem<ActivitySegmentKind>(
                        value: kind,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _iconForSegmentKind(kind),
                              size: 16,
                              color: _colorForSegmentKind(
                                kind,
                                tokens,
                                isDark: isDark,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _labelForSegmentKind(kind, l10n),
                                style: const TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  child: IgnorePointer(
                    child: OutlinedButton.icon(
                      onPressed: () {},
                      icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                      label: Text(
                        l10n.timelineEditorReclassifyAction,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: compactActionStyle,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  key: ValueKey('timeline-editor-remove-${seg.id}'),
                  onPressed: canRemove ? onRemove : null,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 15,
                    color: canRemove ? dangerColor : null,
                  ),
                  label: Text(
                    l10n.timelineEditorRemoveSegment,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: canRemove ? TextStyle(color: dangerColor) : null,
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: canRemove ? dangerColor : inkSecondary,
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    side: BorderSide(
                      color: canRemove
                          ? dangerColor.withValues(alpha: 0.45)
                          : borderColor,
                      width: tokens.borderWidth,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    textStyle: const TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          if (isSplitting && !item.isExcluded && canSplit) ...[
            const SizedBox(height: 8),
            Builder(
              builder: (context) {
                final minIdx = seg.startIndex + 1;
                final maxIdx = seg.endIndex - 1;
                final currentSplit =
                    (pendingSplitIndex ??
                            ((seg.startIndex + seg.endIndex) ~/ 2))
                        .clamp(minIdx, maxIdx);
                final splitDistM = currentSplit < points.length
                    ? math.max(
                        0.0,
                        points[currentSplit].distanceM - seg.startDistanceM,
                      )
                    : 0.0;
                return Container(
                  key: ValueKey('timeline-editor-split-controls-${seg.id}'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: pillSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: borderColor,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${l10n.timelineEditorSplitAction}: ${formatDistance(splitDistM)}',
                        style: HiikoTokens.numbers.merge(
                          (theme.textTheme.labelMedium ??
                                  const TextStyle(fontSize: 12))
                              .copyWith(
                                fontFamily: HiikoTokens.fontFamily,
                                fontWeight: FontWeight.w600,
                                color: inkPrimary,
                              ),
                        ),
                      ),
                      if (maxIdx > minIdx)
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: accentPrimary,
                            inactiveTrackColor: borderColor,
                            thumbColor: accentPrimary,
                          ),
                          child: Slider(
                            key: ValueKey(
                              'timeline-editor-split-slider-${seg.id}',
                            ),
                            min: minIdx.toDouble(),
                            max: maxIdx.toDouble(),
                            divisions: maxIdx - minIdx,
                            value: currentSplit.toDouble(),
                            onChanged: (v) => onSplitChanged(v.round()),
                          ),
                        ),
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          TextButton(
                            onPressed: onCancelSplit,
                            style: TextButton.styleFrom(
                              foregroundColor: inkSecondary,
                              textStyle: const TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            child: Text(l10n.cancel),
                          ),
                          FilledButton.tonal(
                            key: ValueKey(
                              'timeline-editor-split-confirm-${seg.id}',
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: isDark
                                  ? HiikoTokens.darkSurfaceElevated
                                  : HiikoTokens.mint,
                              foregroundColor: accentPrimary,
                              minimumSize: const Size(0, 38),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onPressed: onConfirmSplit,
                            child: Text(l10n.apply),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
