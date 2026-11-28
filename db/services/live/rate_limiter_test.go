package live

import (
	"fmt"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func TestSlidingWindowLimiterPeekDoesNotConsumeAndDetectsLimit(t *testing.T) {
	lim := NewSlidingWindowLimiter(3, 10*time.Minute)
	t0 := time.Date(2026, 11, 19, 12, 0, 0, 0, time.UTC)

	// Calling Peek repeatedly never consumes any slots.
	for i := 0; i < 10; i++ {
		dec := lim.Peek("dev-a", t0)
		if !dec.Allowed || dec.Remaining != 3 {
			t.Fatalf("Peek #%d before any Check = %+v, want Allowed=true Remaining=3", i+1, dec)
		}
	}

	// Consume all 3 slots via Check.
	for i := 0; i < 3; i++ {
		if dec := lim.Check("dev-a", t0.Add(time.Duration(i)*time.Second)); !dec.Allowed {
			t.Fatalf("Check #%d unexpectedly denied: %+v", i+1, dec)
		}
	}

	// Peek must now report Allowed=false with positive RetryAfterSec.
	blocked := lim.Peek("dev-a", t0.Add(10*time.Second))
	if blocked.Allowed || blocked.RetryAfterSec <= 0 {
		t.Fatalf("Peek at limit = %+v, want Allowed=false RetryAfterSec>0", blocked)
	}

	// After window expires, Peek reports Allowed=true again.
	after := lim.Peek("dev-a", t0.Add(10*time.Minute+1*time.Second))
	if !after.Allowed {
		t.Fatalf("Peek after window expiry = %+v, want Allowed=true", after)
	}
}

func TestDefaultLiveRateLimiterSetIncludesGroupLookupFail(t *testing.T) {
	set := NewDefaultLiveRateLimiterSet()
	if set.GroupLookupFail == nil {
		t.Fatal("expected GroupLookupFail limiter to be configured")
	}
	t0 := time.Date(2026, 11, 19, 12, 0, 0, 0, time.UTC)
	for i := 0; i < 10; i++ {
		if dec := set.GroupLookupFail.Check("k", t0); !dec.Allowed {
			t.Fatalf("failure #%d denied early", i+1)
		}
	}
	if dec := set.GroupLookupFail.Peek("k", t0); dec.Allowed {
		t.Fatal("expected 11th lookup within 10m to be blocked")
	}
	if dec := set.GroupLookupFail.Peek("k", t0.Add(10*time.Minute+time.Second)); !dec.Allowed {
		t.Fatal("expected lookup after 10m window to be allowed")
	}
}

func TestSlidingWindowLimiterFullShardKeepsActiveCounters(t *testing.T) {
	lim := NewSlidingWindowLimiter(1, time.Hour)
	now := time.Date(2026, 11, 19, 12, 0, 0, 0, time.UTC)

	// Collect keys that land in the same shard as "victim".
	target := lim.shardFor("victim")
	var others []string
	for i := 0; len(others) < maxTrackedDevicesPerShard; i++ {
		k := fmt.Sprintf("other-%d", i)
		if lim.shardFor(k) == target {
			others = append(others, k)
		}
	}
	// Fill all but one slot with older active keys, then the victim (newest) which gets blocked.
	for i, k := range others[:maxTrackedDevicesPerShard-1] {
		lim.Check(k, now.Add(time.Duration(i)*time.Millisecond))
	}
	lim.Check("victim", now.Add(time.Second))
	// Shard is now full; a brand-new key forces an eviction.
	if !lim.Check(others[maxTrackedDevicesPerShard-1], now.Add(2*time.Second)).Allowed {
		t.Fatal("new key must be admitted")
	}
	if lim.Check("victim", now.Add(3*time.Second)).Allowed {
		t.Fatal("a full shard must not wipe active counters")
	}
	if got := len(target.buckets); got > maxTrackedDevicesPerShard {
		t.Fatalf("shard grew past its cap: %d", got)
	}
}

func TestSlidingWindowLimiterReserveParallelSameNow(t *testing.T) {
	lim := NewSlidingWindowLimiter(5, 15*time.Minute)
	now := time.Date(2026, 11, 23, 12, 0, 0, 0, time.UTC)

	const callers = 20
	var wg sync.WaitGroup
	var allowed, denied atomic.Int32
	start := make(chan struct{})
	for i := 0; i < callers; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			<-start
			dec, stamp := lim.Reserve("dev", now)
			if dec.Allowed {
				if stamp != now.UnixNano() {
					t.Errorf("allowed stamp = %d, want %d", stamp, now.UnixNano())
				}
				allowed.Add(1)
				return
			}
			if dec.RetryAfterSec < 1 {
				t.Errorf("denied RetryAfterSec = %d, want >= 1", dec.RetryAfterSec)
			}
			denied.Add(1)
		}()
	}
	close(start)
	wg.Wait()
	if allowed.Load() != 5 || denied.Load() != callers-5 {
		t.Fatalf("allowed=%d denied=%d, want 5/%d", allowed.Load(), denied.Load(), callers-5)
	}
}

