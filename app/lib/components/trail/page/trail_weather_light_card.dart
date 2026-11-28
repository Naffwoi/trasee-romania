import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpx/gpx.dart' show Gpx;
import 'package:hiiko/components/route_planner/settings_tab.dart'
    show fitnessPaceProvider;
import 'package:hiiko/components/trail/page/trail_time_card.dart';
import 'package:hiiko/components/trail/page/trail_today_strip.dart';
import 'package:hiiko/components/trail/route_weather_strip.dart';
import 'package:hiiko/components/trail/trail_day_periods_card.dart';
import 'package:hiiko/components/trail/trail_environment_section.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/live/trail_environment_models.dart';
import 'package:hiiko/services/route_weather_timeline_service.dart'
    show RouteWeatherTimeline, WeatherPoint;
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show FitnessPaceLevel;
import 'package:hiiko/util/weather/day_period_weather_aggregator.dart';

/// Unified "Weather" hairline card (`C01`, `RD3-1`) combining 7-day forecast
/// strip, sunset verdict (`trail-time`), 14-day recent conditions
/// (`TrailTodayStrip`), day-period breakdown (`TrailDayPeriodsCard`), and
/// route weather checkpoints (`RouteWeatherStrip`).
class TrailWeatherLightCard extends StatefulWidget {
  const TrailWeatherLightCard({
    super.key,
    required this.trailId,
    this.gpx,
    this.displayDurationSec,
    this.showsServerSections = true,
    this.isLiveSummaryEligible = true,
    this.showTodayStrip = true,
    this.recentComments = const <Comment>[],
    this.dayPeriods = const <DayPeriodWeatherSummary>[],
    this.weatherPoints = const <WeatherPoint>[],
    this.arriveAt,
    this.topEle,
    this.topLat,
    this.topLon,
    this.demGrid,
    this.clock,
    this.timeCheckFn,
    this.paceLevel,
    this.onTapReviews,
    this.initialEnvironmentData,
    this.initialRouteTimeline,
  });

  final String trailId;
  final Gpx? gpx;
  final double? displayDurationSec;
  final bool showsServerSections;
  final bool isLiveSummaryEligible;
  final bool showTodayStrip;
  final List<Comment> recentComments;
  final List<DayPeriodWeatherSummary> dayPeriods;
  final List<WeatherPoint> weatherPoints;
  final DateTime? arriveAt;
  final double? topEle;
  final double? topLat;
  final double? topLon;
  final DemTileGrid? demGrid;
  final DateTime Function()? clock;
  final TrailTimeCheckFn? timeCheckFn;
  final FitnessPaceLevel? paceLevel;
  final VoidCallback? onTapReviews;
  final TrailEnvironmentPayload? initialEnvironmentData;
  final RouteWeatherTimeline? initialRouteTimeline;

  @override
  State<TrailWeatherLightCard> createState() => _TrailWeatherLightCardState();
}

class _TrailWeatherLightCardState extends State<TrailWeatherLightCard> {
  final GlobalKey _hourlyKey = GlobalKey();

  void _scrollToHourly() {
    final ctx = _hourlyKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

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

  Widget _buildWithPace(BuildContext context, FitnessPaceLevel resolvedPace) {
    final now = (widget.clock ?? DateTime.now)();
    final hasTimeCheck =
        widget.gpx != null &&
        TrailTimeCard.safeEvaluate(
              gpx: widget.gpx,
              now: now,
              displayDurationSec: widget.displayDurationSec,
              timeCheckFn: widget.timeCheckFn,
              paceLevel: resolvedPace,
            ) !=
            null;

    final hasTodayStrip = widget.showsServerSections && widget.showTodayStrip;
    final hasEnvSection =
        widget.showsServerSections &&
        (widget.initialEnvironmentData != null ||
            (widget.isLiveSummaryEligible && widget.trailId.isNotEmpty));
    final hasDayPeriods =
        widget.showsServerSections &&
        widget.dayPeriods.isNotEmpty &&
        widget.dayPeriods.any((p) => p.hasData);
    final hasRouteWeather =
        widget.showsServerSections &&
        (widget.initialRouteTimeline != null || widget.weatherPoints.length >= 2);

    if (!hasTimeCheck &&
        !hasTodayStrip &&
        !hasEnvSection &&
        !hasDayPeriods &&
        !hasRouteWeather) {
      return const SizedBox.shrink();
    }

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final hasHourly = hasDayPeriods || hasRouteWeather;

    final blocks = <Widget>[
      if (hasEnvSection)
        TrailEnvironmentSection(
          trailId: widget.trailId,
          arriveAt: widget.arriveAt,
          topEle: widget.topEle,
          topLat: widget.topLat,
          topLon: widget.topLon,
          initialData: widget.initialEnvironmentData,
          clock: widget.clock,
          showOuterCard: false,
        ),
      if (hasTimeCheck)
        KeyedSubtree(
          key: const ValueKey('trail-time'),
          child: TrailTimeCard(
            gpx: widget.gpx,
            displayDurationSec: widget.displayDurationSec,
            clock: widget.clock,
            timeCheckFn: widget.timeCheckFn,
            paceLevel: widget.paceLevel,
            embedded: true,
          ),
        ),
      if (hasTodayStrip)
        TrailTodayStrip(
          comments: widget.recentComments,
          clock: widget.clock,
          onTapReviews: widget.onTapReviews,
        ),
      if (hasDayPeriods)
        KeyedSubtree(
          key: _hourlyKey,
          child: TrailDayPeriodsCard(periods: widget.dayPeriods),
        ),
      if (hasRouteWeather)
        KeyedSubtree(
          key: hasDayPeriods ? null : _hourlyKey,
          child: RouteWeatherStrip(
            points: widget.weatherPoints,
            initialTimeline: widget.initialRouteTimeline,
            paceLevel: widget.paceLevel,
            baseDuration:
                widget.displayDurationSec != null &&
                    widget.displayDurationSec! > 0
                ? Duration(seconds: widget.displayDurationSec!.round())
                : null,
            demGrid: widget.demGrid,
            clock: widget.clock,
          ),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.trail_weather_short_title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (theme.textTheme.titleMedium ?? const TextStyle())
                      .copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                ),
              ),
              if (hasHourly)
                InkWell(
                  key: const ValueKey('trail-weather-hourly-link'),
                  borderRadius: BorderRadius.circular(6),
                  onTap: _scrollToHourly,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Text(
                      l10n.trail_weather_hourly_link,
                      style: (theme.textTheme.labelLarge ?? const TextStyle())
                          .copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: tokens.actionPrimary,
                          ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < blocks.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            blocks[i],
          ],
        ],
      ),
    );
  }
}
