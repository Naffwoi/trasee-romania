import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/explore_cluster_tap.dart';

void main() {
  group('explore_cluster_tap', () {
    test('shouldOpenListAfterClusterTap returns true below 20 and false at 20+', () {
      expect(shouldOpenListAfterClusterTap(pointCount: 12), isTrue);
      expect(shouldOpenListAfterClusterTap(pointCount: 19), isTrue);
      expect(shouldOpenListAfterClusterTap(pointCount: 20), isFalse);
      expect(shouldOpenListAfterClusterTap(pointCount: 45), isFalse);
      expect(shouldOpenListAfterClusterTap(pointCount: null), isFalse);
    });

    test('clusterPointCountFromProperties parses numeric and string counts', () {
      expect(clusterPointCountFromProperties({'point_count': 12}), 12);
      expect(clusterPointCountFromProperties({'point_count': '8'}), 8);
      expect(clusterPointCountFromProperties(const {}), isNull);
    });
  });
}
