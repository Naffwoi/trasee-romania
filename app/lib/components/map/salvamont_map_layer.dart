import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/map_marker_gestures.dart';
import 'package:hiiko/components/map/salvamont_point_sheet.dart';
import 'package:hiiko/components/map/screen_marker_layer.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';

const double kSalvamontTapTarget = 32;
const double kSalvamontBaseBadge = 18;
const double kSalvamontRefugeBadge = 16;
const double kSalvamontMinZoom = 9;
const double kSalvamontRefugeMinZoom = 11;

class SalvamontMapLayer extends ConsumerStatefulWidget {
  const SalvamontMapLayer({
    super.key,
    this.forceVisible = false,
    this.refLat,
    this.refLon,
    this.refEle,
    this.isTrailRef = false,
    this.isRo = true,
    this.onRouteToPoint,
  });

  final bool forceVisible;
  final double? refLat;
  final double? refLon;
  final double? refEle;
  final bool isTrailRef;
  final bool isRo;
  final ValueChanged<SalvamontPoint>? onRouteToPoint;

  @override
  ConsumerState<SalvamontMapLayer> createState() => _SalvamontMapLayerState();
}

class _SalvamontMapLayerState extends ConsumerState<SalvamontMapLayer> {
  SalvamontDataset? _cachedDataset;
  List<ml.Marker> _allMarkers = const [];
  List<ml.Marker> _basesOnlyMarkers = const [];

  void _rebuildMarkersIfNeeded(SalvamontDataset dataset) {
    if (identical(_cachedDataset, dataset)) return;
    _cachedDataset = dataset;

    ml.Marker buildMarker(SalvamontPoint pt) {
      final isRefuge = pt.isRefuge;
      final dim = isRefuge ? kSalvamontRefugeBadge : kSalvamontBaseBadge;
      return ml.Marker(
        point: ml.Geographic(lat: pt.lat, lon: pt.lon),
        size: const Size(kSalvamontTapTarget, kSalvamontTapTarget),
        child: MapMarkerGestures(
          key: ValueKey<String>('salvamont-marker-${pt.id}'),
          onTap: () {
            if (!mounted) return;
            showSalvamontPointSheet(
              context,
              point: pt,
              dataset: dataset,
              refLat: widget.refLat,
              refLon: widget.refLon,
              refEle: widget.refEle,
              isTrailRef: widget.isTrailRef,
              isRo: widget.isRo,
              onRouteToPoint: widget.onRouteToPoint,
            );
          },
          child: Center(
            child: SizedBox(
              key: ValueKey<String>('salvamont-badge-${pt.id}'),
              width: dim,
              height: dim,
              child: Container(
                decoration: BoxDecoration(
                  color: isRefuge ? const Color(0xFF334155) : Colors.white,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: isRefuge ? Colors.white : const Color(0xFFC8261B),
                    width: isRefuge ? 1.5 : 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(
                    isRefuge
                        ? Icons.night_shelter_rounded
                        : Icons.local_hospital_rounded,
                    color: isRefuge ? Colors.white : const Color(0xFFC8261B),
                    size: isRefuge ? 10 : 11,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    _allMarkers = [for (final p in dataset.points) buildMarker(p)];
    _basesOnlyMarkers = [
      for (final p in dataset.points)
        if (!p.isRefuge) buildMarker(p),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.forceVisible || ref.watch(showSalvamontLayerProvider);
    if (!enabled) return const SizedBox.shrink();

    final camera = ml.MapCamera.maybeOf(context);
    if (camera == null || camera.zoom < kSalvamontMinZoom) {
      return const SizedBox.shrink();
    }

    final ds = ref.watch(salvamontDatasetProvider).value;
    if (ds == null) return const SizedBox.shrink();

    _rebuildMarkersIfNeeded(ds);
    final markers = camera.zoom >= kSalvamontRefugeMinZoom
        ? _allMarkers
        : _basesOnlyMarkers;
    return ScreenMarkerLayer(markers: markers);
  }
}
