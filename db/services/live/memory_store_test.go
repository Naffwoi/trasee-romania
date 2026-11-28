package live

import (
	"fmt"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"pocketbase/util"
)

func TestGridCellKeyAndNeighborhoodSearch(t *testing.T) {
	omuLat, omuLon := 45.4450, 25.4560
	centerKey := GridCellKey(omuLat, omuLon)
	if centerKey == 0 {
		t.Fatal("expected non-zero cell key for Omu Peak")
	}

	// Same spot within ~50m stays in same or adjacent 500m cell and MUST be covered by 2km radius cells.
	cells2km := GridCellsForRadius(omuLat, omuLon, 2000.0)
	nearKey := GridCellKey(45.4580, 25.4560) // ~1.44 km north
	found := false
	for _, ck := range cells2km {
		if ck == nearKey {
			found = true
			break
		}
	}
	if !found {
		t.Fatalf("expected 1.44km point cell %d to be inside 2km neighborhood (%d cells)", nearKey, len(cells2km))
	}
}

func TestLiveMemoryStorePresenceCorridorAndStationaryWindow(t *testing.T) {
	store := NewLiveMemoryStore()
	t0 := time.Date(2026, 11, 18, 10, 0, 0, 0, time.UTC)

	corridor := [][2]float64{
		{45.4080, 25.5420},
		{45.4300, 25.4900},
	}
	store.PutTrailCorridor("trail-bucegi", corridor)

	// Hiker A (caller), Hiker B (moving, on corridor), Hiker C (stationary=true at cabana), Hiker D (15km away).
	store.UpsertPresence(PresenceEntry{
		DeviceHash:   "hiker-a",
		TrailID:      "trail-bucegi",
		Lat:          45.4090,
		Lon:          25.5400,
		Ele:          1980,
		InNavigation: true,
		Stationary:   false,
		LastSeen:     t0,
	})
	store.UpsertPresence(PresenceEntry{
		DeviceHash:   "hiker-b",
		TrailID:      "trail-bucegi",
		Lat:          45.4150,
		Lon:          25.5250,
		Ele:          2025,
		InNavigation: true,
		Stationary:   false,
		LastSeen:     t0,
	})
	store.UpsertPresence(PresenceEntry{
		DeviceHash:   "hiker-cabana",
		TrailID:      "trail-bucegi",
		Lat:          45.4120,
		Lon:          25.5300,
		Ele:          2000,
		InNavigation: true,
		Stationary:   true,
		LastSeen:     t0,
	})
	store.UpsertPresence(PresenceEntry{
		DeviceHash: "hiker-far",
		TrailID:    "trail-fagaras",
		Lat:        45.6000,
		Lon:        24.6000,
		LastSeen:   t0,
	})

	if got := store.CountActiveNearbyUsers(corridor, "hiker-a", t0); got != 2 {
		t.Fatalf("at t0 CountActiveNearbyUsers = %d, want 2 (hiker-b + hiker-cabana)", got)
	}

	// At t0 + 8m: moving hiker-b (> 2m window) expires from live count,
	// while stationary hiker-cabana (<= 10m stationary window, 2x 300s keepalive) stays active!
	t8m := t0.Add(8 * time.Minute)
	if got := store.CountActiveNearbyUsers(corridor, "hiker-a", t8m); got != 1 {
		t.Fatalf("at t0+8m CountActiveNearbyUsers = %d, want 1 (stationary hiker-cabana still within 10m window)", got)
	}

	// At t0 + 11m: stationary hiker also expires if no 5m keepalive arrived.
	t11m := t0.Add(11 * time.Minute)
	if got := store.CountActiveNearbyUsers(corridor, "hiker-a", t11m); got != 0 {
		t.Fatalf("at t0+11m CountActiveNearbyUsers = %d, want 0", got)
	}
}

