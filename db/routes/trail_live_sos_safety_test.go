package routes

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/core"
)

const tsSecret2 = "ffeeddccbbaa99887766554433221100"

func ssStatus(t *testing.T, app core.App, cid string) string {
	t.Helper()
	rec, err := app.FindFirstRecordByFilter("sos_alerts", "client_sos_id = {:c}", map[string]any{"c": cid})
	if err != nil {
		t.Fatalf("alert %s not found: %v", cid, err)
	}
	return rec.GetString("status")
}

func ssCancelDirect(t *testing.T, app core.App, cid string) {
	t.Helper()
	rec, err := app.FindFirstRecordByFilter("sos_alerts", "client_sos_id = {:c}", map[string]any{"c": cid})
	if err != nil {
		t.Fatal(err)
	}
	rec.Set("status", "cancelled")
	if err := app.Save(rec); err != nil {
		t.Fatal(err)
	}
}

func ssBodyStatus(t *testing.T, raw string) string {
	t.Helper()
	var b struct {
		Status string `json:"status"`
		Sos    struct {
			Status string `json:"status"`
		} `json:"sos"`
	}
	if err := json.Unmarshal([]byte(raw), &b); err != nil {
		t.Fatalf("bad json %s", raw)
	}
	if b.Sos.Status != "" {
		return b.Sos.Status
	}
	return b.Status
}

func TestSosRespondCannotReviveAfterConcurrentCancel(t *testing.T) {
	mux, h, app, _ := tsBuild(t)
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret)); r.Code != http.StatusOK {
		t.Fatalf("create = %d", r.Code)
	}
	// Cancel commits after the handler read the alert as active, before it saves.
	h.sosPreTxHook = func(a core.App) { ssCancelDirect(t, a, tsCid) }
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos/"+tsCid+"/respond", tsTok("r"),
		`{"status":"coming","lat":45.41,"lon":25.51}`)
	h.sosPreTxHook = nil
	if rec.Code != http.StatusOK {
		t.Fatalf("respond = %d: %s", rec.Code, rec.Body.String())
	}
	if got := ssBodyStatus(t, rec.Body.String()); got != "cancelled" {
		t.Fatalf("response status = %q, want cancelled", got)
	}
	if got := ssStatus(t, app, tsCid); got != "cancelled" {
		t.Fatalf("stored status = %q, want cancelled (lost update)", got)
	}
	if rs, _ := app.FindAllRecords("sos_responders"); len(rs) != 0 {
		t.Fatalf("responder update on terminal alert must be ignored, got %d rows", len(rs))
	}
}

func TestSosUpdateCannotReviveOrMoveTerminalAlert(t *testing.T) {
	mux, h, app, _ := tsBuild(t)
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret)); r.Code != http.StatusOK {
		t.Fatalf("create = %d", r.Code)
	}
	// Position update that read "active" while a cancel commits in between.
	h.sosPreTxHook = func(a core.App) { ssCancelDirect(t, a, tsCid) }
	rec := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"),
		fmt.Sprintf(`{"status":"active","lat":46.0,"lon":26.0,"sosClaimSecret":%q}`, tsSecret))
	h.sosPreTxHook = nil
	if rec.Code != http.StatusOK || ssBodyStatus(t, rec.Body.String()) != "cancelled" {
		t.Fatalf("update after cancel = %d %s", rec.Code, rec.Body.String())
	}
	if got := ssStatus(t, app, tsCid); got != "cancelled" {
		t.Fatalf("stored status = %q", got)
	}
	r, _ := app.FindFirstRecordByFilter("sos_alerts", "client_sos_id = {:c}", map[string]any{"c": tsCid})
	if r.GetFloat("lat") != 45.4 {
		t.Fatalf("terminal alert position must not change, lat=%v", r.GetFloat("lat"))
	}
	// Plain resurrect attempt.
	rec = tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"),
		fmt.Sprintf(`{"status":"active","sosClaimSecret":%q}`, tsSecret))
	if rec.Code != http.StatusOK || ssStatus(t, app, tsCid) != "cancelled" {
		t.Fatalf("revive attempt = %d, status %s", rec.Code, ssStatus(t, app, tsCid))
	}
}

