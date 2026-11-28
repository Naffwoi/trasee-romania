import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

class TrailNearbyPlacesRequest {
  final String trailId;
  final double? startLat;
  final double? startLon;
  final List<(double, double)> track;

  const TrailNearbyPlacesRequest({
    required this.trailId,
    this.startLat,
    this.startLon,
    this.track = const [],
  });

  @override
  bool operator ==(Object other) =>
      other is TrailNearbyPlacesRequest &&
      other.trailId == trailId &&
      other.startLat == startLat &&
      other.startLon == startLon &&
      other.track.length == track.length;

  @override
  int get hashCode => Object.hash(trailId, startLat, startLon, track.length);
}

final trailNearbyPlacesServiceProvider = Provider<TrailNearbyPlacesService>(
  (ref) => const TrailNearbyPlacesService(),
);

final trailNearbyPlacesProvider = FutureProvider.autoDispose
    .family<TrailNearbyPlaces, TrailNearbyPlacesRequest>((ref, req) async {
      final api = ref.watch(apiProvider);
      final service = ref.watch(trailNearbyPlacesServiceProvider);
      return service.fetch(
        api: api,
        trailId: req.trailId,
        startLat: req.startLat,
        startLon: req.startLon,
        track: req.track,
      );
    });