func TestReportSpatialIndexDoesNotTruncateBeyond500PermanentLandmarks(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 18, 12, 0, 0, 0, time.UTC)

	// Insert oldest permanent spring right at Bucegi (45.4100, 25.5400).
	store.UpsertReport(CachedReport{
		ID:              "spring-oldest",
		TrailID:         "trail-bucegi",
		Category:        "spring",
		Kind:            "landmark_permanent",
		IsPermanent:     true,
		ConditionStatus: "active",
		Note:            "Izvorul vechi",
		Lat:             45.4100,
		Lon:             25.5400,
		AlongTrackM:     -1,
		ConfirmCount:    4,
		CreatedAt:       now.Add(-30 * 24 * time.Hour),
		LastConfirmedAt: now.Add(-2 * 24 * time.Hour),
	})

	// Insert 650 newer permanent springs far away in Retezat (45.35, 22.88) — previously LIMIT 500 hid spring-oldest!
	for i := 0; i < 650; i++ {
		store.UpsertReport(CachedReport{
			ID:              fmt.Sprintf("spring-retezat-%03d", i),
			TrailID:         "trail-retezat",
			Category:        "spring",
			Kind:            "landmark_permanent",
			IsPermanent:     true,
			ConditionStatus: "active",
			Lat:             45.3500 + float64(i)*0.0001,
			Lon:             22.8800,
			AlongTrackM:     -1,
			ConfirmCount:    1,
			CreatedAt:       now.Add(-time.Duration(650-i) * time.Minute),
			LastConfirmedAt: now.Add(-time.Duration(650-i) * time.Minute),
		})
	}

	got := store.QueryVisibleReports("other-trail", 45.4105, 25.5402, true, now)
	if len(got) != 1 || got[0].ID != "spring-oldest" {
		t.Fatalf("expected spatial index to return spring-oldest despite 650 newer distant landmarks, got %d items", len(got))
	}
}

func TestPushSubCoarseDriftAndSnapshotRoundTrip(t *testing.T) {
	store := NewLiveMemoryStore()
	t0 := time.Date(2026, 11, 18, 12, 0, 0, 0, time.UTC)

	store.UpsertPushSub(PushSubEntry{
		ID:         "rec-push-1",
		DeviceHash: "dev-push-1",
		Endpoint:   "https://push.example/sub1",
		P256dh:     "p256-key",
		Auth:       "auth-key",
		Lat:        45.4000,
		Lon:        25.5000,
		TrailID:    "trail-1",
	}, false)

	// Moving only 80m on same trail MUST NOT mark SQLite row dirty.
	store.TouchPushLocation("dev-push-1", 45.4005, 25.5000, "trail-1")
	if dirty := store.DrainDirtyPushSubs(); len(dirty) != 0 {
		t.Fatalf("expected 0 dirty push subs for 55m move, got %d", len(dirty))
	}

	// Moving ~2.2km north MUST mark SQLite row dirty once.
	store.TouchPushLocation("dev-push-1", 45.4200, 25.5000, "trail-1")
	dirty := store.DrainDirtyPushSubs()
	if len(dirty) != 1 || dirty[0].ID != "rec-push-1" {
		t.Fatalf("expected 1 dirty push sub after 2.2km move, got %+v", dirty)
	}

	// Group + Presence + SOS responder snapshot round-trip.
	store.UpsertGroup(CachedGroup{
		RecordID:        "grp-rec-1",
		Code:            "ABC234",
		TrailID:         "trail-1",
		OwnerDeviceHash: "dev-host",
		ExpiresAt:       t0.Add(12 * time.Hour),
		LastDBSyncAt:    t0,
	})
	heading := 180.0
	store.UpsertGroupMember("ABC234", CachedGroupMember{
		DeviceHash:   "dev-host",
		MemberID:     "112233445566",
		DisplayName:  "Andrei",
		ColorHex:     "#242734",
		Lat:          45.4200,
		Lon:          25.5000,
		Ele:          2100,
		Accuracy:     6.5,
		Heading:      &heading,
		InNavigation: true,
		Stationary:   true,
		CreatedAt:    t0,
		LastSeen:     t0,
	})

	snapPath := filepath.Join(t.TempDir(), "live_state.snap")
	if err := store.SaveSnapshot(snapPath, t0); err != nil {
		t.Fatalf("SaveSnapshot: %v", err)
	}

	restored := NewLiveMemoryStore()
	if err := restored.LoadSnapshot(snapPath, 10*time.Minute, t0.Add(30*time.Second)); err != nil {
		t.Fatalf("LoadSnapshot: %v", err)
	}
	members := restored.ListActiveGroupMembers("ABC234", 10*time.Minute, t0.Add(30*time.Second))
	if len(members) != 1 || members[0].DisplayName != "Andrei" || !members[0].Stationary {
		t.Fatalf("restored group members mismatch: %+v", members)
	}
}

