package routes

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/router"

	"pocketbase/services/live"
)

const testLiveSecret = "test-live-proxy-secret-32-chars!!"

type liveCallOptions struct {
	method     string
	target     string
	body       string
	secret     string
	deviceHash string
	actorID    string
	pathValues map[string]string
}

func invokeLiveHandler(
	t *testing.T,
	app core.App,
	fn func(*core.RequestEvent) error,
	opts liveCallOptions,
) (int, []byte) {
	t.Helper()

	var bodyReader *strings.Reader
	if opts.body != "" {
		bodyReader = strings.NewReader(opts.body)
	} else {
		bodyReader = strings.NewReader("")
	}

	req := httptest.NewRequest(opts.method, opts.target, bodyReader)
	if opts.body != "" {
		req.Header.Set("Content-Type", "application/json")
	}
	if opts.secret != "" {
		req.Header.Set("X-Internal-Secret", opts.secret)
	}
	if opts.deviceHash != "" {
		req.Header.Set("X-Device-Hash", opts.deviceHash)
	}
	if opts.actorID != "" {
		req.Header.Set("X-Actor-Id", opts.actorID)
	}
	for k, v := range opts.pathValues {
		req.SetPathValue(k, v)
	}

	rec := httptest.NewRecorder()
	ev := &core.RequestEvent{App: app}
	ev.Request = req
	ev.Response = rec

	if err := fn(ev); err != nil {
		var apiErr *router.ApiError
		if errors.As(err, &apiErr) {
			raw, _ := json.Marshal(map[string]any{"message": apiErr.Message})
			return apiErr.Status, raw
		}
		t.Fatalf("unexpected non-API error from handler %s %s: %v", opts.method, opts.target, err)
	}

	return rec.Code, rec.Body.Bytes()
}

func TestTrailLiveInternalSecretProtectionAndCollectionRules(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	// Verify all 5 live collections exist and have strictly null API rules,
	// and legacy dead trail_presence has been dropped.
	expectedCollections := []string{
		"trail_reports",
		"trail_report_votes",
		"sos_alerts",
		"sos_responders",
		"push_subscriptions",
	}
	if _, err := app.FindCollectionByNameOrId("trail_presence"); err == nil {
		t.Fatal("legacy collection trail_presence must be dropped from migrated schema")
	}
	for _, name := range expectedCollections {
		col, err := app.FindCollectionByNameOrId(name)
		if err != nil {
			t.Fatalf("collection %q missing from migrated schema: %v", name, err)
		}
		if col.ListRule != nil || col.ViewRule != nil || col.CreateRule != nil || col.UpdateRule != nil || col.DeleteRule != nil {
			t.Fatalf("collection %q must have all API rules nil, got list=%v view=%v create=%v update=%v delete=%v",
				name, col.ListRule, col.ViewRule, col.CreateRule, col.UpdateRule, col.DeleteRule)
		}
	}

	handler := NewTrailLiveHandler(live.NewTrailLiveHub())

	// Missing X-Internal-Secret -> 401
	status, _ := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-1","lat":45.4,"lon":25.5}`,
		deviceHash: "dev-1",
	})
	if status != http.StatusUnauthorized {
		t.Fatalf("missing secret status = %d, want 401", status)
	}

	// Wrong X-Internal-Secret -> 401
	status, _ = invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-1","lat":45.4,"lon":25.5}`,
		secret:     "wrong-secret",
		deviceHash: "dev-1",
	})
	if status != http.StatusUnauthorized {
		t.Fatalf("wrong secret status = %d, want 401", status)
	}

	// Missing X-Device-Hash on mutating endpoint -> 400
	status, _ = invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method: http.MethodPost,
		target: "/live/heartbeat",
		body:   `{"trailId":"trail-1","lat":45.4,"lon":25.5}`,
		secret: testLiveSecret,
	})
	if status != http.StatusBadRequest {
		t.Fatalf("missing X-Device-Hash status = %d, want 400", status)
	}
}

