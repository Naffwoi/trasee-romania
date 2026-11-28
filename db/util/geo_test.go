package util

import (
	"encoding/json"
	"math"
	"os"
	"path/filepath"
	"testing"
)

type goldenDistanceVector struct {
	ID             string  `json:"id"`
	Description    string  `json:"description"`
	Lat1           float64 `json:"lat1"`
	Lon1           float64 `json:"lon1"`
	Lat2           float64 `json:"lat2"`
	Lon2           float64 `json:"lon2"`
	ExpectedMeters float64 `json:"expectedMeters"`
}

type goldenDistanceFixture struct {
	EarthRadiusMeters float64                `json:"earthRadiusMeters"`
	ToleranceMeters   float64                `json:"toleranceMeters"`
	Vectors           []goldenDistanceVector `json:"vectors"`
}

func TestHaversineDistanceGoldenVectors(t *testing.T) {
	fixturePath := filepath.Join("..", "..", "fixtures", "geo", "distance_vectors.json")
	raw, err := os.ReadFile(fixturePath)
	if err != nil {
		t.Fatalf("read golden fixture %s: %v", fixturePath, err)
	}
	var fixture goldenDistanceFixture
	if err := json.Unmarshal(raw, &fixture); err != nil {
		t.Fatalf("parse golden fixture: %v", err)
	}
	if fixture.EarthRadiusMeters != EarthRadiusMeters {
		t.Fatalf("earthRadiusMeters = %v, want %v", fixture.EarthRadiusMeters, EarthRadiusMeters)
	}
	if len(fixture.Vectors) != 10 {
		t.Fatalf("len(vectors) = %d, want 10", len(fixture.Vectors))
	}

	for _, v := range fixture.Vectors {
		t.Run(v.ID, func(t *testing.T) {
			got := HaversineDistanceMeters(v.Lat1, v.Lon1, v.Lat2, v.Lon2)
			if math.Abs(got-v.ExpectedMeters) > fixture.ToleranceMeters {
				t.Fatalf("HaversineDistanceMeters(%s) = %.6f, want %.6f (tol %.6f)",
					v.ID, got, v.ExpectedMeters, fixture.ToleranceMeters)
			}
			alias := HaversineDistance(v.Lat1, v.Lon1, v.Lat2, v.Lon2)
			if alias != got {
				t.Fatalf("HaversineDistance alias = %.6f, want %.6f", alias, got)
			}
			rev := HaversineDistanceMeters(v.Lat2, v.Lon2, v.Lat1, v.Lon1)
			if math.Abs(rev-got) > 1e-6 {
				t.Fatalf("symmetry failed for %s: rev=%.6f, fwd=%.6f", v.ID, rev, got)
			}
		})
	}
}

func TestPointToSegmentProjectionMeters(t *testing.T) {
	offTrack, frac := PointToSegmentProjectionMeters(45.41, 25.505, 45.40, 25.50, 45.40, 25.51)
	if math.Abs(frac-0.5) > 1e-4 {
		t.Fatalf("expected midpoint fraction ~0.5, got %v", frac)
	}
	if math.Abs(offTrack-1111.95) > 5.0 {
		t.Fatalf("expected offTrack ~1112m, got %v", offTrack)
	}

	_, clampedZero := PointToSegmentProjectionMeters(45.40, 25.49, 45.40, 25.50, 45.40, 25.51)
	if clampedZero != 0 {
		t.Fatalf("expected clamped t=0, got %v", clampedZero)
	}

	_, degenerate := PointToSegmentProjectionMeters(45.41, 25.50, 45.40, 25.50, 45.40, 25.50)
	if degenerate != 0 {
		t.Fatalf("expected degenerate t=0, got %v", degenerate)
	}
}