func TestLiveMemoryStoreConcurrentContention(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Now().UTC()
	var wg sync.WaitGroup
	for g := 0; g < 16; g++ {
		wg.Add(1)
		go func(worker int) {
			defer wg.Done()
			for i := 0; i < 200; i++ {
				dh := fmt.Sprintf("dev-%d-%d", worker, i%25)
				store.UpsertPresence(PresenceEntry{
					DeviceHash: dh,
					TrailID:    "trail-stress",
					Lat:        45.30 + float64(i%40)*0.002,
					Lon:        25.40 + float64(worker)*0.002,
					LastSeen:   now,
				})
				_ = store.CountActiveNearbyUsers([][2]float64{{45.32, 25.42}, {45.35, 25.45}}, dh, now)
			}
		}(g)
	}
	wg.Wait()
}

// gridHas reports whether the spatial grid lists dh in cell.
func (s *LiveMemoryStore) gridHas(cell uint32, dh string) bool {
	s.gridMu.RLock()
	defer s.gridMu.RUnlock()
	_, ok := s.grid[cell][dh]
	return ok
}

// gridCellsFor returns every cell that lists dh.
func (s *LiveMemoryStore) gridCellsFor(dh string) []uint32 {
	s.gridMu.RLock()
	defer s.gridMu.RUnlock()
	var cells []uint32
	for cell, bucket := range s.grid {
		if _, ok := bucket[dh]; ok {
			cells = append(cells, cell)
		}
	}
	return cells
}

func TestSweepStalePresenceKeepsConcurrentlyReupsertedDevice(t *testing.T) {
	now := time.Date(2026, 11, 23, 12, 0, 0, 0, time.UTC)
	const dh = "dev-race"
	// Neighbours in many shards widen the window between the shard and grid steps.
	const neighbours = 256

	for iter := 0; iter < 300; iter++ {
		store := NewLiveMemoryStore()
		for i := 0; i < neighbours; i++ {
			store.UpsertPresence(PresenceEntry{
				DeviceHash: fmt.Sprintf("stale-%d", i),
				Lat:        45.40,
				Lon:        25.50,
				LastSeen:   now.Add(-time.Hour),
			})
		}
		store.UpsertPresence(PresenceEntry{DeviceHash: dh, Lat: 45.40, Lon: 25.50, LastSeen: now.Add(-time.Hour)})

		var wg sync.WaitGroup
		start := make(chan struct{})
		wg.Add(2)
		go func() {
			defer wg.Done()
			<-start
			store.SweepStalePresence(now)
		}()
		go func() {
			defer wg.Done()
			<-start
			for i := 0; i < 50; i++ {
				store.UpsertPresence(PresenceEntry{DeviceHash: dh, Lat: 45.40, Lon: 25.50, LastSeen: now})
			}
		}()
		close(start)
		wg.Wait()

		entry, ok := store.GetPresence(dh, PresenceRetentionWindow, now)
		if !ok {
			t.Fatalf("iter %d: re-upserted device lost its presence entry", iter)
		}
		if !store.gridHas(entry.CellKey, dh) {
			t.Fatalf("iter %d: device is present but missing from grid cell %d (cells=%v)", iter, entry.CellKey, store.gridCellsFor(dh))
		}
		if cells := store.gridCellsFor(dh); len(cells) != 1 {
			t.Fatalf("iter %d: device listed in %d grid cells, want 1: %v", iter, len(cells), cells)
		}
		if n := store.PresenceCount(); n != 1 {
			t.Fatalf("iter %d: presence count = %d, want 1", iter, n)
		}
	}
}