func TestTrailLivePresenceCountingPrivacyAndGC(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)

	curTime := time.Date(2026, 11, 17, 12, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return curTime }

	// Active devices:
	// - hiker-a: physically in Bucegi area on trail-bucegi
	// - hiker-b: physically in Bucegi area on trail-bucegi
	// - map-roamer: has app open on general map (trailId="") with location on in Bucegi area (~600 m away)
	// - desktop-far: clicked Start on trail-bucegi from 306 km away (Iași/home) -> must NOT count as in area!
	// - hiker-d: physically in Piatra Craiului (~28 km away)
	for _, h := range []struct {
		device string
		body   string
	}{
		{"hiker-a", `{"trailId":"trail-bucegi","lat":45.408123,"lon":25.541987,"ele":2025,"inNavigation":true}`},
		{"hiker-b", `{"trailId":"trail-bucegi","lat":45.412345,"lon":25.545678,"ele":2110,"inNavigation":true}`},
		{"map-roamer", `{"trailId":"","lat":45.410500,"lon":25.543500,"ele":2050,"inNavigation":false}`},
		{"desktop-far", `{"trailId":"trail-bucegi","lat":47.158455,"lon":27.601442,"ele":120,"inNavigation":true}`},
		{"hiker-d", `{"trailId":"trail-craiului","lat":45.529999,"lon":25.221111,"ele":1800,"inNavigation":true}`},
	} {
		status, raw := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/heartbeat",
			body:       h.body,
			secret:     testLiveSecret,
			deviceHash: h.device,
		})
		if status != http.StatusOK {
			t.Fatalf("heartbeat(%s) status = %d, body = %s", h.device, status, raw)
		}
	}

	// 1. Distant desktop user (306 km away) who pressed Start sees 0 if looking around their own coords,
	// or if trail coords are checked via summary, desktop-far is NEVER counted in Bucegi!
	status, sumFarCheck := invokeLiveHandler(t, app, handler.TrailSummary, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/trail/trail-bucegi/summary?lat=45.4085&lon=25.5420",
		secret:     testLiveSecret,
		deviceHash: "desktop-far",
		pathValues: map[string]string{"id": "trail-bucegi"},
	})
	if status != http.StatusOK {
		t.Fatalf("summary status = %d, body = %s", status, sumFarCheck)
	}
	var sumResp struct {
		ActiveHikers30m int `json:"activeHikers30m"`
	}
	if err := json.Unmarshal(sumFarCheck, &sumResp); err != nil {
		t.Fatalf("unmarshal summary: %v", err)
	}
	// In Bucegi zone (<= 2 km of 45.4085, 25.5420): hiker-a, hiker-b, and map-roamer = 3 (desktop-far & hiker-d excluded!)
	if sumResp.ActiveHikers30m != 3 {
		t.Fatalf("summary activeHikers30m for Bucegi = %d, want 3 (hiker-a + hiker-b + map-roamer, excluding desktop-far)", sumResp.ActiveHikers30m)
	}

	// 2. Repeat heartbeat from hiker-a: excludes caller's own device ("hiker-a"), so sees 2 OTHER active people (hiker-b + map-roamer)!
	status, hbRaw := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-bucegi","lat":45.408555,"lon":25.542222,"ele":2030,"inNavigation":true}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-a",
	})
	if status != http.StatusOK {
		t.Fatalf("repeat heartbeat status = %d", status)
	}

	// Privacy assertion: raw hiker coordinates must NEVER appear in heartbeat or summary responses!
	for _, secretCoord := range []string{"45.408123", "45.408555", "45.412345", "25.545678", "45.410500"} {
		if strings.Contains(string(hbRaw), secretCoord) {
			t.Fatalf("PRIVACY VIOLATION: heartbeat response leaked presence coordinate %s: %s", secretCoord, hbRaw)
		}
	}

	var hbResp struct {
		ActiveHikers30m int              `json:"activeHikers30m"`
		Reports         []TrailReportDto `json:"reports"`
		SosAlerts       []SosAlertDto    `json:"sosAlerts"`
	}
	if err := json.Unmarshal(hbRaw, &hbResp); err != nil {
		t.Fatalf("unmarshal heartbeat: %v", err)
	}
	if hbResp.ActiveHikers30m != 2 {
		t.Fatalf("activeHikers30m for hiker-a (excluding self) = %d, want 2", hbResp.ActiveHikers30m)
	}

	// 3. Explicit DELETE /live/heartbeat when map-roamer closes the app removes them immediately!
	status, _ = invokeLiveHandler(t, app, handler.ClearHeartbeat, liveCallOptions{
		method:     http.MethodDelete,
		target:     "/live/heartbeat",
		secret:     testLiveSecret,
		deviceHash: "map-roamer",
	})
	if status != http.StatusOK {
		t.Fatalf("DELETE /live/heartbeat status = %d, want 200", status)
	}

	status, hbAfterLeave := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-bucegi","lat":45.408555,"lon":25.542222,"ele":2030,"inNavigation":true}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-a",
	})
	if status != http.StatusOK {
		t.Fatalf("heartbeat after leave status = %d", status)
	}
	if err := json.Unmarshal(hbAfterLeave, &hbResp); err != nil {
		t.Fatal(err)
	}
	if hbResp.ActiveHikers30m != 1 {
		t.Fatalf("activeHikers30m after map-roamer closed app = %d, want 1 (only hiker-b)", hbResp.ActiveHikers30m)
	}

	// 4. Advance clock by 3 minutes (> 2 min live window): hiker-b stops sending heartbeats, hiker-a refreshes -> 0 others!
	curTime = curTime.Add(3 * time.Minute)
	status, hbAfter3m := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-bucegi","lat":45.409000,"lon":25.543000}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-a",
	})
	if status != http.StatusOK {
		t.Fatalf("heartbeat after 3m status = %d", status)
	}
	if err := json.Unmarshal(hbAfter3m, &hbResp); err != nil {
		t.Fatal(err)
	}
	if hbResp.ActiveHikers30m != 0 {
		t.Fatalf("activeHikers30m after 3m (no other active users) = %d, want 0", hbResp.ActiveHikers30m)
	}

	// 5. Advance clock past 30m GC retention: stale presence rows are purged, leaving only refreshed hiker-a.
	curTime = curTime.Add(28 * time.Minute)
	_, _ = invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-bucegi","lat":45.409000,"lon":25.543000}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-a",
	})
	if err := RunTrailLiveGC(app, hub, curTime); err != nil {
		t.Fatalf("RunTrailLiveGC: %v", err)
	}
	if gotRam := handler.memoryStore().PresenceCount(); gotRam != 1 {
		t.Fatalf("remaining RAM presence entries after GC = %d, want 1", gotRam)
	}
}