func TestSosAttackerTombstoneDoesNotBlockOwner(t *testing.T) {
	mux, _, app, _ := tsBuild(t)
	// Attacker heard the clientSosId over BLE and "resolves" it with their own secret.
	rec := tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("x"),
		fmt.Sprintf(`{"status":"resolved","sosClaimSecret":%q}`, tsSecret2))
	if rec.Code != http.StatusOK {
		t.Fatalf("attacker resolve = %d", rec.Code)
	}
	rec = tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret))
	if rec.Code != http.StatusOK || ssBodyStatus(t, rec.Body.String()) != "active" {
		t.Fatalf("owner create = %d %s", rec.Code, rec.Body.String())
	}
	// Owner can still cancel for real, and the owner tombstone is recorded next to the attacker's.
	rec = tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"),
		fmt.Sprintf(`{"status":"cancelled","sosClaimSecret":%q}`, tsSecret))
	if rec.Code != http.StatusOK || ssStatus(t, app, tsCid) != "cancelled" {
		t.Fatalf("owner cancel = %d (%s)", rec.Code, rec.Body.String())
	}
	// Attacker cannot resolve the real record.
	rec = tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a2"), tsCreateBody("1234123412341234", tsSecret))
	if rec.Code != http.StatusOK {
		t.Fatal(rec.Body.String())
	}
	rec = tsDo(mux, http.MethodPatch, "/api/v1/live/sos/1234123412341234", tsTok("x"),
		fmt.Sprintf(`{"status":"resolved","sosClaimSecret":%q}`, tsSecret2))
	if rec.Code != http.StatusForbidden {
		t.Fatalf("attacker resolve of real record = %d", rec.Code)
	}
}

func TestSosOwnerTombstoneSurvivesAttackerTombstone(t *testing.T) {
	mux, _, app, _ := tsBuild(t)
	tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"),
		fmt.Sprintf(`{"status":"cancelled","sosClaimSecret":%q}`, tsSecret))
	tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("x"),
		fmt.Sprintf(`{"status":"resolved","sosClaimSecret":%q}`, tsSecret2))
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret))
	if rec.Code != http.StatusOK || ssBodyStatus(t, rec.Body.String()) != "resolved" {
		t.Fatalf("owner tombstone must still block owner create: %d %s", rec.Code, rec.Body.String())
	}
	if n := tsCountSos(t, app); n != 0 {
		t.Fatalf("no alert expected, got %d", n)
	}
}

func TestSosRelayResolveWithoutHashDoesNotTombstone(t *testing.T) {
	mux, _, app, _ := tsBuild(t)
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("c"),
		fmt.Sprintf(`{"clientSosId":%q,"status":"cancelled","sosClaimSecret":%q}`, tsCid, tsSecret))
	if rec.Code != http.StatusOK {
		t.Fatalf("relay resolve = %d", rec.Code)
	}
	if recs, _ := app.FindAllRecords("sos_tombstones"); len(recs) != 0 {
		t.Fatalf("no tombstone without sosClaimHash, got %d", len(recs))
	}
}

func TestSosWrongOwnerClockStillCreatesActiveAlert(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	// Owner phone clock 7 h behind: absolute epoch must be ignored for staleness.
	behind := cur.Add(-7 * time.Hour).Unix()
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"),
		fmt.Sprintf(`{"clientSosId":%q,"sosClaimSecret":%q,"reason":"injury","lat":45.4,"lon":25.5,"packetEpochSec":%d}`, tsCid, tsSecret, behind))
	if rec.Code != http.StatusOK || strings.Contains(rec.Body.String(), `"status":"expired"`) {
		t.Fatalf("owner create with wrong clock = %d %s", rec.Code, rec.Body.String())
	}
	if n := tsCountSos(t, app); n != 1 || ssStatus(t, app, tsCid) != "active" {
		t.Fatalf("want one active alert, got %d", n)
	}
}