func TestUpsertPresenceConcurrentCellMovesKeepGridConsistent(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 23, 12, 0, 0, 0, time.UTC)
	const dh = "dev-mover"
	var wg sync.WaitGroup
	for g := 0; g < 8; g++ {
		wg.Add(1)
		go func(worker int) {
			defer wg.Done()
			for i := 0; i < 300; i++ {
				store.UpsertPresence(PresenceEntry{
					DeviceHash: dh,
					Lat:        45.30 + float64((worker*7+i)%20)*0.01,
					Lon:        25.40,
					LastSeen:   now,
				})
				if i%50 == 0 {
					store.DeletePresence(dh)
				}
			}
		}(g)
	}
	wg.Wait()

	entry, ok := store.GetPresence(dh, PresenceRetentionWindow, now)
	cells := store.gridCellsFor(dh)
	if !ok {
		if len(cells) != 0 {
			t.Fatalf("deleted device still listed in grid cells %v", cells)
		}
		return
	}
	if len(cells) != 1 || cells[0] != entry.CellKey {
		t.Fatalf("grid cells %v do not match presence cell %d", cells, entry.CellKey)
	}
}

func TestPushSubLastSeenTrackedFlushedAndSwept(t *testing.T) {
	store := NewLiveMemoryStore()
	t0 := time.Date(2026, 9, 1, 12, 0, 0, 0, time.UTC)

	store.UpsertPushSub(PushSubEntry{
		ID: "rec-old", DeviceHash: "dev-old", Endpoint: "https://push.example/old",
		P256dh: "k", Auth: "a", LastSeen: t0,
	}, true)
	store.UpsertPushSub(PushSubEntry{
		ID: "rec-fresh", DeviceHash: "dev-fresh", Endpoint: "https://push.example/fresh",
		P256dh: "k", Auth: "a", LastSeen: t0,
	}, true)

	got, ok := store.GetPushSub("https://push.example/old")
	if !ok || !got.LastSeen.Equal(t0) {
		t.Fatalf("hydrated LastSeen = %v (ok=%v), want %v", got.LastSeen, ok, t0)
	}

	// A re-subscribe without an explicit LastSeen refreshes it.
	before := time.Now().UTC()
	store.UpsertPushSub(PushSubEntry{
		ID: "rec-fresh", DeviceHash: "dev-fresh", Endpoint: "https://push.example/fresh",
		P256dh: "k", Auth: "a",
	}, true)
	got, _ = store.GetPushSub("https://push.example/fresh")
	if got.LastSeen.Before(before) {
		t.Fatalf("UpsertPushSub did not refresh LastSeen: %v", got.LastSeen)
	}

	// A heartbeat touch refreshes LastSeen and, being > 1 day newer than the
	// stored stamp, queues a DB flush even without a coarse location drift.
	store.UpsertPushSub(PushSubEntry{
		ID: "rec-touch", DeviceHash: "dev-touch", Endpoint: "https://push.example/touch",
		P256dh: "k", Auth: "a", Lat: 45.4, Lon: 25.5, TrailID: "t", LastSeen: t0,
	}, true)
	store.TouchPushLocation("dev-touch", 45.4001, 25.5, "t")
	got, _ = store.GetPushSub("https://push.example/touch")
	if got.LastSeen.Before(before) {
		t.Fatalf("TouchPushLocation did not refresh LastSeen: %v", got.LastSeen)
	}
	dirty := store.DrainDirtyPushSubs()
	if len(dirty) != 1 || dirty[0].ID != "rec-touch" || dirty[0].SavedLastSeen.Before(before) {
		t.Fatalf("expected rec-touch flushed with fresh last_seen, got %+v", dirty)
	}
	// A second touch within a day does not queue another write.
	store.TouchPushLocation("dev-touch", 45.4002, 25.5, "t")
	if again := store.DrainDirtyPushSubs(); len(again) != 0 {
		t.Fatalf("touch within a day re-queued a flush: %+v", again)
	}

	// Sweeping at a 60-day cutoff removes only the stale subscription.
	cutoff := time.Now().UTC().Add(-60 * 24 * time.Hour)
	removed := store.SweepStalePushSubs(cutoff)
	if len(removed) != 1 || removed[0].Endpoint != "https://push.example/old" {
		t.Fatalf("SweepStalePushSubs removed %+v, want only the old endpoint", removed)
	}
	if _, ok := store.GetPushSub("https://push.example/old"); ok {
		t.Fatal("stale subscription still in RAM")
	}
	for _, ep := range []string{"https://push.example/fresh", "https://push.example/touch"} {
		if _, ok := store.GetPushSub(ep); !ok {
			t.Fatalf("fresh subscription %s was swept", ep)
		}
	}
	if targets := store.SelectSosPushTargets("", "", 45.4, 25.5, time.Now()); len(targets) != 1 {
		t.Fatalf("expected only the touch subscription near the SOS, got %+v", targets)
	}
}

