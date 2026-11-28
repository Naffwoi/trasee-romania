package routes

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/live"
)

// pushClientRoutedTo returns a client that sends every request, whatever its
// public push-service URL, to the local test server srv.
func pushClientRoutedTo(srv *httptest.Server) *http.Client {
	target, _ := url.Parse(srv.URL)
	base := srv.Client().Transport
	return &http.Client{
		Transport: roundTripperFunc(func(r *http.Request) (*http.Response, error) {
			r = r.Clone(r.Context())
			r.URL.Scheme = target.Scheme
			r.URL.Host = target.Host
			r.Host = target.Host
			return base.RoundTrip(r)
		}),
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
}

type roundTripperFunc func(*http.Request) (*http.Response, error)

func (f roundTripperFunc) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func pushSubscribeBody(endpoint string) string {
	return fmt.Sprintf(`{"endpoint":%q,"p256dh":"k-p256dh","auth":"k-auth","lat":45.44,"lon":25.45,"trailId":"trail-omu"}`, endpoint)
}

func TestPushSubscribeRejectsNonPublicEndpoints(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())

	for _, endpoint := range []string{
		"http://fcm.googleapis.com/fcm/send/abc",
		"https://127.0.0.1/push",
		"https://10.0.0.5/push",
		"https://localhost/push",
		"https://search:7700/indexes",
		"https://[::1]/push",
		"https://169.254.169.254/latest/meta-data",
		"https://user:pw@fcm.googleapis.com/fcm/send/abc",
	} {
		st, raw := invokeLiveHandler(t, app, handler.PushSubscribe, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/push/subscribe",
			body:       pushSubscribeBody(endpoint),
			secret:     testLiveSecret,
			deviceHash: "dev-ssrf",
		})
		if st != http.StatusBadRequest {
			t.Fatalf("PushSubscribe(%q) = %d (%s), want 400", endpoint, st, raw)
		}
		if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", endpoint); err == nil {
			t.Fatalf("rejected endpoint %q was persisted", endpoint)
		}
		if _, ok := handler.readyStore(app).GetPushSub(endpoint); ok {
			t.Fatalf("rejected endpoint %q reached the memory store", endpoint)
		}
	}
}

func TestPushSubscribeAcceptsPublicPushServices(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())

	for _, endpoint := range []string{
		"https://fcm.googleapis.com/fcm/send/abc",
		"https://updates.push.services.mozilla.com/wpush/v2/gAAAAABk",
		"https://wns2-par02p.notify.windows.com/w/?token=abc",
		"https://web.push.apple.com/QK1x",
	} {
		st, raw := invokeLiveHandler(t, app, handler.PushSubscribe, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/push/subscribe",
			body:       pushSubscribeBody(endpoint),
			secret:     testLiveSecret,
			deviceHash: "dev-public",
		})
		if st != http.StatusOK {
			t.Fatalf("PushSubscribe(%q) = %d (%s), want 200", endpoint, st, raw)
		}
		if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", endpoint); err != nil {
			t.Fatalf("accepted endpoint %q was not persisted: %v", endpoint, err)
		}
	}
}

