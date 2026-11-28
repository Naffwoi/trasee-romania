package live

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestHourlyCrowdPrivacyFloorTwoDevicesSuppressed(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 26, 15, 0, 0, 0, time.UTC)
	day1H9 := time.Date(2026, 11, 25, 9, 15, 0, 0, time.UTC)

	// (1) 2 distinct devices in hour 9 -> avgHikers MUST be strictly 0 (< HourlyCrowdMinDevices=3).
	for _, dh := range []string{"dev-alpha", "dev-beta"} {
		store.UpsertPresence(PresenceEntry{
			DeviceHash: dh,
			TrailID:    "trail-bucegi",
			Lat:        45.408123,
			Lon:        25.541987,
			LastSeen:   day1H9,
		})
	}
	// Repeat heartbeats from same 2 devices must NOT bypass the privacy floor.
	store.UpsertPresence(PresenceEntry{
		DeviceHash: "dev-alpha",
		TrailID:    "trail-bucegi",
		Lat:        45.409000,
		Lon:        25.542000,
		LastSeen:   day1H9.Add(20 * time.Minute),
	})

	buckets := store.HourlyCrowdAverage("trail-bucegi", now)
	if len(buckets) != 24 {
		t.Fatalf("len(HourlyCrowdAverage) = %d, want 24", len(buckets))
	}
	for h, b := range buckets {
		if b.Hour != h {
			t.Fatalf("buckets[%d].Hour = %d, want %d", h, b.Hour, h)
		}
		if b.AvgHikers != 0 {
			t.Fatalf("hour %d avgHikers = %d, want 0 (2 distinct devices must be suppressed)", h, b.AvgHikers)
		}
	}
	if HasHourlyCrowdSignal(buckets) {
		t.Fatal("HasHourlyCrowdSignal = true for suppressed 2-device trail, want false")
	}
}

func TestHourlyCrowdPrivacyFloorSingleDeviceAcrossFiveDaysSuppressed(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 26, 15, 0, 0, 0, time.UTC)

	// (2) 1 same device across 5 distinct days in hour 9 -> avgHikers MUST be 0.
	for d := 0; d < 5; d++ {
		ts := time.Date(2026, 11, 26-d, 9, 30, 0, 0, time.UTC)
		store.UpsertPresence(PresenceEntry{
			DeviceHash: "solo-regular-hiker-hash",
			TrailID:    "trail-fagaras",
			Lat:        45.601234,
			Lon:        24.612345,
			LastSeen:   ts,
		})
	}

	buckets := store.HourlyCrowdAverage("trail-fagaras", now)
	if len(buckets) != 24 {
		t.Fatalf("len(HourlyCrowdAverage) = %d, want 24", len(buckets))
	}
	if buckets[9].AvgHikers != 0 {
		t.Fatalf("hour 9 avgHikers = %d, want 0 (1 device across 5 days must be suppressed)", buckets[9].AvgHikers)
	}

	// Also verify: 3 distinct devices across 2 days with only 2 devices/day (avg 2.0 < 3.0) -> still suppressed to 0.
	day1 := time.Date(2026, 11, 24, 11, 0, 0, 0, time.UTC)
	day2 := time.Date(2026, 11, 25, 11, 0, 0, 0, time.UTC)
	for _, dh := range []string{"d1", "d2"} {
		store.UpsertPresence(PresenceEntry{DeviceHash: dh, TrailID: "trail-low-avg", Lat: 45.4, Lon: 25.5, LastSeen: day1})
	}
	for _, dh := range []string{"d2", "d3"} {
		store.UpsertPresence(PresenceEntry{DeviceHash: dh, TrailID: "trail-low-avg", Lat: 45.4, Lon: 25.5, LastSeen: day2})
	}
	lowAvgBuckets := store.HourlyCrowdAverage("trail-low-avg", now)
	if lowAvgBuckets[11].AvgHikers != 0 {
		t.Fatalf("hour 11 avgHikers = %d, want 0 (average 2.0 < 3.0 must be suppressed)", lowAvgBuckets[11].AvgHikers)
	}
}