func TestTrailLiveStateHashDeltaAndStationaryWindow(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	curTime := time.Date(2026, 11, 18, 11, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return curTime }

	// Stationary hiker at cabana sends stationary:true heartbeat.
	st, _ := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-bucegi","lat":45.4100,"lon":25.5400,"inNavigation":true,"stationary":true}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-cabana",
	})
	if st != http.StatusOK {
		t.Fatalf("cabana heartbeat status = %d", st)
	}

	// Create one report so stateHash covers non-empty state.
	st, _ = invokeLiveHandler(t, app, handler.CreateReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports",
		body:       `{"trailId":"trail-bucegi","category":"spring","note":"Izvor","lat":45.4102,"lon":25.5402}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-cabana",
	})
	if st != http.StatusOK {
		t.Fatalf("create report status = %d", st)
	}

	// Advance 8m30s (>2m moving window, <10m stationary window): hiker-a queries without stateHash -> gets full payload + stateHash.
	curTime = curTime.Add(8*time.Minute + 30*time.Second)
	st, fullRaw := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-bucegi","lat":45.4105,"lon":25.5405}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-a",
	})
	if st != http.StatusOK {
		t.Fatalf("full heartbeat status = %d: %s", st, fullRaw)
	}
	var fullResp struct {
		ActiveHikers30m int              `json:"activeHikers30m"`
		StateHash       string           `json:"stateHash"`
		Unchanged       bool             `json:"unchanged"`
		Reports         []TrailReportDto `json:"reports"`
	}
	if err := json.Unmarshal(fullRaw, &fullResp); err != nil {
		t.Fatal(err)
	}
	if fullResp.ActiveHikers30m != 1 || len(fullResp.StateHash) != 16 || fullResp.Unchanged || len(fullResp.Reports) != 1 {
		t.Fatalf("unexpected initial full heartbeat response: %+v", fullResp)
	}

	// Repeat heartbeat with matching stateHash -> compact delta response (unchanged: true, omitted reports/sosAlerts).
	st, deltaRaw := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-bucegi","lat":45.4106,"lon":25.5406,"stateHash":"` + fullResp.StateHash + `"}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-a",
	})
	if st != http.StatusOK {
		t.Fatalf("delta heartbeat status = %d: %s", st, deltaRaw)
	}
	var deltaMap map[string]any
	if err := json.Unmarshal(deltaRaw, &deltaMap); err != nil {
		t.Fatal(err)
	}
	if deltaMap["unchanged"] != true {
		t.Fatalf("expected unchanged:true on matching stateHash, got %s", deltaRaw)
	}
	if _, hasReports := deltaMap["reports"]; hasReports {
		t.Fatalf("expected reports array omitted on unchanged delta response, got %s", deltaRaw)
	}
}

func TestTrailLivePermanentLandmarksVsTemporaryHazards(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)

	t0 := time.Date(2026, 11, 17, 9, 0, 0, 0, time.UTC)
	curTime := t0
	handler.Now = func() time.Time { return curTime }

	// 1. Create permanent `spring` landmark (also testing HTML tag stripping on note).
	status, springRaw := invokeLiveHandler(t, app, handler.CreateReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports",
		body:       `{"trailId":"trail-bucegi","category":"spring","note":"<script>evil()</script>Izvor cu apă rece","lat":45.4100,"lon":25.5400,"ele":1950,"alongTrackM":840}`,
		secret:     testLiveSecret,
		deviceHash: "author-spring",
	})
	if status != http.StatusOK {
		t.Fatalf("create spring status = %d, body = %s", status, springRaw)
	}
	if !strings.Contains(string(springRaw), `"expiresAt":null`) {
		t.Fatalf("permanent spring must serialize expiresAt:null, got %s", springRaw)
	}

	var springWrap struct {
		Report TrailReportDto `json:"report"`
	}
	if err := json.Unmarshal(springRaw, &springWrap); err != nil {
		t.Fatal(err)
	}
	spring := springWrap.Report
	if !spring.IsPermanent || spring.Kind != "landmark_permanent" || spring.ExpiresAt != nil {
		t.Fatalf("unexpected permanent spring fields: %+v", spring)
	}
	if strings.Contains(spring.Note, "<script>") || spring.Note != "Izvor cu apă rece" {
		t.Fatalf("HTML sanitization failed on note: %q", spring.Note)
	}

	// Seasonal toggle: seasonal_dry -> dry_or_closed, seasonal_ok -> active, never sets expiresAt!
	curTime = t0.Add(20 * time.Minute)
	status, dryRaw := invokeLiveHandler(t, app, handler.VoteReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports/" + spring.ID + "/vote",
		body:       `{"vote":"seasonal_dry"}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-2",
		pathValues: map[string]string{"id": spring.ID},
	})
	if status != http.StatusOK {
		t.Fatalf("seasonal_dry status = %d: %s", status, dryRaw)
	}
	_ = json.Unmarshal(dryRaw, &springWrap)
	if springWrap.Report.ConditionStatus != "dry_or_closed" || springWrap.Report.ExpiresAt != nil {
		t.Fatalf("expected dry_or_closed with nil expiresAt, got %+v", springWrap.Report)
	}

	curTime = t0.Add(40 * time.Minute)
	status, okRaw := invokeLiveHandler(t, app, handler.VoteReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports/" + spring.ID + "/vote",
		body:       `{"vote":"seasonal_ok"}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-3",
		pathValues: map[string]string{"id": spring.ID},
	})
	if status != http.StatusOK {
		t.Fatalf("seasonal_ok status = %d: %s", status, okRaw)
	}
	_ = json.Unmarshal(okRaw, &springWrap)
	if springWrap.Report.ConditionStatus != "active" || springWrap.Report.ExpiresAt != nil {
		t.Fatalf("expected active with nil expiresAt, got %+v", springWrap.Report)
	}

	// 2. Create temporary `bear` hazard (3h TTL).
	curTime = t0
	status, bearRaw := invokeLiveHandler(t, app, handler.CreateReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports",
		body:       `{"trailId":"trail-bucegi","category":"bear","note":"Urs văzut lângă potecă","lat":45.4200,"lon":25.5500,"ele":2010,"alongTrackM":2150}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-1",
	})
	if status != http.StatusOK {
		t.Fatalf("create bear status = %d: %s", status, bearRaw)
	}
	var bearWrap struct {
		Report TrailReportDto `json:"report"`
	}
	_ = json.Unmarshal(bearRaw, &bearWrap)
	bear := bearWrap.Report
	if bear.IsPermanent || bear.Kind != "hazard" || bear.ExpiresAt == nil {
		t.Fatalf("unexpected temporary bear fields: %+v", bear)
	}
	initialExp, err := time.Parse(time.RFC3339, *bear.ExpiresAt)
	if err != nil {
		t.Fatalf("parse bear expiresAt: %v", err)
	}
	wantInitialExp := t0.Add(3 * time.Hour)
	if !initialExp.Equal(wantInitialExp) {
		t.Fatalf("initial bear expiresAt = %v, want %v", initialExp, wantInitialExp)
	}

	// Deduplication within 40m (~12m offset) at t0 + 1h acts as a `confirm` vote and extends expiresAt to t0 + 4h!
	curTime = t0.Add(1 * time.Hour)
	status, dedupRaw := invokeLiveHandler(t, app, handler.CreateReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports",
		body:       `{"trailId":"trail-bucegi","category":"bear","lat":45.4201,"lon":25.5500}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-2",
	})
	if status != http.StatusOK {
		t.Fatalf("dedup bear status = %d", status)
	}
	_ = json.Unmarshal(dedupRaw, &bearWrap)
	if bearWrap.Report.ID != bear.ID || bearWrap.Report.ConfirmCount != 2 {
		t.Fatalf("expected deduplicated report %s with confirmCount=2, got %+v", bear.ID, bearWrap.Report)
	}
	dedupExp, _ := time.Parse(time.RFC3339, *bearWrap.Report.ExpiresAt)
	if !dedupExp.Equal(t0.Add(4 * time.Hour)) {
		t.Fatalf("dedup extended expiresAt = %v, want %v", dedupExp, t0.Add(4*time.Hour))
	}

	// Explicit `confirm` vote at t0 + 2h extends expiresAt to t0 + 5h!
	curTime = t0.Add(2 * time.Hour)
	status, confRaw := invokeLiveHandler(t, app, handler.VoteReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports/" + bear.ID + "/vote",
		body:       `{"vote":"confirm"}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-3",
		pathValues: map[string]string{"id": bear.ID},
	})
	if status != http.StatusOK {
		t.Fatalf("confirm vote status = %d", status)
	}
	_ = json.Unmarshal(confRaw, &bearWrap)
	confExp, _ := time.Parse(time.RFC3339, *bearWrap.Report.ExpiresAt)
	if !confExp.Equal(t0.Add(5*time.Hour)) || bearWrap.Report.ConfirmCount != 3 {
		t.Fatalf("confirm vote result = %+v (exp=%v, want %v)", bearWrap.Report, confExp, t0.Add(5*time.Hour))
	}

	// 3 `dismiss` votes resolve a temporary hazard!
	for i, voter := range []string{"dismisser-1", "dismisser-2", "dismisser-3"} {
		status, disRaw := invokeLiveHandler(t, app, handler.VoteReport, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/reports/" + bear.ID + "/vote",
			body:       `{"vote":"dismiss"}`,
			secret:     testLiveSecret,
			deviceHash: voter,
			pathValues: map[string]string{"id": bear.ID},
		})
		if status != http.StatusOK {
			t.Fatalf("dismiss #%d status = %d", i+1, status)
		}
		_ = json.Unmarshal(disRaw, &bearWrap)
	}
	if bearWrap.Report.DismissCount != 3 || bearWrap.Report.ConditionStatus != "resolved" {
		t.Fatalf("expected 3 dismiss votes to resolve bear report, got %+v", bearWrap.Report)
	}

	// Create another temporary `deer` (3h TTL) to verify Cron GC expiration while permanent `spring` survives!
	curTime = t0.Add(2 * time.Hour)
	_, deerRaw := invokeLiveHandler(t, app, handler.CreateReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports",
		body:       `{"trailId":"trail-bucegi","category":"deer","lat":45.4250,"lon":25.5550}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-deer",
	})
	var deerWrap struct {
		Report TrailReportDto `json:"report"`
	}
	_ = json.Unmarshal(deerRaw, &deerWrap)

	// Advance past deer expiry (t0 + 6h > t0 + 5h) and run Cron GC:
	// deer must become `resolved`, while permanent `spring` survives active!
	curTime = t0.Add(6 * time.Hour)
	if err := RunTrailLiveGC(app, hub, curTime); err != nil {
		t.Fatalf("RunTrailLiveGC: %v", err)
	}

	deerRec, err := app.FindRecordById("trail_reports", deerWrap.Report.ID)
	if err != nil {
		t.Fatal(err)
	}
	if deerRec.GetString("condition_status") != "resolved" {
		t.Fatalf("expired deer status = %q, want resolved", deerRec.GetString("condition_status"))
	}

	springRec, err := app.FindRecordById("trail_reports", spring.ID)
	if err != nil {
		t.Fatal(err)
	}
	if springRec.GetString("condition_status") != "active" {
		t.Fatalf("permanent spring must survive GC untouched, got status=%q", springRec.GetString("condition_status"))
	}
}

func TestTrailLiveSosPushTargetsRespondersAndSSE(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)

	curTime := time.Date(2026, 11, 17, 14, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return curTime }

	// SOS center: Omu Peak area (45.4450, 25.4560)
	// Near subscriber (~1.1 km south): (45.4350, 25.4560)
	// Presence-updated subscriber: initially subscribed in Bucharest (44.4268, 26.1025, ~125 km away),
	//   then walked within ~2.2 km (45.4250, 25.4560) via heartbeat!
	// Far subscriber (~125 km away in Bucharest, different trail): (44.4268, 26.1025)

	for _, sub := range []struct {
		dev  string
		body string
	}{
		{"dev-victim", `{"endpoint":"https://fcm.googleapis.com/fcm/send/victim","p256dh":"k-victim","auth":"a-victim","lat":45.4450,"lon":25.4560,"trailId":"trail-omu"}`},
		{"dev-near", `{"endpoint":"https://fcm.googleapis.com/fcm/send/near","p256dh":"k-near","auth":"a-near","lat":45.4350,"lon":25.4560,"trailId":"trail-other"}`},
		{"dev-presence", `{"endpoint":"https://fcm.googleapis.com/fcm/send/presence","p256dh":"k-pres","auth":"a-pres","lat":44.4268,"lon":26.1025,"trailId":"trail-bucharest"}`},
		{"dev-far", `{"endpoint":"https://fcm.googleapis.com/fcm/send/far","p256dh":"k-far","auth":"a-far","lat":44.4268,"lon":26.1025,"trailId":"trail-bucharest"}`},
	} {
		st, raw := invokeLiveHandler(t, app, handler.PushSubscribe, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/push/subscribe",
			body:       sub.body,
			secret:     testLiveSecret,
			deviceHash: sub.dev,
		})
		if st != http.StatusOK {
			t.Fatalf("push subscribe(%s) status = %d: %s", sub.dev, st, raw)
		}
	}

	// dev-presence sends a trail presence heartbeat 2.2 km from Omu Peak.
	st, _ := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-omu","lat":45.4250,"lon":25.4560,"ele":2300,"inNavigation":true}`,
		secret:     testLiveSecret,
		deviceHash: "dev-presence",
	})
	if st != http.StatusOK {
		t.Fatalf("dev-presence heartbeat status = %d", st)
	}

	// Connect SSE subscribers: victim, near hiker (~1.1 km), and far hiker (~125 km).
	subVictim, unsubVictim := hub.Subscribe(45.4450, 25.4560, true, "trail-omu", "dev-victim")
	defer unsubVictim()
	subNear, unsubNear := hub.Subscribe(45.4350, 25.4560, true, "trail-other", "dev-near")
	defer unsubNear()
	subFar, unsubFar := hub.Subscribe(44.4268, 26.1025, true, "trail-bucharest", "dev-far")
	defer unsubFar()

	// Trigger SOS from dev-victim!
	st, sosRaw := invokeLiveHandler(t, app, handler.CreateSos, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/sos",
		body:       `{"trailId":"trail-omu","reason":"injury","message":"Entorsă la gleznă sub Vârful Omu","requesterName":"Andrei","lat":45.4450,"lon":25.4560,"ele":2480}`,
		secret:     testLiveSecret,
		deviceHash: "dev-victim",
	})
	if st != http.StatusOK {
		t.Fatalf("CreateSos status = %d: %s", st, sosRaw)
	}

	var createSosResp struct {
		Sos         SosAlertDto     `json:"sos"`
		PushTargets []PushTargetDto `json:"pushTargets"`
	}
	if err := json.Unmarshal(sosRaw, &createSosResp); err != nil {
		t.Fatal(err)
	}
	if !createSosResp.Sos.IsMine || createSosResp.Sos.Status != "active" || createSosResp.Sos.ResponderCount != 0 {
		t.Fatalf("unexpected created SOS DTO: %+v", createSosResp.Sos)
	}

	// PushTargets must include ONLY near (~1112m) and presence (~2224m), NOT victim or far!
	gotEndpoints := map[string]float64{}
	for _, pt := range createSosResp.PushTargets {
		gotEndpoints[pt.Endpoint] = pt.DistanceM
	}
	if len(gotEndpoints) != 2 {
		t.Fatalf("expected exactly 2 pushTargets within 5 km, got %d: %+v", len(gotEndpoints), createSosResp.PushTargets)
	}
	if _, ok := gotEndpoints["https://fcm.googleapis.com/fcm/send/near"]; !ok {
		t.Fatalf("missing near pushTarget: %+v", gotEndpoints)
	}
	if _, ok := gotEndpoints["https://fcm.googleapis.com/fcm/send/presence"]; !ok {
		t.Fatalf("missing presence-matched pushTarget: %+v", gotEndpoints)
	}
	if _, ok := gotEndpoints["https://fcm.googleapis.com/fcm/send/victim"]; ok {
		t.Fatalf("caller's own push subscription must be excluded!")
	}
	if _, ok := gotEndpoints["https://fcm.googleapis.com/fcm/send/far"]; ok {
		t.Fatalf("25km+ push subscription must be excluded!")
	}

	// Verify SSE broadcasts: victim gets isMine=true, near gets isMine=false, far gets nothing!
	select {
	case rawVictim := <-subVictim.Ch:
		victimFrame := string(rawVictim)
		if !strings.Contains(victimFrame, "event: sos_update\n") || !strings.Contains(victimFrame, `"isMine":true`) {
			t.Fatalf("victim SSE frame expected isMine:true, got %s", victimFrame)
		}
	default:
		t.Fatal("expected victim SSE subscriber to receive sos_update")
	}

	select {
	case rawNear := <-subNear.Ch:
		nearFrame := string(rawNear)
		if !strings.Contains(nearFrame, "event: sos_update\n") || !strings.Contains(nearFrame, `"isMine":false`) {
			t.Fatalf("near SSE frame expected isMine:false, got %s", nearFrame)
		}
	default:
		t.Fatal("expected near 5km SSE subscriber to receive sos_update")
	}

	select {
	case farFrame := <-subFar.Ch:
		t.Fatalf("far subscriber outside 5km must NOT receive sos_update, got %s", string(farFrame))
	default:
	}

	sosID := createSosResp.Sos.ID

	// Responder 1 ("dev-presence", 2200m, ETA 1800s) and Responder 2 ("dev-near", 1110m, ETA 920s) tap "coming"!
	for _, r := range []struct {
		dev  string
		body string
	}{
		{"dev-presence", `{"status":"coming","lat":45.4250,"lon":25.4560,"ele":2300,"distanceM":2200,"etaSec":1800}`},
		{"dev-near", `{"status":"coming","lat":45.4350,"lon":25.4560,"ele":2390,"distanceM":1110,"etaSec":920}`},
	} {
		st, raw := invokeLiveHandler(t, app, handler.RespondSos, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/sos/" + sosID + "/respond",
			body:       r.body,
			secret:     testLiveSecret,
			deviceHash: r.dev,
			pathValues: map[string]string{"id": sosID},
		})
		if st != http.StatusOK {
			t.Fatalf("RespondSos(%s) status = %d: %s", r.dev, st, raw)
		}
	}

	// Check summary / responder metrics: responderCount == 2, nearestDistanceM == 1110, nearestEtaSec == 920
	st, sumRaw := invokeLiveHandler(t, app, handler.TrailSummary, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/trail/trail-omu/summary",
		secret:     testLiveSecret,
		deviceHash: "dev-near",
		pathValues: map[string]string{"id": "trail-omu"},
	})
	if st != http.StatusOK {
		t.Fatalf("summary status = %d", st)
	}
	var sumResp struct {
		SosAlerts []SosAlertDto `json:"sosAlerts"`
	}
	_ = json.Unmarshal(sumRaw, &sumResp)
	if len(sumResp.SosAlerts) != 1 {
		t.Fatalf("expected 1 active SOS on trail-omu, got %d", len(sumResp.SosAlerts))
	}
	gotSos := sumResp.SosAlerts[0]
	if gotSos.ResponderCount != 2 || gotSos.NearestDistanceM == nil || *gotSos.NearestDistanceM != 1110 || gotSos.NearestEtaSec == nil || *gotSos.NearestEtaSec != 920 || !gotSos.AmResponding {
		t.Fatalf("unexpected responder stats on SOS: %+v", gotSos)
	}

	// Non-owner PATCH /live/sos/{id} must return 403 Forbidden; owner PATCH resolves cleanly.
	st, _ = invokeLiveHandler(t, app, handler.UpdateSos, liveCallOptions{
		method:     http.MethodPatch,
		target:     "/live/sos/" + sosID,
		body:       `{"status":"resolved"}`,
		secret:     testLiveSecret,
		deviceHash: "dev-near",
		pathValues: map[string]string{"id": sosID},
	})
	if st != http.StatusForbidden {
		t.Fatalf("non-owner PATCH SOS status = %d, want 403", st)
	}

	st, _ = invokeLiveHandler(t, app, handler.UpdateSos, liveCallOptions{
		method:     http.MethodPatch,
		target:     "/live/sos/" + sosID,
		body:       `{"status":"resolved"}`,
		secret:     testLiveSecret,
		deviceHash: "dev-victim",
		pathValues: map[string]string{"id": sosID},
	})
	if st != http.StatusOK {
		t.Fatalf("owner PATCH SOS status = %d, want 200", st)
	}

	// Another device (e.g. the SOS sender) cannot delete someone else's subscription.
	st, _ = invokeLiveHandler(t, app, handler.PushUnsubscribe, liveCallOptions{
		method:     http.MethodDelete,
		target:     "/live/push/subscribe",
		body:       `{"endpoint":"https://fcm.googleapis.com/fcm/send/far"}`,
		secret:     testLiveSecret,
		deviceHash: "dev-victim",
	})
	if st != http.StatusForbidden {
		t.Fatalf("foreign PushUnsubscribe status = %d, want 403", st)
	}
	if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", "https://fcm.googleapis.com/fcm/send/far"); err != nil {
		t.Fatal("foreign device must not delete another device's push subscription")
	}

	// The owning device unsubscribes its endpoint.
	st, _ = invokeLiveHandler(t, app, handler.PushUnsubscribe, liveCallOptions{
		method:     http.MethodDelete,
		target:     "/live/push/subscribe",
		body:       `{"endpoint":"https://fcm.googleapis.com/fcm/send/far"}`,
		secret:     testLiveSecret,
		deviceHash: "dev-far",
	})
	if st != http.StatusOK {
		t.Fatalf("PushUnsubscribe status = %d, want 200", st)
	}
	if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", "https://fcm.googleapis.com/fcm/send/far"); err == nil {
		t.Fatal("expected stale push subscription endpoint to be deleted")
	}

	// Verify GET /live/stream HTTP streaming + keepalive comment
	hub.SetKeepaliveInterval(15 * time.Millisecond)
	ctx, cancel := context.WithCancel(context.Background())
	req := httptest.NewRequest(http.MethodGet, "/live/stream?lat=45.4450&lon=25.4560&trailId=trail-omu", nil).WithContext(ctx)
	req.Header.Set("X-Internal-Secret", testLiveSecret)
	rec := httptest.NewRecorder()
	ev := &core.RequestEvent{App: app}
	ev.Request = req
	ev.Response = rec

	done := make(chan error, 1)
	go func() {
		done <- handler.Stream(ev)
	}()

	time.Sleep(40 * time.Millisecond)
	cancel()
	if err := <-done; err != nil {
		t.Fatalf("Stream returned error: %v", err)
	}
	streamOut := rec.Body.String()
	if !strings.Contains(streamOut, ": keepalive\n\n") {
		t.Fatalf("expected SSE keepalive comment in stream output, got %q", streamOut)
	}
}

