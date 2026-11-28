package live

// Lock order. Presence and the spatial grid must agree, so every write that
// touches both holds the presence shard lock while it updates the grid:
//
//	presenceShard.mu -> LiveMemoryStore.gridMu
//
// NEVER acquire a presence shard lock while holding gridMu, and never hold two
// presence shard locks at once. Readers may take gridMu and release it before
// taking shard locks (see CountActiveNearbyUsers). The remaining store mutexes
// (groups, watch, reports, sos, push, corridor) are independent leaves: none of
// them is held while another store lock is acquired.

import (
	"container/list"
	"math"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"pocketbase/util"
)

const (
	numMemoryShards = 32

	LiveMovingPresenceWindow     = 2 * time.Minute
	LiveStationaryPresenceWindow = 10 * time.Minute
	PresenceRetentionWindow      = 30 * time.Minute
	PresenceCorridorRadiusMeters = 2000.0
	PushCoarseDriftMeters        = 1000.0
	// PushLastSeenFlushInterval is how much newer the in-RAM LastSeen of a push
	// subscription must be than its persisted last_seen before a flush writes it.
	PushLastSeenFlushInterval  = 24 * time.Hour
	DefaultCorridorLRUCapacity = 512
	DefaultCorridorNegativeCap = 512
	DefaultCorridorNegativeTTL = 60 * time.Second
	DefaultSummitLRUCapacity   = 512
)

func shardIndex(key string) uint32 {
	var h uint32 = 2166136261
	for i := 0; i < len(key); i++ {
		h ^= uint32(key[i])
		h *= 16777619
	}
	return h & (numMemoryShards - 1)
}

// PresenceEntry holds ephemeral live GPS telemetry for one hiker device in RAM.
type PresenceEntry struct {
	DeviceHash   string    `json:"deviceHash"`
	TrailID      string    `json:"trailId"`
	Lat          float64   `json:"lat"`
	Lon          float64   `json:"lon"`
	Ele          float64   `json:"ele"`
	InNavigation bool      `json:"inNavigation"`
	Stationary   bool      `json:"stationary"`
	CellKey      uint32    `json:"cellKey"`
	LastSeen     time.Time `json:"lastSeen"`
}

func (p PresenceEntry) isActivelyHikingAt(now time.Time) bool {
	window := LiveMovingPresenceWindow
	if p.Stationary {
		window = LiveStationaryPresenceWindow
	}
	return !p.LastSeen.Before(now.Add(-window))
}

type presenceShard struct {
	mu      sync.RWMutex
	entries map[string]*PresenceEntry
}

// CachedGroup stores the durable group metadata mirrored in RAM alongside last SQLite TTL flush time.
type CachedGroup struct {
	RecordID        string    `json:"recordId"`
	Code            string    `json:"code"`
	TrailID         string    `json:"trailId"`
	OwnerDeviceHash string    `json:"ownerDeviceHash"`
	WatchTokenHash  string    `json:"watchTokenHash,omitempty"`
	WatchCreatedAt  time.Time `json:"watchCreatedAt,omitempty"`
	ExpiresAt       time.Time `json:"expiresAt"`
	LastDBSyncAt    time.Time `json:"lastDbSyncAt"`
}

// CachedGroupMember stores 5s group member telemetry purely in RAM (backed by 60s disk snapshot).
type CachedGroupMember struct {
	DeviceHash   string    `json:"deviceHash"`
	MemberID     string    `json:"memberId"`
	DisplayName  string    `json:"displayName"`
	ColorHex     string    `json:"colorHex"`
	Lat          float64   `json:"lat"`
	Lon          float64   `json:"lon"`
	Ele          float64   `json:"ele"`
	Accuracy     float64   `json:"accuracy"`
	Heading      *float64  `json:"heading,omitempty"`
	Speed        *float64  `json:"speed,omitempty"`
	AlongTrackM  *float64  `json:"alongTrackM,omitempty"`
	InNavigation bool      `json:"inNavigation"`
	OffTrail     bool      `json:"offTrail"`
	Stationary   bool      `json:"stationary"`
	CreatedAt    time.Time `json:"createdAt"`
	LastSeen     time.Time `json:"lastSeen"`
}

// WatchEtaState holds the ephemeral ETA state for a group's active family watch link.
type WatchEtaState struct {
	BaseEtaAt       time.Time
	CurrentEtaAt    time.Time
	ExtendedMinutes int
}

type groupBucket struct {
	meta     CachedGroup
	watchEta WatchEtaState
	members  map[string]*CachedGroupMember // keyed by DeviceHash
}

type groupShard struct {
	mu     sync.RWMutex
	groups map[string]*groupBucket // keyed by normalized GroupCode
}

// CachedReport mirrors active/dry_or_closed trail_reports in a RAM spatial index.
type CachedReport struct {
	ID              string
	TrailID         string
	Category        string
	Kind            string
	IsPermanent     bool
	ConditionStatus string
	Note            string
	Lat             float64
	Lon             float64
	Ele             float64
	AlongTrackM     float64
	PhotoFile       string
	PhotoVerified   bool
	DeviceHash      string
	AuthorActor     string
	ConfirmCount    int
	DismissCount    int
	SpamCount       int
	CreatedAt       time.Time
	LastConfirmedAt time.Time
	ExpiresAt       time.Time // zero when permanent
	CellKey         uint32
}

func (r *CachedReport) IsVisibleAt(now time.Time) bool {
	if r.ConditionStatus != "active" && r.ConditionStatus != "dry_or_closed" {
		return false
	}
	if r.IsPermanent || r.ExpiresAt.IsZero() {
		return true
	}
	return !r.ExpiresAt.Before(now)
}

// CachedSosResponder holds responder telemetry in RAM.
type CachedSosResponder struct {
	RecordID   string    `json:"recordId"`
	SosID      string    `json:"sosId"`
	DeviceHash string    `json:"deviceHash"`
	Lat        float64   `json:"lat"`
	Lon        float64   `json:"lon"`
	Ele        float64   `json:"ele"`
	DistanceM  float64   `json:"distanceM"`
	EtaSec     int       `json:"etaSec"`
	Status     string    `json:"status"`
	LastSeen   time.Time `json:"lastSeen"`
}

// CachedSosAlert mirrors active SOS alerts in RAM for 0-SQL heartbeats.
type CachedSosAlert struct {
	ID               string
	ClientSosID      string
	TrailID          string
	Status           string
	Reason           string
	Message          string
	RequesterName    string
	Lat              float64
	Lon              float64
	Ele              float64
	OriginLat        float64
	OriginLon        float64
	DeviceHash       string
	SosClaimHash     string
	LastPacketEpoch  int64
	RelayedByHash    string
	ResponderCount   int
	NearestDistanceM float64
	NearestEtaSec    int
	CreatedAt        time.Time
	ExpiresAt        time.Time
	LastSeenAt       time.Time
}

// PushSubEntry mirrors Web Push subscriptions in RAM with coarse-drift dirty tracking.
// LastSeen is the last subscribe or heartbeat of the owning device; SavedLastSeen
// is the value persisted in push_subscriptions.last_seen.
type PushSubEntry struct {
	ID            string
	DeviceHash    string
	Endpoint      string
	P256dh        string
	Auth          string
	Lat           float64
	Lon           float64
	TrailID       string
	SavedLat      float64
	SavedLon      float64
	SavedTrail    string
	LastSeen      time.Time
	SavedLastSeen time.Time
	Dirty         bool
}

