package live

import (
	"hash/fnv"
	"math"
	"sync"
	"time"
)

const (
	limiterShardCount         = 32
	maxTrackedDevicesTotal    = 10_240
	maxTrackedDevicesPerShard = maxTrackedDevicesTotal / limiterShardCount // 320
)

// RateLimitDecision describes the sliding-window decision for one device key.
type RateLimitDecision struct {
	Allowed       bool
	Remaining     int
	RetryAfterSec int
}

type limiterShard struct {
	mu      sync.Mutex
	buckets map[string][]int64
}

// SlidingWindowLimiter implements a 32-shard thread-safe sliding-window rate limiter.
type SlidingWindowLimiter struct {
	maxRequests int
	windowNs    int64
	shards      [limiterShardCount]limiterShard
}

// NewSlidingWindowLimiter creates a limiter allowing at most maxRequests per window.
func NewSlidingWindowLimiter(maxRequests int, window time.Duration) *SlidingWindowLimiter {
	l := &SlidingWindowLimiter{
		maxRequests: maxRequests,
		windowNs:    window.Nanoseconds(),
	}
	for i := range l.shards {
		l.shards[i].buckets = make(map[string][]int64, 32)
	}
	return l
}

func (l *SlidingWindowLimiter) shardFor(key string) *limiterShard {
	h := fnv.New32a()
	_, _ = h.Write([]byte(key))
	return &l.shards[h.Sum32()&(limiterShardCount-1)]
}

func pruneBefore(ts []int64, cutoffNs int64) []int64 {
	firstValid := 0
	for firstValid < len(ts) && ts[firstValid] <= cutoffNs {
		firstValid++
	}
	if firstValid == len(ts) {
		return nil
	}
	if firstValid > 0 {
		n := copy(ts, ts[firstValid:])
		return ts[:n]
	}
	return ts
}

// Check records a request for key at now and returns whether it is allowed.
func (l *SlidingWindowLimiter) Check(key string, now time.Time) RateLimitDecision {
	dec, _ := l.Reserve(key, now)
	return dec
}

// Refund removes one previously reserved stamp (as returned by Reserve) for
// key, freeing that slot. Only a single matching stamp is removed even when
// several identical stamps exist; unknown keys or stamps are a no-op.
func (l *SlidingWindowLimiter) Refund(key string, stampNs int64) {
	if key == "" {
		key = "anonymous"
	}
	sh := l.shardFor(key)

	sh.mu.Lock()
	defer sh.mu.Unlock()

	ts := sh.buckets[key]
	for i := len(ts) - 1; i >= 0; i-- {
		if ts[i] != stampNs {
			continue
		}
		ts = append(ts[:i], ts[i+1:]...)
		if len(ts) == 0 {
			delete(sh.buckets, key)
		} else {
			sh.buckets[key] = ts
		}
		return
	}
}

// Reserve atomically checks the quota for key at now and, when allowed,
// records the request. It returns the decision and the recorded stamp
// (now in Unix nanoseconds, 0 when denied) to pass to Refund if the guarded
// operation later fails.
func (l *SlidingWindowLimiter) Reserve(key string, now time.Time) (RateLimitDecision, int64) {
	if key == "" {
		key = "anonymous"
	}
	nowNs := now.UnixNano()
	cutoffNs := nowNs - l.windowNs
	sh := l.shardFor(key)

	sh.mu.Lock()
	defer sh.mu.Unlock()

	active := pruneBefore(sh.buckets[key], cutoffNs)
	if len(active) == 0 {
		delete(sh.buckets, key)
	}

	if len(active) >= l.maxRequests {
		sh.buckets[key] = active
		oldestNs := active[0]
		remSec := math.Ceil(float64(oldestNs+l.windowNs-nowNs) / float64(time.Second))
		retrySec := int(remSec)
		if retrySec < 1 {
			retrySec = 1
		}
		return RateLimitDecision{
			Allowed:       false,
			Remaining:     0,
			RetryAfterSec: retrySec,
		}, 0
	}

	if len(active) == 0 && len(sh.buckets) >= maxTrackedDevicesPerShard {
		for k, ts := range sh.buckets {
			if len(ts) == 0 || ts[len(ts)-1] <= cutoffNs {
				delete(sh.buckets, k)
			}
		}
		if len(sh.buckets) >= maxTrackedDevicesPerShard {
			// Still full of active buckets: drop only the least recently used one
			// instead of wiping every other client's counters.
			var oldestKey string
			oldestNs := int64(math.MaxInt64)
			for k, ts := range sh.buckets {
				if last := ts[len(ts)-1]; last < oldestNs {
					oldestKey, oldestNs = k, last
				}
			}
			delete(sh.buckets, oldestKey)
		}
	}

	if active == nil {
		active = make([]int64, 0, l.maxRequests)
	}
	active = append(active, nowNs)
	sh.buckets[key] = active

	rem := l.maxRequests - len(active)
	if rem < 0 {
		rem = 0
	}
	return RateLimitDecision{
		Allowed:       true,
		Remaining:     rem,
		RetryAfterSec: 0,
	}, nowNs
}