func TestSweepDisallowedPushSubsRemovesDisallowedAndPreservesAllowed(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 23, 12, 0, 0, 0, time.UTC)

	const (
		fcmOK     = "https://fcm.googleapis.com/fcm/send/ok-1"
		appleOK   = "https://web.push.apple.com/QK1x-ok"
		mozillaOK = "https://updates.push.services.mozilla.com/wpush/v2/ok"
		evilBad   = "https://evil.example/push"
		localBad  = "http://127.0.0.1/push"
		spoofBad  = "https://fcm.googleapis.com.evil.com/fcm/send/spoof"
	)

	store.UpsertPushSub(PushSubEntry{ID: "1", DeviceHash: "dev-shared", Endpoint: fcmOK, P256dh: "k", Auth: "a", LastSeen: now}, true)
	store.UpsertPushSub(PushSubEntry{ID: "2", DeviceHash: "dev-shared", Endpoint: localBad, P256dh: "k", Auth: "a", LastSeen: now}, true)
	store.UpsertPushSub(PushSubEntry{ID: "3", DeviceHash: "dev-apple", Endpoint: appleOK, P256dh: "k", Auth: "a", LastSeen: now}, true)
	store.UpsertPushSub(PushSubEntry{ID: "4", DeviceHash: "dev-mozilla", Endpoint: mozillaOK, P256dh: "k", Auth: "a", LastSeen: now}, true)
	store.UpsertPushSub(PushSubEntry{ID: "5", DeviceHash: "dev-evil", Endpoint: evilBad, P256dh: "k", Auth: "a", LastSeen: now}, true)
	store.UpsertPushSub(PushSubEntry{ID: "6", DeviceHash: "dev-spoof", Endpoint: spoofBad, P256dh: "k", Auth: "a", LastSeen: now}, true)

	// Nil predicate is a safe no-op.
	if got := store.SweepDisallowedPushSubs(nil); len(got) != 0 {
		t.Fatalf("SweepDisallowedPushSubs(nil) removed %+v, want none", got)
	}

	removed := store.SweepDisallowedPushSubs(util.IsAllowedWebPushEndpoint)
	if len(removed) != 3 {
		t.Fatalf("SweepDisallowedPushSubs removed %d entries (%+v), want 3", len(removed), removed)
	}
	removedSet := make(map[string]bool, len(removed))
	for _, r := range removed {
		removedSet[r.Endpoint] = true
	}
	for _, ep := range []string{evilBad, localBad, spoofBad} {
		if !removedSet[ep] {
			t.Fatalf("expected %q in removed slice, got %+v", ep, removed)
		}
		if _, ok := store.GetPushSub(ep); ok {
			t.Fatalf("disallowed endpoint %q still in pushByEndpt", ep)
		}
	}

	// Devices that only held disallowed endpoints must be removed from pushByDevice;
	// dev-shared must retain only its allowlisted endpoint.
	store.pushMu.RLock()
	if _, ok := store.pushByDevice["dev-evil"]; ok {
		store.pushMu.RUnlock()
		t.Fatal("dev-evil still present in pushByDevice")
	}
	if _, ok := store.pushByDevice["dev-spoof"]; ok {
		store.pushMu.RUnlock()
		t.Fatal("dev-spoof still present in pushByDevice")
	}
	sharedMap := store.pushByDevice["dev-shared"]
	if len(sharedMap) != 1 || sharedMap[fcmOK] == nil {
		store.pushMu.RUnlock()
		t.Fatalf("dev-shared pushByDevice = %+v, want only %q", sharedMap, fcmOK)
	}
	store.pushMu.RUnlock()

	for _, ep := range []string{fcmOK, appleOK, mozillaOK} {
		if _, ok := store.GetPushSub(ep); !ok {
			t.Fatalf("allowlisted endpoint %q was wrongly swept", ep)
		}
	}
}

