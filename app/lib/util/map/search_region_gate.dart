/// Returns true when the new visible map region is close enough to the last
/// searched one that re-querying clusters/trails would be redundant (for
/// example, repeated `MapEventCameraIdle` callbacks while following GPS).
bool isSameSearchRegion({
  required double lastWest,
  required double lastSouth,
  required double lastEast,
  required double lastNorth,
  required double lastZoom,
  required double west,
  required double south,
  required double east,
  required double north,
  required double zoom,
}) {
  if ((zoom - lastZoom).abs() >= 0.25) return false;

  final lastWidth = (lastEast - lastWest).abs();
  final lastHeight = (lastNorth - lastSouth).abs();
  if (lastWidth <= 0 || lastHeight <= 0) return false;

  final width = (east - west).abs();
  final height = (north - south).abs();
  if (width <= 0 || height <= 0) return false;

  final lastCenterLng = (lastWest + lastEast) / 2;
  final lastCenterLat = (lastSouth + lastNorth) / 2;
  final centerLng = (west + east) / 2;
  final centerLat = (south + north) / 2;

  if ((centerLng - lastCenterLng).abs() >= lastWidth * 0.15) return false;
  if ((centerLat - lastCenterLat).abs() >= lastHeight * 0.15) return false;

  if ((width - lastWidth).abs() >= lastWidth * 0.15) return false;
  if ((height - lastHeight).abs() >= lastHeight * 0.15) return false;

  return true;
}