// PushMatchTarget is a geo-matched push subscription ready for VAPID dispatch.
type PushMatchTarget struct {
	Endpoint  string
	P256dh    string
	Auth      string
	DistanceM float64
}

type corridorEntry struct {
	trailID string
	coords  [][2]float64
	cells   []uint32
}

type corridorNegEntry struct {
	trailID   string
	expiresAt time.Time
}

// CachedTrailSummit stores the derived highest GPX point for a trail in a bounded LRU.
type CachedTrailSummit struct {
	HasSummit bool
	Lat       float64
	Lon       float64
	Ele       float64
}

type summitEntry struct {
	trailID string
	summit  CachedTrailSummit
}

// LiveMemoryStore unifies lock-striped ephemeral GPS presence, group telemetry,
// spatial report/SOS read projections, push subscriptions, and trail corridor LRU.
type LiveMemoryStore struct {
	hydrated      atomic.Bool
	initMu        sync.Mutex
	watchHydrated atomic.Bool
	watchInitMu   sync.Mutex

	presence [numMemoryShards]presenceShard
	gridMu   sync.RWMutex
	grid     map[uint32]map[string]struct{} // cellKey -> set of deviceHash

	hourlyCrowdMu sync.RWMutex
	hourlyCrowd   map[string]map[string]*hourlyDayBuckets // trailID -> dayKey(YYYYMMDD) -> hour(0..23) -> set of deviceHash

	groups      [numMemoryShards]groupShard
	watchMu     sync.RWMutex
	watchByHash map[string]string // watchTokenHash -> normalized group code

	reportsMu      sync.RWMutex
	reportsByID    map[string]*CachedReport
	reportsByTrail map[string]map[string]struct{}
	reportsByCell  map[uint32]map[string]struct{}

	sosMu      sync.RWMutex
	sosByID    map[string]*CachedSosAlert
	responders map[string]map[string]*CachedSosResponder // sosID -> deviceHash -> responder

	pushMu       sync.RWMutex
	pushByEndpt  map[string]*PushSubEntry
	pushByDevice map[string]map[string]*PushSubEntry // deviceHash -> endpoint -> entry
	// lastDisallowedPushSweepUnix tracks the last time a full DB disallowed-endpoint scan ran.
	lastDisallowedPushSweepUnix atomic.Int64

	corridorMu     sync.Mutex
	corridorCap    int
	corridorLRU    *list.List
	corridorMap    map[string]*list.Element
	corridorNegCap int
	corridorNegLRU *list.List
	corridorNegMap map[string]*list.Element
	summitCap      int
	summitLRU      *list.List
	summitMap      map[string]*list.Element
}

var defaultMemoryStore = NewLiveMemoryStore()

// DefaultMemoryStore returns the singleton in-memory store shared by PocketBase live routes & cron.
func DefaultMemoryStore() *LiveMemoryStore {
	return defaultMemoryStore
}

// NewLiveMemoryStore constructs an isolated in-memory spatial store.
func NewLiveMemoryStore() *LiveMemoryStore {
	s := &LiveMemoryStore{
		grid:           make(map[uint32]map[string]struct{}),
		hourlyCrowd:    make(map[string]map[string]*hourlyDayBuckets),
		watchByHash:    make(map[string]string),
		reportsByID:    make(map[string]*CachedReport),
		reportsByTrail: make(map[string]map[string]struct{}),
		reportsByCell:  make(map[uint32]map[string]struct{}),
		sosByID:        make(map[string]*CachedSosAlert),
		responders:     make(map[string]map[string]*CachedSosResponder),
		pushByEndpt:    make(map[string]*PushSubEntry),
		pushByDevice:   make(map[string]map[string]*PushSubEntry),
		corridorCap:    DefaultCorridorLRUCapacity,
		corridorLRU:    list.New(),
		corridorMap:    make(map[string]*list.Element),
		corridorNegCap: DefaultCorridorNegativeCap,
		corridorNegLRU: list.New(),
		corridorNegMap: make(map[string]*list.Element),
		summitCap:      DefaultSummitLRUCapacity,
		summitLRU:      list.New(),
		summitMap:      make(map[string]*list.Element),
	}
	for i := 0; i < numMemoryShards; i++ {
		s.presence[i].entries = make(map[string]*PresenceEntry)
		s.groups[i].groups = make(map[string]*groupBucket)
	}
	return s
}

// EnsureHydrated executes loader at most once for this store instance.
func (s *LiveMemoryStore) EnsureHydrated(loader func(*LiveMemoryStore) error) error {
	if s.hydrated.Load() {
		return nil
	}
	s.initMu.Lock()
	defer s.initMu.Unlock()
	if s.hydrated.Load() {
		return nil
	}
	if loader != nil {
		if err := loader(s); err != nil {
			return err
		}
	}
	s.hydrated.Store(true)
	return nil
}

// ShouldRunDisallowedPushDBSweep returns true on the first call after startup
// and whenever at least interval has elapsed since the previous DB sweep.
func (s *LiveMemoryStore) ShouldRunDisallowedPushDBSweep(now time.Time, interval time.Duration) bool {
	nowUnix := now.UTC().Unix()
	intervalSec := int64(interval / time.Second)
	for {
		prev := s.lastDisallowedPushSweepUnix.Load()
		if prev != 0 && nowUnix-prev < intervalSec {
			return false
		}
		if s.lastDisallowedPushSweepUnix.CompareAndSwap(prev, nowUnix) {
			return true
		}
	}
}

// EnsureWatchTokensHydrated executes loader at most once per store instance to load
// persisted trail_groups watch token hashes into RAM on startup.
func (s *LiveMemoryStore) EnsureWatchTokensHydrated(loader func(*LiveMemoryStore) error) error {
	if s.watchHydrated.Load() {
		return nil
	}
	s.watchInitMu.Lock()
	defer s.watchInitMu.Unlock()
	if s.watchHydrated.Load() {
		return nil
	}
	if loader != nil {
		if err := loader(s); err != nil {
			return err
		}
	}
	s.watchHydrated.Store(true)
	return nil
}

// UpsertPresence inserts or updates a hiker's live GPS fix, mutating the global spatial grid
// ONLY when the hiker crosses a 500m cell boundary.
func (s *LiveMemoryStore) UpsertPresence(in PresenceEntry) {
	dh := strings.TrimSpace(in.DeviceHash)
	if dh == "" {
		return
	}
	newCell := GridCellKey(in.Lat, in.Lon)
	in.DeviceHash = dh
	in.CellKey = newCell

	sh := &s.presence[shardIndex(dh)]
	sh.mu.Lock()
	prev, existed := sh.entries[dh]
	var prevCell uint32
	if existed {
		prevCell = prev.CellKey
		*prev = in
	} else {
		cp := in
		sh.entries[dh] = &cp
	}

	if !existed || prevCell != newCell {
		// Lock order: shard -> grid (still holding sh.mu).
		s.gridMu.Lock()
		if existed {
			s.removeFromGridLocked(prevCell, dh)
		}
		bucket, ok := s.grid[newCell]
		if !ok {
			bucket = make(map[string]struct{}, 4)
			s.grid[newCell] = bucket
		}
		bucket[dh] = struct{}{}
		s.gridMu.Unlock()
	}
	sh.mu.Unlock()

	if in.TrailID != "" && !in.LastSeen.IsZero() {
		s.recordHourlyPresence(in.TrailID, dh, in.LastSeen)
	}
}