func TestPushUnsubscribeRequiresOwningDevice(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())

	const owned = "https://fcm.googleapis.com/fcm/send/owned"
	st, raw := invokeLiveHandler(t, app, handler.PushSubscribe, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/push/subscribe",
		body:       pushSubscribeBody(owned),
		secret:     testLiveSecret,
		deviceHash: "dev-owner",
	})
	if st != http.StatusOK {
		t.Fatalf("PushSubscribe = %d: %s", st, raw)
	}

	hasMemory := func(endpoint string) bool {
		_, ok := handler.readyStore(app).GetPushSub(endpoint)
		return ok
	}

	// Another device (or an anonymous caller) cannot delete the subscription.
	for _, caller := range []string{"dev-stranger", ""} {
		st, raw = invokeLiveHandler(t, app, handler.PushUnsubscribe, liveCallOptions{
			method:     http.MethodDelete,
			target:     "/live/push/subscribe",
			body:       fmt.Sprintf(`{"endpoint":%q}`, owned),
			secret:     testLiveSecret,
			deviceHash: caller,
		})
		if st != http.StatusForbidden {
			t.Fatalf("PushUnsubscribe by %q = %d (%s), want 403", caller, st, raw)
		}
		if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", owned); err != nil {
			t.Fatalf("mismatched caller %q deleted the subscription: %v", caller, err)
		}
		if !hasMemory(owned) {
			t.Fatalf("mismatched caller %q removed the subscription from memory", caller)
		}
	}

	// The owning device deletes it.
	st, raw = invokeLiveHandler(t, app, handler.PushUnsubscribe, liveCallOptions{
		method:     http.MethodDelete,
		target:     "/live/push/subscribe",
		body:       fmt.Sprintf(`{"endpoint":%q}`, owned),
		secret:     testLiveSecret,
		deviceHash: "dev-owner",
	})
	if st != http.StatusOK {
		t.Fatalf("PushUnsubscribe by owner = %d (%s), want 200", st, raw)
	}
	if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", owned); err == nil {
		t.Fatal("owner unsubscribe left the DB row behind")
	}
	if hasMemory(owned) {
		t.Fatal("owner unsubscribe left the memory entry behind")
	}

	// A legacy row without a device_hash may be deleted by any caller.
	const legacy = "https://fcm.googleapis.com/fcm/send/legacy"
	col, err := app.FindCollectionByNameOrId("push_subscriptions")
	if err != nil {
		t.Fatal(err)
	}
	rec := core.NewRecord(col)
	rec.Set("endpoint", legacy)
	rec.Set("p256dh", "k")
	rec.Set("auth", "a")
	if err := app.Save(rec); err != nil {
		t.Fatalf("seed legacy row: %v", err)
	}
	st, raw = invokeLiveHandler(t, app, handler.PushUnsubscribe, liveCallOptions{
		method:     http.MethodDelete,
		target:     "/live/push/subscribe?endpoint=" + legacy,
		secret:     testLiveSecret,
		deviceHash: "dev-anyone",
	})
	if st != http.StatusOK {
		t.Fatalf("PushUnsubscribe legacy = %d (%s), want 200", st, raw)
	}
	if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", legacy); err == nil {
		t.Fatal("legacy row without device_hash was not deleted")
	}

	// Unknown endpoints stay idempotent.
	st, raw = invokeLiveHandler(t, app, handler.PushUnsubscribe, liveCallOptions{
		method:     http.MethodDelete,
		target:     "/live/push/subscribe",
		body:       `{"endpoint":"https://fcm.googleapis.com/fcm/send/unknown"}`,
		secret:     testLiveSecret,
		deviceHash: "dev-anyone",
	})
	if st != http.StatusOK {
		t.Fatalf("PushUnsubscribe unknown = %d (%s), want 200", st, raw)
	}
}

func TestGCPurgesPushSubscriptionsNotSeenFor60Days(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	now := time.Now().UTC()

	col, err := app.FindCollectionByNameOrId("push_subscriptions")
	if err != nil {
		t.Fatal(err)
	}
	seed := func(endpoint, device string, lastSeen time.Time, updated time.Time) string {
		t.Helper()
		rec := core.NewRecord(col)
		rec.Set("endpoint", endpoint)
		rec.Set("device_hash", device)
		rec.Set("p256dh", "k")
		rec.Set("auth", "a")
		rec.Set("lat", 45.44)
		rec.Set("lon", 25.45)
		if !lastSeen.IsZero() {
			rec.Set("last_seen", toPBDateTime(lastSeen))
		}
		if err := app.Save(rec); err != nil {
			t.Fatalf("seed %s: %v", endpoint, err)
		}
		if !updated.IsZero() {
			stamp := toPBDateTime(updated).String()
			if _, err := app.DB().NewQuery(
				"UPDATE push_subscriptions SET updated = {:u}, created = {:u} WHERE id = {:id}",
			).Bind(dbx.Params{"u": stamp, "id": rec.Id}).Execute(); err != nil {
				t.Fatal(err)
			}
		}
		return rec.Id
	}

	const (
		staleEP        = "https://fcm.googleapis.com/fcm/send/stale"
		legacyStaleEP  = "https://fcm.googleapis.com/fcm/send/legacy-stale"
		legacyFreshEP  = "https://fcm.googleapis.com/fcm/send/legacy-fresh"
		revivedEP      = "https://fcm.googleapis.com/fcm/send/revived"
		subscribedEP   = "https://fcm.googleapis.com/fcm/send/subscribed"
		day            = 24 * time.Hour
		staleLastSeen  = 61 * day
		legacyStaleAge = 90 * day
	)
	seed(staleEP, "dev-stale", now.Add(-staleLastSeen), time.Time{})
	seed(legacyStaleEP, "dev-legacy-stale", time.Time{}, now.Add(-legacyStaleAge))
	seed(legacyFreshEP, "dev-legacy-fresh", time.Time{}, time.Time{})
	revivedID := seed(revivedEP, "dev-revived", now.Add(-staleLastSeen), time.Time{})

	// Subscribing (first store access) hydrates RAM and stamps last_seen.
	st, raw := invokeLiveHandler(t, app, handler.PushSubscribe, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/push/subscribe",
		body:       pushSubscribeBody(subscribedEP),
		secret:     testLiveSecret,
		deviceHash: "dev-subscribed",
	})
	if st != http.StatusOK {
		t.Fatalf("PushSubscribe = %d: %s", st, raw)
	}
	subRec, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", subscribedEP)
	if err != nil {
		t.Fatal(err)
	}
	if seen := subRec.GetDateTime("last_seen").Time(); seen.Before(now.Add(-time.Minute)) {
		t.Fatalf("PushSubscribe last_seen = %v, want ~%v", seen, now)
	}

	store := handler.readyStore(app)
	for _, ep := range []string{staleEP, legacyStaleEP, legacyFreshEP, revivedEP, subscribedEP} {
		if _, ok := store.GetPushSub(ep); !ok {
			t.Fatalf("%s was not hydrated into RAM", ep)
		}
	}
	// dev-revived heartbeats again: its RAM last_seen is fresh, DB is 61 days old.
	store.TouchPushLocation("dev-revived", 45.44, 25.45, "")

	if err := RunTrailLiveGC(app, hub, now); err != nil {
		t.Fatalf("RunTrailLiveGC: %v", err)
	}

	for _, ep := range []string{staleEP, legacyStaleEP} {
		if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", ep); err == nil {
			t.Fatalf("%s older than 60 days survived in DB", ep)
		}
		if _, ok := store.GetPushSub(ep); ok {
			t.Fatalf("%s older than 60 days survived in RAM", ep)
		}
	}
	for _, ep := range []string{legacyFreshEP, revivedEP, subscribedEP} {
		if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", ep); err != nil {
			t.Fatalf("recent %s was purged from DB: %v", ep, err)
		}
		if _, ok := store.GetPushSub(ep); !ok {
			t.Fatalf("recent %s was purged from RAM", ep)
		}
	}
	revived, err := app.FindRecordById("push_subscriptions", revivedID)
	if err != nil {
		t.Fatal(err)
	}
	if seen := revived.GetDateTime("last_seen").Time(); seen.Before(now.Add(-time.Minute)) {
		t.Fatalf("revived subscription last_seen not flushed: %v", seen)
	}
}

