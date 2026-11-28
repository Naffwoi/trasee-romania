import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/map/track_replay_engine.dart';

/// Terracotta accent for ski-lift timeline segments (hue ~21.6°, outside the
/// forbidden 35°–60° yellow/gold band).
const Color _kLiftTerracotta = Color(0xFFD98B5F);

/// Interactive bottom player sheet driving a [TrackReplayEngine] (`K3-2`).
///
/// Supports play/pause with `1x`/`2x`/`4x` speed multipliers, a segment-colored
/// scrubbable timeline bar + slider, telemetry readout (`eleM`, `speedKmh`,
/// `gradePct`, peak speed), heatmap color-mode switching (speed vs slope),
/// and pause/lift skip toggling with optional Riverpod persistence.
class TrackReplayPlayerSheet extends StatefulWidget {
  const TrackReplayPlayerSheet({
    super.key,
    required this.engine,
    this.onSkipLiftsChanged,
    this.onClose,
    this.topSpeedKmh,
  });

  final TrackReplayEngine engine;
  final ValueChanged<bool>? onSkipLiftsChanged;
  final VoidCallback? onClose;
  final double? topSpeedKmh;

  @override
  State<TrackReplayPlayerSheet> createState() => _TrackReplayPlayerSheetState();
}

class _TrackReplayPlayerSheetState extends State<TrackReplayPlayerSheet>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastTickElapsed = Duration.zero;
  bool _isPlaying = false;
  late double _peakSpeedKmh;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    widget.engine.addListener(_onEngineChanged);
    _peakSpeedKmh = _resolvePeakSpeedKmh();
  }

  @override
  void didUpdateWidget(covariant TrackReplayPlayerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.engine, widget.engine)) {
      oldWidget.engine.removeListener(_onEngineChanged);
      _stopPlayback(notify: false);
      widget.engine.addListener(_onEngineChanged);
      _peakSpeedKmh = _resolvePeakSpeedKmh();
    } else if (oldWidget.topSpeedKmh != widget.topSpeedKmh) {
      _peakSpeedKmh = _resolvePeakSpeedKmh();
    }
  }

  @override
  void dispose() {
    widget.engine.removeListener(_onEngineChanged);
    _ticker.dispose();
    super.dispose();
  }

  void _onEngineChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onTick(Duration elapsed) {
    final dt = elapsed - _lastTickElapsed;
    _lastTickElapsed = elapsed;
    if (!_isPlaying || dt <= Duration.zero) return;
    widget.engine.advance(dt);
    if (widget.engine.progress >= 1.0) {
      _stopPlayback();
    }
  }

  void _startPlayback() {
    if (_isPlaying) return;
    if (widget.engine.progress >= 1.0) {
      widget.engine.reset();
    }
    _lastTickElapsed = Duration.zero;
    setState(() => _isPlaying = true);
    _ticker.start();
  }

  void _stopPlayback({bool notify = true}) {
    if (_ticker.isActive) {
      _ticker.stop();
    }
    _lastTickElapsed = Duration.zero;
    if (notify && mounted && _isPlaying) {
      setState(() => _isPlaying = false);
    } else {
      _isPlaying = false;
    }
  }

  void _togglePlayPause() {
    if (_isPlaying) {
      _stopPlayback();
    } else {
      _startPlayback();
    }
  }

  void _handleClose() {
    _stopPlayback();
    widget.onClose?.call();
  }

  void _handleSkipLiftsChanged(bool next) {
    widget.engine.skipLiftsAndPauses = next;
    widget.onSkipLiftsChanged?.call(next);
    final container = _maybeContainerOf(context);
    if (container != null) {
      unawaited(
        container
            .read(smartOutdoorPrefsProvider.notifier)
            .setReplaySkipPausesAndLifts(next),
      );
    }
  }

  double _resolvePeakSpeedKmh() {
    final explicit = widget.topSpeedKmh;
    if (explicit != null && explicit.isFinite && explicit >= 0) {
      return explicit;
    }
    return _computePeakSpeedKmh(widget.engine);
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark && !tokens.isSunMode;

    final sheetSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurface : HiikoTokens.surface);
    final pillSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage);
    final selectedChipBg = tokens.isSunMode
        ? HiikoTokens.mint
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint);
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
    final onAccentPrimary = tokens.isSunMode
        ? Colors.white
        : (isDark ? HiikoTokens.darkOnPrimary : Colors.white);
    final cabinetAccent = tokens.isSunMode
        ? HiikoTokens.sunPrimary
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.cabinet);

    final sample = widget.engine.activePoint;
    final peakKmh = math.max(_peakSpeedKmh, sample?.speedKmh ?? 0.0);

    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode;
    final eleText = sample != null ? formatElevation(sample.eleM) : '-';
    final speedText = sample != null
        ? '${formatDecimal(sample.speedKmh, maxDecimals: 1, fixedDecimals: true, locale: localeCode)} km/h'
        : '-';
    final gradeText = sample != null
        ? '${sample.gradePct >= 0 ? '+' : ''}${formatDecimal(sample.gradePct, maxDecimals: 1, fixedDecimals: true, locale: localeCode)}%'
        : '-';
    final topSpeedText = l10n.replayTopSpeedLabel(
      formatDecimal(
        peakKmh,
        maxDecimals: 1,
        fixedDecimals: true,
        locale: localeCode,
      ),
    );

    final metricStyle = HiikoTokens.numbers.merge(
      (theme.textTheme.labelMedium ?? const TextStyle(fontSize: 12)).copyWith(
        fontFamily: HiikoTokens.fontFamily,
        fontWeight: FontWeight.w700,
        color: inkPrimary,
      ),
    );

    return Material(
      key: const ValueKey('track-replay-player-sheet'),
      color: sheetSurface,
      elevation: 6,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: borderColor,
                width: tokens.borderWidth,
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.route_rounded,
                      size: 18,
                      color: accentPrimary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.replayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          fontWeight: FontWeight.w700,
                          color: inkPrimary,
                        ),
                      ),
                    ),
                    if (widget.onClose != null)
                      IconButton(
                        key: const ValueKey('track-replay-close'),
                        tooltip: l10n.close,
                        color: inkSecondary,
                        visualDensity: VisualDensity.compact,
                        onPressed: _handleClose,
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: pillSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: borderColor,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _MetricItem(
                        icon: Icons.terrain_rounded,
                        label: eleText,
                        style: metricStyle,
                        iconColor: inkSecondary,
                      ),
                      _MetricItem(
                        icon: Icons.speed_rounded,
                        label: speedText,
                        style: metricStyle,
                        iconColor: accentPrimary,
                      ),
                      _MetricItem(
                        icon: (sample?.gradePct ?? 0) < 0
                            ? Icons.trending_down_rounded
                            : Icons.trending_up_rounded,
                        label: gradeText,
                        style: metricStyle,
                        iconColor: cabinetAccent,
                      ),
                      Text(
                        topSpeedText,
                        style: metricStyle.copyWith(color: inkSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (widget.engine.segments.isNotEmpty) ...[
                  TimelineMovementStrip(
                    key: const ValueKey('track-replay-timeline-strip'),
                    segments: widget.engine.segments,
                    skipLiftsAndPauses: widget.engine.skipLiftsAndPauses,
                    progress: widget.engine.progress,
                    tokens: tokens,
                    onSeek: widget.engine.seek,
                  ),
                  const SizedBox(height: 2),
                ],
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 7,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14,
                    ),
                    activeTrackColor: accentPrimary,
                    inactiveTrackColor: borderColor,
                    thumbColor: accentPrimary,
                    overlayColor: accentPrimary.withValues(alpha: 0.14),
                  ),
                  child: Slider(
                    key: const ValueKey('track-replay-slider'),
                    value: widget.engine.progress.clamp(0.0, 1.0),
                    onChanged: widget.engine.seek,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('track-replay-play-pause'),
                      style: FilledButton.styleFrom(
                        backgroundColor: accentPrimary,
                        foregroundColor: onAccentPrimary,
                        minimumSize: const Size(0, 38),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        textStyle: const TextStyle(
                          fontFamily: HiikoTokens.fontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: widget.engine.points.isEmpty
                          ? null
                          : _togglePlayPause,
                      icon: Icon(
                        _isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 18,
                      ),
                      label: Text(
                        _isPlaying
                            ? l10n.replayPauseAction
                            : l10n.replayPlayAction,
                      ),
                    ),
                    for (final speed in const [1.0, 2.0, 4.0])
                      _SpeedChip(
                        speed: speed,
                        selected:
                            (widget.engine.playbackSpeed - speed).abs() < 0.01,
                        label: l10n.replaySpeedMultiplier(
                          speed.toInt().toString(),
                        ),
                        backgroundColor: pillSurface,
                        selectedColor: selectedChipBg,
                        borderColor: borderColor,
                        accentColor: accentPrimary,
                        inkPrimary: inkPrimary,
                        borderWidth: tokens.borderWidth,
                        onSelected: () => widget.engine.playbackSpeed = speed,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('track-replay-color-speed'),
                      showCheckmark: false,
                      label: Text(l10n.replayColorBySpeed),
                      selected:
                          widget.engine.colorMode ==
                          ReplayHeatmapColorMode.speed,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: pillSurface,
                      selectedColor: selectedChipBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      labelStyle: theme.textTheme.labelMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w600,
                        color:
                            widget.engine.colorMode ==
                                ReplayHeatmapColorMode.speed
                            ? accentPrimary
                            : inkPrimary,
                      ),
                      side: BorderSide(
                        color:
                            widget.engine.colorMode ==
                                ReplayHeatmapColorMode.speed
                            ? accentPrimary
                            : borderColor,
                        width: tokens.borderWidth,
                      ),
                      onSelected: (_) {
                        widget.engine.colorMode = ReplayHeatmapColorMode.speed;
                      },
                    ),
                    ChoiceChip(
                      key: const ValueKey('track-replay-color-slope'),
                      showCheckmark: false,
                      label: Text(l10n.replayColorBySlope),
                      selected:
                          widget.engine.colorMode ==
                          ReplayHeatmapColorMode.slope,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: pillSurface,
                      selectedColor: selectedChipBg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      labelStyle: theme.textTheme.labelMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w600,
                        color:
                            widget.engine.colorMode ==
                                ReplayHeatmapColorMode.slope
                            ? accentPrimary
                            : inkPrimary,
                      ),
                      side: BorderSide(
                        color:
                            widget.engine.colorMode ==
                                ReplayHeatmapColorMode.slope
                            ? accentPrimary
                            : borderColor,
                        width: tokens.borderWidth,
                      ),
                      onSelected: (_) {
                        widget.engine.colorMode = ReplayHeatmapColorMode.slope;
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _handleSkipLiftsChanged(
                    !widget.engine.skipLiftsAndPauses,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.replaySkipLiftsAndPauses,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontFamily: HiikoTokens.fontFamily,
                              color: inkPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch.adaptive(
                          key: const ValueKey('track-replay-skip-switch'),
                          value: widget.engine.skipLiftsAndPauses,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          activeTrackColor: accentPrimary,
                          onChanged: _handleSkipLiftsChanged,
                        ),
                      ],
                    ),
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

/// Scrubbable segmented timeline bar colored by [ActivitySegmentKind]
/// (`ascent`, `descentRun`, `lift`, `pause`, `vehicleDrive`) (`K3-2`).
class TimelineMovementStrip extends StatelessWidget {
  const TimelineMovementStrip({
    super.key,
    required this.segments,
    required this.skipLiftsAndPauses,
    required this.progress,
    required this.tokens,
    required this.onSeek,
  });

  final List<ClassifiedActivitySegment> segments;
  final bool skipLiftsAndPauses;
  final double progress;
  final OutdoorTokens tokens;
  final ValueChanged<double> onSeek;

  List<ClassifiedActivitySegment> get _visibleSegments {
    if (!skipLiftsAndPauses) return segments;
    final active = segments.where((s) => s.kind.isActive).toList();
    return active.isNotEmpty ? active : segments;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleSegments;
    if (visible.isEmpty) return const SizedBox.shrink();

    final isDark =
        Theme.of(context).brightness == Brightness.dark && !tokens.isSunMode;
    final borderColor = tokens.isSunMode
        ? HiikoTokens.ink
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final cursorColor = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);

    final useDistanceWeight = visible.any((s) => s.distanceM > 0);
    final useDurationWeight =
        !useDistanceWeight && visible.any((s) => s.duration.inSeconds > 0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        void seekAt(double dx) {
          if (width <= 0) return;
          onSeek((dx / width).clamp(0.0, 1.0));
        }

        final clampedProgress = progress.clamp(0.0, 1.0);
        final cursorLeft = width.isFinite && width > 4
            ? (clampedProgress * (width - 3)).clamp(0.0, width - 3)
            : 0.0;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => seekAt(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx),
          child: SizedBox(
            height: 12,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: borderColor,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: Row(
                        children: [
                          for (final seg in visible)
                            Expanded(
                              flex: math.max(
                                1,
                                useDistanceWeight
                                    ? seg.distanceM.round()
                                    : (useDurationWeight
                                          ? seg.duration.inSeconds
                                          : (seg.endIndex - seg.startIndex)),
                              ),
                              child: ColoredBox(
                                color: _colorForSegmentKind(
                                  seg.kind,
                                  tokens,
                                  isDark: isDark,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: cursorLeft,
                  top: -2,
                  bottom: -2,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: cursorColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SpeedChip extends StatelessWidget {
  const _SpeedChip({
    required this.speed,
    required this.selected,
    required this.label,
    required this.backgroundColor,
    required this.selectedColor,
    required this.borderColor,
    required this.accentColor,
    required this.inkPrimary,
    required this.borderWidth,
    required this.onSelected,
  });

  final double speed;
  final bool selected;
  final String label;
  final Color backgroundColor;
  final Color selectedColor;
  final Color borderColor;
  final Color accentColor;
  final Color inkPrimary;
  final double borderWidth;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      key: ValueKey('track-replay-speed-${speed.toInt()}'),
      showCheckmark: false,
      label: Text(label),
      selected: selected,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: backgroundColor,
      selectedColor: selectedColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
      ),
      labelStyle: HiikoTokens.numbers.merge(
        (Theme.of(context).textTheme.labelMedium ??
                const TextStyle(fontSize: 12))
            .copyWith(
              fontFamily: HiikoTokens.fontFamily,
              fontWeight: FontWeight.w700,
              color: selected ? accentColor : inkPrimary,
            ),
      ),
      side: BorderSide(
        color: selected ? accentColor : borderColor,
        width: borderWidth,
      ),
      onSelected: (_) => onSelected(),
    );
  }
}

class _MetricItem extends StatelessWidget {
  const _MetricItem({
    required this.icon,
    required this.label,
    required this.style,
    required this.iconColor,
  });

  final IconData icon;
  final String label;
  final TextStyle style;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: iconColor),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ],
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

double _computePeakSpeedKmh(TrackReplayEngine engine) {
  var maxKmh = engine.activePoint?.speedKmh ?? 0.0;
  for (final seg in engine.segments) {
    if (seg.kind == ActivitySegmentKind.vehicleDrive) continue;
    final segKmh = seg.maxSpeedMps * 3.6;
    if (segKmh.isFinite && segKmh > maxKmh) {
      maxKmh = segKmh;
    }
  }
  final pts = engine.points;
  for (var i = 1; i < pts.length; i++) {
    final a = pts[i - 1];
    final b = pts[i];
    final tA = a.time;
    final tB = b.time;
    if (tA == null || tB == null) continue;
    final dtSec = tB.difference(tA).inMicroseconds / 1e6;
    if (dtSec <= 0) continue;
    final d = haversineMeters(a.lat, a.lon, b.lat, b.lon);
    if (!d.isFinite) continue;
    final kmh = (d / dtSec) * 3.6;
    if (kmh.isFinite &&
        kmh <= ActivitySegmentClassifier.kMaxPlausibleSpeedMps * 3.6 &&
        kmh > maxKmh) {
      maxKmh = kmh;
    }
  }
  return maxKmh;
}

ProviderContainer? _maybeContainerOf(BuildContext context) {
  try {
    return ProviderScope.containerOf(context, listen: false);
  } on StateError {
    return null;
  }
}
