package env

import (
	"cmp"
	"math"
	"slices"
)

type windLevel struct {
	heightM  float64
	speedKmh float64
}

func isFiniteFloat(v float64) bool {
	return !math.IsNaN(v) && !math.IsInf(v, 0)
}

// ridgeWindAt linearly interpolates wind speed at eleM between available pressure
// levels sorted by geopotential height, clamping outside the lowest/highest level
// and skipping missing (height <= 0) or non-finite entries.
func ridgeWindAt(eleM float64, levels []windLevel) float64 {
	if !isFiniteFloat(eleM) || len(levels) == 0 {
		return 0
	}
	valid := make([]windLevel, 0, len(levels))
	for _, lv := range levels {
		if !isFiniteFloat(lv.heightM) || !isFiniteFloat(lv.speedKmh) || lv.heightM <= 0 || lv.speedKmh < 0 {
			continue
		}
		valid = append(valid, lv)
	}
	if len(valid) == 0 {
		return 0
	}
	slices.SortFunc(valid, func(a, b windLevel) int {
		return cmp.Compare(a.heightM, b.heightM)
	})
	if eleM <= valid[0].heightM {
		return valid[0].speedKmh
	}
	last := valid[len(valid)-1]
	if eleM >= last.heightM {
		return last.speedKmh
	}
	for i := 0; i < len(valid)-1; i++ {
		lo, hi := valid[i], valid[i+1]
		if eleM >= lo.heightM && eleM <= hi.heightM {
			span := hi.heightM - lo.heightM
			if span <= 0 {
				return lo.speedKmh
			}
			t := (eleM - lo.heightM) / span
			return lo.speedKmh + t*(hi.speedKmh-lo.speedKmh)
		}
	}
	return last.speedKmh
}