// TestGCContinuesWhenPushPurgeFails proves a failing push-subscription purge is
// logged and does not abort RunTrailLiveGC: later steps still run.
func TestGCContinuesWhenPushPurgeFails(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	t0 := time.Date(2026, 11, 23, 9, 0, 0, 0, time.UTC)
	curTime := t0
	handler.Now = func() time.Time { return curTime }

	// A temporary deer report (3h TTL) that step 2 must resolve.
	st, raw := invokeLiveHandler(t, app, handler.CreateReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports",
		body:       `{"trailId":"trail-bucegi","category":"deer","lat":45.4250,"lon":25.5550}`,
		secret:     testLiveSecret,
		deviceHash: "hiker-deer",
	})
	if st != http.StatusOK {
		t.Fatalf("CreateReport = %d: %s", st, raw)
	}
	var created struct {
		Report TrailReportDto `json:"report"`
	}
	if err := json.Unmarshal(raw, &created); err != nil || created.Report.ID == "" {
		t.Fatalf("decode report: %v (%s)", err, raw)
	}

	// The collection stays cached but its table is gone: the purge query fails.
	if _, err := app.DB().NewQuery("DROP TABLE push_subscriptions").Execute(); err != nil {
		t.Fatalf("drop push_subscriptions: %v", err)
	}
	if err := purgeIdlePushSubscriptions(app, handler.memoryStore(), t0); err == nil {
		t.Fatal("precondition: purgeIdlePushSubscriptions must fail without its table")
	}

	curTime = t0.Add(4 * time.Hour)
	if err := RunTrailLiveGC(app, hub, curTime); err != nil {
		t.Fatalf("RunTrailLiveGC aborted on push purge failure: %v", err)
	}
	rep, err := app.FindRecordById("trail_reports", created.Report.ID)
	if err != nil {
		t.Fatal(err)
	}
	if got := rep.GetString("condition_status"); got != "resolved" {
		t.Fatalf("expired report condition_status = %q, want resolved (GC stopped early)", got)
	}
}

