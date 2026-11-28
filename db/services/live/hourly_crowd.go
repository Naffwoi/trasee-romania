package live

import (
	"sort"
	"strings"
	"time"
)

const (
	// HourlyCrowdMinDevices is the minimum number of distinct devices (and rounded daily
	// average) required before an hourly crowd bucket is revealed; smaller buckets return 0.
	HourlyCrowdMinDevices = 3
	// HourlyCrowdWindowDays is the rolling UTC calendar-day window for hourly crowd averages.
	HourlyCrowdWindowDays = 14
)

// HourlyCrowdBucket represents the anonymized 14-day average hiker count for a UTC hour (0..23).
// Hours below HourlyCrowdMinDevices are suppressed to 0 and never expose device hashes or coords.
type HourlyCrowdBucket struct {
	Hour      int `json:"hour"`
	AvgHikers int `json:"avgHikers"`
}

type hourlyDayBuckets struct {
	hours [24]map[string]struct{}
}

// persistedHourlyCrowdBucket serializes a single (trail, day, hour) distinct-device set
// for local snapshot persistence without storing coordinates or user identifiers.
type persistedHourlyCrowdBucket struct {
	TrailID      string   `json:"trailId"`
	DayKey       string   `json:"dayKey"`
	Hour         int      `json:"hour"`
	DeviceHashes []string `json:"deviceHashes"`
}

func hourlyCrowdDayKey(t time.Time) string {
	return t.UTC().Format("20060102")
}

func hourlyCrowdCutoffDay(now time.Time) string {
	return now.UTC().AddDate(0, 0, -(HourlyCrowdWindowDays - 1)).Format("20060102")
}

func isValidHourlyDayKey(dayKey string) bool {
	if len(dayKey) != 8 {
		return false
	}
	parsed, err := time.Parse("20060102", dayKey)
	if err != nil {
		return false
	}
	return parsed.Format("20060102") == dayKey
}

func isHourlyCrowdDayInWindow(dayKey string, now time.Time) bool {
	if !isValidHourlyDayKey(dayKey) {
		return false
	}
	return dayKey >= hourlyCrowdCutoffDay(now) && dayKey <= hourlyCrowdDayKey(now)
}

// HasHourlyCrowdSignal reports whether at least one hour bucket meets the privacy floor (>= 3).
func HasHourlyCrowdSignal(buckets []HourlyCrowdBucket) bool {
	for _, b := range buckets {
		if b.AvgHikers >= HourlyCrowdMinDevices {
			return true
		}
	}
	return false
}

// recordHourlyPresence tracks distinct deviceHash observations per (trailID, YYYYMMDD, hourUTC).
// Callers must NOT hold any presence shard lock when invoking this method (leaf lock).
func (s *LiveMemoryStore) recordHourlyPresence(trailID, deviceHash string, observedAt time.Time) {
	tid := strings.TrimSpace(trailID)
	dh := strings.TrimSpace(deviceHash)
	if tid == "" || dh == "" || observedAt.IsZero() {
		return
	}
	utc := observedAt.UTC()
	dayKey := hourlyCrowdDayKey(utc)
	hour := utc.Hour()
	if hour < 0 || hour > 23 {
		return
	}

	s.hourlyCrowdMu.Lock()
	defer s.hourlyCrowdMu.Unlock()
	if s.hourlyCrowd == nil {
		s.hourlyCrowd = make(map[string]map[string]*hourlyDayBuckets)
	}
	days, ok := s.hourlyCrowd[tid]
	if !ok {
		days = make(map[string]*hourlyDayBuckets, HourlyCrowdWindowDays)
		s.hourlyCrowd[tid] = days
	}
	dayBucket, ok := days[dayKey]
	if !ok {
		dayBucket = &hourlyDayBuckets{}
		days[dayKey] = dayBucket
	}
	hset := dayBucket.hours[hour]
	if hset == nil {
		hset = make(map[string]struct{}, 4)
		dayBucket.hours[hour] = hset
	}
	hset[dh] = struct{}{}
}

func (s *LiveMemoryStore) exportHourlyCrowdSnapshot(now time.Time) []persistedHourlyCrowdBucket {
	if now.IsZero() {
		now = time.Now().UTC()
	}
	cutoffDay := hourlyCrowdCutoffDay(now)
	todayKey := hourlyCrowdDayKey(now)

	s.hourlyCrowdMu.RLock()
	var out []persistedHourlyCrowdBucket
	for tid, days := range s.hourlyCrowd {
		for dayKey, bucket := range days {
			if dayKey < cutoffDay || dayKey > todayKey {
				continue
			}
			for h := 0; h < 24; h++ {
				hset := bucket.hours[h]
				if len(hset) == 0 {
					continue
				}
				hashes := make([]string, 0, len(hset))
				for dh := range hset {
					hashes = append(hashes, dh)
				}
				sort.Strings(hashes)
				out = append(out, persistedHourlyCrowdBucket{
					TrailID:      tid,
					DayKey:       dayKey,
					Hour:         h,
					DeviceHashes: hashes,
				})
			}
		}
	}
	s.hourlyCrowdMu.RUnlock()

	sort.Slice(out, func(i, j int) bool {
		if out[i].TrailID != out[j].TrailID {
			return out[i].TrailID < out[j].TrailID
		}
		if out[i].DayKey != out[j].DayKey {
			return out[i].DayKey < out[j].DayKey
		}
		return out[i].Hour < out[j].Hour
	})
	return out
}

func (s *LiveMemoryStore) restoreHourlyCrowdSnapshot(buckets []persistedHourlyCrowdBucket, now time.Time) {
	if len(buckets) == 0 {
		return
	}
	if now.IsZero() {
		now = time.Now().UTC()
	}

	s.hourlyCrowdMu.Lock()
	defer s.hourlyCrowdMu.Unlock()
	if s.hourlyCrowd == nil {
		s.hourlyCrowd = make(map[string]map[string]*hourlyDayBuckets)
	}
	for _, b := range buckets {
		tid := strings.TrimSpace(b.TrailID)
		if tid == "" || b.Hour < 0 || b.Hour > 23 || !isHourlyCrowdDayInWindow(b.DayKey, now) {
			continue
		}
		days, ok := s.hourlyCrowd[tid]
		if !ok {
			days = make(map[string]*hourlyDayBuckets, HourlyCrowdWindowDays)
			s.hourlyCrowd[tid] = days
		}
		dayBucket, ok := days[b.DayKey]
		if !ok {
			dayBucket = &hourlyDayBuckets{}
			days[b.DayKey] = dayBucket
		}
		hset := dayBucket.hours[b.Hour]
		for _, rawDH := range b.DeviceHashes {
			dh := strings.TrimSpace(rawDH)
			if dh == "" {
				continue
			}
			if hset == nil {
				hset = make(map[string]struct{}, len(b.DeviceHashes))
				dayBucket.hours[b.Hour] = hset
			}
			hset[dh] = struct{}{}
		}
	}
}