func TestLiveMemoryStoreWatchEtaCleanupOnRevokeRotateAndSweep(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 25, 10, 0, 0, 0, time.UTC)

	store.UpsertGroup(CachedGroup{
		Code:            "ABC123",
		TrailID:         "trail-1",
		OwnerDeviceHash: "owner-1",
		WatchTokenHash:  "hash-1",
		WatchCreatedAt:  now,
		ExpiresAt:       now.Add(1 * time.Hour),
	})

	eta1 := WatchEtaState{
		BaseEtaAt:       now.Add(2 * time.Hour),
		CurrentEtaAt:    now.Add(2*time.Hour + 30*time.Minute),
		ExtendedMinutes: 30,
	}
	if !store.SetGroupWatchEta("ABC123", "hash-1", eta1) {
		t.Fatal("SetGroupWatchEta returned false for active hash")
	}
	got, ok := store.GetGroupWatchEta("ABC123", "hash-1")
	if !ok || got.ExtendedMinutes != 30 || !got.CurrentEtaAt.Equal(eta1.CurrentEtaAt) {
		t.Fatalf("GetGroupWatchEta = (%+v, %v), want %+v", got, ok, eta1)
	}
	// Wrong hash returns false.
	if _, ok := store.GetGroupWatchEta("ABC123", "other-hash"); ok {
		t.Fatal("expected GetGroupWatchEta to return false for non-matching hash")
	}

	// Token rotation clears previous ETA state.
	store.SetGroupWatchToken("ABC123", "hash-2", now.Add(time.Minute))
	if _, ok := store.GetGroupWatchEta("ABC123", "hash-1"); ok {
		t.Fatal("expected old hash ETA to be cleared on token rotation")
	}
	if _, ok := store.GetGroupWatchEta("ABC123", "hash-2"); ok {
		t.Fatal("expected new hash to have empty ETA until explicitly set")
	}

	// Set ETA on hash-2, then revoke token (empty hash, as in LeaveGroup / DeleteGroupWatch).
	if !store.SetGroupWatchEta("ABC123", "hash-2", eta1) {
		t.Fatal("SetGroupWatchEta returned false for rotated hash")
	}
	store.SetGroupWatchToken("ABC123", "", time.Time{})
	if _, ok := store.GetGroupWatchEta("ABC123", "hash-2"); ok {
		t.Fatal("expected ETA to be cleared when watch token is revoked")
	}

	// Set new token + ETA, then expire group via SweepGroupsGC.
	store.SetGroupWatchToken("ABC123", "hash-3", now.Add(2*time.Minute))
	store.SetGroupWatchEta("ABC123", "hash-3", eta1)
	store.SweepGroupsGC(2*time.Hour, now.Add(2*time.Hour))
	if _, ok := store.GetGroupWatchEta("ABC123", "hash-3"); ok {
		t.Fatal("expected ETA to be cleared when group expires in SweepGroupsGC")
	}

	// Concurrent read/write/sweep race check.
	var wg sync.WaitGroup
	for i := 0; i < 8; i++ {
		wg.Add(1)
		go func(id int) {
			defer wg.Done()
			code := fmt.Sprintf("GRP%03d", id)
			h := fmt.Sprintf("hash-%d", id)
			for j := 0; j < 25; j++ {
				store.UpsertGroup(CachedGroup{
					Code:           code,
					WatchTokenHash: h,
					ExpiresAt:      now.Add(time.Duration(j) * time.Minute),
				})
				store.SetGroupWatchEta(code, h, eta1)
				_, _ = store.GetGroupWatchEta(code, h)
				store.SweepGroupsGC(time.Hour, now.Add(10*time.Minute))
			}
		}(i)
	}
	wg.Wait()
}

