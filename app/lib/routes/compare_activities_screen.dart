import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/journal/tug_of_war_stat_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart'
    show ActivitySegmentSummary;
import 'package:hiiko/util/journal/activity_compare_engine.dart';

/// Optional seed passed via `GoRoute.extra` to pre-select activities for
/// comparison (`K3-3`).
@immutable
class CompareActivitiesSeed {
  const CompareActivitiesSeed({
    this.initialActivityA,
    this.initialActivityB,
    this.segmentSummaryA,
    this.segmentSummaryB,
  });

  final HikeSummary? initialActivityA;
  final HikeSummary? initialActivityB;
  final ActivitySegmentSummary? segmentSummaryA;
  final ActivitySegmentSummary? segmentSummaryB;
}

String _safeUnit(WidgetRef ref) {
  try {
    return ref.watch(unitProvider);
  } catch (_) {
    return 'metric';
  }
}

/// Side-by-side comparison screen for two recorded hikes or ski-touring
/// activities (`K3-3`).
class CompareActivitiesScreen extends ConsumerStatefulWidget {
  const CompareActivitiesScreen({super.key, this.seed});

  final CompareActivitiesSeed? seed;

  @override
  ConsumerState<CompareActivitiesScreen> createState() =>
      _CompareActivitiesScreenState();
}

