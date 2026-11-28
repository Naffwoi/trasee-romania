package routes

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/live"
)

const (
	tsCid    = "abcdabcdabcdabcd"
	tsSecret = "0f0e0d0c0b0a09080706050403020100"
)

func tsDo(mux http.Handler, method, path, token, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	if body != "" {
		req.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		req.Header.Set("X-Device-Token", token)
	}
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

func tsCreateBody(cid, secret string) string {
	return fmt.Sprintf(`{"clientSosId":%q,"sosClaimSecret":%q,"trailId":"t1","reason":"injury","lat":45.4,"lon":25.5}`, cid, secret)
}

func tsCountSos(t *testing.T, app core.App) int {
	t.Helper()
	recs, err := app.FindAllRecords("sos_alerts")
	if err != nil {
		t.Fatal(err)
	}
	return len(recs)
}

func tsBuild(t *testing.T) (http.Handler, *TrailLiveHandler, *core.BaseApp, *time.Time) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	h := NewTrailLiveHandler(live.NewTrailLiveHub())
	h.Vapid = live.NewVapidDispatcher(app.DataDir(), nil)
	h.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	h.ActorCache = NewActorIDCache(0)
	cur := time.Date(2026, 11, 19, 10, 0, 0, 0, time.UTC)
	h.Now = func() time.Time { return cur }
	registerTrailLiveRouterGroups(pbRouter, h)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatal(err)
	}
	return mux, h, app, &cur
}

func tsTok(c string) string { return strings.Repeat(c, 64) }

