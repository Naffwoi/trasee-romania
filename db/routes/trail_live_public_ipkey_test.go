package routes

import (
	"net/http/httptest"
	"testing"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/router"
)

func ipKeyForRemote(remoteAddr string) string {
	req := httptest.NewRequest("GET", "/", nil)
	req.RemoteAddr = remoteAddr
	return realClientRateLimitIPKey(&core.RequestEvent{Event: router.Event{Request: req}})
}

func TestRealClientRateLimitIPKeyIPv6UsesSlash64(t *testing.T) {
	a := ipKeyForRemote("[2a02:2f0a:1234:5678:1111:2222:3333:4444]:443")
	b := ipKeyForRemote("[2a02:2f0a:1234:5678:ffff:eeee:dddd:cccc]:443")
	c := ipKeyForRemote("[2a02:2f0a:1234:5679::1]:443")
	if a == "" || a != b {
		t.Fatalf("same /64 must share a key: %q vs %q", a, b)
	}
	if a == c {
		t.Fatalf("different /64 must not share a key: %q", c)
	}
	if want := "ip:2a02:2f0a:1234:5678::/64"; a != want {
		t.Fatalf("key = %q, want %q", a, want)
	}
}

func TestRealClientRateLimitIPKeyIPv4Unchanged(t *testing.T) {
	if got := ipKeyForRemote("203.0.113.9:1234"); got != "ip:203.0.113.9" {
		t.Fatalf("ipv4 key = %q", got)
	}
	if got := ipKeyForRemote("[::ffff:203.0.113.9]:1234"); got != "ip:203.0.113.9" {
		t.Fatalf("mapped ipv4 key = %q", got)
	}
	if got := ipKeyForRemote("[fd00::1]:1234"); got != "" {
		t.Fatalf("private ipv6 must have no key, got %q", got)
	}
}