class _CompareActivitiesScreenState
    extends ConsumerState<CompareActivitiesScreen> {
  String? _selectedKeyA;
  String? _selectedKeyB;

  @override
  void initState() {
    super.initState();
    _selectedKeyA = widget.seed?.initialActivityA?.key;
    _selectedKeyB = widget.seed?.initialActivityB?.key;
  }

  List<HikeSummary> _mergeOptions(List<HikeSummary> loaded) {
    final byKey = <String, HikeSummary>{};
    final seedA = widget.seed?.initialActivityA;
    final seedB = widget.seed?.initialActivityB;
    if (seedA != null) byKey[seedA.key] = seedA;
    if (seedB != null) byKey[seedB.key] = seedB;
    for (final hike in loaded) {
      byKey.putIfAbsent(hike.key, () => hike);
    }
    return byKey.values.toList(growable: false);
  }

  HikeSummary? _resolveA(List<HikeSummary> options) {
    if (options.isEmpty) return null;
    final key = _selectedKeyA;
    if (key != null) {
      for (final h in options) {
        if (h.key == key) return h;
      }
    }
    return options.first;
  }

  HikeSummary? _resolveB(List<HikeSummary> options, HikeSummary? activityA) {
    if (options.isEmpty) return null;
    final key = _selectedKeyB;
    if (key != null) {
      for (final h in options) {
        if (h.key == key) return h;
      }
    }
    if (options.length < 2) return null;
    for (final h in options) {
      if (h.key != activityA?.key) return h;
    }
    return options[1];
  }

  ActivitySegmentSummary? _segmentFor(HikeSummary hike) {
    if (hike.key == widget.seed?.initialActivityA?.key) {
      return widget.seed?.segmentSummaryA;
    }
    if (hike.key == widget.seed?.initialActivityB?.key) {
      return widget.seed?.segmentSummaryB;
    }
    return null;
  }

  Future<void> _pickActivity({
    required bool isSlotA,
    required List<HikeSummary> options,
    required String? currentKey,
    required String unit,
    required String localeTag,
  }) async {
    if (options.isEmpty) return;
    final l10n = AppLocalizations.of(context)!;
    final picked = await showModalBottomSheet<HikeSummary>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetCtx) {
        final tokens = OutdoorTokens.of(sheetCtx);
        final theme = Theme.of(sheetCtx);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetCtx).size.height * 0.65,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(
                    isSlotA
                        ? l10n.comparePickActivityA
                        : l10n.comparePickActivityB,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: options.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      color: tokens.hairlineBorder.withValues(alpha: 0.4),
                    ),
                    itemBuilder: (_, index) {
                      final hike = options[index];
                      final selected = hike.key == currentKey;
                      final dateStr = dateFormatYMMMd(
                        localeTag,
                      ).format(hike.date);
                      final distStr = formatDistance(
                        hike.distanceM,
                        unit: unit,
                      );
                      final gainStr =
                          '+${formatElevation(hike.elevationGainM, unit: unit)}';
                      return ListTile(
                        selected: selected,
                        title: Text(
                          hike.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        subtitle: Text(
                          '$dateStr · $distStr · $gainStr',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HiikoTokens.numbers.copyWith(
                            fontSize: 12,
                            color: tokens.inkSecondary,
                          ),
                        ),
                        trailing: selected
                            ? Icon(
                                Icons.check_circle_rounded,
                                color: tokens.actionPrimary,
                              )
                            : null,
                        onTap: () => Navigator.of(sheetCtx).pop(hike),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || picked == null) return;
    setState(() {
      if (isSlotA) {
        _selectedKeyA = picked.key;
      } else {
        _selectedKeyB = picked.key;
      }
    });
  }

  void _swapActivities(HikeSummary? activityA, HikeSummary? activityB) {
    if (activityA == null || activityB == null) return;
    setState(() {
      _selectedKeyA = activityB.key;
      _selectedKeyB = activityA.key;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final unit = _safeUnit(ref);
    final localeTag = Localizations.localeOf(context).toLanguageTag();

    final hikesAsync = ref.watch(myHikesProvider);
    final options = _mergeOptions(hikesAsync.value ?? const <HikeSummary>[]);
    final isLoading =
        hikesAsync.isLoading && !hikesAsync.hasValue && options.isEmpty;

    final activityA = _resolveA(options);
    final activityB = _resolveB(options, activityA);

    final colorA = tokens.actionPrimary;
    final colorB = tokens.statusWarning;

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: HiikoPageHeader(
        backgroundColor: tokens.canvas,
        leading: HiikoHeaderIconButton(
          key: const ValueKey('compare-back-button'),
          tooltip: l10n.trail_action_back,
          icon: Icons.arrow_back_rounded,
          onPressed: () {
            final router = GoRouter.maybeOf(context);
            if (router != null && router.canPop()) {
              router.pop();
            } else if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              router?.go('/journal');
            }
          },
        ),
        titleText: l10n.compareTitle,
      ),
      body: isLoading
          ? Center(
              child: CircularProgressIndicator(color: tokens.actionPrimary),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                _PickerRow(
                  activityA: activityA,
                  activityB: activityB,
                  colorA: colorA,
                  colorB: colorB,
                  unit: unit,
                  localeTag: localeTag,
                  hasOptions: options.isNotEmpty,
                  onPickA: () => _pickActivity(
                    isSlotA: true,
                    options: options,
                    currentKey: activityA?.key,
                    unit: unit,
                    localeTag: localeTag,
                  ),
                  onPickB: () => _pickActivity(
                    isSlotA: false,
                    options: options,
                    currentKey: activityB?.key,
                    unit: unit,
                    localeTag: localeTag,
                  ),
                  onSwap: activityA != null && activityB != null
                      ? () => _swapActivities(activityA, activityB)
                      : null,
                ),
                const SizedBox(height: 16),
                if (activityA != null && activityB != null)
                  _ComparisonBody(
                    activityA: activityA,
                    activityB: activityB,
                    comparison: ActivityCompareEngine.compare(
                      activityA,
                      activityB,
                      segmentSummaryA: _segmentFor(activityA),
                      segmentSummaryB: _segmentFor(activityB),
                    ),
                    colorA: colorA,
                    colorB: colorB,
                    unit: unit,
                  )
                else
                  _CompareSurfaceCard(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        options.isEmpty
                            ? l10n.journal_empty
                            : l10n.comparePickActivityB,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.activityA,
    required this.activityB,
    required this.colorA,
    required this.colorB,
    required this.unit,
    required this.localeTag,
    required this.hasOptions,
    required this.onPickA,
    required this.onPickB,
    required this.onSwap,
  });

  final HikeSummary? activityA;
  final HikeSummary? activityB;
  final Color colorA;
  final Color colorB;
  final String unit;
  final String localeTag;
  final bool hasOptions;
  final VoidCallback onPickA;
  final VoidCallback onPickB;
  final VoidCallback? onSwap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        Expanded(
          child: _ActivitySlotCard(
            slotKey: const ValueKey('compare-pick-a'),
            badge: 'A',
            prompt: l10n.comparePickActivityA,
            activity: activityA,
            accentColor: colorA,
            unit: unit,
            localeTag: localeTag,
            onTap: hasOptions ? onPickA : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Center(
            child: IconButton(
              key: const ValueKey('compare-swap-button'),
              tooltip: l10n.reverse_direction,
              onPressed: onSwap,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              icon: Icon(
                Icons.swap_horiz_rounded,
                size: 20,
                color: onSwap != null
                    ? tokens.inkPrimary
                    : tokens.inkSecondary.withValues(alpha: 0.4),
              ),
            ),
          ),
        ),
        Expanded(
          child: _ActivitySlotCard(
            slotKey: const ValueKey('compare-pick-b'),
            badge: 'B',
            prompt: l10n.comparePickActivityB,
            activity: activityB,
            accentColor: colorB,
            unit: unit,
            localeTag: localeTag,
            onTap: hasOptions ? onPickB : null,
          ),
        ),
        ],
      ),
    );
  }
}

class _ActivitySlotCard extends StatelessWidget {
  const _ActivitySlotCard({
    required this.slotKey,
    required this.badge,
    required this.prompt,
    required this.activity,
    required this.accentColor,
    required this.unit,
    required this.localeTag,
    required this.onTap,
  });