// HourlyCrowdAverage returns anonymized 14-day average hiker counts across all 24 UTC hours (0..23).
// Hours with fewer than HourlyCrowdMinDevices distinct devices or an average < 3.0 are suppressed to 0.
func (s *LiveMemoryStore) HourlyCrowdAverage(trailID string, now time.Time) []HourlyCrowdBucket {
	out := make([]HourlyCrowdBucket, 24)
	for h := 0; h < 24; h++ {
		out[h] = HourlyCrowdBucket{Hour: h, AvgHikers: 0}
	}
	tid := strings.TrimSpace(trailID)
	if tid == "" {
		return out
	}
	if now.IsZero() {
		now = time.Now().UTC()
	}
	cutoffDay := hourlyCrowdCutoffDay(now)
	todayKey := hourlyCrowdDayKey(now)

	s.hourlyCrowdMu.RLock()
	defer s.hourlyCrowdMu.RUnlock()

	days, ok := s.hourlyCrowd[tid]
	if !ok || len(days) == 0 {
		return out
	}

	for h := 0; h < 24; h++ {
		observedDays := 0
		sumDailyDistinct := 0
		var distinctAcrossDays map[string]struct{}

		for dayKey, bucket := range days {
			if dayKey < cutoffDay || dayKey > todayKey {
				continue
			}
			hset := bucket.hours[h]
			if len(hset) == 0 {
				continue
			}
			observedDays++
			sumDailyDistinct += len(hset)
			if distinctAcrossDays == nil {
				distinctAcrossDays = make(map[string]struct{}, len(hset))
			}
			for dh := range hset {
				distinctAcrossDays[dh] = struct{}{}
			}
		}

		if observedDays == 0 || len(distinctAcrossDays) < HourlyCrowdMinDevices {
			continue
		}
		avg := float64(sumDailyDistinct) / float64(observedDays)
		if avg < float64(HourlyCrowdMinDevices) {
			continue
		}
		rounded := int(math.Round(avg))
		if rounded < HourlyCrowdMinDevices {
			rounded = HourlyCrowdMinDevices
		}
		out[h].AvgHikers = rounded
	}
	return out
}

// SweepHourlyCrowd prunes hourly crowd day buckets older than the 14-day rolling window.
func (s *LiveMemoryStore) SweepHourlyCrowd(now time.Time) int {
	if now.IsZero() {
		now = time.Now().UTC()
	}
	cutoffDay := hourlyCrowdCutoffDay(now)

	s.hourlyCrowdMu.Lock()
	defer s.hourlyCrowdMu.Unlock()

	removed := 0
	for tid, days := range s.hourlyCrowd {
		for dayKey := range days {
			if dayKey < cutoffDay {
				delete(days, dayKey)
				removed++
			}
		}
		if len(days) == 0 {
			delete(s.hourlyCrowd, tid)
		}
	}
	return removed
}

// removeFromGridLocked drops dh from cell. Callers hold gridMu.
func (s *LiveMemoryStore) removeFromGridLocked(cell uint32, dh string) {
	if bucket, ok := s.grid[cell]; ok {
		delete(bucket, dh)
		if len(bucket) == 0 {
			delete(s.grid, cell)
		}
	}
}

// DeletePresence immediately removes a hiker's presence entry (e.g. DELETE /live/heartbeat).
func (s *LiveMemoryStore) DeletePresence(deviceHash string) {
	dh := strings.TrimSpace(deviceHash)
	if dh == "" {
		return
	}
	sh := &s.presence[shardIndex(dh)]
	sh.mu.Lock()
	defer sh.mu.Unlock()
	prev, existed := sh.entries[dh]
	if !existed {
		return
	}
	delete(sh.entries, dh)
	// Lock order: shard -> grid (still holding sh.mu).
	s.gridMu.Lock()
	s.removeFromGridLocked(prev.CellKey, dh)
	s.gridMu.Unlock()
}

// GetPresence retrieves a copy of a hiker's presence entry if present and within retentionWindow.
func (s *LiveMemoryStore) GetPresence(deviceHash string, retentionWindow time.Duration, now time.Time) (PresenceEntry, bool) {
	dh := strings.TrimSpace(deviceHash)
	if dh == "" {
		return PresenceEntry{}, false
	}
	sh := &s.presence[shardIndex(dh)]
	sh.mu.RLock()
	entry, ok := sh.entries[dh]
	var cp PresenceEntry
	if ok {
		cp = *entry
	}
	sh.mu.RUnlock()
	if !ok || cp.LastSeen.Before(now.Add(-retentionWindow)) {
		return PresenceEntry{}, false
	}
	return cp, true
}

// PresenceCount returns the total number of retained presence entries across all 32 shards.
func (s *LiveMemoryStore) PresenceCount() int {
	total := 0
	for i := 0; i < numMemoryShards; i++ {
		s.presence[i].mu.RLock()
		total += len(s.presence[i].entries)
		s.presence[i].mu.RUnlock()
	}
	return total
}

// SweepStalePresence purges presence entries older than PresenceRetentionWindow (30m).
// Each shard's stale entries leave the grid while that shard is still locked, so a
// concurrent UpsertPresence of the same device can never be evicted from the grid.
func (s *LiveMemoryStore) SweepStalePresence(now time.Time) int {
	cutoff := now.Add(-PresenceRetentionWindow)
	removed := 0
	for i := 0; i < numMemoryShards; i++ {
		sh := &s.presence[i]
		sh.mu.Lock()
		gridLocked := false
		for dh, entry := range sh.entries {
			if !entry.LastSeen.Before(cutoff) {
				continue
			}
			if !gridLocked {
				// Lock order: shard -> grid (still holding sh.mu).
				s.gridMu.Lock()
				gridLocked = true
			}
			delete(sh.entries, dh)
			s.removeFromGridLocked(entry.CellKey, dh)
			removed++
		}
		if gridLocked {
			s.gridMu.Unlock()
		}
		sh.mu.Unlock()
	}
	return removed
}

// CountActiveNearbyUsers counts distinct OTHER devices actively hiking (2m moving / 10m stationary)
// within 2,000 m of corridor using the 500m spatial grid.
func (s *LiveMemoryStore) CountActiveNearbyUsers(corridor [][2]float64, callerDeviceHash string, now time.Time) int {
	return s.CountActiveNearbyUsersWithCells(corridor, nil, callerDeviceHash, now)
}

// CountActiveNearbyUsersWithCells counts distinct OTHER devices actively hiking within 2,000 m
// of corridor, reusing precomputed 500m grid cells when provided.
func (s *LiveMemoryStore) CountActiveNearbyUsersWithCells(corridor [][2]float64, cells []uint32, callerDeviceHash string, now time.Time) int {
	if len(corridor) == 0 {
		return 0
	}
	if len(cells) == 0 {
		cells = GridCellsForCorridor(corridor, PresenceCorridorRadiusMeters+250.0)
	}
	candidates := make([]string, 0, 16)

	s.gridMu.RLock()
	for _, ck := range cells {
		for dh := range s.grid[ck] {
			if dh != "" && dh != callerDeviceHash {
				candidates = append(candidates, dh)
			}
		}
	}
	s.gridMu.RUnlock()

	if len(candidates) == 0 {
		return 0
	}

	seen := make(map[string]struct{}, len(candidates))
	matched := 0
	for _, dh := range candidates {
		if _, dup := seen[dh]; dup {
			continue
		}
		seen[dh] = struct{}{}

		sh := &s.presence[shardIndex(dh)]
		sh.mu.RLock()
		entry, ok := sh.entries[dh]
		var cp PresenceEntry
		if ok {
			cp = *entry
		}
		sh.mu.RUnlock()

		if !ok || !cp.isActivelyHikingAt(now) {
			continue
		}
		if DistanceToCorridorMeters(cp.Lat, cp.Lon, corridor) <= PresenceCorridorRadiusMeters {
			matched++
		}
	}
	return matched
}