// TestPushSubscribeRejectsForeignDeviceHijack: once deviceA owns endpoint E,
// deviceB cannot re-register E (403) and the stored row keeps deviceA's keys;
// deviceA itself can still update E.
func TestPushSubscribeRejectsForeignDeviceHijack(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())

	const endpoint = "https://fcm.googleapis.com/fcm/send/hijack-target"
	subscribe := func(device, p256dh, auth string) (int, string) {
		t.Helper()
		st, raw := invokeLiveHandler(t, app, handler.PushSubscribe, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/push/subscribe",
			body:       fmt.Sprintf(`{"endpoint":%q,"p256dh":%q,"auth":%q,"lat":45.44,"lon":25.45}`, endpoint, p256dh, auth),
			secret:     testLiveSecret,
			deviceHash: device,
		})
		return st, string(raw)
	}
	assertOwner := func(device, p256dh, auth string) {
		t.Helper()
		rec, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", endpoint)
		if err != nil {
			t.Fatalf("subscription row missing: %v", err)
		}
		if got := rec.GetString("device_hash"); got != device {
			t.Fatalf("device_hash = %q, want %q", got, device)
		}
		if rec.GetString("p256dh") != p256dh || rec.GetString("auth") != auth {
			t.Fatalf("keys = %q/%q, want %q/%q", rec.GetString("p256dh"), rec.GetString("auth"), p256dh, auth)
		}
		mem, ok := handler.readyStore(app).GetPushSub(endpoint)
		if !ok || mem.DeviceHash != device || mem.P256dh != p256dh || mem.Auth != auth {
			t.Fatalf("memory entry = %+v (ok=%v), want owner %q keys %q/%q", mem, ok, device, p256dh, auth)
		}
	}

	if st, raw := subscribe("dev-a", "a-p256dh", "a-auth"); st != http.StatusOK {
		t.Fatalf("deviceA subscribe = %d: %s", st, raw)
	}
	assertOwner("dev-a", "a-p256dh", "a-auth")

	if st, raw := subscribe("dev-b", "b-p256dh", "b-auth"); st != http.StatusForbidden {
		t.Fatalf("deviceB hijack = %d (%s), want 403", st, raw)
	}
	assertOwner("dev-a", "a-p256dh", "a-auth")

	if st, raw := subscribe("dev-a", "a2-p256dh", "a2-auth"); st != http.StatusOK {
		t.Fatalf("deviceA re-subscribe = %d: %s", st, raw)
	}
	assertOwner("dev-a", "a2-p256dh", "a2-auth")
}

// TestPushSubscribeRejectsNonAllowlistedPushHosts: public https URLs that are
// not a known Web Push service (or are lookalikes of one) are refused.
func TestPushSubscribeRejectsNonAllowlistedPushHosts(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())

	for _, endpoint := range []string{
		"https://push.example/browser-1",
		"https://evil.com/fcm/send/abc",
		"https://fcm.googleapis.com.evil.com/fcm/send/abc",
		"https://attacker.fcm.googleapis.com/fcm/send/abc",
		"https://push.services.mozilla.com/wpush/v2/x",
		"https://notify.windows.com/w/?token=abc",
		"https://push.apple.com/QK1x",
		"https://fcm.googleapis.com:8443/fcm/send/abc",
		"https://1.1.1.1/push",
		"https://192.168.1.10/push",
		"http://updates.push.services.mozilla.com/wpush/v2/x",
	} {
		st, raw := invokeLiveHandler(t, app, handler.PushSubscribe, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/push/subscribe",
			body:       pushSubscribeBody(endpoint),
			secret:     testLiveSecret,
			deviceHash: "dev-allowlist",
		})
		if st != http.StatusBadRequest {
			t.Fatalf("PushSubscribe(%q) = %d (%s), want 400", endpoint, st, raw)
		}
		if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", endpoint); err == nil {
			t.Fatalf("rejected endpoint %q was persisted", endpoint)
		}
		if _, ok := handler.readyStore(app).GetPushSub(endpoint); ok {
			t.Fatalf("rejected endpoint %q reached the memory store", endpoint)
		}
	}
}

