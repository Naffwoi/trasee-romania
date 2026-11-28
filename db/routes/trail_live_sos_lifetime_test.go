package routes

import (
	"encoding/json"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/core"
)

func slFind(t *testing.T, app core.App, cid string) *core.Record {
	t.Helper()
	rec, err := app.FindFirstRecordByFilter("sos_alerts", "client_sos_id = {:c}", map[string]any{"c": cid})
	if err != nil {
		t.Fatal(err)
	}
	return rec
}

func slLastSeen(t *testing.T, app core.App, cid string) time.Time {
	return slFind(t, app, cid).GetDateTime("last_seen_at").Time().UTC()
}

func slCreate(t *testing.T, mux http.Handler) {
	t.Helper()
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret)); r.Code != http.StatusOK {
		t.Fatalf("create = %d: %s", r.Code, r.Body.String())
	}
}

func slRelayBody(claim string, epoch int64, extra string) string {
	return fmt.Sprintf(`{"clientSosId":%q,"sosClaimHash":%q,"reason":"injury","lat":45.4,"lon":25.5,"packetEpochSec":%d%s}`,
		tsCid, claim, epoch, extra)
}

func slNearby(t *testing.T, mux http.Handler) []map[string]any {
	t.Helper()
	r := tsDo(mux, http.MethodGet, "/api/v1/live/trail/t1/summary?lat=45.4&lon=25.5", tsTok("z"), "")
	if r.Code != http.StatusOK {
		t.Fatalf("summary = %d: %s", r.Code, r.Body.String())
	}
	var out struct {
		Sos []map[string]any `json:"sosAlerts"`
	}
	if err := json.Unmarshal(r.Body.Bytes(), &out); err != nil {
		t.Fatal(err)
	}
	return out.Sos
}

func TestSosActiveNeverAutoExpiresByGC(t *testing.T) {
	mux, h, app, cur := tsBuild(t)
	slCreate(t, mux)
	*cur = cur.Add(30 * 24 * time.Hour)
	if err := RunTrailLiveGC(app, h.liveHub(), *cur); err != nil {
		t.Fatal(err)
	}
	if got := ssStatus(t, app, tsCid); got != "active" {
		t.Fatalf("status = %q, want active", got)
	}
	got := slNearby(t, mux)
	if len(got) != 1 || got[0]["status"] != "active" {
		t.Fatalf("active alert must still be listed nearby after 30 days, got %v", got)
	}
}

func TestSosActiveStaysActiveEvenWithPastExpiresAtInDB(t *testing.T) {
	mux, h, app, cur := tsBuild(t)
	slCreate(t, mux)
	rec := slFind(t, app, tsCid)
	rec.Set("expires_at", toPBDateTime(cur.Add(-48*time.Hour)))
	if err := app.Save(rec); err != nil {
		t.Fatal(err)
	}
	h.memoryStore().UpsertSos(recordToCachedSos(rec))
	if err := RunTrailLiveGC(app, h.liveHub(), *cur); err != nil {
		t.Fatal(err)
	}
	if got := ssStatus(t, app, tsCid); got != "active" {
		t.Fatalf("status = %q, want active", got)
	}
	if got := slNearby(t, mux); len(got) != 1 {
		t.Fatalf("legacy past expires_at must not hide an active alert, got %v", got)
	}
}

