package util

import (
	"math"
	"testing"

	"github.com/twpayne/go-polyline"
)

// makeLinearNorthTrack builds a track heading due north from baseLat/baseLon
// of totalLengthMeters split into segments uniform steps.
func makeLinearNorthTrack(baseLat, baseLon, totalLengthMeters float64, segments int) [][2]float64 {
	// 1 degree of latitude is approx 111194.9266m on our EarthRadiusMeters sphere.
	metersPerDegLat := (math.Pi / 180.0) * EarthRadiusMeters
	pts := make([][2]float64, segments+1)
	for i := 0; i <= segments; i++ {
		dist := totalLengthMeters * float64(i) / float64(segments)
		pts[i] = [2]float64{baseLat + dist/metersPerDegLat, baseLon}
	}
	return pts
}

func TestTrimPolylineEndsDrops200mFromBothEndsWithLinearInterpolation(t *testing.T) {
	// Sparse 1000m track (only 3 vertices: 0m, 500m, 1000m) tests linear cut interpolation.
	track := makeLinearNorthTrack(45.4000, 25.5000, 1000.0, 2)
	trimmed := TrimPolylineEnds(track, DefaultPrivacyTrimMeters)
	if len(trimmed) < 2 {
		t.Fatalf("expected trimmed track with >= 2 points, got %d", len(trimmed))
	}

	startOffset := HaversineDistanceMeters(track[0][0], track[0][1], trimmed[0][0], trimmed[0][1])
	endOffset := HaversineDistanceMeters(track[len(track)-1][0], track[len(track)-1][1], trimmed[len(trimmed)-1][0], trimmed[len(trimmed)-1][1])
	remainingLen := segmentLengthMeters(trimmed)

	if math.Abs(startOffset-200.0) > 1.0 {
		t.Fatalf("start offset = %.2fm, want ~200m", startOffset)
	}
	if math.Abs(endOffset-200.0) > 1.0 {
		t.Fatalf("end offset = %.2fm, want ~200m", endOffset)
	}
	if math.Abs(remainingLen-600.0) > 2.0 {
		t.Fatalf("remaining track length = %.2fm, want ~600m", remainingLen)
	}
	// Middle vertex at 500m should be preserved between start (200m) and end (800m).
	if len(trimmed) != 3 {
		t.Fatalf("expected 3 vertices [200m, 500m, 800m], got %d: %+v", len(trimmed), trimmed)
	}
}

func TestTrimPolylineEndsShortTrackReturnsNil(t *testing.T) {
	for _, length := range []float64{0, 100, 399, 400} {
		track := makeLinearNorthTrack(45.4000, 25.5000, length, 10)
		if got := TrimPolylineEnds(track, DefaultPrivacyTrimMeters); got != nil {
			t.Fatalf("track len=%.1fm <= 400m: got %d pts, want nil", length, len(got))
		}
	}
	if got := TrimPolylineEnds(nil, DefaultPrivacyTrimMeters); got != nil {
		t.Fatalf("nil coords returned %v, want nil", got)
	}
	if got := TrimPolylineEnds([][2]float64{{45.4, 25.5}}, DefaultPrivacyTrimMeters); got != nil {
		t.Fatalf("single coord returned %v, want nil", got)
	}
}

func TestSimplifyToMaxPointsCapsAt500AndPreservesEndpoints(t *testing.T) {
	// 2500-point wiggly track so RDP actually has geometry to simplify.
	const totalPts = 2500
	track := make([][2]float64, totalPts)
	for i := 0; i < totalPts; i++ {
		lat := 45.4000 + float64(i)*0.0001
		lon := 25.5000 + math.Sin(float64(i)*0.2)*0.0005
		track[i] = [2]float64{lat, lon}
	}

	simplified := SimplifyToMaxPoints(track, MaxPublicPolylinePoints)
	if len(simplified) > MaxPublicPolylinePoints {
		t.Fatalf("len(simplified) = %d, want <= %d", len(simplified), MaxPublicPolylinePoints)
	}
	if len(simplified) < 2 {
		t.Fatalf("len(simplified) = %d, want >= 2", len(simplified))
	}
	if simplified[0] != track[0] {
		t.Fatalf("start endpoint changed: got %v, want %v", simplified[0], track[0])
	}
	if simplified[len(simplified)-1] != track[len(track)-1] {
		t.Fatalf("end endpoint changed: got %v, want %v", simplified[len(simplified)-1], track[len(track)-1])
	}

	// Short input is copied unmodified.
	short := track[:10]
	kept := SimplifyToMaxPoints(short, MaxPublicPolylinePoints)
	if len(kept) != 10 || kept[0] != short[0] || kept[9] != short[9] {
		t.Fatalf("short track unexpectedly altered: len=%d", len(kept))
	}
}