// TestPublicSosPushDeletesStaleEndpointsFromDBAndMemory: when the native SOS
// push dispatch gets 404/410 from the push service, the endpoint is removed
// from both push_subscriptions and the LiveMemoryStore; healthy ones stay.
func TestPublicSosPushDeletesStaleEndpointsFromDBAndMemory(t *testing.T) {
	var delivered atomic.Int32
	pushSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasSuffix(r.URL.Path, "/gone"):
			w.WriteHeader(http.StatusGone)
		case strings.HasSuffix(r.URL.Path, "/missing"):
			w.WriteHeader(http.StatusNotFound)
		default:
			delivered.Add(1)
			w.WriteHeader(http.StatusCreated)
		}
	}))
	defer pushSrv.Close()

	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	handler.Vapid = live.NewVapidDispatcher(app.DataDir(), pushClientRoutedTo(pushSrv))
	handler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	handler.ActorCache = NewActorIDCache(0)
	registerTrailLiveRouterGroups(pbRouter, handler)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}

	_, subPub, err := live.GenerateTestSubscriberKeys()
	if err != nil {
		t.Fatalf("GenerateTestSubscriberKeys: %v", err)
	}
	const (
		okEP      = "https://fcm.googleapis.com/fcm/send/ok"
		goneEP    = "https://updates.push.services.mozilla.com/wpush/v2/gone"
		missingEP = "https://fcm.googleapis.com/fcm/send/missing"
	)
	for i, ep := range []string{okEP, goneEP, missingEP} {
		body, _ := json.Marshal(map[string]any{
			"endpoint": ep,
			"keys":     map[string]string{"p256dh": subPub, "auth": "dGVzdC1hdXRoLTE2Ynl0ZXM"},
			"lat":      45.4085,
			"lon":      25.5425,
			"trailId":  "bucegi-stale",
		})
		req := httptest.NewRequest(http.MethodPost, "/api/v1/live/push/subscribe", strings.NewReader(string(body)))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Device-Token", strings.Repeat(string(rune('b'+i)), 64))
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("subscribe %s = %d: %s", ep, rec.Code, rec.Body.String())
		}
	}

	req := httptest.NewRequest(http.MethodPost, "/api/v1/live/sos",
		strings.NewReader(`{"trailId":"bucegi-stale","reason":"injury","lat":45.4080,"lon":25.5420}`))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Device-Token", strings.Repeat("a", 64))
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("public SOS = %d: %s", rec.Code, rec.Body.String())
	}

	store := handler.memoryStore()
	gone := func(ep string) bool {
		_, dbErr := app.FindFirstRecordByData("push_subscriptions", "endpoint", ep)
		_, inMem := store.GetPushSub(ep)
		return dbErr != nil && !inMem
	}
	deadline := time.Now().Add(10 * time.Second)
	for !(gone(goneEP) && gone(missingEP) && delivered.Load() == 1) {
		if time.Now().After(deadline) {
			t.Fatalf("stale endpoints not purged: gone=%v missing=%v delivered=%d", gone(goneEP), gone(missingEP), delivered.Load())
		}
		time.Sleep(20 * time.Millisecond)
	}
	if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", okEP); err != nil {
		t.Fatalf("healthy endpoint removed from DB: %v", err)
	}
	if _, ok := store.GetPushSub(okEP); !ok {
		t.Fatal("healthy endpoint removed from memory store")
	}
}

