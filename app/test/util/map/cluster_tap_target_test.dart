import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/trail_markers.dart';
import 'package:hiiko/util/map/cluster_tap_target.dart';

void main() {
  group('clusterBoxFromProperties', () {
    test('reads a valid box from numeric properties', () {
      final box = clusterBoxFromProperties({
        'bbox_w': 7.0,
        'bbox_s': 47.0,
        'bbox_e': 7.6,
        'bbox_n': 47.2,
      });
      expect(box, (west: 7.0, south: 47.0, east: 7.6, north: 47.2));
    });

    test('accepts ints and numeric strings', () {
      final box = clusterBoxFromProperties({
        'bbox_w': 7,
        'bbox_s': '47',
        'bbox_e': '7.6',
        'bbox_n': 47.2,
      });
      expect(box, (west: 7.0, south: 47.0, east: 7.6, north: 47.2));
    });

    test('returns null when a side is missing', () {
      expect(
        clusterBoxFromProperties({'bbox_w': 7.0, 'bbox_s': 47.0}),
        isNull,
      );
    });

    test('returns null when all trails share one point', () {
      expect(
        clusterBoxFromProperties({
          'bbox_w': 7.0,
          'bbox_s': 47.0,
          'bbox_e': 7.0,
          'bbox_n': 47.0,
        }),
        isNull,
      );
    });

    test('returns null for an inverted box', () {
      expect(
        clusterBoxFromProperties({
          'bbox_w': 8.0,
          'bbox_s': 47.0,
          'bbox_e': 7.0,
          'bbox_n': 47.2,
        }),
        isNull,
      );
    });
  });

  group('cluster tap zoom cap & picker trigger', () {
    test('caps fallback zoom at 15.5', () {
      expect(cappedClusterTapZoom(10.0), 13.0);
      expect(cappedClusterTapZoom(13.5), 15.5);
      expect(cappedClusterTapZoom(15.5), 15.5);
      expect(cappedClusterTapZoom(17.0), 15.5);
    });

    test('computes box max span', () {
      expect(clusterBoxMaxSpan(null), 0.0);
      expect(
        clusterBoxMaxSpan((west: 25.0, south: 45.0, east: 25.01, north: 45.02)),
        closeTo(0.02, 1e-9),
      );
    });

    test('opens picker at zoom >= 14.5 or when span < 0.0015 deg', () {
      const wideBox = (west: 25.0, south: 45.0, east: 25.05, north: 45.05);
      const tightBox = (west: 25.5, south: 45.4, east: 25.5008, north: 45.4008);

      expect(shouldOpenClusterPicker(currentZoom: 12.0, box: wideBox), isFalse);
      expect(shouldOpenClusterPicker(currentZoom: 14.5, box: wideBox), isTrue);
      expect(shouldOpenClusterPicker(currentZoom: 16.0, box: null), isTrue);
      expect(shouldOpenClusterPicker(currentZoom: 11.0, box: tightBox), isTrue);
      expect(shouldOpenClusterPicker(currentZoom: 11.0, box: null), isFalse);
    });

    test('spiderfies co-located unclustered trail markers', () {
      final features = [
        {
          'properties': {'id': 't1', 'point_count': 1},
          'geometry': {
            'coordinates': [25.5310, 45.4180],
          },
        },
        {
          'properties': {'id': 't2', 'point_count': 1},
          'geometry': {
            'coordinates': [25.53102, 45.41801],
          },
        },
        {
          'properties': {'id': 't3', 'point_count': 1},
          'geometry': {
            'coordinates': [25.6000, 45.5000],
          },
        },
      ];

      final resolved = resolveUnclusteredMarkerPositions(features);
      expect(resolved, hasLength(3));
      final p1 = resolved[0];
      final p2 = resolved[1];
      final p3 = resolved[2];
      // Co-located markers are pushed apart so they do not share exact coordinates.
      expect((p1.lat - p2.lat).abs() + (p1.lon - p2.lon).abs(), greaterThan(0.0002));
      // Isolated marker keeps its exact coordinates.
      expect(p3.lat, 45.5000);
      expect(p3.lon, 25.6000);
    });
  });
}
