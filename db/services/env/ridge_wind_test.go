package env

import (
	"math"
	"testing"
)

func TestRidgeWindAtInterpolatesBetweenLevels(t *testing.T) {
	levels := []windLevel{{heightM: 1409, speedKmh: 18.3}, {heightM: 1900, speedKmh: 32.0}, {heightM: 2956, speedKmh: 55.1}}
	got := ridgeWindAt(2505, levels)
	if math.Abs(got-45.2) > 0.3 {
		t.Fatalf("want about 45.2 km/h at 2505 m, got %.1f", got)
	}
}

func TestRidgeWindAtClampsOutsideTheLevels(t *testing.T) {
	levels := []windLevel{{1409, 18.3}, {1900, 32.0}, {2956, 55.1}}
	if got := ridgeWindAt(900, levels); got != 18.3 {
		t.Fatalf("below the lowest level: want 18.3, got %.1f", got)
	}
	if got := ridgeWindAt(3200, levels); got != 55.1 {
		t.Fatalf("above the highest level: want 55.1, got %.1f", got)
	}
}

func TestRidgeWindAtIgnoresMissingLevels(t *testing.T) {
	// A level with height 0 (the model did not return it) is skipped.
	levels := []windLevel{{0, 0}, {1900, 32.0}, {2956, 55.1}}
	if got := ridgeWindAt(1900, levels); got != 32.0 {
		t.Fatalf("want 32.0, got %.1f", got)
	}
	if got := ridgeWindAt(2000, nil); got != 0 {
		t.Fatalf("no levels: want 0, got %.1f", got)
	}
}

func TestRidgeWindAtHandlesUnsortedAndNonFiniteLevels(t *testing.T) {
	levels := []windLevel{
		{heightM: 2956, speedKmh: 55.1},
		{heightM: math.NaN(), speedKmh: 99.0},
		{heightM: 1409, speedKmh: 18.3},
		{heightM: 1900, speedKmh: math.Inf(1)},
		{heightM: 1900, speedKmh: 32.0},
	}
	got := ridgeWindAt(2505, levels)
	if math.Abs(got-45.2) > 0.3 {
		t.Fatalf("want about 45.2 km/h at 2505 m, got %.1f", got)
	}
}
