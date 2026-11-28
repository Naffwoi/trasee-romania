package util

import "math"

// EarthRadiusMeters is the mean spherical Earth radius used across Dart,
// TypeScript, Go, and Python geo helpers (fixtures/geo/distance_vectors.json).
const EarthRadiusMeters = 6371000.0

// HaversineDistanceMeters returns the great-circle distance in metres between
// two WGS84 coordinates using the Haversine formula with EarthRadiusMeters.
func HaversineDistanceMeters(lat1 float64, lon1 float64, lat2 float64, lon2 float64) float64 {
	lat1Rad := lat1 * math.Pi / 180
	lat2Rad := lat2 * math.Pi / 180
	dLat := (lat2 - lat1) * math.Pi / 180
	dLon := (lon2 - lon1) * math.Pi / 180

	sinLat := math.Sin(dLat / 2)
	sinLon := math.Sin(dLon / 2)

	h := sinLat*sinLat + math.Cos(lat1Rad)*math.Cos(lat2Rad)*sinLon*sinLon
	if h < 0 {
		h = 0
	} else if h > 1 {
		h = 1
	}
	return 2 * EarthRadiusMeters * math.Atan2(math.Sqrt(h), math.Sqrt(1-h))
}

// HaversineDistance returns the great-circle distance in metres between two
// WGS84 coordinates. Alias of HaversineDistanceMeters kept for existing callers.
func HaversineDistance(lat1 float64, lon1 float64, lat2 float64, lon2 float64) float64 {
	return HaversineDistanceMeters(lat1, lon1, lat2, lon2)
}

// PointToSegmentProjectionMeters projects (pLat, pLon) onto the segment
// (startLat, startLon) -> (endLat, endLon) in a local equirectangular tangent
// frame centred at (pLat, pLon), returning (offTrackMeters, clampedT).
func PointToSegmentProjectionMeters(
	pLat float64,
	pLon float64,
	startLat float64,
	startLon float64,
	endLat float64,
	endLon float64,
) (float64, float64) {
	latRad := pLat * math.Pi / 180
	cosLat := math.Cos(latRad)
	toXY := func(lat, lon float64) (float64, float64) {
		x := (lon - pLon) * math.Pi / 180 * cosLat * EarthRadiusMeters
		y := (lat - pLat) * math.Pi / 180 * EarthRadiusMeters
		return x, y
	}

	startX, startY := toXY(startLat, startLon)
	endX, endY := toXY(endLat, endLon)
	dx := endX - startX
	dy := endY - startY
	lengthSquared := dx*dx + dy*dy
	if lengthSquared == 0 {
		return math.Hypot(startX, startY), 0
	}
	t := -(startX*dx + startY*dy) / lengthSquared
	if t < 0 {
		t = 0
	} else if t > 1 {
		t = 1
	}
	closestX := startX + t*dx
	closestY := startY + t*dy
	return math.Hypot(closestX, closestY), t
}
