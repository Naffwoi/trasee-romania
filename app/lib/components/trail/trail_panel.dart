import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:hiiko/components/me/massif_catalog.dart'
    show massifCatalogProvider;
import 'package:hiiko/components/route_planner/settings_tab.dart'
    show fitnessPaceProvider;
import 'package:hiiko/components/trail/avalanche_exposure_summary_banner.dart';
import 'package:hiiko/components/trail/google_place_photos_strip.dart';
import 'package:hiiko/components/trail/page/crowd_conditions_card.dart';
import 'package:hiiko/components/trail/page/now_on_trail_section.dart';
import 'package:hiiko/components/trail/page/review_summary_card.dart';
import 'package:hiiko/components/trail/page/trail_ascents_section.dart';
import 'package:hiiko/components/trail/page/trail_cabins_card.dart';
import 'package:hiiko/components/trail/page/trail_conditions_section.dart';
import 'package:hiiko/components/trail/page/trail_connections_card.dart';
import 'package:hiiko/components/trail/page/trail_fact_rows.dart';
import 'package:hiiko/components/trail/page/trail_getting_there_card.dart';
import 'package:hiiko/components/trail/page/trail_hero.dart';
import 'package:hiiko/components/trail/page/trail_panel_data.dart';
import 'package:hiiko/components/trail/page/trail_panel_header.dart';
import 'package:hiiko/components/trail/page/trail_panel_sections.dart';
import 'package:hiiko/components/trail/page/trail_photo_strip.dart';
import 'package:hiiko/components/trail/page/trail_reviews_section.dart';
import 'package:hiiko/components/trail/page/trail_route_preview_card.dart';
import 'package:hiiko/components/trail/page/trail_seasonality_card.dart';
import 'package:hiiko/components/trail/page/trail_stats_row.dart';
import 'package:hiiko/components/trail/page/trail_tag_chips.dart';
import 'package:hiiko/components/trail/page/trail_time_card.dart';
import 'package:hiiko/components/trail/page/trail_weather_light_card.dart';
import 'package:hiiko/components/trail/sync_status_section.dart';
import 'package:hiiko/components/trail/trail_highlights_section.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/components/trail/trail_salvamont_card.dart';
import 'package:hiiko/components/trail/trail_view_viewer_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/provider/trail/trail_nearby_places_provider.dart';
import 'package:hiiko/services/route_weather_timeline_service.dart'
    show WeatherPoint;
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/format.dart' show trailDisplayDuration;
import 'package:hiiko/util/trail/trail_seasonality_calculator.dart';
import 'package:hiiko/util/trail/trail_time_check.dart';
import 'package:hiiko/util/weather/day_period_weather_aggregator.dart';

export 'package:hiiko/components/trail/page/trail_panel_data.dart'
    show parseOpenMeteoDayPeriodSlots, trailDayPeriodsProvider;

class TrailPanel extends ConsumerWidget {
  const TrailPanel({
    super.key,
    required this.trail,
    required this.scrollController,
    this.availableOffline = false,
    this.ascentsSectionKey,
    this.reviewsSectionKey,
    this.embedNativeMap = true,
    this.clock,
    this.timeCheckFn,
    this.onGroupTap,
  });