// GetTrailCorridor looks up cached decoded trail coordinates from the bounded LRU.
func (s *LiveMemoryStore) GetTrailCorridor(trailID string) ([][2]float64, bool) {
	s.corridorMu.Lock()
	defer s.corridorMu.Unlock()
	if elem, ok := s.corridorMap[trailID]; ok {
		s.corridorLRU.MoveToFront(elem)
		return elem.Value.(corridorEntry).coords, true
	}
	return nil, false
}

// GetTrailCorridorWithCells looks up cached decoded trail coordinates and precomputed
// 500m corridor cells, or reports a bounded negative-cache hit when missing is true.
func (s *LiveMemoryStore) GetTrailCorridorWithCells(trailID string, now time.Time) ([][2]float64, []uint32, bool, bool) {
	if trailID == "" {
		return nil, nil, false, false
	}
	s.corridorMu.Lock()
	defer s.corridorMu.Unlock()
	if elem, ok := s.corridorMap[trailID]; ok {
		s.corridorLRU.MoveToFront(elem)
		entry := elem.Value.(corridorEntry)
		return entry.coords, entry.cells, true, false
	}
	if elem, ok := s.corridorNegMap[trailID]; ok {
		neg := elem.Value.(corridorNegEntry)
		if !neg.expiresAt.IsZero() && now.After(neg.expiresAt) {
			s.corridorNegLRU.Remove(elem)
			delete(s.corridorNegMap, trailID)
			return nil, nil, false, false
		}
		s.corridorNegLRU.MoveToFront(elem)
		return nil, nil, false, true
	}
	return nil, nil, false, false
}

// PutTrailCorridor caches decoded trail coordinates and their precomputed 500m corridor
// cell set in the bounded 512-trail LRU.
func (s *LiveMemoryStore) PutTrailCorridor(trailID string, coords [][2]float64) {
	if trailID == "" || len(coords) == 0 {
		return
	}
	cells := GridCellsForCorridor(coords, PresenceCorridorRadiusMeters+250.0)
	s.corridorMu.Lock()
	defer s.corridorMu.Unlock()
	if negElem, ok := s.corridorNegMap[trailID]; ok {
		s.corridorNegLRU.Remove(negElem)
		delete(s.corridorNegMap, trailID)
	}
	entry := corridorEntry{trailID: trailID, coords: coords, cells: cells}
	if elem, ok := s.corridorMap[trailID]; ok {
		s.corridorLRU.MoveToFront(elem)
		elem.Value = entry
		return
	}
	elem := s.corridorLRU.PushFront(entry)
	s.corridorMap[trailID] = elem
	if s.corridorLRU.Len() > s.corridorCap {
		oldest := s.corridorLRU.Back()
		if oldest != nil {
			s.corridorLRU.Remove(oldest)
			delete(s.corridorMap, oldest.Value.(corridorEntry).trailID)
		}
	}
}

// PutMissingTrailCorridor caches a missing or geometry-less trailID in a separate bounded
// negative LRU (512 entries, 60s TTL) so unknown trailIDs do not hit SQLite on every heartbeat
// or evict valid cached corridors.
func (s *LiveMemoryStore) PutMissingTrailCorridor(trailID string, now time.Time) {
	if trailID == "" {
		return
	}
	s.corridorMu.Lock()
	defer s.corridorMu.Unlock()
	if _, ok := s.corridorMap[trailID]; ok {
		return
	}
	entry := corridorNegEntry{
		trailID:   trailID,
		expiresAt: now.Add(DefaultCorridorNegativeTTL),
	}
	if elem, ok := s.corridorNegMap[trailID]; ok {
		s.corridorNegLRU.MoveToFront(elem)
		elem.Value = entry
		return
	}
	elem := s.corridorNegLRU.PushFront(entry)
	s.corridorNegMap[trailID] = elem
	if s.corridorNegLRU.Len() > s.corridorNegCap {
		oldest := s.corridorNegLRU.Back()
		if oldest != nil {
			s.corridorNegLRU.Remove(oldest)
			delete(s.corridorNegMap, oldest.Value.(corridorNegEntry).trailID)
		}
	}
}

// GetTrailSummit looks up a cached trail summit coordinate from the bounded LRU.
func (s *LiveMemoryStore) GetTrailSummit(trailID string) (CachedTrailSummit, bool) {
	if trailID == "" {
		return CachedTrailSummit{}, false
	}
	s.corridorMu.Lock()
	defer s.corridorMu.Unlock()
	if elem, ok := s.summitMap[trailID]; ok {
		s.summitLRU.MoveToFront(elem)
		return elem.Value.(summitEntry).summit, true
	}
	return CachedTrailSummit{}, false
}

// PutTrailSummit caches a trail's derived summit coordinate (or negative HasSummit=false)
// in the bounded 512-trail LRU, invalidated via InvalidateTrailCorridor on trail update/delete.
func (s *LiveMemoryStore) PutTrailSummit(trailID string, summit CachedTrailSummit) {
	if trailID == "" {
		return
	}
	s.corridorMu.Lock()
	defer s.corridorMu.Unlock()
	entry := summitEntry{trailID: trailID, summit: summit}
	if elem, ok := s.summitMap[trailID]; ok {
		s.summitLRU.MoveToFront(elem)
		elem.Value = entry
		return
	}
	elem := s.summitLRU.PushFront(entry)
	s.summitMap[trailID] = elem
	if s.summitLRU.Len() > s.summitCap {
		oldest := s.summitLRU.Back()
		if oldest != nil {
			s.summitLRU.Remove(oldest)
			delete(s.summitMap, oldest.Value.(summitEntry).trailID)
		}
	}
}

// InvalidateTrailCorridor evicts a trail's cached polyline, negative corridor entry,
// and derived summit coordinate when the trail record is updated or deleted.
func (s *LiveMemoryStore) InvalidateTrailCorridor(trailID string) {
	if trailID == "" {
		return
	}
	s.corridorMu.Lock()
	defer s.corridorMu.Unlock()
	if elem, ok := s.corridorMap[trailID]; ok {
		s.corridorLRU.Remove(elem)
		delete(s.corridorMap, trailID)
	}
	if elem, ok := s.corridorNegMap[trailID]; ok {
		s.corridorNegLRU.Remove(elem)
		delete(s.corridorNegMap, trailID)
	}
	if elem, ok := s.summitMap[trailID]; ok {
		s.summitLRU.Remove(elem)
		delete(s.summitMap, trailID)
	}
}

