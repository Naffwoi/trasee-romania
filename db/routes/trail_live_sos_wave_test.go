package routes

import (
	"fmt"
	"net/http"
	"testing"
	"time"
)

func wvCreateWithEpoch(cid, secret string, epoch int64) string {
	return fmt.Sprintf(`{"clientSosId":%q,"sosClaimSecret":%q,"trailId":"t1","reason":"injury","lat":45.4,"lon":25.5,"packetEpochSec":%d}`, cid, secret, epoch)
}

func wvDrain(ch <-chan []byte) int {
	n := 0
	for {
		select {
		case <-ch:
			n++
		default:
			return n
		}
	}
}

func TestSosAdminResolveSyncsStoreBroadcastsAndTombstones(t *testing.T) {
	mux, h, app, _ := tsBuild(t)
	h.registerSosAdminSyncHook(app)
	slCreate(t, mux)
	sub, unsub := h.liveHub().Subscribe(45.4, 25.5, true, "t1", "dev-listener")
	defer unsub()
	if n := len(slNearby(t, mux)); n != 1 {
		t.Fatalf("precondition: want 1 nearby, got %d", n)
	}
	wvDrain(sub.Ch)

	// Admin UI save (not a route).
	rec := slFind(t, app, tsCid)
	rec.Set("status", "resolved")
	if err := app.Save(rec); err != nil {
		t.Fatal(err)
	}
	if n := len(slNearby(t, mux)); n != 0 {
		t.Fatalf("store must drop resolved alert, nearby=%d", n)
	}
	if n := wvDrain(sub.Ch); n != 1 {
		t.Fatalf("want exactly 1 broadcast, got %d", n)
	}
	want, _ := computeSosClaimHashFromSecret(tsSecret)
	tomb, err := app.FindFirstRecordByFilter("sos_tombstones", "client_sos_id = {:c} && claim_hash = {:h}", map[string]any{"c": tsCid, "h": want})
	if err != nil || tomb == nil {
		t.Fatalf("tombstone missing: %v", err)
	}

	// A later non-status admin edit of the terminal alert must not re-broadcast.
	rec = slFind(t, app, tsCid)
	rec.Set("message", "edited")
	if err := app.Save(rec); err != nil {
		t.Fatal(err)
	}
	if n := wvDrain(sub.Ch); n != 0 {
		t.Fatalf("edit of terminal alert re-broadcast %d", n)
	}
}

func TestSosRouteResolveWithHookBroadcastsExactlyOnce(t *testing.T) {
	mux, h, app, _ := tsBuild(t)
	h.registerSosAdminSyncHook(app)
	slCreate(t, mux)
	sub, unsub := h.liveHub().Subscribe(45.4, 25.5, true, "t1", "dev-listener")
	defer unsub()
	wvDrain(sub.Ch)
	r := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"), fmt.Sprintf(`{"status":"resolved","sosClaimSecret":%q}`, tsSecret))
	if r.Code != http.StatusOK {
		t.Fatalf("patch = %d", r.Code)
	}
	if n := wvDrain(sub.Ch); n != 1 {
		t.Fatalf("want 1 broadcast, got %d", n)
	}
}

func TestSosLastSeenNeverMovesBackward(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	slCreate(t, mux)
	created := *cur
	*cur = cur.Add(-time.Hour) // clock stepped back
	if r := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"), `{"lat":45.41,"lon":25.51}`); r.Code != http.StatusOK {
		t.Fatalf("patch = %d", r.Code)
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(created) {
		t.Fatalf("owner patch moved last_seen_at back: %v", got)
	}
	// Owner replay/claim path too.
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret)); r.Code != http.StatusOK {
		t.Fatalf("replay = %d", r.Code)
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(created) {
		t.Fatalf("replay moved last_seen_at back: %v", got)
	}
	// Relay with a huge packet age (older relayLastSeen) but a newer stamp.
	claim := slFind(t, app, tsCid).GetString("sos_claim_hash")
	*cur = created.Add(time.Hour)
	body := slRelayBody(claim, created.Add(30*time.Minute).Unix(), `,"packetAgeSec":20000`)
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("m"), body); r.Code != http.StatusOK {
		t.Fatalf("relay = %d", r.Code)
	}
	if got := slLastSeen(t, app, tsCid); got.Before(created) {
		t.Fatalf("relay moved last_seen_at back: %v", got)
	}
}

func TestSosRelayEchoSameStampDoesNotAdvanceLastSeen(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	slCreate(t, mux)
	claim := slFind(t, app, tsCid).GetString("sos_claim_hash")
	*cur = cur.Add(time.Hour)
	stamp := cur.Unix()
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("m"), slRelayBody(claim, stamp, "")); r.Code != http.StatusOK {
		t.Fatalf("relay = %d", r.Code)
	}
	first := slLastSeen(t, app, tsCid)
	if !first.Equal(*cur) {
		t.Fatalf("newer stamp must advance: %v", first)
	}
	*cur = cur.Add(time.Hour)
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("m2"), slRelayBody(claim, stamp, "")); r.Code != http.StatusOK {
		t.Fatalf("echo = %d", r.Code)
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(first) {
		t.Fatalf("echo advanced last_seen_at: %v", got)
	}
}

func TestSosSlowOwnerClockDoesNotFreezeRelays(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	slow := cur.Add(-3 * time.Hour).Unix()
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), wvCreateWithEpoch(tsCid, tsSecret, slow)); r.Code != http.StatusOK {
		t.Fatalf("create = %d: %s", r.Code, r.Body.String())
	}
	if got := int64(slFind(t, app, tsCid).GetFloat("last_packet_epoch")); got != slow {
		t.Fatalf("create epoch = %d, want owner stamp %d", got, slow)
	}
	// PATCH without a stamp leaves it unchanged.
	if r := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"), `{"lat":45.4,"lon":25.5}`); r.Code != http.StatusOK {
		t.Fatalf("patch = %d", r.Code)
	}
	if got := int64(slFind(t, app, tsCid).GetFloat("last_packet_epoch")); got != slow {
		t.Fatalf("patch w/o stamp changed epoch to %d", got)
	}
	// PATCH with a stamp stores it.
	if r := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"), fmt.Sprintf(`{"lat":45.4,"lon":25.5,"packetEpochSec":%d}`, slow+30)); r.Code != http.StatusOK {
		t.Fatalf("patch = %d", r.Code)
	}
	if got := int64(slFind(t, app, tsCid).GetFloat("last_packet_epoch")); got != slow+30 {
		t.Fatalf("patch epoch = %d", got)
	}
	// Relay carrying the owner's next stamp (still 3 h behind server) moves the position.
	claim := slFind(t, app, tsCid).GetString("sos_claim_hash")
	body := fmt.Sprintf(`{"clientSosId":%q,"sosClaimHash":%q,"reason":"injury","lat":45.4005,"lon":25.5,"packetEpochSec":%d}`, tsCid, claim, slow+60)
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("m"), body); r.Code != http.StatusOK {
		t.Fatalf("relay = %d: %s", r.Code, r.Body.String())
	}
	if lat := slFind(t, app, tsCid).GetFloat("lat"); lat != 45.4005 {
		t.Fatalf("relay frozen by slow owner clock, lat=%v", lat)
	}
}