  final Trail trail;
  final bool availableOffline;
  final ScrollController scrollController;
  final GlobalKey? ascentsSectionKey;
  final GlobalKey? reviewsSectionKey;
  final bool embedNativeMap;
  final DateTime Function()? clock;
  final TrailTimeCheckFn? timeCheckFn;
  final VoidCallback? onGroupTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).value;
    // E4: the outgoing Trail.mock() panel of the Skeletonizer cross-fade is
    // rebuilt with enabled: false; it must still never query the server.
    final isSkeleton =
        (Skeletonizer.maybeOf(context)?.enabled ?? false) ||
        trail.id == kMockTrailId;
    final serverUrl = user?.serverUrl ?? kDefaultServerUrl;

    final webPhotos = trail.photos
        .where((p) => !isPlaceholderPhotoName(p))
        .map((p) => trail.getFileUrl(serverUrl, p, thumb: '1200x0') ?? '')
        .where((u) => u.isNotEmpty)
        .toList();

    final metrics = trail.expand?.gpx == null
        ? null
        : memoizedTrailMetrics(trail.expand!.gpx!);

    final displayDuration = trailDisplayDuration(trail);
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    final showsServerSections = !isUnsyncedState(trail.syncState);

    final List<SummitLog> summitLogs =
        (showsServerSections && !isSkeleton && trail.id.isNotEmpty)
        ? (ref.watch(summitLogListProvider(trail.id)).value ??
              trail.expand?.summitLogsViaTrail ??
              const [])
        : (trail.expand?.summitLogsViaTrail ?? const []);

    final List<Comment> recentComments =
        (showsServerSections && !isSkeleton && trail.id.isNotEmpty)
        ? (ref.watch(commentProvider(trail.id)).value ??
              trail.expand?.commentsViaTrail ??
              const [])
        : (trail.expand?.commentsViaTrail ?? const []);

    final summitPhotoUrls = <String>[
      for (final log in summitLogs)
        for (final p in log.photos)
          if (!isPlaceholderPhotoName(p))
            if ((log.getFileUrl(serverUrl, p, thumb: '800x0') ?? '')
                case final url when url.isNotEmpty)
              url,
    ];
    final allHikerPhotoUrls = <String>{
      ...webPhotos,
      ...summitPhotoUrls,
    }.toList(growable: false);

    final nearbyPlaces =
        (showsServerSections && !isSkeleton && trail.id.isNotEmpty)
        ? ref
              .watch(
                trailNearbyPlacesProvider(
                  TrailNearbyPlacesRequest(
                    trailId: trail.id,
                    startLat: trail.lat,
                    startLon: trail.lon,
                    track: extractTrailTrackCoords(trail.expand?.gpx),
                  ),
                ),
              )
              .value
        : null;

    final paceLevel = ref.watch(fitnessPaceProvider);
    final now = (clock ?? DateTime.now)();
    final timeCheck = !isSkeleton
        ? TrailTimeCard.safeEvaluate(
            gpx: trail.expand?.gpx,
            now: now,
            displayDurationSec: displayDuration,
            timeCheckFn: timeCheckFn,
            paceLevel: paceLevel,
          )
        : null;
    final dualDifficulty = !isSkeleton
        ? TrailStatsRow.computeDualDifficulty(trail, gpx: trail.expand?.gpx)
        : null;
    final topPoint = (!isSkeleton && timeCheck == null)
        ? computeTrailTopPoint(trail.expand?.gpx)
        : null;

    final canLoadLiveHighlights =
        showsServerSections && !isSkeleton && isLiveSummaryTrailId(trail.id);
    final trailViewPhotos = canLoadLiveHighlights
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
    final seasonalityProfile = canLoadLiveHighlights
        ? TrailSeasonalityCalculator.compute(
            summitLogs: summitLogs,
            trailViewPhotos: trailViewPhotos,
            maxElevationM: memoizedMaxElevation(trail),
          )
        : null;

    final tokens = OutdoorTokens.of(context);
    final sheetBg = theme.scaffoldBackgroundColor;

    final weatherPoints = trail.expand?.gpx == null
        ? const <WeatherPoint>[]
        : memoizedWeatherPoints(trail.expand!.gpx!);
    final canFetchServerWeather =
        showsServerSections && !isSkeleton && isLiveSummaryTrailId(trail.id);
    final double forecastLat =
        (trail.lat != null &&
            trail.lon != null &&
            (trail.lat != 0.0 || trail.lon != 0.0))
        ? trail.lat!
        : (weatherPoints.isNotEmpty ? weatherPoints.first.lat : 0.0);
    final double forecastLon =
        (trail.lat != null &&
            trail.lon != null &&
            (trail.lat != 0.0 || trail.lon != 0.0))
        ? trail.lon!
        : (weatherPoints.isNotEmpty ? weatherPoints.first.lon : 0.0);
    final double effectiveTopLat =
        timeCheck?.topLat ?? topPoint?.lat ?? forecastLat;
    final double effectiveTopLon =
        timeCheck?.topLon ?? topPoint?.lon ?? forecastLon;
    final double? effectiveTopEle =
        timeCheck?.topEle ?? topPoint?.ele ?? memoizedMaxElevation(trail);
    final dayPeriods = canFetchServerWeather
        ? (ref
                  .watch(
                    trailDayPeriodsProvider((
                      lat: effectiveTopLat,
                      lon: effectiveTopLon,
                      elevationM: effectiveTopEle,
                    )),
                  )
                  .value ??
              const <DayPeriodWeatherSummary>[])
        : const <DayPeriodWeatherSummary>[];
    final showWeatherCard =
        !isSkeleton &&
        (showsServerSections ||
            (trail.expand?.gpx != null && timeCheck != null));
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final hasDerivedTags = !isSkeleton && deriveTrailTagChips(trail).isNotEmpty;
    final massifs = ref.watch(massifCatalogProvider).value;
    final descriptionSplit = splitTrailDescription(trail.description);
    final avalancheReport =
        (!isSkeleton &&
            trail.expand?.gpx != null &&
            weatherPoints.length >= 2)
        ? memoizedAvalancheReport(
            trail.expand!.gpx!,
            ref.watch(tileProxyServerProvider)?.terrainDemGrid,
          )
        : null;

    return SingleChildScrollView(
      controller: scrollController,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              KeyedSubtree(
                key: const ValueKey('trail-hero'),
                child: TrailHero(
                  trail: trail,
                  webPhotos: allHikerPhotoUrls,
                  photoCredits: trail.photoCredits,
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 24,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: sheetBg,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          DecoratedBox(
            decoration: BoxDecoration(color: sheetBg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrailPanelHeader(
                  trail: trail,
                  availableOffline: availableOffline,
                  isSkeleton: isSkeleton,
                  showsServerSections: showsServerSections,
                  massifs: massifs,
                ),
                const SizedBox(height: 14),
                // Full-bleed upload status band for unsynced local captures.
                if (isUnsyncedState(trail.syncState))
                  SyncStatusSection(trail: trail),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 4. Fact rows (train, marking, water) directly below stats
                      if (!isSkeleton) TrailFactRows(trail: trail),
                      // 5. Elevation profile BEFORE mini map + Timeline
                      TrailRoutePreviewCard(
                        trail: trail,
                        totalDistance: metrics?.distance,
                        isSkeleton: isSkeleton,
                        embedNativeMap: embedNativeMap,
                      ),
                      // 6a. Description ('Despre traseu')
                      if (isSkeleton)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 16),
                          child: Skeleton.replace(
                            width: double.infinity,
                            height: 60,
                            child: SizedBox(width: double.infinity, height: 60),
                          ),
                        )
                      else if (descriptionSplit.narrative.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: TrailDescriptionBlock(
                            description: trail.description,
                          ),
                        )
                      else if (trail.description.trim().isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Text(
                            l10n.no_description_for_now,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ),
                      // 6b. Tag chips below 'Despre traseu'
                      if (hasDerivedTags)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: TrailTagChips(trail: trail),
                        ),
                      // 6c. 'Ce zic drumeții' mint summary card (>= 3 reviews)
                      if (showsServerSections && !isSkeleton)
                        HikersSaySummaryCard(
                          trail: trail,
                          comments: recentComments,
                        ),
                      // 6d. Weather & light
                      if (showWeatherCard)
                        KeyedSubtree(
                          key: const ValueKey('trail-weather'),
                          child: TrailWeatherLightCard(
                            trailId: trail.id,
                            gpx: trail.expand?.gpx,
                            displayDurationSec: displayDuration,
                            showsServerSections: showsServerSections,
                            isLiveSummaryEligible: isLiveSummaryTrailId(
                              trail.id,
                            ),
                            recentComments: recentComments,
                            dayPeriods: dayPeriods,
                            weatherPoints: weatherPoints,
                            arriveAt: timeCheck?.arriveTop,
                            topEle: timeCheck?.topEle ?? topPoint?.ele,
                            topLat: timeCheck?.topLat ?? topPoint?.lat,
                            topLon: timeCheck?.topLon ?? topPoint?.lon,
                            demGrid: ref
                                .watch(tileProxyServerProvider)
                                ?.terrainDemGrid,
                            clock: clock,
                            timeCheckFn: timeCheckFn,
                            onTapReviews: reviewsSectionKey == null
                                ? null
                                : () {
                                    final ctx =
                                        reviewsSectionKey!.currentContext;
                                    if (ctx != null) {
                                      Scrollable.ensureVisible(
                                        ctx,
                                        duration: disableAnimations
                                            ? Duration.zero
                                            : const Duration(milliseconds: 300),
                                        curve: Curves.easeOutCubic,
                                      );
                                    }
                                  },
                          ),
                        ),
                      // 6e. Conditions & Crowd ('Când e aglomerat')
                      if (showsServerSections)
                        KeyedSubtree(
                          key: const ValueKey('trail-conditions'),
                          child: !isSkeleton
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (isLiveSummaryTrailId(trail.id))
                                      NowOnTrailSection(trail: trail),
                                    TrailConditionsSection(trail: trail),
                                    CrowdConditionsCard(
                                      comments: recentComments,
                                      now: now,
                                    ),
                                  ],
                                )
                              : const SizedBox.shrink(),
                        ),
                      if (seasonalityProfile != null)
                        KeyedSubtree(
                          key: const ValueKey('trail-seasonality'),
                          child: TrailSeasonalityCard(
                            profile: seasonalityProfile,
                          ),
                        ),
                      // 7. Facts (Getting there, Cabins, Connections)
                      if (showsServerSections) ...[
                        KeyedSubtree(
                          key: const ValueKey('trail-getting-there'),
                          child: !isSkeleton
                              ? TrailGettingThereCard(
                                  trail: trail,
                                  parking: nearbyPlaces?.parking,
                                )
                              : const SizedBox.shrink(),
                        ),
                        if ((nearbyPlaces?.cabins ?? const []).isNotEmpty)
                          KeyedSubtree(
                            key: const ValueKey('trail-cabins'),
                            child: TrailCabinsCard(
                              cabins: nearbyPlaces!.cabins,
                            ),
                          ),
                        KeyedSubtree(
                          key: const ValueKey('trail-connections'),
                          child: !isSkeleton
                              ? TrailConnectionsCard(trail: trail)
                              : const SizedBox.shrink(),
                        ),
                      ],
                      // 8. Reviews
                      if (showsServerSections)
                        KeyedSubtree(
                          key: isSkeleton ? null : reviewsSectionKey,
                          child: KeyedSubtree(
                            key: const ValueKey('trail-reviews'),
                            child: !isSkeleton
                                ? TrailReviewsSection(trail: trail)
                                : const SizedBox.shrink(),
                          ),
                        ),
                      // 9. Photos, Highlights, Ascents, Avalanche, Help, Ride Verdict, Technical Details
                      if (showsServerSections) ...[
                        KeyedSubtree(
                          key: const ValueKey('trail-photos'),
                          child: !isSkeleton
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    TrailPhotoStrip(
                                      trail: trail,
                                      photoUrls: allHikerPhotoUrls,
                                      credits: trail.photoCredits,
                                    ),
                                    if (trail.googlePlaceId.trim().isNotEmpty)
                                      GooglePlacePhotosStrip(
                                        trailId: trail.id,
                                        googlePlaceId: trail.googlePlaceId,
                                      ),
                                  ],
                                )
                              : const SizedBox.shrink(),
                        ),
                        if (canLoadLiveHighlights)
                          KeyedSubtree(
                            key: const ValueKey('trail-highlights'),
                            child: TrailHighlightsSection(
                              trailId: trail.id,
                              onOpenTrailView: trailViewPhotos.isNotEmpty
                                  ? () => showTrailViewViewerSheet(
                                      context,
                                      photos: trailViewPhotos,
                                      onUpvote: (photo) => ref
                                          .read(
                                            trailHighlightsRepositoryProvider,
                                          )
                                          .vote(
                                            targetType: 'photo',
                                            targetId: photo.id,
                                            vote: 'up',
                                            trailId: trail.id,
                                          ),
                                      onReport: (photo, reason) => ref
                                          .read(
                                            trailHighlightsRepositoryProvider,
                                          )
                                          .vote(
                                            targetType: 'photo',
                                            targetId: photo.id,
                                            vote: 'report',
                                            reason: reason.wireValue,
                                            trailId: trail.id,
                                          ),
                                    )
                                  : null,
                            ),
                          ),
                        KeyedSubtree(
                          key: isSkeleton ? null : ascentsSectionKey,
                          child: KeyedSubtree(
                            key: const ValueKey('trail-ascents'),
                            child: !isSkeleton
                                ? TrailAscentsSection(trail: trail)
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ],
                      if (avalancheReport != null &&
                          avalancheReport.hasDemCoverage &&
                          avalancheReport.metersIn30PlusDeg > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: AvalancheExposureSummaryBanner(
                            report: avalancheReport,
                          ),
                        ),
                      KeyedSubtree(
                        key: const ValueKey('trail-help'),
                        child: !isSkeleton
                            ? TrailSalvamontCard(
                                trail: trail,
                                gpx: trail.expand?.gpx,
                                demGrid: ref
                                    .watch(tileProxyServerProvider)
                                    ?.terrainDemGrid,
                              )
                            : const SizedBox.shrink(),
                      ),
                      if (showsServerSections &&
                          !isSkeleton &&
                          isLiveSummaryTrailId(trail.id))
                        TrailRideVerdictSlot(trailId: trail.id),
                      TrailTechnicalDetailsSection(
                        trail: trail,
                        dualDifficulty: dualDifficulty,
                        isSkeleton: isSkeleton,
                      ),
                      if (!isSkeleton &&
                          (descriptionSplit.sourceAttribution ?? '')
                              .isNotEmpty)
                        Padding(
                          key: const ValueKey('trail-source-attribution'),
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            '${l10n.photo_credit_source_label}: ${descriptionSplit.sourceAttribution}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: HiikoTokens.fontFamily,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