func TestHourlyCrowdMultiDayAverageAndIsolation(t *testing.T) {
	if HourlyCrowdMinDevices != 3 {
		t.Fatalf("HourlyCrowdMinDevices = %d, want 3", HourlyCrowdMinDevices)
	}
	if HourlyCrowdWindowDays != 14 {
		t.Fatalf("HourlyCrowdWindowDays = %d, want 14", HourlyCrowdWindowDays)
	}

	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 26, 15, 0, 0, 0, time.UTC)
	day1H10 := time.Date(2026, 11, 24, 10, 5, 0, 0, time.UTC)
	day2H10 := time.Date(2026, 11, 25, 10, 45, 0, 0, time.UTC)

	// (3) 3 distinct devices day 1 + 5 distinct devices day 2 in hour 10 -> avg = (3+5)/2 = 4.
	for i := 1; i <= 3; i++ {
		dh := fmt.Sprintf("hiker-day1-%d", i)
		store.UpsertPresence(PresenceEntry{
			DeviceHash: dh,
			TrailID:    "trail-omu",
			Lat:        45.445811,
			Lon:        25.456322,
			LastSeen:   day1H10,
		})
		// Duplicate heartbeat in same hour on same day must not double-count.
		store.UpsertPresence(PresenceEntry{
			DeviceHash: dh,
			TrailID:    "trail-omu",
			Lat:        45.445900,
			Lon:        25.456400,
			LastSeen:   day1H10.Add(10 * time.Minute),
		})
	}
	for i := 1; i <= 5; i++ {
		store.UpsertPresence(PresenceEntry{
			DeviceHash: fmt.Sprintf("hiker-day2-%d", i),
			TrailID:    "trail-omu",
			Lat:        45.446000,
			Lon:        25.456500,
			LastSeen:   day2H10,
		})
	}

	// Empty trailID presence must be ignored for hourly crowd tracking.
	for i := 1; i <= 5; i++ {
		store.UpsertPresence(PresenceEntry{
			DeviceHash: fmt.Sprintf("roamer-%d", i),
			TrailID:    "",
			Lat:        45.446000,
			Lon:        25.456500,
			LastSeen:   day2H10,
		})
	}

	buckets := store.HourlyCrowdAverage("trail-omu", now)
	if len(buckets) != 24 {
		t.Fatalf("len(HourlyCrowdAverage) = %d, want 24", len(buckets))
	}
	if buckets[10].AvgHikers != 4 {
		t.Fatalf("hour 10 avgHikers = %d, want 4", buckets[10].AvgHikers)
	}
	if !HasHourlyCrowdSignal(buckets) {
		t.Fatal("HasHourlyCrowdSignal = false, want true")
	}
	for h := 0; h < 24; h++ {
		if h == 10 {
			continue
		}
		if buckets[h].AvgHikers != 0 {
			t.Fatalf("hour %d avgHikers = %d, want 0", h, buckets[h].AvgHikers)
		}
	}

	// Other trails remain isolated.
	other := store.HourlyCrowdAverage("trail-other", now)
	if HasHourlyCrowdSignal(other) {
		t.Fatalf("expected trail-other to have no hourly crowd signal, got %+v", other)
	}

	// (5) Serialized output must never contain deviceHash, lat, lon, or user ID.
	raw, err := json.Marshal(buckets)
	if err != nil {
		t.Fatalf("json.Marshal(buckets): %v", err)
	}
	jsonStr := string(raw)
	for _, forbidden := range []string{
		"hiker-day1",
		"hiker-day2",
		"deviceHash",
		"45.445",
		"25.456",
		"lat",
		"lon",
		"userId",
		"actorId",
	} {
		if strings.Contains(jsonStr, forbidden) {
			t.Fatalf("PRIVACY VIOLATION: hourly crowd JSON leaked %q: %s", forbidden, jsonStr)
		}
	}
}

