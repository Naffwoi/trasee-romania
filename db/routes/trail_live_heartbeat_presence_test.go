package routes

import (
	"encoding/json"
	"net/http"
	"testing"
	"time"

	"pocketbase/services/live"
)

func TestTrailLiveHeartbeatPresenceFalseReturnsSosWithoutStoringPresence(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	now := time.Date(2026, 11, 19, 11, 0, 0, 0, time.UTC)
	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	handler.Now = func() time.Time { return now }

	// 1. Seed an active SOS near Bucegi (45.40, 25.54) on trail-bucegi.
	stSos, rawSos := invokeLiveHandler(t, app, handler.CreateSos, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/sos",
		body:       `{"trailId":"trail-bucegi","reason":"injury","message":"Entorsă","lat":45.401,"lon":25.541,"ele":2050}`,
		secret:     testLiveSecret,
		deviceHash: "sos-owner-device",
	})
	if stSos != http.StatusOK {
		t.Fatalf("CreateSos = %d: %s", stSos, rawSos)
	}
	var sosCreated struct {
		Sos SosAlertDto `json:"sos"`
	}
	if err := json.Unmarshal(rawSos, &sosCreated); err != nil {
		t.Fatalf("unmarshal CreateSos: %v", err)
	}

	// 2. Register a push subscription and SSE subscriber for browser-device at Bucharest (125 km away).
	stSub, rawSub := invokeLiveHandler(t, app, handler.PushSubscribe, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/push/subscribe",
		body:       `{"endpoint":"https://fcm.googleapis.com/fcm/send/browser-1","p256dh":"key-p256dh","auth":"key-auth","lat":44.4268,"lon":26.1025,"trailId":"trail-bucharest"}`,
		secret:     testLiveSecret,
		deviceHash: "browser-device",
	})
	if stSub != http.StatusOK {
		t.Fatalf("PushSubscribe = %d: %s", stSub, rawSub)
	}
	sseSub, unsub := hub.Subscribe(44.4268, 26.1025, true, "trail-bucharest", "browser-device")
	defer unsub()

	// 3. Send a coarse heartbeat with presence:false near the active SOS.
	stHb, rawHb := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-bucegi","lat":45.40,"lon":25.54,"presence":false}`,
		secret:     testLiveSecret,
		deviceHash: "browser-device",
	})
	if stHb != http.StatusOK {
		t.Fatalf("Heartbeat(presence:false) = %d: %s", stHb, rawHb)
	}
	var hbResp struct {
		ActiveHikers30m int           `json:"activeHikers30m"`
		SosAlerts       []SosAlertDto `json:"sosAlerts"`
	}
	if err := json.Unmarshal(rawHb, &hbResp); err != nil {
		t.Fatalf("unmarshal heartbeat: %v (%s)", err, rawHb)
	}
	if len(hbResp.SosAlerts) != 1 || hbResp.SosAlerts[0].ID != sosCreated.Sos.ID {
		t.Fatalf("expected active nearby SOS %q in heartbeat(presence:false) response, got %+v", sosCreated.Sos.ID, hbResp.SosAlerts)
	}
	if hbResp.ActiveHikers30m != 0 {
		t.Fatalf("expected activeHikers30m=0 after presence:false heartbeat, got %d", hbResp.ActiveHikers30m)
	}

	// 4. Another caller querying trail summary must see activeHikers30m == 0 (no presence stored).
	stSum, rawSum := invokeLiveHandler(t, app, handler.TrailSummary, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/trail/trail-bucegi/summary?lat=45.40&lon=25.54",
		secret:     testLiveSecret,
		deviceHash: "observer-device",
		pathValues: map[string]string{"id": "trail-bucegi"},
	})
	if stSum != http.StatusOK {
		t.Fatalf("TrailSummary = %d: %s", stSum, rawSum)
	}
	var sumResp struct {
		ActiveHikers30m int `json:"activeHikers30m"`
	}
	if err := json.Unmarshal(rawSum, &sumResp); err != nil {
		t.Fatalf("unmarshal TrailSummary: %v", err)
	}
	if sumResp.ActiveHikers30m != 0 {
		t.Fatalf("TrailSummary activeHikers30m = %d, want 0 (presence:false must not record presence)", sumResp.ActiveHikers30m)
	}

	// 5. Push subscription location must NOT have been updated to Bucegi.
	targets := handler.memoryStore().SelectSosPushTargets("sos-owner-device", "trail-bucegi", 45.401, 25.541, now)
	if len(targets) != 0 {
		t.Fatalf("presence:false must not move push subscription location into SOS radius, got targets=%+v", targets)
	}

	// 6. SSE subscriber location must NOT have been updated to Bucegi (broadcast at Bucegi must not reach Bucharest sub).
	hub.BroadcastReportUpdate(live.GeoTarget{
		TrailID:   "trail-bucegi",
		Lat:       45.401,
		Lon:       25.541,
		HasCoords: true,
	}, map[string]any{"id": "rep-bucegi-1", "category": "bear"})
	select {
	case frame := <-sseSub.Ch:
		t.Fatalf("presence:false must not move SSE subscriber location to Bucegi, got frame: %s", string(frame))
	default:
	}

	// 7. Backwards compat: omitting `presence` defaults to true and DOES record presence.
	stNav, rawNav := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/heartbeat",
		body:       `{"trailId":"trail-bucegi","lat":45.40,"lon":25.54,"inNavigation":true}`,
		secret:     testLiveSecret,
		deviceHash: "nav-hiker-device",
	})
	if stNav != http.StatusOK {
		t.Fatalf("Heartbeat(default presence) = %d: %s", stNav, rawNav)
	}
	stSum2, rawSum2 := invokeLiveHandler(t, app, handler.TrailSummary, liveCallOptions{
		method:     http.MethodGet,
		target:     "/live/trail/trail-bucegi/summary?lat=45.40&lon=25.54",
		secret:     testLiveSecret,
		deviceHash: "observer-device",
		pathValues: map[string]string{"id": "trail-bucegi"},
	})
	if stSum2 != http.StatusOK {
		t.Fatalf("TrailSummary #2 = %d: %s", stSum2, rawSum2)
	}
	var sumResp2 struct {
		ActiveHikers30m int `json:"activeHikers30m"`
	}
	if err := json.Unmarshal(rawSum2, &sumResp2); err != nil {
		t.Fatalf("unmarshal TrailSummary #2: %v", err)
	}
	if sumResp2.ActiveHikers30m != 1 {
		t.Fatalf("TrailSummary after default heartbeat activeHikers30m = %d, want 1", sumResp2.ActiveHikers30m)
	}
}