func TestBuildPublicSummitPolylineShowStartTrueAndFalse(t *testing.T) {
	// 2 km track with 1200 points.
	track := makeLinearNorthTrack(45.4000, 25.5000, 2000.0, 1200)
	// Add gentle curvature so points stay interesting.
	for i := 1; i < len(track)-1; i++ {
		track[i][1] += math.Sin(float64(i)*0.05) * 0.0003
	}
	origStart := track[0]
	origEnd := track[len(track)-1]

	// showStart == true: endpoints intact (within 1e-5 polyline precision ~1.1m).
	encodedFull := BuildPublicSummitPolyline(track, true)
	if encodedFull == "" {
		t.Fatal("BuildPublicSummitPolyline(showStart=true) returned empty string")
	}
	decodedFull, _, err := polyline.DecodeCoords([]byte(encodedFull))
	if err != nil {
		t.Fatalf("decode full polyline: %v", err)
	}
	if len(decodedFull) < 2 || len(decodedFull) > MaxPublicPolylinePoints {
		t.Fatalf("full decoded len = %d, want [2..%d]", len(decodedFull), MaxPublicPolylinePoints)
	}
	if d := HaversineDistanceMeters(origStart[0], origStart[1], decodedFull[0][0], decodedFull[0][1]); d > 2.0 {
		t.Fatalf("showStart=true moved start endpoint by %.2fm, want <= 2m", d)
	}
	if d := HaversineDistanceMeters(origEnd[0], origEnd[1], decodedFull[len(decodedFull)-1][0], decodedFull[len(decodedFull)-1][1]); d > 2.0 {
		t.Fatalf("showStart=true moved end endpoint by %.2fm, want <= 2m", d)
	}

	// showStart == false: first & last 200m dropped.
	encodedTrimmed := BuildPublicSummitPolyline(track, false)
	if encodedTrimmed == "" {
		t.Fatal("BuildPublicSummitPolyline(showStart=false) returned empty string")
	}
	decodedTrimmed, _, err := polyline.DecodeCoords([]byte(encodedTrimmed))
	if err != nil {
		t.Fatalf("decode trimmed polyline: %v", err)
	}
	if len(decodedTrimmed) < 2 || len(decodedTrimmed) > MaxPublicPolylinePoints {
		t.Fatalf("trimmed decoded len = %d, want [2..%d]", len(decodedTrimmed), MaxPublicPolylinePoints)
	}
	startDist := HaversineDistanceMeters(origStart[0], origStart[1], decodedTrimmed[0][0], decodedTrimmed[0][1])
	endDist := HaversineDistanceMeters(origEnd[0], origEnd[1], decodedTrimmed[len(decodedTrimmed)-1][0], decodedTrimmed[len(decodedTrimmed)-1][1])
	if startDist < 150.0 {
		t.Fatalf("showStart=false did not trim start: distance from origStart = %.2fm", startDist)
	}
	if endDist < 150.0 {
		t.Fatalf("showStart=false did not trim end: distance from origEnd = %.2fm", endDist)
	}

	// Short <= 400m track returns empty when showStart=false, but non-empty when showStart=true.
	shortTrack := makeLinearNorthTrack(45.4000, 25.5000, 350.0, 20)
	if got := BuildPublicSummitPolyline(shortTrack, false); got != "" {
		t.Fatalf("short track with showStart=false = %q, want empty", got)
	}
	if got := BuildPublicSummitPolyline(shortTrack, true); got == "" {
		t.Fatal("short track with showStart=true should still encode")
	}

	// Ensure original input slice was never mutated.
	if track[0] != origStart || track[len(track)-1] != origEnd {
		t.Fatal("BuildPublicSummitPolyline mutated input slice")
	}
}
