import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:skeletonizer/skeletonizer.dart';
import 'package:hiiko/components/base/trail_map.dart';
import 'package:hiiko/components/trail/elevation_profile.dart';
import 'package:hiiko/components/trail/surface_breakdown_bar.dart';
import 'package:hiiko/components/trail/trail_timeline.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/trail/route_location.dart';

class TrailRoutePreviewCard extends StatefulWidget {
  const TrailRoutePreviewCard({
    super.key,
    required this.trail,
    this.totalDistance,
    this.isSkeleton = false,
    this.embedNativeMap = true,
  });

  final Trail trail;
  final double? totalDistance;
  final bool isSkeleton;
  final bool embedNativeMap;

  @override
  State<TrailRoutePreviewCard> createState() => _TrailRoutePreviewCardState();
}

class _TrailRoutePreviewCardState extends State<TrailRoutePreviewCard> {
  static const String _kScrubCursorSourceId = 'scrub-cursor-point';
  static const String _kScrubCursorLayerId = 'scrub-cursor-circle';

  final ValueNotifier<ml.Geographic?> _scrubMarkerPosition =
      ValueNotifier<ml.Geographic?>(null);
  ml.MapController? _mapController;
  bool _cursorLayerAdded = false;

  @override
  void dispose() {
    _scrubMarkerPosition.dispose();
    super.dispose();
  }

  void _handleScrubChanged(ElevationScrubSample? sample) {
    final nextPos = sample == null
        ? null
        : ml.Geographic(lat: sample.lat, lon: sample.lon);
    _scrubMarkerPosition.value = nextPos;
    _syncGeoJsonCursorSource(nextPos);
  }

  void _syncGeoJsonCursorSource(ml.Geographic? point) {
    final style = _mapController?.style;
    if (style == null) return;

    final geoJson = point == null
        ? '{"type":"FeatureCollection","features":[]}'
        : jsonEncode({
            'type': 'FeatureCollection',
            'features': [
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'Point',
                  'coordinates': [point.lon, point.lat],
                },
                'properties': const <String, dynamic>{},
              },
            ],
          });

    if (!_cursorLayerAdded) {
      _cursorLayerAdded = true;
      style
          .addSource(ml.GeoJsonSource(id: _kScrubCursorSourceId, data: geoJson))
          .then((_) {
            return style.addLayer(
              const ml.CircleStyleLayer(
                id: _kScrubCursorLayerId,
                sourceId: _kScrubCursorSourceId,
                paint: {
                  'circle-radius': 6.0,
                  'circle-color': '#FFFFFF',
                  'circle-stroke-width': 2.0,
                  'circle-stroke-color': '#0F172A',
                },
              ),
            );
          })
          .catchError((_) {});
    } else {
      style.updateGeoJsonSource(id: _kScrubCursorSourceId, data: geoJson).ignore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final trail = widget.trail;
    final gpx = trail.expand?.gpx;
    final waypoints = trail.expand?.waypointsViaTrail ?? const [];
    if (gpx == null && !widget.isSkeleton && waypoints.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final mapLocation = trailMapLocation(trail);
    final surfaceBreakdown = gpx != null
        ? SurfaceBreakdown.fromTrail(trail: trail, gpx: gpx)
        : SurfaceBreakdown.empty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (gpx != null) ...[
          Text(
            l10n.trail_elevation_profile_title,
            key: const ValueKey('trail-elevation-profile-title'),
            style: (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 8),
          ElevationProfile(
            key: const ValueKey('trail-elevation-profile'),
            trail: trail,
            gpx: gpx,
            chartHeight: 112,
            compactTrailPage: true,
            enableLineTouch: true,
            onScrubChanged: _handleScrubChanged,
          ),
          const SizedBox(height: 16),
          Container(
            key: const ValueKey('trail-mini-map-card'),
            margin: const EdgeInsets.only(bottom: 16),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              ),
            ),
            child: SizedBox(
              height: 200,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: widget.embedNativeMap
                        ? Material(
                            child: ValueListenableBuilder<ml.Geographic?>(
                              valueListenable: _scrubMarkerPosition,
                              builder: (context, markerPos, _) {
                                return TrailMap(
                                  trail: trail,
                                  disabled: true,
                                  elevationMarkerPosition: markerPos,
                                  initialCameraFitPadding:
                                      const EdgeInsets.fromLTRB(
                                        48,
                                        52,
                                        48,
                                        36,
                                      ),
                                  embedded: true,
                                  onMapCreated: (controller) {
                                    _mapController = controller;
                                    _cursorLayerAdded = false;
                                  },
                                  onTap: mapLocation == null
                                      ? null
                                      : (_) => context.push(mapLocation),
                                );
                              },
                            ),
                          )
                        : Container(
                            color: tokens.surfaceElevated,
                          ),
                  ),
                  Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: IconButton(
                        key: const ValueKey('trail-mini-map-expand-btn'),
                        style: IconButton.styleFrom(
                          backgroundColor: tokens.surfaceCard,
                          foregroundColor: tokens.inkPrimary,
                          side: BorderSide(
                            color: tokens.hairlineBorder,
                            width: tokens.borderWidth,
                          ),
                        ),
                        icon: Icon(
                          Icons.open_in_full_outlined,
                          size: 18,
                          color: tokens.inkPrimary,
                        ),
                        onPressed: mapLocation == null
                            ? null
                            : () => context.push(mapLocation),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!surfaceBreakdown.isEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: SurfaceBreakdownBar(breakdown: surfaceBreakdown),
            ),
          ],
        ],
        if (widget.isSkeleton && gpx == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Skeleton.leaf(
              child: Container(
                height: 200,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: const BorderRadius.all(Radius.circular(16)),
                ),
              ),
            ),
          ),
        TrailTimeline(
          waypoints: waypoints,
          totalDistance: widget.totalDistance,
        ),
      ],
    );
  }
}