func TestSosOwnerCancelBeforeCreateTombstonesAndBlocksLateCreate(t *testing.T) {
	mux, h, app, _ := tsBuild(t)
	// Subscribe a nearby SSE listener: nothing may be broadcast.
	sub, unsub := h.liveHub().Subscribe(45.4, 25.5, true, "t1", "dev-listener")
	defer unsub()

	// Cancel arrives first, no record exists.
	rec := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"),
		fmt.Sprintf(`{"status":"cancelled","sosClaimSecret":%q}`, tsSecret))
	if rec.Code != http.StatusOK {
		t.Fatalf("cancel-before-create = %d: %s", rec.Code, rec.Body.String())
	}
	var body map[string]any
	_ = json.Unmarshal(rec.Body.Bytes(), &body)
	if body["status"] != "resolved" || body["tombstoned"] != true {
		t.Fatalf("unexpected body %v", body)
	}
	if n := tsCountSos(t, app); n != 0 {
		t.Fatalf("no alert may be created, got %d", n)
	}

	// Owner's own late create (and retries) -> resolved, no alert, no push, no SSE, no rate limit use.
	for i := 0; i < 5; i++ {
		rec = tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret))
		if rec.Code != http.StatusOK {
			t.Fatalf("late create #%d = %d: %s", i, rec.Code, rec.Body.String())
		}
		body = nil
		_ = json.Unmarshal(rec.Body.Bytes(), &body)
		if body["status"] != "resolved" || body["tombstoned"] != true {
			t.Fatalf("late create body %v", body)
		}
		if _, hasPush := body["pushTargets"]; hasPush {
			t.Fatalf("must not expose pushTargets: %v", body)
		}
	}
	if n := tsCountSos(t, app); n != 0 {
		t.Fatalf("tombstoned create must not create alert, got %d", n)
	}
	select {
	case m := <-sub.Ch:
		t.Fatalf("no SSE expected, got %s", m)
	default:
	}
	// 5 tombstoned creates did not consume the 3/15min SOS limiter.
	for i, cid := range []string{"1111111111111111", "2222222222222222", "3333333333333333"} {
		if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(cid, tsSecret)); r.Code != http.StatusOK {
			t.Fatalf("fresh create #%d = %d: %s", i, r.Code, r.Body.String())
		}
	}

	// A different claim for a tombstoned id is NOT blocked (tombstones are claim-bound).
	rec = tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("b"),
		tsCreateBody(tsCid, "ffffffffffffffffffffffffffffffff"))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"status":"active"`) {
		t.Fatalf("different claim on tombstoned id = %d %s", rec.Code, rec.Body.String())
	}

	// Tombstone persisted with claim hash.
	tomb, err := app.FindFirstRecordByFilter("sos_tombstones", "client_sos_id = {:c}", map[string]any{"c": tsCid})
	if err != nil {
		t.Fatalf("tombstone not persisted: %v", err)
	}
	want, _ := computeSosClaimHashFromSecret(tsSecret)
	if tomb.GetString("claim_hash") != want {
		t.Fatalf("claim hash mismatch")
	}
}

func TestSosResolveWithoutRecordMalformedIs404AndWrongKeyNotTombstoned(t *testing.T) {
	mux, _, app, _ := tsBuild(t)
	cases := []struct{ name, id, body string }{
		{"bad secret", tsCid, `{"status":"resolved","sosClaimSecret":"zz"}`},
		{"missing secret", tsCid, `{"status":"resolved"}`},
		{"bad id", "nothex", fmt.Sprintf(`{"status":"resolved","sosClaimSecret":%q}`, tsSecret)},
		{"non-resolution status", tsCid, fmt.Sprintf(`{"status":"active","sosClaimSecret":%q}`, tsSecret)},
	}
	for _, c := range cases {
		rec := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+c.id, tsTok("a"), c.body)
		if rec.Code != http.StatusNotFound {
			t.Fatalf("%s = %d, want 404 (%s)", c.name, rec.Code, rec.Body.String())
		}
	}
	if recs, _ := app.FindAllRecords("sos_tombstones"); len(recs) != 0 {
		t.Fatalf("malformed requests must not tombstone")
	}
}

func TestSosRelayResolveWithoutRecordTombstonesAndBlocksRelayedCreate(t *testing.T) {
	mux, h, app, _ := tsBuild(t)
	sub, unsub := h.liveHub().Subscribe(45.4, 25.5, true, "t1", "dev-listener")
	defer unsub()
	claimHash, _ := computeSosClaimHashFromSecret(tsSecret)

	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("c"),
		fmt.Sprintf(`{"clientSosId":%q,"sosClaimHash":%q,"status":"cancelled","sosClaimSecret":%q}`, tsCid, claimHash, tsSecret))
	if rec.Code != http.StatusOK {
		t.Fatalf("relay resolve w/o record = %d: %s", rec.Code, rec.Body.String())
	}
	var body map[string]any
	_ = json.Unmarshal(rec.Body.Bytes(), &body)
	if body["status"] != "resolved" || body["tombstoned"] != true {
		t.Fatalf("body %v", body)
	}

	// Another hiker's delayed relayed create.
	rec = tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("d"),
		fmt.Sprintf(`{"clientSosId":%q,"sosClaimHash":%q,"reason":"injury","lat":45.4,"lon":25.5}`, tsCid, claimHash))
	if rec.Code != http.StatusOK {
		t.Fatalf("relayed create = %d: %s", rec.Code, rec.Body.String())
	}
	body = nil
	_ = json.Unmarshal(rec.Body.Bytes(), &body)
	if body["status"] != "resolved" || body["tombstoned"] != true {
		t.Fatalf("relayed create must be tombstoned: %v", body)
	}
	if n := tsCountSos(t, app); n != 0 {
		t.Fatalf("no alert may exist, got %d", n)
	}
	select {
	case m := <-sub.Ch:
		t.Fatalf("no SSE expected, got %s", m)
	default:
	}

	// A different claim hash for the same id is not covered by the tombstone.
	rec = tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("d"),
		fmt.Sprintf(`{"clientSosId":%q,"sosClaimHash":"0000000000000000","reason":"injury","lat":45.4,"lon":25.5}`, tsCid))
	if rec.Code != http.StatusOK || tsCountSos(t, app) != 1 {
		t.Fatalf("different-claim relay must create normally: %d", rec.Code)
	}
}

func TestSosResolveOfExistingRecordAlsoTombstones(t *testing.T) {
	mux, _, app, _ := tsBuild(t)
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret)); r.Code != http.StatusOK {
		t.Fatalf("create = %d", r.Code)
	}
	rec := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"),
		fmt.Sprintf(`{"status":"resolved","sosClaimSecret":%q}`, tsSecret))
	if rec.Code != http.StatusOK {
		t.Fatalf("patch = %d: %s", rec.Code, rec.Body.String())
	}
	if _, err := app.FindFirstRecordByFilter("sos_tombstones", "client_sos_id = {:c}", map[string]any{"c": tsCid}); err != nil {
		t.Fatalf("owner resolve of existing alert must tombstone: %v", err)
	}
}

func TestSosTombstoneExpiresAfter24HoursAndGCPrunes(t *testing.T) {
	mux, h, app, cur := tsBuild(t)
	if r := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"),
		fmt.Sprintf(`{"status":"resolved","sosClaimSecret":%q}`, tsSecret)); r.Code != http.StatusOK {
		t.Fatalf("resolve = %d", r.Code)
	}
	*cur = cur.Add(24*time.Hour + time.Minute)

	if err := RunTrailLiveGC(app, h.liveHub(), *cur); err != nil {
		t.Fatal(err)
	}
	if recs, _ := app.FindAllRecords("sos_tombstones"); len(recs) != 0 {
		t.Fatalf("GC must prune tombstones older than 24h, got %d", len(recs))
	}
	r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret))
	if r.Code != http.StatusOK || !strings.Contains(r.Body.String(), `"status":"active"`) {
		t.Fatalf("after expiry create must be active: %d %s", r.Code, r.Body.String())
	}
}

func TestSosMineListsOwnAlertsWithoutSideEffects(t *testing.T) {
	mux, h, app, cur := tsBuild(t)
	for _, c := range []struct{ cid, tok string }{{tsCid, "a"}, {"1212121212121212", "b"}} {
		if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok(c.tok), tsCreateBody(c.cid, tsSecret)); r.Code != http.StatusOK {
			t.Fatalf("create = %d", r.Code)
		}
	}
	// Autodate uses the wall clock; pin `created` to the handler clock.
	if _, err := app.DB().NewQuery("UPDATE sos_alerts SET created = {:c}").
		Bind(map[string]any{"c": toPBDateTime(*cur).String()}).Execute(); err != nil {
		t.Fatal(err)
	}
	// Resolve own alert A: still listed with status resolved.
	_ = tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"), fmt.Sprintf(`{"status":"resolved","sosClaimSecret":%q}`, tsSecret))

	presenceBefore := h.memoryStore().PresenceCount()
	rec := tsDo(mux, http.MethodGet, "/api/v1/live/sos/mine", tsTok("a"), "")
	if rec.Code != http.StatusOK {
		t.Fatalf("mine = %d: %s", rec.Code, rec.Body.String())
	}
	var out struct {
		Active []map[string]any `json:"active"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
		t.Fatal(err)
	}
	if len(out.Active) != 1 {
		t.Fatalf("want 1 own alert, got %v", out.Active)
	}
	a := out.Active[0]
	if a["clientSosId"] != tsCid || a["status"] != "resolved" || a["id"] == "" || a["createdAt"] == "" {
		t.Fatalf("bad item %v", a)
	}
	if len(a) != 5 || a["lastSeenAt"] == "" {
		t.Fatalf("exactly id/clientSosId/status/createdAt/lastSeenAt expected, got %v", a)
	}
	if h.memoryStore().PresenceCount() != presenceBefore {
		t.Fatal("GET mine must not touch presence")
	}

	// Active alerts are never dropped by time: B (active) is still listed 31h later.
	if _, err := app.DB().NewQuery("UPDATE sos_alerts SET updated = {:c}").
		Bind(map[string]any{"c": toPBDateTime(*cur).String()}).Execute(); err != nil {
		t.Fatal(err)
	}
	*cur = cur.Add(31 * time.Hour)
	rec = tsDo(mux, http.MethodGet, "/api/v1/live/sos/mine", tsTok("b"), "")
	_ = json.Unmarshal(rec.Body.Bytes(), &out)
	if rec.Code != http.StatusOK || len(out.Active) != 1 || out.Active[0]["status"] != "active" {
		t.Fatalf("active alert must stay listed after 31h: %d %s", rec.Code, rec.Body.String())
	}
	// The resolved alert A is dropped once older than 24h.
	rec = tsDo(mux, http.MethodGet, "/api/v1/live/sos/mine", tsTok("a"), "")
	_ = json.Unmarshal(rec.Body.Bytes(), &out)
	if rec.Code != http.StatusOK || len(out.Active) != 0 || !strings.Contains(rec.Body.String(), `"active":[]`) {
		t.Fatalf("expected resolved alert dropped after 24h: %d %s", rec.Code, rec.Body.String())
	}

	// No device token -> 400.
	if r := tsDo(mux, http.MethodGet, "/api/v1/live/sos/mine", "", ""); r.Code != http.StatusBadRequest {
		t.Fatalf("no token = %d", r.Code)
	}
}

func TestSosMineRateLimitedAnd503WhenStoreUnavailable(t *testing.T) {
	mux, _, app, _ := tsBuild(t)
	for i := 0; i < 30; i++ {
		if r := tsDo(mux, http.MethodGet, "/api/v1/live/sos/mine", tsTok("a"), ""); r.Code != http.StatusOK {
			t.Fatalf("mine #%d = %d", i+1, r.Code)
		}
	}
	r := tsDo(mux, http.MethodGet, "/api/v1/live/sos/mine", tsTok("a"), "")
	if r.Code != http.StatusTooManyRequests || r.Header().Get("Retry-After") == "" {
		t.Fatalf("31st = %d", r.Code)
	}

	col, err := app.FindCollectionByNameOrId("sos_alerts")
	if err != nil {
		t.Fatal(err)
	}
	if err := app.Delete(col); err != nil {
		t.Fatal(err)
	}
	r = tsDo(mux, http.MethodGet, "/api/v1/live/sos/mine", tsTok("z"), "")
	if r.Code != http.StatusServiceUnavailable {
		t.Fatalf("broken store must be 503, got %d: %s", r.Code, r.Body.String())
	}
}