func TestSlidingWindowLimiterRefundRemovesExactlyOneStamp(t *testing.T) {
	lim := NewSlidingWindowLimiter(3, 15*time.Minute)
	now := time.Date(2026, 11, 23, 12, 0, 0, 0, time.UTC)

	var stamps []int64
	for i := 0; i < 3; i++ {
		dec, stamp := lim.Reserve("dev", now)
		if !dec.Allowed {
			t.Fatalf("reserve #%d denied: %+v", i+1, dec)
		}
		stamps = append(stamps, stamp)
	}
	if dec, _ := lim.Reserve("dev", now); dec.Allowed {
		t.Fatal("4th reserve must be denied")
	}

	// Identical timestamps: one refund frees exactly one slot.
	lim.Refund("dev", stamps[0])
	if dec := lim.Peek("dev", now); !dec.Allowed || dec.Remaining != 1 {
		t.Fatalf("after one refund Peek = %+v, want Allowed Remaining=1", dec)
	}
	if dec, _ := lim.Reserve("dev", now); !dec.Allowed {
		t.Fatal("reserve after refund must be allowed")
	}
	if dec, _ := lim.Reserve("dev", now); dec.Allowed {
		t.Fatal("refund must not free more than one slot")
	}

	// Refunding a stamp that is not present is a no-op.
	lim.Refund("dev", now.Add(-time.Hour).UnixNano())
	if dec := lim.Peek("dev", now); dec.Allowed {
		t.Fatalf("unknown-stamp refund freed a slot: %+v", dec)
	}

	// Refunding every stamp removes the key entirely.
	for i := 0; i < 3; i++ {
		lim.Refund("dev", now.UnixNano())
	}
	if got := lim.TotalTrackedKeys(); got != 0 {
		t.Fatalf("TotalTrackedKeys after full refund = %d, want 0", got)
	}
	lim.Refund("dev", now.UnixNano()) // missing key: no panic
}

func TestSlidingWindowLimiterRefundKeepsOtherStamps(t *testing.T) {
	lim := NewSlidingWindowLimiter(3, 15*time.Minute)
	t0 := time.Date(2026, 11, 23, 12, 0, 0, 0, time.UTC)
	_, s1 := lim.Reserve("dev", t0)
	_, s2 := lim.Reserve("dev", t0.Add(time.Second))
	_, s3 := lim.Reserve("dev", t0.Add(2*time.Second))
	lim.Refund("dev", s2)
	sh := lim.shardFor("dev")
	got := sh.buckets["dev"]
	if len(got) != 2 || got[0] != s1 || got[1] != s3 {
		t.Fatalf("bucket after refund = %v, want [%d %d]", got, s1, s3)
	}
}