// Peek checks whether key is currently rate-limited at now without recording a request.
func (l *SlidingWindowLimiter) Peek(key string, now time.Time) RateLimitDecision {
	if key == "" {
		key = "anonymous"
	}
	nowNs := now.UnixNano()
	cutoffNs := nowNs - l.windowNs
	sh := l.shardFor(key)

	sh.mu.Lock()
	defer sh.mu.Unlock()

	active := pruneBefore(sh.buckets[key], cutoffNs)
	if len(active) == 0 {
		delete(sh.buckets, key)
	} else {
		sh.buckets[key] = active
	}

	if len(active) >= l.maxRequests {
		oldestNs := active[0]
		remSec := math.Ceil(float64(oldestNs+l.windowNs-nowNs) / float64(time.Second))
		retrySec := int(remSec)
		if retrySec < 1 {
			retrySec = 1
		}
		return RateLimitDecision{
			Allowed:       false,
			Remaining:     0,
			RetryAfterSec: retrySec,
		}
	}

	rem := l.maxRequests - len(active)
	if rem < 0 {
		rem = 0
	}
	return RateLimitDecision{
		Allowed:       true,
		Remaining:     rem,
		RetryAfterSec: 0,
	}
}

// Reset clears all shards.
func (l *SlidingWindowLimiter) Reset() {
	for i := range l.shards {
		l.shards[i].mu.Lock()
		clear(l.shards[i].buckets)
		l.shards[i].mu.Unlock()
	}
}

// TotalTrackedKeys returns the total active keys across all shards.
func (l *SlidingWindowLimiter) TotalTrackedKeys() int {
	total := 0
	for i := range l.shards {
		l.shards[i].mu.Lock()
		total += len(l.shards[i].buckets)
		l.shards[i].mu.Unlock()
	}
	return total
}

// LiveRateLimiterSet groups the endpoint rate-limit thresholds.
type LiveRateLimiterSet struct {
	Heartbeat  *SlidingWindowLimiter
	Reports    *SlidingWindowLimiter
	Votes      *SlidingWindowLimiter
	Sos        *SlidingWindowLimiter
	SosRelay   *SlidingWindowLimiter
	SosUpdate  *SlidingWindowLimiter
	SosRespond *SlidingWindowLimiter
	SosMine    *SlidingWindowLimiter
	// SosStatus limits the read-only GET /live/sos/{id} status lookup per device (60/min).
	SosStatus       *SlidingWindowLimiter
	PushSubscribe   *SlidingWindowLimiter
	GroupCreate     *SlidingWindowLimiter
	GroupJoin       *SlidingWindowLimiter
	GroupPing       *SlidingWindowLimiter
	GroupLookupFail *SlidingWindowLimiter
	// GroupLookupFailIP is the per-client-IP failed-lookup limiter (generous: carrier NAT).
	GroupLookupFailIP *SlidingWindowLimiter
	// TrailSummary / TrailSummaryIP limit GET /live/trail/{id}/summary per device / per IP.
	TrailSummary   *SlidingWindowLimiter
	TrailSummaryIP *SlidingWindowLimiter
	// WatchIP limits public GET /api/v1/live/watch/{token} per client IP (30/min).
	WatchIP *SlidingWindowLimiter
	// Leaderboard / LeaderboardIP limit GET /live/trail/{id}/leaderboard independently of the summary.
	Leaderboard   *SlidingWindowLimiter
	LeaderboardIP *SlidingWindowLimiter
	// Environment / EnvironmentIP limit GET /live/trail/{id}/environment (upstream weather calls).
	Environment   *SlidingWindowLimiter
	EnvironmentIP *SlidingWindowLimiter
}

// NewDefaultLiveRateLimiterSet builds the standard /api/v1/live/* rate limiters.
func NewDefaultLiveRateLimiterSet() *LiveRateLimiterSet {
	return &LiveRateLimiterSet{
		Heartbeat: NewSlidingWindowLimiter(6, time.Minute),
		Reports:   NewSlidingWindowLimiter(6, 10*time.Minute),
		Votes:     NewSlidingWindowLimiter(20, 5*time.Minute),
		// 5 (not 3) per 15 min per device: an accidental send + cancel must never leave a
		// genuine SOS rate-limited. Replays/claims of an existing clientSosId and
		// tombstoned/expired creates do not consume it.
		Sos:               NewSlidingWindowLimiter(5, 15*time.Minute),
		SosRelay:          NewSlidingWindowLimiter(20, 5*time.Minute),
		SosUpdate:         NewSlidingWindowLimiter(30, time.Minute),
		SosRespond:        NewSlidingWindowLimiter(30, time.Minute),
		SosMine:           NewSlidingWindowLimiter(30, time.Minute),
		SosStatus:         NewSlidingWindowLimiter(60, time.Minute),
		PushSubscribe:     NewSlidingWindowLimiter(12, 5*time.Minute),
		GroupCreate:       NewSlidingWindowLimiter(10, 10*time.Minute),
		GroupJoin:         NewSlidingWindowLimiter(15, 5*time.Minute),
		GroupPing:         NewSlidingWindowLimiter(30, time.Minute),
		GroupLookupFail:   NewSlidingWindowLimiter(10, 10*time.Minute),
		GroupLookupFailIP: NewSlidingWindowLimiter(50, 10*time.Minute),
		TrailSummary:      NewSlidingWindowLimiter(60, time.Minute),
		TrailSummaryIP:    NewSlidingWindowLimiter(120, time.Minute),
		WatchIP:           NewSlidingWindowLimiter(30, time.Minute),
		Leaderboard:       NewSlidingWindowLimiter(30, time.Minute),
		LeaderboardIP:     NewSlidingWindowLimiter(90, time.Minute),
		Environment:       NewSlidingWindowLimiter(20, time.Minute),
		EnvironmentIP:     NewSlidingWindowLimiter(60, time.Minute),
	}
}