func TestSosMineKeepsOldActiveAndReportsLastSeen(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	slCreate(t, mux)
	created := *cur
	*cur = cur.Add(10 * 24 * time.Hour)
	if _, err := app.DB().NewQuery("UPDATE sos_alerts SET created = {:c}, updated = {:c}, expires_at = {:c}").
		Bind(map[string]any{"c": toPBDateTime(created).String()}).Execute(); err != nil {
		t.Fatal(err)
	}
	rec := tsDo(mux, http.MethodGet, "/api/v1/live/sos/mine", tsTok("a"), "")
	var out struct {
		Active []map[string]any `json:"active"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil || rec.Code != http.StatusOK {
		t.Fatalf("mine = %d %s", rec.Code, rec.Body.String())
	}
	if len(out.Active) != 1 || out.Active[0]["status"] != "active" {
		t.Fatalf("10-day-old active alert must be listed as active, got %v", out.Active)
	}
	if out.Active[0]["lastSeenAt"] != created.Format(time.RFC3339) {
		t.Fatalf("lastSeenAt = %v, want %s", out.Active[0]["lastSeenAt"], created.Format(time.RFC3339))
	}
}

func TestSosLastSeenSetOnCreateAndInDto(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret))
	if r.Code != http.StatusOK {
		t.Fatal(r.Body.String())
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(*cur) {
		t.Fatalf("last_seen_at = %v, want %v", got, *cur)
	}
	var body struct {
		Sos map[string]any `json:"sos"`
	}
	_ = json.Unmarshal(r.Body.Bytes(), &body)
	if body.Sos["lastSeenAt"] != cur.Format(time.RFC3339) {
		t.Fatalf("create dto lastSeenAt = %v", body.Sos["lastSeenAt"])
	}
	if got := slNearby(t, mux); len(got) != 1 || got[0]["lastSeenAt"] != cur.Format(time.RFC3339) {
		t.Fatalf("nearby lastSeenAt = %v", got)
	}
}

func TestSosOwnerPositionPatchRefreshesLastSeen(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	slCreate(t, mux)
	*cur = cur.Add(5 * time.Hour)
	r := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"), `{"lat":45.41,"lon":25.51}`)
	if r.Code != http.StatusOK {
		t.Fatalf("patch = %d: %s", r.Code, r.Body.String())
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(*cur) {
		t.Fatalf("last_seen_at = %v, want %v", got, *cur)
	}
	var body struct {
		Sos map[string]any `json:"sos"`
	}
	_ = json.Unmarshal(r.Body.Bytes(), &body)
	if body.Sos["lastSeenAt"] != cur.Format(time.RFC3339) {
		t.Fatalf("patch dto lastSeenAt = %v", body.Sos["lastSeenAt"])
	}
}

func TestSosOwnerClaimPatchRefreshesLastSeen(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	slCreate(t, mux)
	*cur = cur.Add(5 * time.Hour)
	body := fmt.Sprintf(`{"sosClaimSecret":%q}`, tsSecret)
	if r := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("b"), body); r.Code != http.StatusOK {
		t.Fatalf("patch = %d", r.Code)
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(*cur) {
		t.Fatalf("last_seen_at = %v, want %v", got, *cur)
	}
}

func TestSosResponderDoesNotRefreshLastSeen(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	slCreate(t, mux)
	created := *cur
	*cur = cur.Add(2 * time.Hour)
	r := tsDo(mux, http.MethodPost, "/api/v1/live/sos/"+tsCid+"/respond", tsTok("r"), `{"status":"coming","lat":45.41,"lon":25.51}`)
	if r.Code != http.StatusOK {
		t.Fatalf("respond = %d: %s", r.Code, r.Body.String())
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(created) {
		t.Fatalf("responder must not refresh last_seen_at: %v", got)
	}
	var body struct {
		Sos map[string]any `json:"sos"`
	}
	_ = json.Unmarshal(r.Body.Bytes(), &body)
	if body.Sos["lastSeenAt"] != created.Format(time.RFC3339) {
		t.Fatalf("respond dto lastSeenAt = %v", body.Sos["lastSeenAt"])
	}
}

func TestSosRelayNewerStampRefreshesLastSeenOldStampDoesNot(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	slCreate(t, mux)
	claim := slFind(t, app, tsCid).GetString("sos_claim_hash")
	created := *cur
	*cur = cur.Add(5 * time.Hour)
	// Older stamp than the stored one: no refresh.
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("m"), slRelayBody(claim, created.Unix()-100, "")); r.Code != http.StatusOK {
		t.Fatalf("relay = %d", r.Code)
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(created) {
		t.Fatalf("old stamp refreshed last_seen_at: %v", got)
	}
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("m"), slRelayBody(claim, cur.Unix(), "")); r.Code != http.StatusOK {
		t.Fatalf("relay = %d", r.Code)
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(*cur) {
		t.Fatalf("last_seen_at = %v, want %v", got, *cur)
	}
}

func TestSosRelayCreateSetsLastSeen(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	claim, _ := computeSosClaimHashFromSecret(tsSecret)
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("m"), slRelayBody(claim, cur.Unix(), "")); r.Code != http.StatusOK {
		t.Fatalf("relay = %d: %s", r.Code, r.Body.String())
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(*cur) {
		t.Fatalf("last_seen_at = %v, want %v", got, *cur)
	}
}

func TestSosLegacyExpiredStaysReadableAndOnlyOwnerReactivates(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	slCreate(t, mux)
	rec := slFind(t, app, tsCid)
	claim := rec.GetString("sos_claim_hash")
	rec.Set("status", "expired")
	if err := app.Save(rec); err != nil {
		t.Fatal(err)
	}
	*cur = cur.Add(7 * time.Hour)

	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("m"), slRelayBody(claim, cur.Unix(), "")); r.Code != http.StatusOK {
		t.Fatalf("relay = %d", r.Code)
	}
	if got := ssStatus(t, app, tsCid); got != "expired" {
		t.Fatalf("relay revived: %q", got)
	}
	_ = tsDo(mux, http.MethodPost, "/api/v1/live/sos/"+tsCid+"/respond", tsTok("r"), `{"status":"coming","lat":45.41,"lon":25.51}`)
	if got := ssStatus(t, app, tsCid); got != "expired" {
		t.Fatalf("responder revived: %q", got)
	}
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret)); r.Code != http.StatusOK {
		t.Fatalf("owner reclaim = %d: %s", r.Code, r.Body.String())
	}
	if got := ssStatus(t, app, tsCid); got != "active" {
		t.Fatalf("status = %q, want active", got)
	}
	if got := slLastSeen(t, app, tsCid); !got.Equal(*cur) {
		t.Fatalf("reactivation last_seen_at = %v, want %v", got, *cur)
	}
}

func TestSosOwnerResolveStillWorksLongAfterCreate(t *testing.T) {
	mux, h, app, cur := tsBuild(t)
	slCreate(t, mux)
	*cur = cur.Add(3 * 24 * time.Hour)
	if err := RunTrailLiveGC(app, h.liveHub(), *cur); err != nil {
		t.Fatal(err)
	}
	body := fmt.Sprintf(`{"status":"resolved","sosClaimSecret":%q}`, tsSecret)
	if r := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"), body); r.Code != http.StatusOK {
		t.Fatalf("resolve = %d", r.Code)
	}
	if got := ssStatus(t, app, tsCid); got != "resolved" {
		t.Fatalf("status = %q, want resolved", got)
	}
}