// UpsertGroup registers or updates group session metadata in RAM.
func (s *LiveMemoryStore) UpsertGroup(g CachedGroup) {
	code := strings.ToUpper(strings.TrimSpace(g.Code))
	if code == "" {
		return
	}
	g.Code = code
	g.WatchTokenHash = strings.TrimSpace(g.WatchTokenHash)
	sh := &s.groups[shardIndex(code)]
	sh.mu.Lock()
	var prevHash string
	bucket, ok := sh.groups[code]
	if !ok {
		bucket = &groupBucket{
			meta:    g,
			members: make(map[string]*CachedGroupMember, 4),
		}
		sh.groups[code] = bucket
	} else {
		prevHash = bucket.meta.WatchTokenHash
		bucket.meta = g
	}
	if prevHash != g.WatchTokenHash {
		bucket.watchEta = WatchEtaState{}
		s.watchMu.Lock()
		if prevHash != "" && s.watchByHash[prevHash] == code {
			delete(s.watchByHash, prevHash)
		}
		if g.WatchTokenHash != "" {
			s.watchByHash[g.WatchTokenHash] = code
		}
		s.watchMu.Unlock()
	} else if g.WatchTokenHash != "" {
		s.watchMu.Lock()
		s.watchByHash[g.WatchTokenHash] = code
		s.watchMu.Unlock()
	}
	sh.mu.Unlock()
}

// SetGroupWatchToken updates or clears a group's watch token hash and timestamp atomically in RAM.
// Changing or clearing the watch token automatically clears any previous WatchEtaState.
func (s *LiveMemoryStore) SetGroupWatchToken(code, tokenHash string, createdAt time.Time) (CachedGroup, bool) {
	norm := strings.ToUpper(strings.TrimSpace(code))
	if norm == "" {
		return CachedGroup{}, false
	}
	tokenHash = strings.TrimSpace(tokenHash)
	sh := &s.groups[shardIndex(norm)]
	sh.mu.Lock()
	defer sh.mu.Unlock()
	bucket, ok := sh.groups[norm]
	if !ok {
		return CachedGroup{}, false
	}
	prevHash := bucket.meta.WatchTokenHash
	bucket.meta.WatchTokenHash = tokenHash
	bucket.meta.WatchCreatedAt = createdAt
	if prevHash != tokenHash {
		bucket.watchEta = WatchEtaState{}
	}
	s.watchMu.Lock()
	if prevHash != "" && prevHash != tokenHash && s.watchByHash[prevHash] == norm {
		delete(s.watchByHash, prevHash)
	}
	if tokenHash != "" {
		s.watchByHash[tokenHash] = norm
	}
	s.watchMu.Unlock()
	return bucket.meta, true
}

// GetGroupWatchEta returns the active watch ETA state for a group if its current watch token matches tokenHash.
func (s *LiveMemoryStore) GetGroupWatchEta(code, tokenHash string) (WatchEtaState, bool) {
	norm := strings.ToUpper(strings.TrimSpace(code))
	tokenHash = strings.TrimSpace(tokenHash)
	if norm == "" || tokenHash == "" {
		return WatchEtaState{}, false
	}
	sh := &s.groups[shardIndex(norm)]
	sh.mu.RLock()
	defer sh.mu.RUnlock()
	bucket, ok := sh.groups[norm]
	if !ok || bucket.meta.WatchTokenHash != tokenHash {
		return WatchEtaState{}, false
	}
	if bucket.watchEta.CurrentEtaAt.IsZero() && bucket.watchEta.BaseEtaAt.IsZero() && bucket.watchEta.ExtendedMinutes == 0 {
		return WatchEtaState{}, false
	}
	return bucket.watchEta, true
}

// SetGroupWatchEta stores the watch ETA state on the group bucket when its active watch token matches tokenHash.
func (s *LiveMemoryStore) SetGroupWatchEta(code, tokenHash string, st WatchEtaState) bool {
	norm := strings.ToUpper(strings.TrimSpace(code))
	tokenHash = strings.TrimSpace(tokenHash)
	if norm == "" || tokenHash == "" {
		return false
	}
	sh := &s.groups[shardIndex(norm)]
	sh.mu.Lock()
	defer sh.mu.Unlock()
	bucket, ok := sh.groups[norm]
	if !ok || bucket.meta.WatchTokenHash != tokenHash {
		return false
	}
	bucket.watchEta = st
	return true
}

// GetActiveGroupByWatchHash resolves an active (non-expired) group by its SHA-256 watch token hash.
func (s *LiveMemoryStore) GetActiveGroupByWatchHash(tokenHash string, now time.Time) (CachedGroup, bool) {
	tokenHash = strings.TrimSpace(tokenHash)
	if tokenHash == "" {
		return CachedGroup{}, false
	}
	s.watchMu.RLock()
	code, ok := s.watchByHash[tokenHash]
	s.watchMu.RUnlock()
	if !ok || code == "" {
		return CachedGroup{}, false
	}
	meta, active := s.GetActiveGroup(code, now)
	if !active || meta.WatchTokenHash != tokenHash {
		return CachedGroup{}, false
	}
	return meta, true
}

// GetActiveGroup returns the cached group metadata if not expired at now.
func (s *LiveMemoryStore) GetActiveGroup(code string, now time.Time) (CachedGroup, bool) {
	norm := strings.ToUpper(strings.TrimSpace(code))
	if norm == "" {
		return CachedGroup{}, false
	}
	sh := &s.groups[shardIndex(norm)]
	sh.mu.RLock()
	bucket, ok := sh.groups[norm]
	var meta CachedGroup
	if ok {
		meta = bucket.meta
	}
	sh.mu.RUnlock()
	if !ok || (!meta.ExpiresAt.IsZero() && meta.ExpiresAt.Before(now)) {
		return CachedGroup{}, false
	}
	return meta, true
}

// DeleteGroup removes a group and all of its members from RAM.
func (s *LiveMemoryStore) DeleteGroup(code string) {
	norm := strings.ToUpper(strings.TrimSpace(code))
	if norm == "" {
		return
	}
	sh := &s.groups[shardIndex(norm)]
	sh.mu.Lock()
	var prevHash string
	if bucket, ok := sh.groups[norm]; ok {
		prevHash = bucket.meta.WatchTokenHash
		delete(sh.groups, norm)
	}
	if prevHash != "" {
		s.watchMu.Lock()
		if s.watchByHash[prevHash] == norm {
			delete(s.watchByHash, prevHash)
		}
		s.watchMu.Unlock()
	}
	sh.mu.Unlock()
}

// TouchGroupTTL extends the in-memory group ExpiresAt and reports whether SQLite also needs a lazy write
// based on the SQL-persisted expiry (LastDBSyncAt + ttl), so frequent 5s pings never starve hourly DB syncs.
func (s *LiveMemoryStore) TouchGroupTTL(code string, newExpiresAt time.Time, dbRefreshThreshold time.Duration, now time.Time) (CachedGroup, bool) {
	norm := strings.ToUpper(strings.TrimSpace(code))
	sh := &s.groups[shardIndex(norm)]
	sh.mu.Lock()
	defer sh.mu.Unlock()
	bucket, ok := sh.groups[norm]
	if !ok {
		return CachedGroup{}, false
	}
	ttl := newExpiresAt.Sub(now)
	sqlExpiresAt := bucket.meta.ExpiresAt
	if !bucket.meta.LastDBSyncAt.IsZero() && ttl > 0 {
		sqlExpiresAt = bucket.meta.LastDBSyncAt.Add(ttl)
	}
	needsDBWrite := bucket.meta.LastDBSyncAt.IsZero() || sqlExpiresAt.Sub(now) < dbRefreshThreshold
	bucket.meta.ExpiresAt = newExpiresAt
	if needsDBWrite {
		bucket.meta.LastDBSyncAt = now
	}
	return bucket.meta, needsDBWrite
}