func TestTrailLiveSnowCategoryCreateAndSummary(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	t0 := time.Date(2026, 11, 20, 9, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return t0 }

	st, createRaw := invokeLiveHandler(t, app, handler.CreateReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports",
		body:       `{"trailId":"trail-fagaras","category":"snow","note":"Zapada mare pe creasta","lat":45.6010,"lon":24.7360}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-snow-1",
	})
	if st != http.StatusOK {
		t.Fatalf("create snow report status = %d, body = %s", st, createRaw)
	}

	var created struct {
		Report TrailReportDto `json:"report"`
	}
	if err := json.Unmarshal(createRaw, &created); err != nil {
		t.Fatalf("unmarshal create snow response: %v", err)
	}
	rep := created.Report
	if rep.Category != "snow" || rep.Kind != "hazard" || rep.IsPermanent {
		t.Fatalf("unexpected snow report metadata: %+v", rep)
	}
	if rep.ExpiresAt == nil {
		t.Fatalf("expected non-nil expiresAt for snow report")
	}
	expTime, err := time.Parse(time.RFC3339, *rep.ExpiresAt)
	if err != nil {
		t.Fatalf("parse expiresAt %q: %v", *rep.ExpiresAt, err)
	}
	if diff := expTime.Sub(t0); diff != 72*time.Hour {
		t.Fatalf("snow report TTL = %v, want 72h", diff)
	}

	// Verify snow report appears in TrailSummary.
	st, sumRaw := invokeLiveHandler(t, app, handler.TrailSummary, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/trail/trail-fagaras/summary",
		secret:     testLiveSecret,
		deviceHash: "hiker-snow-2",
		pathValues: map[string]string{"id": "trail-fagaras"},
	})
	if st != http.StatusOK {
		t.Fatalf("summary status = %d, body = %s", st, sumRaw)
	}
	var sum struct {
		Reports []TrailReportDto `json:"reports"`
	}
	if err := json.Unmarshal(sumRaw, &sum); err != nil {
		t.Fatalf("unmarshal summary: %v", err)
	}
	found := false
	for _, r := range sum.Reports {
		if r.ID == rep.ID && r.Category == "snow" && r.Kind == "hazard" {
			found = true
			break
		}
	}
	if !found {
		t.Fatalf("expected snow report %s in trail summary, got %+v", rep.ID, sum.Reports)
	}
}

func TestCreateSosAllowsNullLocationAndLastKnownAge(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	t0 := time.Date(2026, 11, 26, 10, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return t0 }

	// 1. SOS with location: null and no lat/lon must succeed (S0-2).
	st, raw := invokeLiveHandler(t, app, handler.CreateSos, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/sos",
		body:       `{"trailId":"trail-omu","reason":"lost","message":"Fără semnal GPS","requesterName":"Elena","location":null,"clientSosId":"0123456789abcdef","sosClaimSecret":"0123456789abcdef0123456789abcdef"}`,
		secret:     testLiveSecret,
		deviceHash: "dev-noloc-1",
	})
	if st != http.StatusOK {
		t.Fatalf("CreateSos with location:null status = %d, want 200 (body: %s)", st, raw)
	}
	var resp struct {
		Sos SosAlertDto `json:"sos"`
	}
	if err := json.Unmarshal(raw, &resp); err != nil {
		t.Fatalf("unmarshal CreateSos response: %v", err)
	}
	if resp.Sos.Status != "active" || resp.Sos.Lat != 0 || resp.Sos.Lon != 0 || resp.Sos.TrailID != "trail-omu" {
		t.Fatalf("unexpected SOS dto for null location: %+v", resp.Sos)
	}

	// Verify it appears in TrailSummary for group/trail peers.
	st, sumRaw := invokeLiveHandler(t, app, handler.TrailSummary, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/trail/trail-omu/summary",
		secret:     testLiveSecret,
		deviceHash: "dev-peer-1",
		pathValues: map[string]string{"id": "trail-omu"},
	})
	if st != http.StatusOK {
		t.Fatalf("TrailSummary status = %d, body = %s", st, sumRaw)
	}
	var sum struct {
		SosAlerts []SosAlertDto `json:"sosAlerts"`
	}
	if err := json.Unmarshal(sumRaw, &sum); err != nil {
		t.Fatalf("unmarshal summary: %v", err)
	}
	if len(sum.SosAlerts) != 1 || sum.SosAlerts[0].ID != resp.Sos.ID {
		t.Fatalf("expected null-location SOS in trail summary, got %+v", sum.SosAlerts)
	}

	// 2. SOS with nested location object + ageSec also succeeds.
	st, raw2 := invokeLiveHandler(t, app, handler.CreateSos, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/sos",
		body:       `{"trailId":"trail-omu","reason":"injury","location":{"lat":45.44,"lon":25.45,"ele":2100,"ageSec":600}}`,
		secret:     testLiveSecret,
		deviceHash: "dev-noloc-2",
	})
	if st != http.StatusOK {
		t.Fatalf("CreateSos with nested location+ageSec status = %d, want 200 (body: %s)", st, raw2)
	}
	var resp2 struct {
		Sos SosAlertDto `json:"sos"`
	}
	if err := json.Unmarshal(raw2, &resp2); err != nil {
		t.Fatalf("unmarshal resp2: %v", err)
	}
	if resp2.Sos.Lat != 45.44 || resp2.Sos.Lon != 25.45 || resp2.Sos.Ele != 2100 {
		t.Fatalf("unexpected SOS dto for nested location: %+v", resp2.Sos)
	}

	// 3. Partial coordinates (lat without lon) must still fail with 400.
	st, _ = invokeLiveHandler(t, app, handler.CreateSos, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/sos",
		body:       `{"reason":"lost","lat":45.44}`,
		secret:     testLiveSecret,
		deviceHash: "dev-noloc-3",
	})
	if st != http.StatusBadRequest {
		t.Fatalf("CreateSos with partial coords status = %d, want 400", st)
	}
}

func TestTrailLiveStreamConcurrencyCap(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	hub := live.NewTrailLiveHub()
	hub.SetKeepaliveInterval(10 * time.Second)
	handler := NewTrailLiveHandler(hub)
	handler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	registerTrailLiveRouterGroups(pbRouter, handler)

	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}
	srv := httptest.NewServer(mux)
	defer srv.Close()

	type openConn struct {
		resp   *http.Response
		cancel context.CancelFunc
	}
	closeConn := func(c openConn) {
		if c.cancel != nil {
			c.cancel()
		}
		if c.resp != nil && c.resp.Body != nil {
			_ = c.resp.Body.Close()
		}
	}
	dialStream := func(token string) (openConn, error) {
		ctx, cancel := context.WithCancel(context.Background())
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, srv.URL+"/api/v1/live/stream?trailId=trail-cap", nil)
		if err != nil {
			cancel()
			return openConn{}, err
		}
		if token != "" {
			req.Header.Set("X-Device-Token", token)
		}
		resp, err := srv.Client().Do(req)
		if err != nil {
			cancel()
			return openConn{}, err
		}
		if resp.StatusCode == http.StatusOK {
			line, readErr := bufio.NewReader(resp.Body).ReadString('\n')
			if readErr != nil || !strings.Contains(line, "connected") {
				cancel()
				_ = resp.Body.Close()
				return openConn{}, fmt.Errorf("expected connected SSE frame, got %q (err=%v)", line, readErr)
			}
		}
		return openConn{resp: resp, cancel: cancel}, nil
	}
	waitUntil := func(cond func() bool, desc string) {
		t.Helper()
		deadline := time.Now().Add(2 * time.Second)
		for !cond() && time.Now().Before(deadline) {
			time.Sleep(5 * time.Millisecond)
		}
		if !cond() {
			t.Fatalf("timed out waiting for %s (subs=%d)", desc, hub.SubscriberCount())
		}
	}

	// 1. Per-device cap (default 4): 4 concurrent streams succeed, 5th returns 429,
	// another device is unaffected, and closing one allows a replacement stream.
	devA := strings.Repeat("a", 64)
	devB := strings.Repeat("b", 64)
	hashA, err := live.ComputeDeviceHash(devA, "")
	if err != nil {
		t.Fatalf("ComputeDeviceHash: %v", err)
	}

	var connsA []openConn
	for i := 0; i < live.DefaultMaxSubscribersPerDevice; i++ {
		c, err := dialStream(devA)
		if err != nil {
			t.Fatalf("devA stream #%d failed: %v", i+1, err)
		}
		if c.resp.StatusCode != http.StatusOK {
			closeConn(c)
			t.Fatalf("devA stream #%d status = %d, want 200", i+1, c.resp.StatusCode)
		}
		connsA = append(connsA, c)
	}
	if got := hub.DeviceSubscriberCount(hashA); got != 4 {
		t.Fatalf("devA active subscriber count = %d, want 4", got)
	}

	// 5th concurrent stream from devA -> 429 + Retry-After + unified envelope.
	c5, err := dialStream(devA)
	if err != nil {
		t.Fatalf("devA 5th dial error: %v", err)
	}
	if c5.resp.StatusCode != http.StatusTooManyRequests {
		closeConn(c5)
		t.Fatalf("devA 5th concurrent SSE status = %d, want 429", c5.resp.StatusCode)
	}
	if c5.resp.Header.Get("Retry-After") == "" {
		closeConn(c5)
		t.Fatal("expected Retry-After header on 429 SSE rejection")
	}
	var errBody map[string]any
	_ = json.NewDecoder(c5.resp.Body).Decode(&errBody)
	closeConn(c5)
	if errBody["code"] != "rate_limited" {
		t.Fatalf("expected rate_limited code on 429 SSE response, got %v", errBody)
	}

	// Different device devB is NOT blocked by devA's cap.
	connB, err := dialStream(devB)
	if err != nil || connB.resp.StatusCode != http.StatusOK {
		t.Fatalf("devB concurrent SSE status = %v (err=%v), want 200", connB.resp, err)
	}

	// Close one of devA's streams -> defer unsubscribe releases slot -> another devA stream succeeds!
	closeConn(connsA[0])
	connsA = connsA[1:]
	waitUntil(func() bool { return hub.DeviceSubscriberCount(hashA) == 3 }, "devA subscriber count to drop to 3")

	replacement, err := dialStream(devA)
	if err != nil {
		t.Fatalf("devA replacement dial error: %v", err)
	}
	if replacement.resp.StatusCode != http.StatusOK {
		closeConn(replacement)
		t.Fatalf("devA replacement SSE status = %d, want 200", replacement.resp.StatusCode)
	}
	connsA = append(connsA, replacement)

	closeConn(connB)
	for _, c := range connsA {
		closeConn(c)
	}
	waitUntil(func() bool { return hub.SubscriberCount() == 0 }, "all subscribers released")

	// 2. Concurrent -race burst: 12 simultaneous streams from the same device yield exactly 4 OK and 8 429.
	devBurst := strings.Repeat("c", 64)
	const burstCount = 12
	start := make(chan struct{})
	release := make(chan struct{})
	var okCount, tooManyCount atomic.Int32
	var reported sync.WaitGroup
	var finished sync.WaitGroup
	reported.Add(burstCount)
	finished.Add(burstCount)

	for i := 0; i < burstCount; i++ {
		go func() {
			defer finished.Done()
			<-start
			c, dialErr := dialStream(devBurst)
			if dialErr != nil {
				reported.Done()
				t.Errorf("burst dial error: %v", dialErr)
				return
			}
			switch c.resp.StatusCode {
			case http.StatusOK:
				okCount.Add(1)
				reported.Done()
				<-release
				closeConn(c)
			case http.StatusTooManyRequests:
				tooManyCount.Add(1)
				closeConn(c)
				reported.Done()
			default:
				code := c.resp.StatusCode
				closeConn(c)
				reported.Done()
				t.Errorf("unexpected burst SSE status = %d", code)
			}
		}()
	}

	close(start)
	reported.Wait()
	if okCount.Load() != 4 || tooManyCount.Load() != burstCount-4 {
		close(release)
		finished.Wait()
		t.Fatalf("concurrent burst got ok=%d 429=%d, want ok=4 429=%d", okCount.Load(), tooManyCount.Load(), burstCount-4)
	}
	close(release)
	finished.Wait()
	waitUntil(func() bool { return hub.SubscriberCount() == 0 }, "burst subscribers released")

	// 3. Global cap (configured to 3 for fast testing): blocks 4th distinct/anonymous stream, allows after close.
	hub.SetConnectionLimits(4, 3)
	var globalConns []openConn
	for _, tok := range []string{"", strings.Repeat("d", 64), strings.Repeat("e", 64)} {
		c, err := dialStream(tok)
		if err != nil {
			t.Fatalf("global cap dial (%q) error: %v", tok, err)
		}
		if c.resp.StatusCode != http.StatusOK {
			closeConn(c)
			t.Fatalf("global cap stream status = %d, want 200", c.resp.StatusCode)
		}
		globalConns = append(globalConns, c)
	}
	overGlobal, err := dialStream(strings.Repeat("f", 64))
	if err != nil {
		t.Fatalf("4th global stream dial error: %v", err)
	}
	if overGlobal.resp.StatusCode != http.StatusTooManyRequests {
		closeConn(overGlobal)
		t.Fatalf("4th global SSE stream status = %d, want 429", overGlobal.resp.StatusCode)
	}
	closeConn(overGlobal)

	closeConn(globalConns[0])
	globalConns = globalConns[1:]
	waitUntil(func() bool { return hub.SubscriberCount() == 2 }, "global subscriber count to drop to 2")

	afterFree, err := dialStream(strings.Repeat("f", 64))
	if err != nil {
		t.Fatalf("post-free global stream dial error: %v", err)
	}
	if afterFree.resp.StatusCode != http.StatusOK {
		closeConn(afterFree)
		t.Fatalf("post-free global SSE stream status = %d, want 200", afterFree.resp.StatusCode)
	}
	globalConns = append(globalConns, afterFree)
	for _, c := range globalConns {
		closeConn(c)
	}
	waitUntil(func() bool { return hub.SubscriberCount() == 0 }, "global subscribers released")
}
