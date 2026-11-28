import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/navigation/cooperative_gps_fusion.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

void main() {
  test('a recording fuses with a co-located group member (B4 feeds recordings too)', () {
    final now = DateTime.utc(2026, 11, 22, 10);
    final nowMs = now.millisecondsSinceEpoch;
    final c = NavTrackProgressController(
      isRecording: true,
      demGrid: DemTileGrid(),
      isActive: () => true,
      isFrozen: () => false,
      isOnline: () => false,
      isLiveConfigured: () => false,
      localeCode: () => 'ro',
      userAltitudeM: () => null,
      currentGeoFix: () => null,
      lastInterpolatedPosition: () => null,
      onAnimateMarkerTo: (_, _, _) {},
      onPushOffTrailSource: (_) {},
      onPushOffTrailGeoJson: (_) {},
      onOffTrailAlert: (_, _) {},
      resolvePeerObservations: (_) => <PeerGpsObservation>[
        PeerGpsObservation(memberId: 'peer-1', lat: 45.00009, lon: 25.0, accuracy: 5.0, updatedAtMs: nowMs - 2000),
      ],
      clock: () => now,
    );
    addTearDown(c.dispose);
    final fused = c.fuseIncomingFix(
      SelfGpsObservation(lat: 45.0, lon: 25.0, accuracy: 20.0, timestampMs: nowMs),
      rawAccuracy: 20.0,
      nowMs: nowMs,
    );
    expect(fused, isNotNull);
    expect(fused!.source, FusedGpsSource.cooperative);
    expect(c.effectiveGpsAccuracy.value, lessThan(20.0));
  });
}