func TestGridCellsForCorridorTighterThanBBoxAndComplete(t *testing.T) {
	// ~30km diagonal trail across Bucegi -> Fagaras direction.
	corridor := [][2]float64{
		{45.3000, 25.3000},
		{45.4000, 25.4300},
		{45.5000, 25.5600},
	}
	pad := PresenceCorridorRadiusMeters + 250.0
	bboxCells := GridCellsForBBox(45.3000, 45.5000, 25.3000, 25.5600, pad)
	corridorCells := GridCellsForCorridor(corridor, pad)

	if len(corridorCells) >= len(bboxCells) {
		t.Fatalf("expected corridor cells (%d) to be strictly fewer than full bbox cells (%d)", len(corridorCells), len(bboxCells))
	}
	cellSet := make(map[uint32]struct{}, len(corridorCells))
	for _, ck := range corridorCells {
		if _, dup := cellSet[ck]; dup {
			t.Fatalf("duplicate cell key %d in GridCellsForCorridor", ck)
		}
		cellSet[ck] = struct{}{}
	}

	// Every sample point along the trail +/- 1.5km perpendicular MUST be in corridorCells.
	for i := 0; i <= 20; i++ {
		frac := float64(i) / 20.0
		lat := 45.3000 + frac*(45.5000-45.3000)
		lon := 25.3000 + frac*(25.5600-25.3000)
		for _, dLat := range []float64{-0.012, 0, 0.012} {
			ck := GridCellKey(lat+dLat, lon)
			if _, ok := cellSet[ck]; !ok {
				t.Fatalf("missing cell key %d for point (%.4f, %.4f) near corridor", ck, lat+dLat, lon)
			}
		}
	}
}