// UpsertGroupMember updates or inserts a group member's 5s telemetry in RAM.
func (s *LiveMemoryStore) UpsertGroupMember(code string, m CachedGroupMember) CachedGroupMember {
	norm := strings.ToUpper(strings.TrimSpace(code))
	dh := strings.TrimSpace(m.DeviceHash)
	if norm == "" || dh == "" {
		return m
	}
	sh := &s.groups[shardIndex(norm)]
	sh.mu.Lock()
	defer sh.mu.Unlock()

	bucket, ok := sh.groups[norm]
	if !ok {
		bucket = &groupBucket{
			meta:    CachedGroup{Code: norm, ExpiresAt: m.LastSeen.Add(12 * time.Hour)},
			members: make(map[string]*CachedGroupMember, 4),
		}
		sh.groups[norm] = bucket
	}
	existing, exists := bucket.members[dh]
	if exists {
		m.CreatedAt = existing.CreatedAt
		if strings.TrimSpace(m.DisplayName) == "" {
			m.DisplayName = existing.DisplayName
		}
		*existing = m
		return *existing
	}
	if m.CreatedAt.IsZero() {
		m.CreatedAt = m.LastSeen
	}
	cp := m
	bucket.members[dh] = &cp
	return cp
}

// GetGroupMember returns one member in a group if present.
func (s *LiveMemoryStore) GetGroupMember(code, deviceHash string) (CachedGroupMember, bool) {
	norm := strings.ToUpper(strings.TrimSpace(code))
	dh := strings.TrimSpace(deviceHash)
	sh := &s.groups[shardIndex(norm)]
	sh.mu.RLock()
	defer sh.mu.RUnlock()
	bucket, ok := sh.groups[norm]
	if !ok {
		return CachedGroupMember{}, false
	}
	m, ok := bucket.members[dh]
	if !ok {
		return CachedGroupMember{}, false
	}
	return *m, true
}

// HasGroupMember reports whether deviceHash is currently a member of group code in RAM.
func (s *LiveMemoryStore) HasGroupMember(code, deviceHash string) bool {
	_, ok := s.GetGroupMember(code, deviceHash)
	return ok
}

// RemoveGroupMember deletes a single member from a group in RAM.
// It returns true if deviceHash was an active member of code and was removed,
// and false otherwise.
func (s *LiveMemoryStore) RemoveGroupMember(code, deviceHash string) bool {
	norm := strings.ToUpper(strings.TrimSpace(code))
	dh := strings.TrimSpace(deviceHash)
	sh := &s.groups[shardIndex(norm)]
	sh.mu.Lock()
	defer sh.mu.Unlock()
	bucket, ok := sh.groups[norm]
	if !ok {
		return false
	}
	if _, exists := bucket.members[dh]; !exists {
		return false
	}
	delete(bucket.members, dh)
	return true
}

// ListActiveGroupMembers returns members with LastSeen >= now - activeWindow ordered by CreatedAt ASC.
func (s *LiveMemoryStore) ListActiveGroupMembers(code string, activeWindow time.Duration, now time.Time) []CachedGroupMember {
	norm := strings.ToUpper(strings.TrimSpace(code))
	cutoff := now.Add(-activeWindow)
	sh := &s.groups[shardIndex(norm)]
	sh.mu.RLock()
	bucket, ok := sh.groups[norm]
	if !ok {
		sh.mu.RUnlock()
		return nil
	}
	out := make([]CachedGroupMember, 0, len(bucket.members))
	for _, m := range bucket.members {
		if !m.LastSeen.Before(cutoff) {
			out = append(out, *m)
		}
	}
	sh.mu.RUnlock()

	sort.Slice(out, func(i, j int) bool {
		if out[i].CreatedAt.Equal(out[j].CreatedAt) {
			return out[i].MemberID < out[j].MemberID
		}
		return out[i].CreatedAt.Before(out[j].CreatedAt)
	})
	return out
}

// GroupMemberCount returns total retained (including idle <2h) members for a group code.
func (s *LiveMemoryStore) GroupMemberCount(code string) int {
	norm := strings.ToUpper(strings.TrimSpace(code))
	sh := &s.groups[shardIndex(norm)]
	sh.mu.RLock()
	defer sh.mu.RUnlock()
	if bucket, ok := sh.groups[norm]; ok {
		return len(bucket.members)
	}
	return 0
}

// SweepGroupsGC purges expired groups and members stale beyond memberStaleWindow (2h).
func (s *LiveMemoryStore) SweepGroupsGC(memberStaleWindow time.Duration, now time.Time) {
	memberCutoff := now.Add(-memberStaleWindow)
	for i := 0; i < numMemoryShards; i++ {
		sh := &s.groups[i]
		sh.mu.Lock()
		var expiredHashes []struct {
			hash string
			code string
		}
		for code, bucket := range sh.groups {
			if !bucket.meta.ExpiresAt.IsZero() && bucket.meta.ExpiresAt.Before(now) {
				if bucket.meta.WatchTokenHash != "" {
					expiredHashes = append(expiredHashes, struct {
						hash string
						code string
					}{hash: bucket.meta.WatchTokenHash, code: code})
				}
				delete(sh.groups, code)
				continue
			}
			for dh, m := range bucket.members {
				if m.LastSeen.IsZero() || m.LastSeen.Before(memberCutoff) {
					delete(bucket.members, dh)
				}
			}
		}
		if len(expiredHashes) > 0 {
			s.watchMu.Lock()
			for _, item := range expiredHashes {
				if s.watchByHash[item.hash] == item.code {
					delete(s.watchByHash, item.hash)
				}
			}
			s.watchMu.Unlock()
		}
		sh.mu.Unlock()
	}
}

// UpsertReport indexes an active/dry_or_closed report by ID, TrailID, and 500m spatial cell.
func (s *LiveMemoryStore) UpsertReport(rep CachedReport) {
	if rep.ID == "" {
		return
	}
	if rep.ConditionStatus != "active" && rep.ConditionStatus != "dry_or_closed" {
		s.RemoveReport(rep.ID)
		return
	}
	rep.CellKey = GridCellKey(rep.Lat, rep.Lon)

	s.reportsMu.Lock()
	defer s.reportsMu.Unlock()

	if prev, ok := s.reportsByID[rep.ID]; ok {
		if prev.TrailID != "" && prev.TrailID != rep.TrailID {
			if tset, ok := s.reportsByTrail[prev.TrailID]; ok {
				delete(tset, rep.ID)
			}
		}
		if prev.CellKey != rep.CellKey {
			if cset, ok := s.reportsByCell[prev.CellKey]; ok {
				delete(cset, rep.ID)
			}
		}
	}

	cp := rep
	s.reportsByID[rep.ID] = &cp
	if rep.TrailID != "" {
		tset, ok := s.reportsByTrail[rep.TrailID]
		if !ok {
			tset = make(map[string]struct{}, 4)
			s.reportsByTrail[rep.TrailID] = tset
		}
		tset[rep.ID] = struct{}{}
	}
	cset, ok := s.reportsByCell[rep.CellKey]
	if !ok {
		cset = make(map[string]struct{}, 4)
		s.reportsByCell[rep.CellKey] = cset
	}
	cset[rep.ID] = struct{}{}
}

