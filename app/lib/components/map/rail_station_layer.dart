import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

const Color kRailWalkLineColor = Color(0xFF4A9183);

/// Custom MapLibre line layer supporting fractional `line-width` (3.5) and
/// fractional `line-dasharray` (`[1.4, 1.7]`) for the station-to-trailhead
/// walking link.
@immutable
class RailWalkLineLayer extends ml.Layer<ml.Feature<ml.LineString>> {
  const RailWalkLineLayer({
    required super.list,
    super.minZoom = 0,
    super.maxZoom = 24,
  });

  @override
  Map<String, Object> getPaint() => const <String, Object>{
    'line-color': '#4A9183',
    'line-opacity': 1.0,
    'line-width': 3.5,
    'line-dasharray': <double>[1.4, 1.7],
  };

  @override
  Map<String, Object> getLayout() => const <String, Object>{
    'line-cap': 'round',
    'line-join': 'round',
  };

  @override
  ml.StyleLayer createStyleLayer(int index) => ml.LineStyleLayer(
    id: getLayerId(index),
    sourceId: getSourceId(index),
    paint: getPaint(),
    layout: getLayout(),
    minZoom: minZoom,
    maxZoom: maxZoom,
  );
}

/// Builds the dashed blue walking line layer between ([stationLat], [stationLon])
/// and ([trailLat], [trailLon]).
List<ml.Layer> buildRailWalkLayers({
  required double stationLat,
  required double stationLon,
  required double trailLat,
  required double trailLon,
}) {
  return <ml.Layer>[
    RailWalkLineLayer(
      list: <ml.Feature<ml.LineString>>[
        ml.Feature<ml.LineString>(
          geometry: ml.LineString.from(<ml.Geographic>[
            ml.Geographic(lat: stationLat, lon: stationLon),
            ml.Geographic(lat: trailLat, lon: trailLon),
          ]),
        ),
      ],
    ),
  ];
}

/// Builds a white rounded-rect station marker with a train icon and localized
/// `rail_station_label` text at ([stationLat], [stationLon]).
ml.Marker buildRailStationMarker(
  BuildContext context, {
  required String stationName,
  required double stationLat,
  required double stationLon,
}) {
  final l10n = AppLocalizations.of(context)!;
  final label = l10n.rail_station_label(stationName);

  return ml.Marker(
    point: ml.Geographic(lat: stationLat, lon: stationLon),
    size: const Size(164, 34),
    alignment: Alignment.center,
    child: Center(
      child: Container(
        key: const ValueKey('rail-station-marker'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: HiikoTokens.border, width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.train_outlined,
              size: 15,
              color: HiikoTokens.forest,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF1F2330),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

List<ml.Layer> railWalkLayers(TrailSearchResult t) {
  final stationLat = t.railStationLat;
  final stationLon = t.railStationLon;
  if (!t.trainAccessible ||
      t.railStationName.isEmpty ||
      stationLat == null ||
      stationLon == null) {
    return const [];
  }
  return buildRailWalkLayers(
    stationLat: stationLat,
    stationLon: stationLon,
    trailLat: t.geo.lat,
    trailLon: t.geo.lng,
  );
}

List<ml.Marker> railStationMarkers(BuildContext c, TrailSearchResult t) {
  final stationLat = t.railStationLat;
  final stationLon = t.railStationLon;
  if (!t.trainAccessible ||
      t.railStationName.isEmpty ||
      stationLat == null ||
      stationLon == null) {
    return const [];
  }
  return <ml.Marker>[
    buildRailStationMarker(
      c,
      stationName: t.railStationName,
      stationLat: stationLat,
      stationLon: stationLon,
    ),
  ];
}

/// One-time session hint chip shown when 3D tilted-relief mode is enabled in
/// Explore. Auto-dismisses after a few seconds or on tap, and stays dismissed
/// for the remainder of the app session.
class Map3dHint extends ConsumerStatefulWidget {
  const Map3dHint({super.key});

  @override
  ConsumerState<Map3dHint> createState() => _Map3dHintState();
}

class _Map3dHintState extends ConsumerState<Map3dHint> {
  Timer? _autoHideTimer;
  bool _hasShown = false;

  void _scheduleAutoHide() {
    _autoHideTimer ??= Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      ref.read(map3dHintDismissedProvider.notifier).markDismissed();
    });
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final is3d = ref.watch(map3dProvider);
    final dismissed = ref.watch(map3dHintDismissedProvider);

    if (dismissed) {
      _autoHideTimer?.cancel();
      _autoHideTimer = null;
      return const SizedBox.shrink();
    }

    if (!is3d) {
      if (_hasShown) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref.read(map3dHintDismissedProvider.notifier).markDismissed();
          }
        });
      }
      return const SizedBox.shrink();
    }

    _hasShown = true;
    _scheduleAutoHide();

    final l10n = AppLocalizations.of(context)!;

    return GestureDetector(
      key: const ValueKey('map-3d-hint-chip'),
      onTap: () {
        _autoHideTimer?.cancel();
        ref.read(map3dHintDismissedProvider.notifier).markDismissed();
      },
      child: Material(
        color: HiikoTokens.ink.withValues(alpha: 0.90),
        elevation: 4,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.touch_app_outlined,
                size: 16,
                color: Colors.white,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  l10n.map_3d_hint,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