func TestTrailCorridorPrecomputedCellsAndNegativeCacheBoundedAndInvalidated(t *testing.T) {
	store := NewLiveMemoryStore()
	now := time.Date(2026, 11, 25, 10, 0, 0, 0, time.UTC)

	coords := [][2]float64{{45.4080, 25.5420}, {45.4300, 25.4900}}
	store.PutTrailCorridor("trail-ok", coords)

	gotCoords, gotCells, found, missing := store.GetTrailCorridorWithCells("trail-ok", now)
	if !found || missing || len(gotCoords) != 2 || len(gotCells) == 0 {
		t.Fatalf("GetTrailCorridorWithCells(trail-ok) = (len=%d, cells=%d, found=%v, missing=%v)", len(gotCoords), len(gotCells), found, missing)
	}

	// Negative cache entry with TTL + invalidation.
	store.PutMissingTrailCorridor("trail-missing", now)
	_, _, found, missing = store.GetTrailCorridorWithCells("trail-missing", now.Add(10*time.Second))
	if found || !missing {
		t.Fatalf("expected negative cache hit within TTL, got found=%v missing=%v", found, missing)
	}
	// Expired after TTL.
	_, _, found, missing = store.GetTrailCorridorWithCells("trail-missing", now.Add(2*time.Minute))
	if found || missing {
		t.Fatalf("expected negative cache miss after TTL, got found=%v missing=%v", found, missing)
	}

	// Re-insert negative cache entry, then explicitly invalidate it.
	store.PutMissingTrailCorridor("trail-missing", now)
	store.InvalidateTrailCorridor("trail-missing")
	_, _, found, missing = store.GetTrailCorridorWithCells("trail-missing", now.Add(5*time.Second))
	if found || missing {
		t.Fatalf("expected InvalidateTrailCorridor to evict negative cache entry, got found=%v missing=%v", found, missing)
	}

	// Negative cache must be bounded and must NOT evict valid positive trail entries.
	for i := 0; i < DefaultCorridorLRUCapacity+100; i++ {
		store.PutMissingTrailCorridor(fmt.Sprintf("unknown-%d", i), now)
	}
	if _, _, found, missing := store.GetTrailCorridorWithCells("trail-ok", now); !found || missing {
		t.Fatalf("unknown trail spam evicted valid trail-ok (found=%v, missing=%v)", found, missing)
	}
	// Oldest negative entry must have been evicted by LRU bound.
	if _, _, _, missing := store.GetTrailCorridorWithCells("unknown-0", now.Add(time.Second)); missing {
		t.Fatal("expected oldest negative cache entry unknown-0 to be evicted by LRU bound")
	}

	// CountActiveNearbyUsersWithCells matches CountActiveNearbyUsers.
	store.UpsertPresence(PresenceEntry{
		DeviceHash: "hiker-1",
		Lat:        45.4150,
		Lon:        25.5250,
		LastSeen:   now,
	})
	if c1, c2 := store.CountActiveNearbyUsers(coords, "caller", now), store.CountActiveNearbyUsersWithCells(gotCoords, gotCells, "caller", now); c1 != 1 || c2 != 1 {
		t.Fatalf("CountActiveNearbyUsers=%d, CountActiveNearbyUsersWithCells=%d, want 1", c1, c2)
	}
}

func TestTrailSummitCacheBoundedAndInvalidated(t *testing.T) {
	store := NewLiveMemoryStore()
	want := CachedTrailSummit{HasSummit: true, Lat: 45.4458, Lon: 25.4563, Ele: 2505}
	store.PutTrailSummit("trail-omu", want)

	got, ok := store.GetTrailSummit("trail-omu")
	if !ok || got != want {
		t.Fatalf("GetTrailSummit = (%+v, %v), want (%+v, true)", got, ok, want)
	}

	// InvalidateTrailCorridor must invalidate summit cache too.
	store.InvalidateTrailCorridor("trail-omu")
	if _, ok := store.GetTrailSummit("trail-omu"); ok {
		t.Fatal("expected InvalidateTrailCorridor to evict cached summit")
	}

	// Bound check: inserting > DefaultSummitLRUCapacity evicts oldest.
	for i := 0; i < DefaultSummitLRUCapacity+50; i++ {
		store.PutTrailSummit(fmt.Sprintf("trail-%d", i), want)
	}
	if _, ok := store.GetTrailSummit("trail-0"); ok {
		t.Fatal("expected oldest summit entry trail-0 to be evicted by LRU bound")
	}
	if _, ok := store.GetTrailSummit(fmt.Sprintf("trail-%d", DefaultSummitLRUCapacity+49)); !ok {
		t.Fatal("expected newest summit entry to remain in cache")
	}
}