  final Key slotKey;
  final String badge;
  final String prompt;
  final HikeSummary? activity;
  final Color accentColor;
  final String unit;
  final String localeTag;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final item = activity;

    return Semantics(
      button: onTap != null,
      label: item != null ? '$badge: ${item.name}' : prompt,
      child: Material(
        key: slotKey,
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
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 18,
                      height: 18,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: accentColor,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (onTap != null)
                      Icon(
                        Icons.expand_more_rounded,
                        size: 16,
                        color: tokens.inkSecondary,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  item?.name ?? prompt,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    color: item != null ? tokens.inkPrimary : tokens.inkSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (item != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${formatDistance(item.distanceM, unit: unit)} · ${dateFormatYMMMd(localeTag).format(item.date)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HiikoTokens.numbers.copyWith(
                      fontSize: 11,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ComparisonBody extends StatelessWidget {
  const _ComparisonBody({
    required this.activityA,
    required this.activityB,
    required this.comparison,
    required this.colorA,
    required this.colorB,
    required this.unit,
  });

  final HikeSummary activityA;
  final HikeSummary activityB;
  final ActivityComparisonResult comparison;
  final Color colorA;
  final Color colorB;
  final String unit;

  String _formatSpeed(double kmh, {String? locale}) {
    if (unit == 'imperial') {
      return '${formatDecimal(kmh * 0.621371, maxDecimals: 1, fixedDecimals: true, locale: locale ?? 'en')} mph';
    }
    return '${formatDecimal(kmh, maxDecimals: 1, fixedDecimals: true, locale: locale)} km/h';
  }

  String? _leadBadge({
    required AppLocalizations l10n,
    required double delta,
    required double threshold,
    required String Function(double absDelta) formatAbs,
  }) {
    if (!delta.isFinite || delta.abs() < threshold) return null;
    final leader = delta > 0 ? 'A' : 'B';
    return l10n.compareDeltaFaster('$leader +${formatAbs(delta.abs())}');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CompareSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TugOfWarStatBar(
                metricLabel: l10n.compareDistanceMetric,
                valueALabel: formatDistance(comparison.distanceAM, unit: unit),
                valueBLabel: formatDistance(comparison.distanceBM, unit: unit),
                valueA: comparison.distanceAM,
                valueB: comparison.distanceBM,
                deltaBadge: _leadBadge(
                  l10n: l10n,
                  delta: comparison.distanceDeltaM,
                  threshold: 1.0,
                  formatAbs: (abs) => formatDistance(abs, unit: unit),
                ),
                colorA: colorA,
                colorB: colorB,
              ),
              const SizedBox(height: 14),
              TugOfWarStatBar(
                metricLabel: l10n.compareVerticalGainMetric,
                valueALabel: '+${formatElevation(comparison.gainAM, unit: unit)}',
                valueBLabel: '+${formatElevation(comparison.gainBM, unit: unit)}',
                valueA: comparison.gainAM,
                valueB: comparison.gainBM,
                deltaBadge: _leadBadge(
                  l10n: l10n,
                  delta: comparison.gainDeltaM,
                  threshold: 1.0,
                  formatAbs: (abs) => formatElevation(abs, unit: unit),
                ),
                colorA: colorA,
                colorB: colorB,
              ),
              const SizedBox(height: 14),
              TugOfWarStatBar(
                metricLabel: l10n.compareVerticalLossMetric,
                valueALabel: '-${formatElevation(comparison.lossAM, unit: unit)}',
                valueBLabel: '-${formatElevation(comparison.lossBM, unit: unit)}',
                valueA: comparison.lossAM,
                valueB: comparison.lossBM,
                deltaBadge: _leadBadge(
                  l10n: l10n,
                  delta: comparison.lossDeltaM,
                  threshold: 1.0,
                  formatAbs: (abs) => formatElevation(abs, unit: unit),
                ),
                colorA: colorA,
                colorB: colorB,
              ),
              const SizedBox(height: 14),
              TugOfWarStatBar(
                metricLabel: l10n.compareTopSpeedMetric,
                valueALabel: _formatSpeed(
                  comparison.topSpeedAKmh,
                  locale: localeCode,
                ),
                valueBLabel: _formatSpeed(
                  comparison.topSpeedBKmh,
                  locale: localeCode,
                ),
                valueA: comparison.topSpeedAKmh,
                valueB: comparison.topSpeedBKmh,
                deltaBadge: _leadBadge(
                  l10n: l10n,
                  delta: comparison.topSpeedDeltaKmh,
                  threshold: 0.1,
                  formatAbs: (abs) => _formatSpeed(abs, locale: localeCode),
                ),
                colorA: colorA,
                colorB: colorB,
              ),
              const SizedBox(height: 14),
              TugOfWarStatBar(
                metricLabel: l10n.compareActiveTimeMetric,
                valueALabel: formatElapsed(comparison.activeDurationA),
                valueBLabel: formatElapsed(comparison.activeDurationB),
                valueA: comparison.activeDurationA.inSeconds.toDouble(),
                valueB: comparison.activeDurationB.inSeconds.toDouble(),
                deltaBadge: _leadBadge(
                  l10n: l10n,
                  delta: comparison.activeDurationDelta.inSeconds.toDouble(),
                  threshold: 1.0,
                  formatAbs: (abs) => formatElapsed(
                    Duration(seconds: abs.round()),
                  ),
                ),
                colorA: colorA,
                colorB: colorB,
              ),
              if (comparison.runsA > 0 || comparison.runsB > 0) ...[
                const SizedBox(height: 14),
                TugOfWarStatBar(
                  metricLabel: l10n.compareRunsMetric,
                  valueALabel: '${comparison.runsA}',
                  valueBLabel: '${comparison.runsB}',
                  valueA: comparison.runsA.toDouble(),
                  valueB: comparison.runsB.toDouble(),
                  deltaBadge: _leadBadge(
                    l10n: l10n,
                    delta: comparison.runsDelta.toDouble(),
                    threshold: 1.0,
                    formatAbs: (abs) => '${abs.round()}',
                  ),
                  colorA: colorA,
                  colorB: colorB,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        _ElevationOverlayCard(
          nameA: activityA.name,
          nameB: activityB.name,
          curveA: comparison.elevationCurveA,
          curveB: comparison.elevationCurveB,
          colorA: colorA,
          colorB: colorB,
          unit: unit,
        ),
      ],
    );
  }
}

class _ElevationOverlayCard extends StatelessWidget {
  const _ElevationOverlayCard({
    required this.nameA,
    required this.nameB,
    required this.curveA,
    required this.curveB,
    required this.colorA,
    required this.colorB,
    required this.unit,
  });

  final String nameA;
  final String nameB;
  final List<double> curveA;
  final List<double> curveB;
  final Color colorA;
  final Color colorB;
  final String unit;

  List<FlSpot> _toSpots(List<double> curve) {
    if (curve.isEmpty) return const <FlSpot>[];
    final denom = curve.length > 1 ? curve.length - 1 : 1;
    return [
      for (var i = 0; i < curve.length; i++)
        FlSpot((i / denom) * 100.0, curve[i]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);

    var minEle = double.infinity;
    var maxEle = double.negativeInfinity;
    for (final v in curveA) {
      if (v.isFinite) {
        if (v < minEle) minEle = v;
        if (v > maxEle) maxEle = v;
      }
    }
    for (final v in curveB) {
      if (v.isFinite) {
        if (v < minEle) minEle = v;
        if (v > maxEle) maxEle = v;
      }
    }
    if (!minEle.isFinite || !maxEle.isFinite) {
      minEle = 0.0;
      maxEle = 100.0;
    }

    final spread = maxEle - minEle;
    final pad = math.max(20.0, spread * 0.15);
    final minY = minEle - pad;
    final maxY = maxEle + pad;
    final ySpan = math.max(40.0, maxY - minY);

    final spotsA = _toSpots(curveA);
    final spotsB = _toSpots(curveB);

    return _CompareSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _LegendDot(color: colorA),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  nameA,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _LegendDot(color: colorB),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  nameB,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 184,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: 100,
                minY: minY,
                maxY: maxY,
                lineTouchData: const LineTouchData(enabled: false),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: math.max(10.0, ySpan / 3.0),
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
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 22,
                      interval: 50,
                      getTitlesWidget: (value, meta) {
                        if (value != 0 && value != 50 && value != 100) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '${value.round()}%',
                            style: HiikoTokens.numbers.copyWith(
                              fontSize: 10,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 46,
                      interval: math.max(10.0, ySpan / 2.0),
                      getTitlesWidget: (value, meta) {
                        if (value == meta.min || value == meta.max) {
                          return const SizedBox.shrink();
                        }
                        return Text(
                          formatElevation(value, unit: unit),
                          style: HiikoTokens.numbers.copyWith(
                            fontSize: 10,
                            color: tokens.inkSecondary,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spotsA,
                    isCurved: true,
                    curveSmoothness: 0.2,
                    color: colorA,
                    barWidth: 2.5,
                    isStrokeCapRound: true,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: true,
                      color: colorA.withValues(alpha: 0.14),
                    ),
                  ),
                  LineChartBarData(
                    spots: spotsB,
                    isCurved: true,
                    curveSmoothness: 0.2,
                    color: colorB,
                    barWidth: 2.5,
                    isStrokeCapRound: true,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: true,
                      color: colorB.withValues(alpha: 0.12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _CompareSurfaceCard extends StatelessWidget {
  const _CompareSurfaceCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: child,
    );
  }
}
