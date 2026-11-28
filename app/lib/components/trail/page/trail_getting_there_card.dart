import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/components/map/train_access_sheet.dart'
    show buildTrainTimetableUrl, formatTrainWalkDistance;
import 'package:hiiko/components/trail/trailhead_street_preview_strip.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

typedef GettingThereUrlLauncher =
    Future<bool> Function(Uri uri, {LaunchMode mode});

class TrailGettingThereCard extends ConsumerStatefulWidget {
  const TrailGettingThereCard({
    super.key,
    required this.trail,
    this.parking,
    this.urlLauncher,
  });

  final Trail trail;
  final TrailParking? parking;
  final GettingThereUrlLauncher? urlLauncher;

  @override
  ConsumerState<TrailGettingThereCard> createState() =>
      _TrailGettingThereCardState();
}

class _TrailGettingThereCardState extends ConsumerState<TrailGettingThereCard> {
  bool _hasStreetPhotos = false;
  MassifDownloadProgress? _massifProgress;
  CancelToken? _massifCancelToken;
  final GlobalKey _streetPreviewKey = GlobalKey();
  final MassifPackEstimateCache _massifEstimateCache =
      MassifPackEstimateCache();

  @override
  void dispose() {
    _massifCancelToken?.cancel('disposed');
    super.dispose();
  }

  List<Trail> _safeLibrary() {
    try {
      return ref.watch(trailLibraryProvider);
    } catch (_) {
      return const <Trail>[];
    }
  }

  Set<String> _safeDownloadedIds() {
    try {
      return ref.watch(downloadedTrailIdsProvider);
    } catch (_) {
      return const <String>{};
    }
  }

  List<RegionEntity> _safeRegions() {
    try {
      return ref.watch(regionListNotifierProvider);
    } catch (_) {
      return const <RegionEntity>[];
    }
  }

  Future<void> _startMassifDownload(
    Massif massif,
    List<Trail> knownTrails,
    List<RegionEntity> regions,
    Set<String> downloadedIds,
  ) async {
    if (_massifCancelToken != null) return;
    final token = CancelToken();
    setState(() => _massifCancelToken = token);
    try {
      await runMassifPackDownload(
        ref: ref,
        massif: massif,
        trails: knownTrails,
        regions: regions,
        downloadedIds: downloadedIds,
        cancelToken: token,
        isMounted: () => mounted,
        onProgress: (progress) => setState(() => _massifProgress = progress),
        onInsufficientDiskSpace: (message) {
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message)));
        },
        onError: (_) {
          final l10n = AppLocalizations.of(context);
          if (l10n == null) return;
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(l10n.regions_download_failed)));
        },
      );
    } finally {
      if (mounted) {
        setState(() {
          _massifCancelToken = null;
          _massifProgress = null;
        });
      }
    }
  }

  String? _parkingSubtitle(
    AppLocalizations l10n,
    TrailParking parking,
    String locale,
  ) {
    final parts = <String>[];
    final rawFee = parking.fee?.trim().toLowerCase();
    if (rawFee != null && rawFee.isNotEmpty) {
      if (rawFee == 'no' ||
          rawFee == 'false' ||
          rawFee == 'free' ||
          rawFee == '0') {
        parts.add(l10n.trail_parking_free);
      } else {
        parts.add(l10n.trail_parking_paid);
      }
    }
    if (parking.capacity != null && parking.capacity! > 0) {
      parts.add(l10n.trail_parking_spaces(parking.capacity!));
    }
    if (parking.distanceM > 0) {
      final distStr = formatTrainWalkDistance(parking.distanceM, locale);
      parts.add(l10n.trail_parking_distance(distStr));
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final trail = widget.trail;
    final hasTrain =
        trail.trainAccessible && trail.railStationName.trim().isNotEmpty;
    final parking = widget.parking;
    final hasParking = parking != null;
    final massif = trail.id.isNotEmpty ? resolveMassifForTrail(trail) : null;

    final strip = TrailheadStreetPreviewStrip(
      key: _streetPreviewKey,
      trailId: trail.id,
      lat: trail.lat,
      lon: trail.lon,
      urlLauncher: widget.urlLauncher == null
          ? null
          : (uri) => widget.urlLauncher!(
              uri,
              mode: LaunchMode.externalApplication,
            ),
      onPhotosAvailableChanged: (available) {
        if (mounted && _hasStreetPhotos != available) {
          setState(() => _hasStreetPhotos = available);
        }
      },
    );

    if (!hasTrain && !hasParking && !_hasStreetPhotos && massif == null) {
      return strip;
    }

    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toString();
    final launchExternal = widget.urlLauncher ?? launchUrl;

    final library = _safeLibrary();
    final downloadedIds = _safeDownloadedIds();
    final regions = _safeRegions();
    final knownTrails = <Trail>[
      trail,
      for (final t in library)
        if (t.id != trail.id) t,
    ];

    MassifPackEstimate? massifEstimate;
    var massifReady = false;
    if (massif != null) {
      final evaluated = _massifEstimateCache.evaluate(
        massif: massif,
        trails: knownTrails,
        regions: regions,
        downloadedTrailIds: downloadedIds,
      );
      massifEstimate = evaluated.estimate;
      massifReady = evaluated.isReady;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.trail_access_title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (massif != null && massifEstimate != null) ...[
            const SizedBox(height: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.landscape_outlined,
                      size: 18,
                      color: tokens.actionPrimary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        massif.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (massifReady)
                  Container(
                    key: const ValueKey('trail-massif-pack-btn'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.statusSafe.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: tokens.statusSafe,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.offline_pin,
                          size: 15,
                          color: tokens.statusSafe,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            l10n.massifPackReadyBadge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: tokens.statusSafe,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  OutlinedButton.icon(
                    key: const ValueKey('trail-massif-pack-btn'),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      side: BorderSide(
                        color: tokens.hairlineBorder,
                        width: tokens.borderWidth,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    onPressed: _massifCancelToken != null
                        ? () => _massifCancelToken?.cancel('user cancelled')
                        : () => _startMassifDownload(
                            massif,
                            knownTrails,
                            regions,
                            downloadedIds,
                          ),
                    icon: _massifCancelToken != null
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              value: _massifProgress?.fraction,
                              strokeWidth: 2,
                            ),
                          )
                        : Icon(
                            Icons.download_for_offline_outlined,
                            size: 16,
                            color: tokens.actionPrimary,
                          ),
                    label: Text(
                      l10n.massifPackDownloadButton(
                        massifEstimate.totalEstimatedMb,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tabularMetricStyle(
                        (theme.textTheme.labelSmall ?? const TextStyle())
                            .copyWith(
                              color: tokens.inkPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (hasTrain) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: FaIcon(
                    FontAwesomeIcons.train,
                    size: 14,
                    color: tokens.actionPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.trail_train_row(
                          trail.railStationName.trim(),
                          formatTrainWalkDistance(
                            trail.railStationDistanceM,
                            locale,
                          ),
                        ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      InkWell(
                        onTap: () => launchExternal(
                          buildTrainTimetableUrl(trail.railStationName),
                          mode: LaunchMode.externalApplication,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            l10n.trail_train_timetable,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: tokens.actionPrimary,
                              fontWeight: FontWeight.w700,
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
          if (hasParking) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.local_parking_rounded,
                    size: 17,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.trail_parking_title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (_parkingSubtitle(l10n, parking, locale)
                          case final subtitle?) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.68,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
          if (_hasStreetPhotos) const SizedBox(height: 12),
          strip,
        ],
      ),
    );
  }
}
