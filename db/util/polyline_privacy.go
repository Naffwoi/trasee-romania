package util

import (
	"fmt"
	"math"

	"github.com/pocketbase/pocketbase/core"
	"github.com/twpayne/go-polyline"
)

const (
	// DefaultPrivacyTrimMeters is the distance dropped from both ends of a public
	// summit log polyline when show_start is disabled (RD6-7).
	DefaultPrivacyTrimMeters = 200.0
	// MaxPublicPolylinePoints caps the vertex count of encoded public summit log
	// polylines so feed payloads remain compact.
	MaxPublicPolylinePoints = 500
)

// TrimPolylineEnds drops the first trimMeters and last trimMeters along cumulative
// haversine distance, linearly interpolating the cut points so sparse vertices do
// not jump awkwardly. Returns nil if len(coords) < 2 or total track length <= 2*trimMeters.
func TrimPolylineEnds(coords [][2]float64, trimMeters float64) [][2]float64 {
	n := len(coords)
	if n < 2 || math.IsNaN(trimMeters) || math.IsInf(trimMeters, 0) {
		return nil
	}
	if trimMeters <= 0 {
		out := make([][2]float64, n)
		copy(out, coords)
		return out
	}

	cum := make([]float64, n)
	total := 0.0
	for i := 1; i < n; i++ {
		d := HaversineDistanceMeters(coords[i-1][0], coords[i-1][1], coords[i][0], coords[i][1])
		if !math.IsNaN(d) && !math.IsInf(d, 0) && d > 0 {
			total += d
		}
		cum[i] = total
	}
	if total <= 2*trimMeters+1e-6 {
		return nil
	}

	startDist := trimMeters
	endDist := total - trimMeters

	startPt := interpolateCoordAtDistance(coords, cum, startDist)
	endPt := interpolateCoordAtDistance(coords, cum, endDist)

	out := make([][2]float64, 0, n)
	out = append(out, startPt)
	for i := 1; i < n-1; i++ {
		if cum[i] > startDist && cum[i] < endDist {
			out = append(out, coords[i])
		}
	}
	out = append(out, endPt)
	return out
}

func interpolateCoordAtDistance(coords [][2]float64, cum []float64, targetDist float64) [2]float64 {
	if targetDist <= 0 {
		return coords[0]
	}
	last := len(coords) - 1
	if targetDist >= cum[last] {
		return coords[last]
	}
	for i := 1; i <= last; i++ {
		if cum[i] < targetDist {
			continue
		}
		prevD := cum[i-1]
		nextD := cum[i]
		span := nextD - prevD
		if span <= 0 {
			return coords[i]
		}
		ratio := (targetDist - prevD) / span
		return [2]float64{
			coords[i-1][0] + (coords[i][0]-coords[i-1][0])*ratio,
			coords[i-1][1] + (coords[i][1]-coords[i-1][1])*ratio,
		}
	}
	return coords[last]
}

// SimplifyToMaxPoints simplifies coords using iterative Ramer-Douglas-Peucker
// (with uniform index fallback if needed) so that len(result) <= maxPoints while
// preserving the first and last endpoints whenever len(coords) >= 2 and maxPoints >= 2.
func SimplifyToMaxPoints(coords [][2]float64, maxPoints int) [][2]float64 {
	n := len(coords)
	if maxPoints <= 0 || n == 0 {
		return nil
	}
	if n <= maxPoints {
		out := make([][2]float64, n)
		copy(out, coords)
		return out
	}
	if maxPoints == 1 {
		return [][2]float64{coords[0]}
	}
	if maxPoints == 2 {
		return [][2]float64{coords[0], coords[n-1]}
	}

	// Exponential search to find an RDP tolerance yielding <= maxPoints.
	loTol := 0.0
	hiTol := 1.0
	best := SimplifyLatLonMeters(coords, hiTol)
	for step := 0; step < 24 && len(best) > maxPoints; step++ {
		loTol = hiTol
		hiTol *= 2.0
		best = SimplifyLatLonMeters(coords, hiTol)
	}

	if len(best) <= maxPoints {
		// Refine with binary search so we keep good geometric detail close to maxPoints.
		if loTol > 0 {
			for i := 0; i < 6; i++ {
				mid := (loTol + hiTol) * 0.5
				cand := SimplifyLatLonMeters(coords, mid)
				if len(cand) <= maxPoints {
					best = cand
					hiTol = mid
				} else {
					loTol = mid
				}
			}
		}
		return best
	}

	// Defensive uniform decimation preserving endpoints if RDP could not shrink further.
	out := make([][2]float64, maxPoints)
	out[0] = coords[0]
	out[maxPoints-1] = coords[n-1]
	for i := 1; i < maxPoints-1; i++ {
		idx := int(math.Round(float64(i) * float64(n-1) / float64(maxPoints-1)))
		if idx < 1 {
			idx = 1
		}
		if idx > n-2 {
			idx = n - 2
		}
		out[i] = coords[idx]
	}
	return out
}

// BuildPublicSummitPolyline builds the encoded public polyline for a summit log.
// When showStart is true, start and finish endpoints are kept intact; when showStart
// is false, DefaultPrivacyTrimMeters (200 m) is trimmed from both ends. The result is
// simplified to at most MaxPublicPolylinePoints (500) points and encoded with go-polyline.
// Raw GPX files are never modified.
func BuildPublicSummitPolyline(coords [][2]float64, showStart bool) string {
	if len(coords) < 2 {
		return ""
	}
	working := coords
	if !showStart {
		working = TrimPolylineEnds(working, DefaultPrivacyTrimMeters)
		if len(working) < 2 {
			return ""
		}
	}
	working = SimplifyToMaxPoints(working, MaxPublicPolylinePoints)
	if len(working) < 2 {
		return ""
	}
	encodedInput := make([][]float64, len(working))
	for i, pt := range working {
		encodedInput[i] = []float64{pt[0], pt[1]}
	}
	return string(polyline.EncodeCoords(encodedInput))
}

// ExtractRecordGPXCoords streams [lat, lon] coordinates from an unsaved or saved GPX
// file attached to r without loading an XML DOM tree or modifying the GPX file.
func ExtractRecordGPXCoords(app core.App, r *core.Record) ([][2]float64, error) {
	if app == nil || r == nil {
		return nil, nil
	}
	reader, cleanup, err := openRecordGPXReader(app, r)
	if err != nil {
		return nil, err
	}
	if reader == nil {
		return nil, nil
	}
	defer cleanup()

	streamed, err := StreamGPXData(reader)
	if err != nil {
		return nil, fmt.Errorf("parse gpx stream: %w", err)
	}

	var coords [][2]float64
	if len(streamed.TrackSegments) > 0 {
		for _, seg := range streamed.TrackSegments {
			coords = append(coords, seg...)
		}
	} else if len(streamed.RouteSegments) > 0 {
		for _, seg := range streamed.RouteSegments {
			coords = append(coords, seg...)
		}
	}
	return coords, nil
}
