package env

import (
	"fmt"
	"testing"
	"time"
)

func TestStoreMemoCapsSizeAndEvictsExpiredFirst(t *testing.T) {
	m := map[string]cachedEntry[int]{}
	now := time.Now()
	m["old"] = cachedEntry[int]{val: 1, expiresAt: now.Add(-time.Minute)}
	for i := 0; i < memoMaxEntries*3; i++ {
		storeMemo(m, fmt.Sprintf("k%d", i), cachedEntry[int]{val: i, expiresAt: now.Add(time.Hour + time.Duration(i)*time.Second)}, now)
		if len(m) > memoMaxEntries {
			t.Fatalf("memo grew to %d, cap %d", len(m), memoMaxEntries)
		}
	}
	if _, ok := m["old"]; ok {
		t.Fatal("expired entry should have been evicted")
	}
	last := fmt.Sprintf("k%d", memoMaxEntries*3-1)
	if _, ok := m[last]; !ok {
		t.Fatal("newest entry must be kept")
	}
}