// RemoveReport removes a resolved or spam_hidden report from the live spatial index.
func (s *LiveMemoryStore) RemoveReport(reportID string) {
	s.reportsMu.Lock()
	defer s.reportsMu.Unlock()
	prev, ok := s.reportsByID[reportID]
	if !ok {
		return
	}
	delete(s.reportsByID, reportID)
	if prev.TrailID != "" {
		if tset, ok := s.reportsByTrail[prev.TrailID]; ok {
			delete(tset, reportID)
			if len(tset) == 0 {
				delete(s.reportsByTrail, prev.TrailID)
			}
		}
	}
	if cset, ok := s.reportsByCell[prev.CellKey]; ok {
		delete(cset, reportID)
		if len(cset) == 0 {
			delete(s.reportsByCell, prev.CellKey)
		}
	}
}

// QueryVisibleReports returns all visible reports matching trailID OR within 5,000m of (lat, lon),
// sorted newest-first without any global 500-row truncation bug.
func (s *LiveMemoryStore) QueryVisibleReports(trailID string, lat, lon float64, hasCoords bool, now time.Time) []CachedReport {
	var cells []uint32
	if hasCoords {
		cells = GridCellsForRadius(lat, lon, LiveRadiusMeters+300.0)
	}

	s.reportsMu.RLock()
	seen := make(map[string]struct{}, 16)
	out := make([]CachedReport, 0, 16)

	if trailID != "" {
		for id := range s.reportsByTrail[trailID] {
			if rep, ok := s.reportsByID[id]; ok && rep.IsVisibleAt(now) {
				seen[id] = struct{}{}
				out = append(out, *rep)
			}
		}
	}
	if hasCoords {
		for _, ck := range cells {
			for id := range s.reportsByCell[ck] {
				if _, dup := seen[id]; dup {
					continue
				}
				rep, ok := s.reportsByID[id]
				if !ok || !rep.IsVisibleAt(now) {
					continue
				}
				if util.HaversineDistanceMeters(lat, lon, rep.Lat, rep.Lon) <= LiveRadiusMeters {
					seen[id] = struct{}{}
					out = append(out, *rep)
				}
			}
		}
	}
	s.reportsMu.RUnlock()

	sort.Slice(out, func(i, j int) bool {
		if out[i].CreatedAt.Equal(out[j].CreatedAt) {
			return out[i].ID > out[j].ID
		}
		return out[i].CreatedAt.After(out[j].CreatedAt)
	})
	return out
}

// FindNearbyDuplicateReport finds the closest visible report of the same category within maxMeters.
func (s *LiveMemoryStore) FindNearbyDuplicateReport(category string, lat, lon, maxMeters float64, now time.Time) (CachedReport, bool) {
	cells := GridCellsForRadius(lat, lon, maxMeters+200.0)
	bestDist := maxMeters + 1.0
	var best CachedReport
	found := false

	s.reportsMu.RLock()
	for _, ck := range cells {
		for id := range s.reportsByCell[ck] {
			rep, ok := s.reportsByID[id]
			if !ok || rep.Category != category || !rep.IsVisibleAt(now) {
				continue
			}
			d := util.HaversineDistanceMeters(lat, lon, rep.Lat, rep.Lon)
			if d <= maxMeters && d < bestDist {
				bestDist = d
				best = *rep
				found = true
			}
		}
	}
	s.reportsMu.RUnlock()
	return best, found
}

// UpsertSos caches or removes an SOS alert depending on whether its status is active.
func (s *LiveMemoryStore) UpsertSos(alert CachedSosAlert) {
	if alert.ID == "" {
		return
	}
	s.sosMu.Lock()
	defer s.sosMu.Unlock()
	if alert.Status != "active" {
		delete(s.sosByID, alert.ID)
		delete(s.responders, alert.ID)
		return
	}
	cp := alert
	s.sosByID[alert.ID] = &cp
}

// UpsertSosResponder updates a responder's status/ETA in RAM.
func (s *LiveMemoryStore) UpsertSosResponder(r CachedSosResponder) {
	if r.SosID == "" || r.DeviceHash == "" {
		return
	}
	s.sosMu.Lock()
	defer s.sosMu.Unlock()
	rmap, ok := s.responders[r.SosID]
	if !ok {
		rmap = make(map[string]*CachedSosResponder, 4)
		s.responders[r.SosID] = rmap
	}
	cp := r
	rmap[r.DeviceHash] = &cp
}

// QueryActiveSos queries active SOS (never time-expired) alerts matching caller, trailID, 5km radius, or responder role.
func (s *LiveMemoryStore) QueryActiveSos(trailID string, lat, lon float64, hasCoords bool, callerDeviceHash string, now time.Time) ([]CachedSosAlert, map[string]map[string]bool) {
	cutoff := now.Add(-PresenceRetentionWindow)
	s.sosMu.RLock()
	alerts := make([]CachedSosAlert, 0, len(s.sosByID))
	respBySos := make(map[string]map[string]bool, len(s.sosByID))

	for _, rec := range s.sosByID {
		if rec.Status != "active" {
			continue
		}
		rmap := s.responders[rec.ID]
		activeResp := make(map[string]bool, len(rmap))
		for dh, r := range rmap {
			if r.Status == "coming" && !r.LastSeen.Before(cutoff) {
				activeResp[dh] = true
			}
		}

		matched := callerDeviceHash != "" && (rec.DeviceHash == callerDeviceHash || activeResp[callerDeviceHash])
		if !matched && trailID != "" && rec.TrailID == trailID {
			matched = true
		}
		if !matched && hasCoords && util.HaversineDistanceMeters(lat, lon, rec.Lat, rec.Lon) <= LiveRadiusMeters {
			matched = true
		}
		if matched {
			alerts = append(alerts, *rec)
			respBySos[rec.ID] = activeResp
		}
	}
	s.sosMu.RUnlock()

	sort.Slice(alerts, func(i, j int) bool {
		if alerts[i].CreatedAt.Equal(alerts[j].CreatedAt) {
			return alerts[i].ID > alerts[j].ID
		}
		return alerts[i].CreatedAt.After(alerts[j].CreatedAt)
	})
	return alerts, respBySos
}

// UpsertPushSub registers or updates a Web Push subscription in RAM.
func (s *LiveMemoryStore) UpsertPushSub(sub PushSubEntry, markSaved bool) {
	ep := strings.TrimSpace(sub.Endpoint)
	if ep == "" {
		return
	}
	sub.Endpoint = ep
	if sub.LastSeen.IsZero() {
		sub.LastSeen = time.Now().UTC()
	}
	if markSaved || (!sub.Dirty && sub.SavedLat == 0 && sub.SavedLon == 0 && sub.SavedTrail == "") {
		sub.SavedLat = sub.Lat
		sub.SavedLon = sub.Lon
		sub.SavedTrail = sub.TrailID
		sub.SavedLastSeen = sub.LastSeen
		sub.Dirty = false
	}

	s.pushMu.Lock()
	defer s.pushMu.Unlock()

	if prev, ok := s.pushByEndpt[ep]; ok && prev.DeviceHash != sub.DeviceHash {
		if dmap, ok := s.pushByDevice[prev.DeviceHash]; ok {
			delete(dmap, ep)
			if len(dmap) == 0 {
				delete(s.pushByDevice, prev.DeviceHash)
			}
		}
	}
	cp := sub
	s.pushByEndpt[ep] = &cp
	if sub.DeviceHash != "" {
		dmap, ok := s.pushByDevice[sub.DeviceHash]
		if !ok {
			dmap = make(map[string]*PushSubEntry, 1)
			s.pushByDevice[sub.DeviceHash] = dmap
		}
		dmap[ep] = &cp
	}
}

