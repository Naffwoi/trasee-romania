import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpx/gpx.dart' show Gpx, Trk, Trkseg;
import 'package:hiiko/components/route_planner/settings_tab.dart'
    show fitnessPaceProvider;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/conversion.dart' show hasUsablePosition;
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show FitnessPaceLevel;
import 'package:hiiko/util/trail/trail_time_check.dart';

typedef TrailTimeCheckFn =
    TrailTimeCheck? Function({
      required Gpx gpx,
      required DateTime now,
      double? displayDurationSec,
    });

class TrailTimeCard extends StatefulWidget {
  const TrailTimeCard({
    super.key,
    required this.gpx,
    this.displayDurationSec,
    this.clock,
    this.timeCheckFn,
    this.paceLevel,
    this.embedded = false,
  });

  final Gpx? gpx;
  final double? displayDurationSec;
  final DateTime Function()? clock;
  final TrailTimeCheckFn? timeCheckFn;
  final FitnessPaceLevel? paceLevel;
  final bool embedded;

  static Gpx _normalizeForEta(Gpx gpx) {
    final hasTrackPts = gpx.trks
        .expand((t) => t.trksegs)
        .expand((s) => s.trkpts)
        .any(hasUsablePosition);
    if (hasTrackPts) return gpx;

    final rtePts = gpx.rtes
        .expand((r) => r.rtepts)
        .where(hasUsablePosition)
        .toList();
    if (rtePts.isEmpty) return gpx;

    return Gpx()
      ..trks = [
        Trk(trksegs: [Trkseg(trkpts: rtePts)]),
      ];
  }

  static TrailTimeCheck? safeEvaluate({
    required Gpx? gpx,
    required DateTime now,
    double? displayDurationSec,
    TrailTimeCheckFn? timeCheckFn,
    FitnessPaceLevel paceLevel = FitnessPaceLevel.moderate,
  }) {
    if (gpx == null) return null;
    try {
      final fn = timeCheckFn ?? computeTrailTimeCheck;
      double? effectiveDurationSec;
      if (displayDurationSec != null &&
          displayDurationSec.isFinite &&
          displayDurationSec > 0) {
        effectiveDurationSec = displayDurationSec * paceLevel.durationMultiplier;
      } else if (paceLevel != FitnessPaceLevel.moderate &&
          timeCheckFn == null) {
        final calc = EtaCalculator.fromGpx(_normalizeForEta(gpx));
        final baseSec = calc.baseSecondsAt(calc.totalDistanceM);
        if (baseSec.isFinite && baseSec > 0) {
          effectiveDurationSec = baseSec * paceLevel.durationMultiplier;
        }
      }
      return fn(
        gpx: gpx,
        now: now,
        displayDurationSec: effectiveDurationSec,
      );
    } on UnimplementedError {
      return null;
    }
  }

  @override
  State<TrailTimeCard> createState() => _TrailTimeCardState();
}

class _TrailTimeCardState extends State<TrailTimeCard> {
  Timer? _minuteTimer;

  @override
  void initState() {
    super.initState();
    _minuteTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _minuteTimer?.cancel();
    super.dispose();
  }

  static String _hhMm(DateTime dt) => formatClock(dt.isUtc ? dt.toLocal() : dt);

  @override
  Widget build(BuildContext context) {
    final explicitPace = widget.paceLevel;
    if (explicitPace != null) {
      return _buildWithPace(context, explicitPace);
    }
    final hasProviderScope =
        context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
        null;
    if (!hasProviderScope) {
      return _buildWithPace(context, FitnessPaceLevel.moderate);
    }
    return Consumer(
      builder: (ctx, ref, _) =>
          _buildWithPace(ctx, ref.watch(fitnessPaceProvider)),
    );
  }

  Widget _buildWithPace(BuildContext context, FitnessPaceLevel paceLevel) {
    final now = (widget.clock ?? DateTime.now)();
    final check = TrailTimeCard.safeEvaluate(
      gpx: widget.gpx,
      now: now,
      displayDurationSec: widget.displayDurationSec,
      timeCheckFn: widget.timeCheckFn,
      paceLevel: paceLevel,
    );
    if (check == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isLate = check.status == TrailTimeStatus.late;
    final isTight = check.status == TrailTimeStatus.tight;

    final Color accentFg = isLate
        ? tokens.statusDanger
        : isTight
        ? tokens.statusWarning
        : tokens.statusSafe;
    final Color bg = tokens.isSunMode
        ? tokens.surfaceCard
        : isLate
        ? (isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg)
        : isTight
        ? tokens.statusWarning.withValues(alpha: isDark ? 0.16 : 0.10)
        : (widget.embedded
              ? tokens.statusSafe.withValues(alpha: isDark ? 0.12 : 0.08)
              : tokens.surfaceCard);
    final Border? border = widget.embedded
        ? (isLate || isTight || tokens.isSunMode
              ? Border.all(
                  color: accentFg.withValues(
                    alpha: tokens.isSunMode ? 0.9 : 0.35,
                  ),
                  width: tokens.borderWidth,
                )
              : null)
        : Border.all(
            color: (isLate || isTight)
                ? accentFg.withValues(alpha: tokens.isSunMode ? 0.9 : 0.45)
                : tokens.hairlineBorder,
            width: tokens.borderWidth,
          );

    final arriveTopStr = _hhMm(check.arriveTop);
    final sunsetStr = _hhMm(check.sunset);
    final latestStartStr = _hhMm(check.latestStart);

    final statusLine = switch (check.status) {
      TrailTimeStatus.late => l10n.trail_time_late(latestStartStr),
      TrailTimeStatus.tight => l10n.nav_sunset_hurry(sunsetStr),
      TrailTimeStatus.ok => l10n.nav_sunset_safe(sunsetStr),
    };

    return Container(
      margin: widget.embedded ? EdgeInsets.zero : const EdgeInsets.only(bottom: 16),
      padding: EdgeInsets.all(widget.embedded ? 12 : 14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(widget.embedded ? 12 : 16),
        border: border,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isLate
                    ? Icons.warning_amber_rounded
                    : Icons.wb_twilight_rounded,
                size: 18,
                color: accentFg,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.trail_time_title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w700,
                    color: isLate ? accentFg : tokens.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            l10n.trail_time_arrive_top(arriveTopStr),
            style: tabularMetricStyle(
              (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: isLate ? accentFg : tokens.inkPrimary,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            statusLine,
            style: tabularMetricStyle(
              (theme.textTheme.labelMedium ?? const TextStyle()).copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w700,
                color: accentFg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