func TestSosPacketAgeRelayExpiresOnlyAbove24hOwnerNever(t *testing.T) {
	mux, _, app, _ := tsBuild(t)
	claim, _ := computeSosClaimHashFromSecret(tsSecret)
	// Relay held 24 h + 1 s by a mule (mule-clock age) -> expired.
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("c"),
		fmt.Sprintf(`{"clientSosId":%q,"sosClaimHash":%q,"reason":"injury","lat":45.4,"lon":25.5,"packetAgeSec":%d}`, tsCid, claim, 86401))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"status":"expired"`) {
		t.Fatalf("stale relay = %d %s", rec.Code, rec.Body.String())
	}
	if strings.Contains(rec.Body.String(), "pushTargets") {
		t.Fatalf("no push targets expected: %s", rec.Body.String())
	}
	if n := tsCountSos(t, app); n != 0 {
		t.Fatalf("no alert for stale relay, got %d", n)
	}
	// 7 h relay is accepted now (was rejected under the old 6 h rule).
	rec = tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("c"),
		fmt.Sprintf(`{"clientSosId":%q,"sosClaimHash":%q,"reason":"injury","lat":45.4,"lon":25.5,"packetAgeSec":%d}`, tsCid, claim, 7*3600))
	if rec.Code != http.StatusOK || tsCountSos(t, app) != 1 {
		t.Fatalf("7h relay must create: %d %s", rec.Code, rec.Body.String())
	}
}

func TestSosRelayExactly24hAccepted(t *testing.T) {
	mux, _, app, _ := tsBuild(t)
	claim, _ := computeSosClaimHashFromSecret(tsSecret)
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("c"),
		fmt.Sprintf(`{"clientSosId":%q,"sosClaimHash":%q,"reason":"injury","lat":45.4,"lon":25.5,"packetAgeSec":%d}`, tsCid, claim, 86400))
	if rec.Code != http.StatusOK || tsCountSos(t, app) != 1 {
		t.Fatalf("24h relay must create: %d %s", rec.Code, rec.Body.String())
	}
}

func TestSosOwnerCreateIgnoresPacketAge(t *testing.T) {
	mux, _, app, _ := tsBuild(t)
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"),
		fmt.Sprintf(`{"clientSosId":%q,"sosClaimSecret":%q,"reason":"injury","lat":45.4,"lon":25.5,"packetAgeSec":%d}`, tsCid, tsSecret, 5*86400))
	if rec.Code != http.StatusOK || strings.Contains(rec.Body.String(), `"status":"expired"`) {
		t.Fatalf("owner create must never be rejected for age: %d %s", rec.Code, rec.Body.String())
	}
	if n := tsCountSos(t, app); n != 1 || ssStatus(t, app, tsCid) != "active" {
		t.Fatalf("want one active alert, got %d", n)
	}
}

func TestSosRelayWithWrongOriginatorClockButFreshIsAccepted(t *testing.T) {
	mux, _, app, cur := tsBuild(t)
	claim, _ := computeSosClaimHashFromSecret(tsSecret)
	behind := cur.Add(-9 * time.Hour).Unix()
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos/relay", tsTok("c"),
		fmt.Sprintf(`{"clientSosId":%q,"sosClaimHash":%q,"reason":"injury","lat":45.4,"lon":25.5,"packetEpochSec":%d,"packetAgeSec":120}`, tsCid, claim, behind))
	if rec.Code != http.StatusOK || strings.Contains(rec.Body.String(), `"status":"expired"`) || tsCountSos(t, app) != 1 {
		t.Fatalf("fresh relay with wrong originator clock = %d %s", rec.Code, rec.Body.String())
	}
}

func TestSosTombstoneSurvives23hAndExpiresAfter24h(t *testing.T) {
	mux, _, _, cur := tsBuild(t)
	tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"),
		fmt.Sprintf(`{"status":"cancelled","sosClaimSecret":%q}`, tsSecret))
	*cur = cur.Add(23 * time.Hour)
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret))
	if rec.Code != http.StatusOK || ssBodyStatus(t, rec.Body.String()) != "resolved" {
		t.Fatalf("tombstone must hold at 23h: %d %s", rec.Code, rec.Body.String())
	}
	*cur = cur.Add(2 * time.Hour)
	rec = tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret))
	if ssBodyStatus(t, rec.Body.String()) == "resolved" {
		t.Fatalf("tombstone must lapse after 24h: %s", rec.Body.String())
	}
}

func TestSosRespondAlertDeletedBetweenReadsIs404(t *testing.T) {
	mux, h, app, _ := tsBuild(t)
	if r := tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret)); r.Code != http.StatusOK {
		t.Fatalf("create = %d", r.Code)
	}
	h.sosPreTxHook = func(a core.App) {
		r, err := a.FindFirstRecordByFilter("sos_alerts", "client_sos_id = {:c}", map[string]any{"c": tsCid})
		if err != nil {
			t.Fatal(err)
		}
		if err := a.Delete(r); err != nil {
			t.Fatal(err)
		}
	}
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos/"+tsCid+"/respond", tsTok("r"),
		`{"status":"coming","lat":45.41,"lon":25.51}`)
	h.sosPreTxHook = nil
	_ = app
	if rec.Code != http.StatusNotFound {
		t.Fatalf("respond after delete = %d: %s", rec.Code, rec.Body.String())
	}
}

func TestSosCreateVsCancelNeverLeavesActiveAndTombstone(t *testing.T) {
	for i := 0; i < 5; i++ {
		mux, _, app, _ := tsBuild(t)
		var wg sync.WaitGroup
		wg.Add(2)
		go func() {
			defer wg.Done()
			tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("a"), tsCreateBody(tsCid, tsSecret))
		}()
		go func() {
			defer wg.Done()
			tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tsCid, tsTok("a"),
				fmt.Sprintf(`{"status":"cancelled","sosClaimSecret":%q}`, tsSecret))
		}()
		wg.Wait()
		// Finish the cancel if it ran first and the create was suppressed or vice versa.
		tombs, _ := app.FindAllRecords("sos_tombstones")
		recs, _ := app.FindAllRecords("sos_alerts")
		for _, r := range recs {
			if r.GetString("status") == "active" && len(tombs) > 0 {
				t.Fatalf("iteration %d: active alert alongside tombstone", i)
			}
		}
	}
}