func TestPushStaleEndpointsInternalRouteAuthValidationAndDeletion(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	handler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	handler.ActorCache = NewActorIDCache(0)
	registerTrailLiveRouterGroups(pbRouter, handler)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}

	callMux := func(method, target, body, secret, deviceHash, deviceToken string) (int, []byte) {
		t.Helper()
		req := httptest.NewRequest(method, target, strings.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		if secret != "" {
			req.Header.Set("X-Internal-Secret", secret)
		}
		if deviceHash != "" {
			req.Header.Set("X-Device-Hash", deviceHash)
		}
		if deviceToken != "" {
			req.Header.Set("X-Device-Token", deviceToken)
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		return rec.Code, rec.Body.Bytes()
	}

	const sampleEP = "https://fcm.googleapis.com/fcm/send/stale-auth-check"

	// 1. Missing or wrong X-Internal-Secret must be rejected (401/403) both via mux and direct handler.
	for _, secret := range []string{"", "wrong-secret"} {
		st, raw := callMux(http.MethodPost, "/live/push/stale", fmt.Sprintf(`{"endpoint":%q}`, sampleEP), secret, "", "")
		if st != http.StatusUnauthorized && st != http.StatusForbidden {
			t.Fatalf("mux POST /live/push/stale secret=%q -> %d (%s), want 401/403", secret, st, raw)
		}
		st, raw = invokeLiveHandler(t, app, handler.ReportStalePushEndpoints, liveCallOptions{
			method: http.MethodPost,
			target: "/live/push/stale",
			body:   fmt.Sprintf(`{"endpoint":%q}`, sampleEP),
			secret: secret,
		})
		if st != http.StatusUnauthorized && st != http.StatusForbidden {
			t.Fatalf("direct ReportStalePushEndpoints secret=%q -> %d (%s), want 401/403", secret, st, raw)
		}
	}

	// 2. Public route /api/v1/live/push/stale MUST NOT be exposed (404/405).
	st, raw := callMux(
		http.MethodPost,
		"/api/v1/live/push/stale",
		fmt.Sprintf(`{"endpoint":%q}`, sampleEP),
		testLiveSecret,
		"",
		strings.Repeat("a", 64),
	)
	if st != http.StatusNotFound && st != http.StatusMethodNotAllowed {
		t.Fatalf("POST /api/v1/live/push/stale = %d (%s), want 404/405 (must not be exposed publicly)", st, raw)
	}

	// H.4-2: oversize body is rejected before decoding.
	big := `{"endpoints":["` + strings.Repeat("a", maxPublicLiveJSONBodyBytes+1) + `"]}`
	if st, raw := callMux(http.MethodPost, "/live/push/stale", big, testLiveSecret, "", ""); st != http.StatusBadRequest && st != http.StatusRequestEntityTooLarge {
		t.Fatalf("oversize body -> %d (%s), want 400/413", st, raw)
	}

	// 3. Empty / whitespace-only / invalid JSON payloads return 400.
	for _, badBody := range []string{
		`{}`,
		`{"endpoint":"   "}`,
		`{"endpoints":[]}`,
		`{"endpoints":["", "  \t "]}`,
		`{not-json`,
	} {
		st, raw = callMux(http.MethodPost, "/live/push/stale", badBody, testLiveSecret, "", "")
		if st != http.StatusBadRequest {
			t.Fatalf("POST /live/push/stale body=%s -> %d (%s), want 400", badBody, st, raw)
		}
	}

	// 4. Seed subscriptions owned by different devices + a healthy keep subscription + a RAM-only entry.
	const (
		epSingle  = "https://fcm.googleapis.com/fcm/send/stale-single"
		epBatch1  = "https://updates.push.services.mozilla.com/wpush/v2/stale-b1"
		epBatch2  = "https://web.push.apple.com/stale-b2"
		epCombo1  = "https://fcm.googleapis.com/fcm/send/stale-combo-1"
		epCombo2  = "https://fcm.googleapis.com/fcm/send/stale-combo-2"
		epRamOnly = "https://fcm.googleapis.com/fcm/send/stale-ram-only"
		epKeep    = "https://fcm.googleapis.com/fcm/send/stale-keep"
	)
	for i, ep := range []string{epSingle, epBatch1, epBatch2, epCombo1, epCombo2, epKeep} {
		subSt, subRaw := invokeLiveHandler(t, app, handler.PushSubscribe, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/push/subscribe",
			body:       pushSubscribeBody(ep),
			secret:     testLiveSecret,
			deviceHash: fmt.Sprintf("dev-owner-%d", i),
		})
		if subSt != http.StatusOK {
			t.Fatalf("PushSubscribe(%s) = %d: %s", ep, subSt, subRaw)
		}
	}
	store := handler.readyStore(app)
	store.UpsertPushSub(live.PushSubEntry{
		DeviceHash: "dev-ram-only",
		Endpoint:   epRamOnly,
		P256dh:     "k",
		Auth:       "a",
		LastSeen:   time.Now().UTC(),
	}, true)

	assertGone := func(ep string) {
		t.Helper()
		if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", ep); err == nil {
			t.Fatalf("stale endpoint %q survived in DB", ep)
		}
		if _, ok := store.GetPushSub(ep); ok {
			t.Fatalf("stale endpoint %q survived in RAM", ep)
		}
	}
	assertPresent := func(ep string) {
		t.Helper()
		if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", ep); err != nil {
			t.Fatalf("healthy endpoint %q missing from DB: %v", ep, err)
		}
		if _, ok := store.GetPushSub(ep); !ok {
			t.Fatalf("healthy endpoint %q missing from RAM", ep)
		}
	}

	// Single endpoint deletion with empty X-Device-Hash.
	st, raw = callMux(http.MethodPost, "/live/push/stale", fmt.Sprintf(`{"endpoint":"  %s  "}`, epSingle), testLiveSecret, "", "")
	if st != http.StatusOK {
		t.Fatalf("single stale delete = %d (%s), want 200", st, raw)
	}
	var resp struct {
		OK      bool `json:"ok"`
		Deleted int  `json:"deleted"`
	}
	if err := json.Unmarshal(raw, &resp); err != nil || !resp.OK || resp.Deleted != 1 {
		t.Fatalf("single stale delete body = %s, want {ok:true, deleted:1}", raw)
	}
	assertGone(epSingle)
	assertPresent(epKeep)

	// Multiple endpoints deletion with arbitrary (non-owner) X-Device-Hash, duplicates, blanks, RAM-only, and unknown.
	batchPayload, _ := json.Marshal(map[string]any{
		"endpoints": []string{
			epBatch1,
			"  " + epBatch2 + "  ",
			epBatch1,
			"",
			"   ",
			epRamOnly,
			"https://fcm.googleapis.com/fcm/send/does-not-exist",
		},
	})
	st, raw = callMux(http.MethodPost, "/live/push/stale", string(batchPayload), testLiveSecret, "dev-arbitrary-sos-sender", "")
	if st != http.StatusOK {
		t.Fatalf("batch stale delete = %d (%s), want 200", st, raw)
	}
	resp.OK = false
	resp.Deleted = -1
	if err := json.Unmarshal(raw, &resp); err != nil || !resp.OK || resp.Deleted != 2 {
		t.Fatalf("batch stale delete body = %s, want {ok:true, deleted:2}", raw)
	}
	assertGone(epBatch1)
	assertGone(epBatch2)
	assertGone(epRamOnly)
	assertPresent(epKeep)

	// Combined endpoint + endpoints payload.
	comboPayload, _ := json.Marshal(map[string]any{
		"endpoint":  epCombo1,
		"endpoints": []string{epCombo2, epCombo1},
	})
	st, raw = callMux(http.MethodPost, "/live/push/stale", string(comboPayload), testLiveSecret, "", "")
	if st != http.StatusOK {
		t.Fatalf("combo stale delete = %d (%s), want 200", st, raw)
	}
	resp.OK = false
	resp.Deleted = -1
	if err := json.Unmarshal(raw, &resp); err != nil || !resp.OK || resp.Deleted != 2 {
		t.Fatalf("combo stale delete body = %s, want {ok:true, deleted:2}", raw)
	}
	assertGone(epCombo1)
	assertGone(epCombo2)
	assertPresent(epKeep)

	// 5. Batch cap at 100 endpoints: seed 105 endpoints, send all 105 -> only first 100 deleted.
	col, err := app.FindCollectionByNameOrId("push_subscriptions")
	if err != nil {
		t.Fatal(err)
	}
	const totalSeeded = 105
	batchAll := make([]string, 0, totalSeeded)
	for i := 0; i < totalSeeded; i++ {
		ep := fmt.Sprintf("https://fcm.googleapis.com/fcm/send/cap-%03d", i)
		batchAll = append(batchAll, ep)
		rec := core.NewRecord(col)
		rec.Set("endpoint", ep)
		rec.Set("device_hash", fmt.Sprintf("dev-cap-%03d", i))
		rec.Set("p256dh", "k")
		rec.Set("auth", "a")
		rec.Set("last_seen", toPBDateTime(time.Now().UTC()))
		if err := app.Save(rec); err != nil {
			t.Fatalf("seed cap %d: %v", i, err)
		}
		store.UpsertPushSub(live.PushSubEntry{
			ID: rec.Id, DeviceHash: fmt.Sprintf("dev-cap-%03d", i), Endpoint: ep, P256dh: "k", Auth: "a", LastSeen: time.Now().UTC(),
		}, true)
	}
	capPayload, _ := json.Marshal(map[string]any{"endpoints": batchAll})
	st, raw = callMux(http.MethodPost, "/live/push/stale", string(capPayload), testLiveSecret, "", "")
	if st != http.StatusOK {
		t.Fatalf("cap stale delete = %d (%s), want 200", st, raw)
	}
	resp.OK = false
	resp.Deleted = -1
	if err := json.Unmarshal(raw, &resp); err != nil || !resp.OK || resp.Deleted != 100 {
		t.Fatalf("cap stale delete body = %s, want {ok:true, deleted:100}", raw)
	}
	for i := 0; i < 100; i++ {
		assertGone(batchAll[i])
	}
	for i := 100; i < totalSeeded; i++ {
		assertPresent(batchAll[i])
	}
	assertPresent(epKeep)
}