func TestHourlyCrowdPruningAndExclusionBeyond14Days(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 26, 16, 0, 0, 0, time.UTC)

	// (4) Records >14 days old (15 days ago) in hour 8 -> must be excluded from HourlyCrowdAverage and pruned by SweepHourlyCrowd.
	staleDay := now.AddDate(0, 0, -15)
	staleH8 := time.Date(staleDay.Year(), staleDay.Month(), staleDay.Day(), 8, 10, 0, 0, time.UTC)
	for i := 1; i <= 6; i++ {
		store.UpsertPresence(PresenceEntry{
			DeviceHash: fmt.Sprintf("old-hiker-%d", i),
			TrailID:    "trail-retezat",
			Lat:        45.35,
			Lon:        22.88,
			LastSeen:   staleH8,
		})
	}

	// Record inside 14-day window (13 days ago = 14th day including today) in hour 14 -> must remain included!
	edgeDay := now.AddDate(0, 0, -13)
	edgeH14 := time.Date(edgeDay.Year(), edgeDay.Month(), edgeDay.Day(), 14, 0, 0, 0, time.UTC)
	for i := 1; i <= 4; i++ {
		store.UpsertPresence(PresenceEntry{
			DeviceHash: fmt.Sprintf("edge-hiker-%d", i),
			TrailID:    "trail-retezat",
			Lat:        45.35,
			Lon:        22.88,
			LastSeen:   edgeH14,
		})
	}

	// Even BEFORE explicit SweepHourlyCrowd, HourlyCrowdAverage MUST exclude >14d records.
	beforeSweep := store.HourlyCrowdAverage("trail-retezat", now)
	if beforeSweep[8].AvgHikers != 0 {
		t.Fatalf("before sweep: hour 8 (>14d old) avgHikers = %d, want 0", beforeSweep[8].AvgHikers)
	}
	if beforeSweep[14].AvgHikers != 4 {
		t.Fatalf("before sweep: hour 14 (13d old) avgHikers = %d, want 4", beforeSweep[14].AvgHikers)
	}

	pruned := store.SweepHourlyCrowd(now)
	if pruned < 1 {
		t.Fatalf("SweepHourlyCrowd(now) pruned = %d, want >= 1 stale day bucket", pruned)
	}

	// Second sweep at same time prunes 0.
	if pruned2 := store.SweepHourlyCrowd(now); pruned2 != 0 {
		t.Fatalf("second SweepHourlyCrowd(now) pruned = %d, want 0", pruned2)
	}

	afterSweep := store.HourlyCrowdAverage("trail-retezat", now)
	if afterSweep[8].AvgHikers != 0 {
		t.Fatalf("after sweep: hour 8 avgHikers = %d, want 0", afterSweep[8].AvgHikers)
	}
	if afterSweep[14].AvgHikers != 4 {
		t.Fatalf("after sweep: hour 14 avgHikers = %d, want 4", afterSweep[14].AvgHikers)
	}

	// Advance clock by 2 more days: edgeDay is now 15 days old and must be pruned completely.
	futureNow := now.AddDate(0, 0, 2)
	if pruned3 := store.SweepHourlyCrowd(futureNow); pruned3 < 1 {
		t.Fatalf("SweepHourlyCrowd(futureNow) pruned = %d, want >= 1", pruned3)
	}
	afterFuture := store.HourlyCrowdAverage("trail-retezat", futureNow)
	if afterFuture[14].AvgHikers != 0 {
		t.Fatalf("after clock advance: hour 14 avgHikers = %d, want 0", afterFuture[14].AvgHikers)
	}
}

