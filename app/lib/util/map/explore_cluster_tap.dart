const int kExploreClusterOpenListThreshold = 20;

bool shouldOpenListAfterClusterTap({required int? pointCount}) {
  if (pointCount == null) return false;
  return pointCount > 0 && pointCount < kExploreClusterOpenListThreshold;
}

int? clusterPointCountFromProperties(Map<Object?, Object?> props) {
  final raw = props['point_count'];
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw);
  return null;
}