func TestGCPurgesDisallowedPushSubscriptionsFromDBAndRAM(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	now := time.Now().UTC()

	col, err := app.FindCollectionByNameOrId("push_subscriptions")
	if err != nil {
		t.Fatal(err)
	}
	seedDB := func(endpoint, device string) {
		t.Helper()
		rec := core.NewRecord(col)
		rec.Set("endpoint", endpoint)
		rec.Set("device_hash", device)
		rec.Set("p256dh", "k")
		rec.Set("auth", "a")
		rec.Set("lat", 45.44)
		rec.Set("lon", 25.45)
		rec.Set("last_seen", toPBDateTime(now))
		if err := app.Save(rec); err != nil {
			t.Fatalf("seed %s: %v", endpoint, err)
		}
	}

	const (
		evilDB       = "https://evil.example/push"
		loopbackDB   = "http://127.0.0.1/push"
		spoofDB      = "https://fcm.googleapis.com.evil.com/fcm/send/spoof"
		dbOnlyBad    = "https://db-only.evil.example/push"
		ramOnlyBad1  = "https://attacker.internal/push"
		ramOnlyBad2  = "http://169.254.169.254/latest/meta-data"
		fcmFresh     = "https://fcm.googleapis.com/fcm/send/fresh-allowed"
		appleFresh   = "https://web.push.apple.com/QK1x-fresh-allowed"
		mozillaFresh = "https://updates.push.services.mozilla.com/wpush/v2/fresh-allowed"
		ramOnlyOK    = "https://wns2-par02p.notify.windows.com/w/?token=ram-allowed"
	)

	seedDB(evilDB, "dev-evil")
	seedDB(loopbackDB, "dev-loopback")
	seedDB(spoofDB, "dev-spoof")
	seedDB(fcmFresh, "dev-fcm")
	seedDB(appleFresh, "dev-apple")
	seedDB(mozillaFresh, "dev-mozilla")

	// Hydrate RAM store from DB, then also add RAM-only entries and a post-hydration DB-only bad row.
	store := handler.readyStore(app)
	seedDB(dbOnlyBad, "dev-db-only-bad")
	store.UpsertPushSub(live.PushSubEntry{DeviceHash: "dev-ram-bad-1", Endpoint: ramOnlyBad1, P256dh: "k", Auth: "a", LastSeen: now}, true)
	store.UpsertPushSub(live.PushSubEntry{DeviceHash: "dev-ram-bad-2", Endpoint: ramOnlyBad2, P256dh: "k", Auth: "a", LastSeen: now}, true)
	store.UpsertPushSub(live.PushSubEntry{DeviceHash: "dev-ram-ok", Endpoint: ramOnlyOK, P256dh: "k", Auth: "a", LastSeen: now}, true)

	if err := RunTrailLiveGC(app, hub, now); err != nil {
		t.Fatalf("RunTrailLiveGC: %v", err)
	}

	for _, ep := range []string{evilDB, loopbackDB, spoofDB, dbOnlyBad, ramOnlyBad1, ramOnlyBad2} {
		if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", ep); err == nil {
			t.Fatalf("disallowed endpoint %q survived in DB after GC", ep)
		}
		if _, ok := store.GetPushSub(ep); ok {
			t.Fatalf("disallowed endpoint %q survived in RAM after GC", ep)
		}
	}

	for _, ep := range []string{fcmFresh, appleFresh, mozillaFresh} {
		if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", ep); err != nil {
			t.Fatalf("fresh allowlisted endpoint %q missing from DB after GC: %v", ep, err)
		}
		if _, ok := store.GetPushSub(ep); !ok {
			t.Fatalf("fresh allowlisted endpoint %q missing from RAM after GC", ep)
		}
	}
	if _, ok := store.GetPushSub(ramOnlyOK); !ok {
		t.Fatalf("fresh allowlisted RAM-only endpoint %q missing from RAM after GC", ramOnlyOK)
	}

	// Second GC tick 2 minutes later skips the full SQLite table scan (hourly throttle),
	// then a tick >1 hour later runs it again.
	const lateBad = "https://late-bad.evil.example/push"
	seedDB(lateBad, "dev-late-bad")
	if err := RunTrailLiveGC(app, hub, now.Add(2*time.Minute)); err != nil {
		t.Fatalf("RunTrailLiveGC +2m: %v", err)
	}
	if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", lateBad); err != nil {
		t.Fatalf("expected 2-min GC tick to skip full DB disallowed scan, but %q was deleted", lateBad)
	}
	if err := RunTrailLiveGC(app, hub, now.Add(61*time.Minute)); err != nil {
		t.Fatalf("RunTrailLiveGC +61m: %v", err)
	}
	if _, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", lateBad); err == nil {
		t.Fatalf("expected hourly GC tick to purge disallowed DB endpoint %q", lateBad)
	}
}

func TestPurgeIdlePushSubscriptionsUsesLastSeenIndex(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	cutoffStr := toPBDateTime(time.Now().UTC().Add(-pushSubscriptionMaxIdle)).String()

	type planRow struct {
		Detail string `db:"detail"`
	}
	var plan []planRow
	err := app.DB().NewQuery(
		"EXPLAIN QUERY PLAN SELECT id, endpoint FROM push_subscriptions " +
			"WHERE (last_seen > '' AND last_seen < {:cutoff}) " +
			"OR (last_seen = '' AND COALESCE(NULLIF(updated, ''), created) < {:cutoff})",
	).Bind(dbx.Params{"cutoff": cutoffStr}).All(&plan)
	if err != nil {
		t.Fatalf("EXPLAIN QUERY PLAN: %v", err)
	}
	usedIndex := false
	for _, row := range plan {
		if strings.Contains(row.Detail, "idx_push_subscriptions_last_seen") {
			usedIndex = true
			break
		}
	}
	if !usedIndex {
		t.Fatalf("expected purgeIdlePushSubscriptions query to use idx_push_subscriptions_last_seen, got plan: %+v", plan)
	}
}