func TestHourlyCrowdSnapshotSaveLoadRoundTripAndPruning(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 26, 12, 0, 0, 0, time.UTC)

	day1H10 := time.Date(2026, 11, 24, 10, 0, 0, 0, time.UTC)
	day2H10 := time.Date(2026, 11, 25, 10, 0, 0, 0, time.UTC)
	staleH7 := time.Date(2026, 11, 5, 7, 0, 0, 0, time.UTC) // 21 days old

	for i := 1; i <= 3; i++ {
		store.UpsertPresence(PresenceEntry{
			DeviceHash: fmt.Sprintf("snap-d1-%d", i),
			TrailID:    "trail-snap",
			Lat:        45.412345,
			Lon:        25.512345,
			LastSeen:   day1H10,
		})
	}
	for i := 1; i <= 5; i++ {
		store.UpsertPresence(PresenceEntry{
			DeviceHash: fmt.Sprintf("snap-d2-%d", i),
			TrailID:    "trail-snap",
			Lat:        45.419876,
			Lon:        25.519876,
			LastSeen:   day2H10,
		})
	}
	for i := 1; i <= 6; i++ {
		store.UpsertPresence(PresenceEntry{
			DeviceHash: fmt.Sprintf("snap-old-%d", i),
			TrailID:    "trail-snap",
			Lat:        45.411111,
			Lon:        25.511111,
			LastSeen:   staleH7,
		})
	}

	snapPath := filepath.Join(t.TempDir(), "live_state.snap")
	if err := store.SaveSnapshot(snapPath, now); err != nil {
		t.Fatalf("SaveSnapshot: %v", err)
	}

	// Verify persisted snapshot hourlyCrowd JSON contains NO coords or user IDs and pruned >14d bucket on save.
	rawSnap, err := os.ReadFile(snapPath)
	if err != nil {
		t.Fatalf("ReadFile(snapPath): %v", err)
	}
	var snapDoc map[string]json.RawMessage
	if err := json.Unmarshal(rawSnap, &snapDoc); err != nil {
		t.Fatalf("Unmarshal snapshot: %v", err)
	}
	hcRaw := string(snapDoc["hourlyCrowd"])
	if hcRaw == "" || hcRaw == "null" {
		t.Fatalf("expected hourlyCrowd in persisted snapshot, got %s", string(rawSnap))
	}
	for _, forbidden := range []string{"45.41", "25.51", "lat", "lon", "userId", "actorId", "20261105"} {
		if strings.Contains(hcRaw, forbidden) {
			t.Fatalf("persisted hourlyCrowd must not contain %q: %s", forbidden, hcRaw)
		}
	}

	// Restore into a fresh store and verify avgHikers == 4 for hour 10.
	restored := NewLiveMemoryStore()
	if err := restored.LoadSnapshot(snapPath, 15*time.Minute, now.Add(30*time.Second)); err != nil {
		t.Fatalf("LoadSnapshot: %v", err)
	}
	got := restored.HourlyCrowdAverage("trail-snap", now.Add(30*time.Second))
	if got[10].AvgHikers != 4 {
		t.Fatalf("restored hour 10 avgHikers = %d, want 4", got[10].AvgHikers)
	}
	if got[7].AvgHikers != 0 {
		t.Fatalf("restored stale hour 7 avgHikers = %d, want 0", got[7].AvgHikers)
	}

	// Also verify LoadSnapshot itself prunes >14d buckets if an on-disk snapshot already contains them.
	// Save at staleH7+1m (when 20261105 is fresh!), then load at now (21 days later) -> must prune 20261105!
	storeAtOldTime := NewLiveMemoryStore()
	for i := 1; i <= 5; i++ {
		storeAtOldTime.UpsertPresence(PresenceEntry{
			DeviceHash: fmt.Sprintf("ancient-%d", i),
			TrailID:    "trail-ancient",
			Lat:        45.4,
			Lon:        25.5,
			LastSeen:   staleH7,
		})
	}
	oldSnapPath := filepath.Join(t.TempDir(), "old_state.snap")
	if err := storeAtOldTime.SaveSnapshot(oldSnapPath, staleH7.Add(time.Minute)); err != nil {
		t.Fatalf("SaveSnapshot(old): %v", err)
	}
	restoredFromOld := NewLiveMemoryStore()
	// Load with maxAge=0 (no snapshot-age short circuit) at `now` (21 days later) -> must prune >14d buckets.
	if err := restoredFromOld.LoadSnapshot(oldSnapPath, 0, now); err != nil {
		t.Fatalf("LoadSnapshot(old): %v", err)
	}
	if b := restoredFromOld.HourlyCrowdAverage("trail-ancient", now); b[7].AvgHikers != 0 {
		t.Fatalf("expected LoadSnapshot to prune >14d bucket, got hour 7 avgHikers = %d", b[7].AvgHikers)
	}
	if pruned := restoredFromOld.SweepHourlyCrowd(now); pruned != 0 {
		t.Fatalf("expected LoadSnapshot to have already pruned >14d buckets, SweepHourlyCrowd still found %d", pruned)
	}
}

func TestHourlyCrowdConcurrentAccess(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 26, 12, 0, 0, 0, time.UTC)

	var wg sync.WaitGroup
	for g := 0; g < 8; g++ {
		wg.Add(1)
		go func(worker int) {
			defer wg.Done()
			for i := 0; i < 100; i++ {
				store.UpsertPresence(PresenceEntry{
					DeviceHash: fmt.Sprintf("conc-%d-%d", worker, i%10),
					TrailID:    fmt.Sprintf("trail-%d", i%3),
					Lat:        45.4,
					Lon:        25.5,
					LastSeen:   now.AddDate(0, 0, -(i % 20)),
				})
				_ = store.HourlyCrowdAverage("trail-0", now)
				if i%25 == 0 {
					store.SweepHourlyCrowd(now)
				}
			}
		}(g)
	}
	wg.Wait()
}