// GetPushSub returns a copy of the subscription stored for endpoint.
func (s *LiveMemoryStore) GetPushSub(endpoint string) (PushSubEntry, bool) {
	ep := strings.TrimSpace(endpoint)
	s.pushMu.RLock()
	defer s.pushMu.RUnlock()
	sub, ok := s.pushByEndpt[ep]
	if !ok {
		return PushSubEntry{}, false
	}
	return *sub, true
}

// DeletePushSub removes a Web Push subscription by endpoint from RAM.
func (s *LiveMemoryStore) DeletePushSub(endpoint string) {
	ep := strings.TrimSpace(endpoint)
	s.pushMu.Lock()
	defer s.pushMu.Unlock()
	prev, ok := s.pushByEndpt[ep]
	if !ok {
		return
	}
	delete(s.pushByEndpt, ep)
	if dmap, ok := s.pushByDevice[prev.DeviceHash]; ok {
		delete(dmap, ep)
		if len(dmap) == 0 {
			delete(s.pushByDevice, prev.DeviceHash)
		}
	}
}

// TouchPushLocation updates live coordinates and LastSeen in RAM and marks Dirty
// ONLY on >= 1,000m drift, trail change, or a LastSeen more than
// PushLastSeenFlushInterval newer than the persisted one.
func (s *LiveMemoryStore) TouchPushLocation(deviceHash string, lat, lon float64, trailID string) {
	if deviceHash == "" {
		return
	}
	now := time.Now().UTC()
	s.pushMu.RLock()
	_, exists := s.pushByDevice[deviceHash]
	s.pushMu.RUnlock()
	if !exists {
		return
	}

	s.pushMu.Lock()
	defer s.pushMu.Unlock()
	for _, sub := range s.pushByDevice[deviceHash] {
		sub.Lat = lat
		sub.Lon = lon
		sub.TrailID = trailID
		if now.After(sub.LastSeen) {
			sub.LastSeen = now
		}
		if !sub.Dirty {
			if sub.SavedTrail != trailID ||
				(sub.SavedLat == 0 && sub.SavedLon == 0) ||
				util.HaversineDistanceMeters(sub.SavedLat, sub.SavedLon, lat, lon) >= PushCoarseDriftMeters ||
				sub.LastSeen.Sub(sub.SavedLastSeen) >= PushLastSeenFlushInterval {
				sub.Dirty = true
			}
		}
	}
}

// DrainDirtyPushSubs atomically snapshots and clears dirty flags for periodic batched SQLite persistence.
func (s *LiveMemoryStore) DrainDirtyPushSubs() []PushSubEntry {
	s.pushMu.Lock()
	defer s.pushMu.Unlock()
	var out []PushSubEntry
	for _, sub := range s.pushByEndpt {
		if sub.Dirty && sub.ID != "" {
			sub.SavedLat = sub.Lat
			sub.SavedLon = sub.Lon
			sub.SavedTrail = sub.TrailID
			sub.SavedLastSeen = sub.LastSeen
			sub.Dirty = false
			out = append(out, *sub)
		}
	}
	return out
}

// SweepStalePushSubs removes subscriptions whose LastSeen is before cutoff and
// returns the removed entries.
func (s *LiveMemoryStore) SweepStalePushSubs(cutoff time.Time) []PushSubEntry {
	s.pushMu.Lock()
	defer s.pushMu.Unlock()
	var removed []PushSubEntry
	for ep, sub := range s.pushByEndpt {
		if !sub.LastSeen.Before(cutoff) {
			continue
		}
		removed = append(removed, *sub)
		delete(s.pushByEndpt, ep)
		if dmap, ok := s.pushByDevice[sub.DeviceHash]; ok {
			delete(dmap, ep)
			if len(dmap) == 0 {
				delete(s.pushByDevice, sub.DeviceHash)
			}
		}
	}
	return removed
}

// SweepDisallowedPushSubs removes subscriptions whose endpoint fails isAllowed
// from both pushByEndpt and pushByDevice, returning the removed entries.
func (s *LiveMemoryStore) SweepDisallowedPushSubs(isAllowed func(string) bool) []PushSubEntry {
	if isAllowed == nil {
		return nil
	}
	s.pushMu.Lock()
	defer s.pushMu.Unlock()
	var removed []PushSubEntry
	for ep, sub := range s.pushByEndpt {
		if isAllowed(ep) {
			continue
		}
		removed = append(removed, *sub)
		delete(s.pushByEndpt, ep)
		if dmap, ok := s.pushByDevice[sub.DeviceHash]; ok {
			delete(dmap, ep)
			if len(dmap) == 0 {
				delete(s.pushByDevice, sub.DeviceHash)
			}
		}
	}
	return removed
}

// SelectSosPushTargets matches nearby Web Push endpoints within 5km or on sosTrailID in RAM with 0 SQL queries.
func (s *LiveMemoryStore) SelectSosPushTargets(callerDeviceHash, sosTrailID string, sosLat, sosLon float64, now time.Time) []PushMatchTarget {
	s.pushMu.RLock()
	subs := make([]PushSubEntry, 0, len(s.pushByEndpt))
	for _, sub := range s.pushByEndpt {
		if sub.DeviceHash != callerDeviceHash && sub.Endpoint != "" && sub.P256dh != "" && sub.Auth != "" {
			subs = append(subs, *sub)
		}
	}
	s.pushMu.RUnlock()

	targets := make([]PushMatchTarget, 0)
	seenEndpoints := make(map[string]struct{})
	for _, sub := range subs {
		if _, dup := seenEndpoints[sub.Endpoint]; dup {
			continue
		}
		matched := false
		bestDist := math.Inf(1)

		if pres, ok := s.GetPresence(sub.DeviceHash, PresenceRetentionWindow, now); ok {
			d := util.HaversineDistanceMeters(sosLat, sosLon, pres.Lat, pres.Lon)
			bestDist = d
			if d <= LiveRadiusMeters || (sosTrailID != "" && pres.TrailID == sosTrailID) {
				matched = true
			}
		}
		if sub.Lat != 0 || sub.Lon != 0 {
			d := util.HaversineDistanceMeters(sosLat, sosLon, sub.Lat, sub.Lon)
			if math.IsInf(bestDist, 1) {
				bestDist = d
			}
			if d <= LiveRadiusMeters {
				matched = true
			}
		}
		if sosTrailID != "" && sub.TrailID == sosTrailID {
			matched = true
		}

		if matched {
			seenEndpoints[sub.Endpoint] = struct{}{}
			if math.IsInf(bestDist, 1) {
				bestDist = 0
			}
			targets = append(targets, PushMatchTarget{
				Endpoint:  sub.Endpoint,
				P256dh:    sub.P256dh,
				Auth:      sub.Auth,
				DistanceM: math.Round(bestDist),
			})
		}
	}
	return targets
}
