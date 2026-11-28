package routes

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/live"
)

func buildPublicLiveTestMux(t *testing.T, pushClient *http.Client) (http.Handler, *TrailLiveHandler) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	handler.Vapid = live.NewVapidDispatcher(app.DataDir(), pushClient)
	handler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	handler.ActorCache = NewActorIDCache(0)

	registerTrailLiveRouterGroups(pbRouter, handler)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}
	return mux, handler
}

func TestPublicLiveHeartbeatValidatesDeviceTokenStripsSpoofedHeadersAndRateLimits(t *testing.T) {
	mux, _ := buildPublicLiveTestMux(t, nil)
	validToken := strings.Repeat("d", 64)

	// 1. Missing X-Device-Token -> 400 {"message":"invalid_device_token"} even if attacker spoofs X-Device-Hash + X-Internal-Secret
	spoofReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/heartbeat", strings.NewReader(`{"lat":45.408,"lon":25.542}`))
	spoofReq.Header.Set("Content-Type", "application/json")
	spoofReq.Header.Set("X-Device-Hash", strings.Repeat("f", 64))
	spoofReq.Header.Set("X-Internal-Secret", testLiveSecret)
	spoofRec := httptest.NewRecorder()
	mux.ServeHTTP(spoofRec, spoofReq)
	if spoofRec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 when X-Device-Token is missing despite spoofed headers, got %d (%s)", spoofRec.Code, spoofRec.Body.String())
	}

	// 2. 6 valid heartbeats in 60s -> 200 OK; 7th -> 429 + Retry-After
	for i := 0; i < 6; i++ {
		req := httptest.NewRequest(http.MethodPost, "/api/v1/live/heartbeat", strings.NewReader(`{"lat":45.408,"lon":25.542,"inNavigation":true}`))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Device-Token", validToken)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("heartbeat #%d expected 200, got %d: %s", i+1, rec.Code, rec.Body.String())
		}
	}

	req7 := httptest.NewRequest(http.MethodPost, "/api/v1/live/heartbeat", strings.NewReader(`{"lat":45.408,"lon":25.542}`))
	req7.Header.Set("Content-Type", "application/json")
	req7.Header.Set("X-Device-Token", validToken)
	rec7 := httptest.NewRecorder()
	mux.ServeHTTP(rec7, req7)
	if rec7.Code != http.StatusTooManyRequests {
		t.Fatalf("expected 429 on 7th heartbeat in 60s, got %d: %s", rec7.Code, rec7.Body.String())
	}
	if rec7.Header().Get("Retry-After") == "" {
		t.Fatalf("expected Retry-After header on 429 response")
	}
}

func TestPublicLiveSosDispatchesNativeWebPushAndNeverLeaksPushTargets(t *testing.T) {
	var pushReceived atomic.Int32
	doneCh := make(chan struct{}, 1)
	pushSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		pushReceived.Add(1)
		w.WriteHeader(http.StatusCreated)
		select {
		case doneCh <- struct{}{}:
		default:
		}
	}))
	defer pushSrv.Close()

	// Endpoints must be public https URLs; route them to the local push server.
	mux, _ := buildPublicLiveTestMux(t, pushClientRoutedTo(pushSrv))

	// 1. Verify GET /api/v1/live/push/vapid-public-key
	vapidReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/push/vapid-public-key", nil)
	vapidRec := httptest.NewRecorder()
	mux.ServeHTTP(vapidRec, vapidReq)
	if vapidRec.Code != http.StatusOK {
		t.Fatalf("vapid-public-key expected 200, got %d: %s", vapidRec.Code, vapidRec.Body.String())
	}
	var vapidBody map[string]string
	_ = json.Unmarshal(vapidRec.Body.Bytes(), &vapidBody)
	if len(vapidBody["publicKey"]) < 60 {
		t.Fatalf("expected valid publicKey, got %v", vapidBody)
	}

	// 2. Nearby hiker B subscribes to Web Push
	_, subPub, err := live.GenerateTestSubscriberKeys()
	if err != nil {
		t.Fatalf("GenerateTestSubscriberKeys: %v", err)
	}
	hikerBToken := strings.Repeat("b", 64)
	subBody, _ := json.Marshal(map[string]any{
		"endpoint": "https://fcm.googleapis.com/fcm/send/notify-b",
		"keys": map[string]string{
			"p256dh": subPub,
			"auth":   "dGVzdC1hdXRoLTE2Ynl0ZXM",
		},
		"lat":     45.4085,
		"lon":     25.5425,
		"trailId": "bucegi-1",
	})
	subReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/push/subscribe", strings.NewReader(string(subBody)))
	subReq.Header.Set("Content-Type", "application/json")
	subReq.Header.Set("X-Device-Token", hikerBToken)
	subRec := httptest.NewRecorder()
	mux.ServeHTTP(subRec, subReq)
	if subRec.Code != http.StatusOK {
		t.Fatalf("push subscribe expected 200, got %d: %s", subRec.Code, subRec.Body.String())
	}

	// 3. Hiker A triggers POST /api/v1/live/sos
	hikerAToken := strings.Repeat("a", 64)
	sosReq := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/sos",
		strings.NewReader(`{"trailId":"bucegi-1","reason":"injury","message":"Ajutor","lat":45.4080,"lon":25.5420,"ele":2100}`),
	)
	sosReq.Header.Set("Content-Type", "application/json")
	sosReq.Header.Set("X-Device-Token", hikerAToken)
	sosRec := httptest.NewRecorder()
	mux.ServeHTTP(sosRec, sosReq)
	if sosRec.Code != http.StatusOK {
		t.Fatalf("public POST /api/v1/live/sos expected 200, got %d: %s", sosRec.Code, sosRec.Body.String())
	}

	// CRITICAL SECURITY INVARIANT: public response MUST NEVER contain pushTargets!
	var sosResp map[string]any
	if err := json.Unmarshal(sosRec.Body.Bytes(), &sosResp); err != nil {
		t.Fatalf("unmarshal sos response: %v", err)
	}
	if _, leaked := sosResp["pushTargets"]; leaked {
		t.Fatalf("SECURITY VIOLATION: public /api/v1/live/sos leaked subscriber pushTargets: %s", sosRec.Body.String())
	}
	if sosResp["sos"] == nil {
		t.Fatalf("expected sos object in response, got %v", sosResp)
	}

	<-doneCh
	if pushReceived.Load() != 1 {
		t.Fatalf("expected 1 native Go Web Push notification dispatched, got %d", pushReceived.Load())
	}
}

func TestPublicLiveGroupPrivacyAndSSERequiresMember(t *testing.T) {
	mux, _ := buildPublicLiveTestMux(t, nil)
	creatorToken := strings.Repeat("c", 64)
	strangerToken := strings.Repeat("s", 64)

	// 1. Creator creates a group via public route -> 8-char code.
	createReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups", strings.NewReader(`{"displayName":"Creator","lat":45.4,"lon":25.5}`))
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", creatorToken)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK {
		t.Fatalf("public CreateGroup = %d: %s", createRec.Code, createRec.Body.String())
	}
	var created GroupSessionDto
	_ = json.Unmarshal(createRec.Body.Bytes(), &created)
	if len(created.Code) != 8 {
		t.Fatalf("public group code len = %d (%q), want 8", len(created.Code), created.Code)
	}

	// 2. Non-member GET /api/v1/live/groups/{code} gets only {"code", "member_count"}.
	getReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/groups/"+created.Code, nil)
	getReq.Header.Set("X-Device-Token", strangerToken)
	getRec := httptest.NewRecorder()
	mux.ServeHTTP(getRec, getReq)
	if getRec.Code != http.StatusOK {
		t.Fatalf("public non-member GetGroup = %d: %s", getRec.Code, getRec.Body.String())
	}
	var nonMember map[string]any
	_ = json.Unmarshal(getRec.Body.Bytes(), &nonMember)
	if len(nonMember) != 2 || nonMember["code"] != created.Code || nonMember["member_count"] != float64(1) {
		t.Fatalf("public non-member GetGroup = %s, want only {code, member_count}", getRec.Body.String())
	}

	// 3. Non-member SSE stream with groupCode -> 403.
	sseReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/stream?groupCode="+created.Code+"&deviceToken="+strangerToken, nil)
	sseRec := httptest.NewRecorder()
	mux.ServeHTTP(sseRec, sseReq)
	if sseRec.Code != http.StatusForbidden {
		t.Fatalf("public non-member group SSE = %d, want 403 (body: %s)", sseRec.Code, sseRec.Body.String())
	}

	// 4. Anonymous SSE stream with groupCode -> 403.
	anonReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/stream?groupCode="+created.Code, nil)
	anonRec := httptest.NewRecorder()
	mux.ServeHTTP(anonRec, anonReq)
	if anonRec.Code != http.StatusForbidden {
		t.Fatalf("public anonymous group SSE = %d, want 403 (body: %s)", anonRec.Code, anonRec.Body.String())
	}
}

func TestPublicLiveSosReplayNotRateLimited(t *testing.T) {
	mux, _ := buildPublicLiveTestMux(t, nil)
	deviceToken := strings.Repeat("e", 64)

	postSos := func(clientSosID, claimSecret string) *httptest.ResponseRecorder {
		body, _ := json.Marshal(map[string]any{
			"clientSosId":    clientSosID,
			"sosClaimSecret": claimSecret,
			"trailId":        "bucegi-1",
			"reason":         "injury",
			"message":        "Need help",
			"lat":            45.4080,
			"lon":            25.5420,
			"ele":            2100,
		})
		req := httptest.NewRequest(http.MethodPost, "/api/v1/live/sos", strings.NewReader(string(body)))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Device-Token", deviceToken)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		return rec
	}

	cid1 := "0123456789abcdef"
	sec1 := "00112233445566778899aabbccddeeff"

	// Initial creation -> 200 (consumes 1 of 3 slots).
	rec1 := postSos(cid1, sec1)
	if rec1.Code != http.StatusOK {
		t.Fatalf("initial SOS = %d: %s", rec1.Code, rec1.Body.String())
	}
	var first struct {
		Sos SosAlertDto `json:"sos"`
	}
	_ = json.Unmarshal(rec1.Body.Bytes(), &first)
	if first.Sos.ID == "" {
		t.Fatalf("expected non-empty SOS ID: %s", rec1.Body.String())
	}

	// 5 replays of the same clientSosId -> ALL 200 and same alert ID (do NOT consume rate limit).
	for i := 1; i <= 5; i++ {
		replayRec := postSos(cid1, sec1)
		if replayRec.Code != http.StatusOK {
			t.Fatalf("SOS replay #%d = %d, want 200 (body: %s)", i, replayRec.Code, replayRec.Body.String())
		}
		var replayed struct {
			Sos SosAlertDto `json:"sos"`
		}
		_ = json.Unmarshal(replayRec.Body.Bytes(), &replayed)
		if replayed.Sos.ID != first.Sos.ID {
			t.Fatalf("replay #%d returned different SOS ID %q, want %q", i, replayed.Sos.ID, first.Sos.ID)
		}
	}

	// Replays did not exhaust the 5-per-15m rate limit: 4 more distinct SOS alerts succeed.
	for idx, cid := range []string{"1111111111111111", "2222222222222222", "4444444444444444", "5555555555555555"} {
		rec := postSos(cid, sec1)
		if rec.Code != http.StatusOK {
			t.Fatalf("distinct SOS #%d = %d, want 200 (replays should not consume quota): %s", idx+2, rec.Code, rec.Body.String())
		}
	}

	// 6th distinct SOS alert exceeds the 5-per-15m limit -> 429.
	rec4 := postSos("3333333333333333", sec1)
	if rec4.Code != http.StatusTooManyRequests {
		t.Fatalf("6th distinct SOS = %d, want 429 (body: %s)", rec4.Code, rec4.Body.String())
	}
	if rec4.Header().Get("Retry-After") == "" {
		t.Fatal("expected Retry-After header on 429")
	}

	// Even after hitting 429 for new alerts, replaying existing cid1 still returns 200!
	recReplayAfterLimit := postSos(cid1, sec1)
	if recReplayAfterLimit.Code != http.StatusOK {
		t.Fatalf("replay of existing SOS after rate limit = %d, want 200 (body: %s)", recReplayAfterLimit.Code, recReplayAfterLimit.Body.String())
	}
}

type liveTestLogBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *liveTestLogBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *liveTestLogBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

func (b *liveTestLogBuffer) Reset() {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.buf.Reset()
}

type liveLogCaptureApp struct {
	core.App
	logger *slog.Logger
}

func (a *liveLogCaptureApp) Logger() *slog.Logger {
	return a.logger
}

func TestPublicLiveStreamHeaderAndQueryFallbackDeprecation(t *testing.T) {
	baseApp := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	var logBuf liveTestLogBuffer
	captureApp := &liveLogCaptureApp{
		App:    baseApp,
		logger: slog.New(slog.NewTextHandler(&logBuf, &slog.HandlerOptions{Level: slog.LevelDebug})),
	}

	pbRouter, err := apis.NewRouter(captureApp)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	handler.Vapid = live.NewVapidDispatcher(baseApp.DataDir(), nil)
	handler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	handler.ActorCache = NewActorIDCache(0)

	registerTrailLiveRouterGroups(pbRouter, handler)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}

	srv := httptest.NewServer(mux)
	defer srv.Close()

	memberToken := strings.Repeat("m", 64)
	strangerToken := strings.Repeat("s", 64)

	// Create a group so SSE groupCode subscription proves device-token auth succeeded.
	createReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups", strings.NewReader(`{"displayName":"Leader","lat":45.4,"lon":25.5}`))
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", memberToken)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK {
		t.Fatalf("CreateGroup = %d: %s", createRec.Code, createRec.Body.String())
	}
	var created GroupSessionDto
	if err := json.Unmarshal(createRec.Body.Bytes(), &created); err != nil {
		t.Fatalf("decode CreateGroup: %v", err)
	}

	openSSE := func(rawURL, headerToken string) (int, string, string) {
		t.Helper()
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		defer cancel()
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, srv.URL+rawURL, nil)
		if err != nil {
			t.Fatalf("NewRequest: %v", err)
		}
		if headerToken != "" {
			req.Header.Set("X-Device-Token", headerToken)
		}
		resp, err := srv.Client().Do(req)
		if err != nil {
			t.Fatalf("GET %s: %v", rawURL, err)
		}
		defer resp.Body.Close()

		line, _ := bufio.NewReader(resp.Body).ReadString('\n')
		cancel()
		return resp.StatusCode, resp.Header.Get("Content-Type"), line
	}

	// 1. Header-only X-Device-Token works for SSE with NO deprecation warning.
	logBuf.Reset()
	status, ct, firstLine := openSSE("/api/v1/live/stream?groupCode="+created.Code, memberToken)
	if status != http.StatusOK {
		t.Fatalf("header-only SSE status = %d, want 200", status)
	}
	if !strings.HasPrefix(ct, "text/event-stream") {
		t.Fatalf("header-only SSE Content-Type = %q, want text/event-stream", ct)
	}
	if !strings.Contains(firstLine, "connected") {
		t.Fatalf("header-only SSE first line = %q, want connected event", firstLine)
	}
	if logs := logBuf.String(); strings.Contains(strings.ToLower(logs), "deprecated") {
		t.Fatalf("header-only SSE logged unexpected deprecation warning: %s", logs)
	}

	// 2. Query-param fallback (?deviceToken=) still works (browser EventSource cannot send headers), logs NO warning and never leaks the token.
	logBuf.Reset()
	status, ct, firstLine = openSSE("/api/v1/live/stream?groupCode="+created.Code+"&deviceToken="+memberToken, "")
	if status != http.StatusOK {
		t.Fatalf("query-fallback SSE status = %d, want 200", status)
	}
	if !strings.HasPrefix(ct, "text/event-stream") {
		t.Fatalf("query-fallback SSE Content-Type = %q, want text/event-stream", ct)
	}
	if !strings.Contains(firstLine, "connected") {
		t.Fatalf("query-fallback SSE first line = %q, want connected event", firstLine)
	}
	logs := logBuf.String()
	if strings.Contains(logs, "level=WARN") || strings.Contains(strings.ToLower(logs), "deprecated") {
		t.Fatalf("?deviceToken= fallback must not log a deprecation warning, got: %q", logs)
	}
	if strings.Contains(logs, memberToken) {
		t.Fatalf("deprecation log must not leak raw device token: %q", logs)
	}

	// 3. When both X-Device-Token header and ?deviceToken= query are supplied, header wins and no deprecation is logged.
	logBuf.Reset()
	status, _, _ = openSSE("/api/v1/live/stream?groupCode="+created.Code+"&deviceToken="+strangerToken, memberToken)
	if status != http.StatusOK {
		t.Fatalf("header+query SSE status = %d, want 200 (header memberToken must take precedence over query strangerToken)", status)
	}
	if logs := logBuf.String(); strings.Contains(strings.ToLower(logs), "deprecated") {
		t.Fatalf("header+query SSE logged unexpected deprecation warning: %s", logs)
	}
}

func TestPublicLiveTrailSummaryIsRateLimitedPerDeviceAndPerIP(t *testing.T) {
	mux, _ := buildPublicLiveTestMux(t, nil)

	get := func(token, remoteAddr string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/some-trail/summary", nil)
		if token != "" {
			req.Header.Set("X-Device-Token", token)
		}
		req.RemoteAddr = remoteAddr
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		return rec
	}

	// Per device: 60/min, 61st -> 429 + Retry-After.
	devToken := strings.Repeat("a", 64)
	for i := 0; i < 60; i++ {
		if rec := get(devToken, "198.51.100.7:1000"); rec.Code == http.StatusTooManyRequests {
			t.Fatalf("summary #%d rate limited too early", i+1)
		}
	}
	rec := get(devToken, "198.51.100.7:1000")
	if rec.Code != http.StatusTooManyRequests || rec.Header().Get("Retry-After") == "" {
		t.Fatalf("61st summary = %d (Retry-After=%q), want 429", rec.Code, rec.Header().Get("Retry-After"))
	}

	// Per IP: 120/min across rotating device tokens, 121st -> 429.
	for i := 0; i < 120; i++ {
		tok := fmt.Sprintf("%064x", i+1)
		if rec := get(tok, "203.0.113.77:2000"); rec.Code == http.StatusTooManyRequests {
			t.Fatalf("per-IP summary #%d rate limited too early", i+1)
		}
	}
	if rec := get(fmt.Sprintf("%064x", 9999), "203.0.113.77:2000"); rec.Code != http.StatusTooManyRequests {
		t.Fatalf("121st summary from same IP = %d, want 429", rec.Code)
	}
	// Another IP is unaffected.
	if rec := get(fmt.Sprintf("%064x", 5000), "203.0.113.78:2000"); rec.Code == http.StatusTooManyRequests {
		t.Fatalf("other IP wrongly limited")
	}
}

// sosStatusGet performs GET /api/v1/live/sos/{id} with an optional device token.
func sosStatusGet(mux http.Handler, id, token string) *httptest.ResponseRecorder {
	return tsDo(mux, http.MethodGet, "/api/v1/live/sos/"+id, token, "")
}

func decodeSosStatus(t *testing.T, rec *httptest.ResponseRecorder) map[string]any {
	t.Helper()
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("decode sos status: %v (%s)", err, rec.Body.String())
	}
	return body
}

// assertSosStatusNoPII guards that the read-only status lookup never echoes
// requester identity, free-text message or location.
func assertSosStatusNoPII(t *testing.T, rec *httptest.ResponseRecorder) {
	t.Helper()
	body := decodeSosStatus(t, rec)
	for _, k := range []string{"requesterName", "message", "lat", "lon", "ele", "deviceHash", "device_hash", "sos"} {
		if _, ok := body[k]; ok {
			t.Fatalf("sos status leaked %q: %s", k, rec.Body.String())
		}
	}
	for _, needle := range []string{"Ion Popescu", "Ajutor la stana", "45.4", "25.5"} {
		if strings.Contains(rec.Body.String(), needle) {
			t.Fatalf("sos status leaked %q: %s", needle, rec.Body.String())
		}
	}
}

func TestPublicLiveSosStatusActiveResolvedTombstonedAndUnknown(t *testing.T) {
	mux, _, _, _ := tsBuild(t)
	owner := tsTok("a")
	viewer := tsTok("v")
	const cid = "0123456789abcdef"
	const secret = "00112233445566778899aabbccddeeff"

	createBody := fmt.Sprintf(`{"clientSosId":%q,"sosClaimSecret":%q,"trailId":"t1","reason":"injury","message":"Ajutor la stana","requesterName":"Ion Popescu","lat":45.4,"lon":25.5}`, cid, secret)
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos", owner, createBody)
	if rec.Code != http.StatusOK {
		t.Fatalf("create = %d: %s", rec.Code, rec.Body.String())
	}
	var created struct {
		Sos SosAlertDto `json:"sos"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &created)
	if created.Sos.ID == "" {
		t.Fatalf("missing created id: %s", rec.Body.String())
	}

	// Active, looked up by record id and by clientSosId, from any device.
	for _, key := range []string{created.Sos.ID, cid} {
		rec = sosStatusGet(mux, key, viewer)
		if rec.Code != http.StatusOK {
			t.Fatalf("GET /sos/%s = %d: %s", key, rec.Code, rec.Body.String())
		}
		if got := rec.Header().Get("Cache-Control"); got != "no-store" {
			t.Fatalf("GET /sos/%s Cache-Control = %q, want no-store", key, got)
		}
		body := decodeSosStatus(t, rec)
		if body["id"] != created.Sos.ID || body["clientSosId"] != cid || body["status"] != "active" {
			t.Fatalf("GET /sos/%s body = %v", key, body)
		}
		assertSosStatusNoPII(t, rec)
	}

	// Owner resolves -> lookup reports resolved (by both keys).
	rec = tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+created.Sos.ID, owner, `{"status":"resolved"}`)
	if rec.Code != http.StatusOK {
		t.Fatalf("resolve = %d: %s", rec.Code, rec.Body.String())
	}
	for _, key := range []string{created.Sos.ID, cid} {
		rec = sosStatusGet(mux, key, viewer)
		body := decodeSosStatus(t, rec)
		if rec.Code != http.StatusOK || body["status"] != "resolved" || body["id"] != created.Sos.ID {
			t.Fatalf("resolved GET /sos/%s = %d %v", key, rec.Code, body)
		}
		assertSosStatusNoPII(t, rec)
	}

	// Cancelled alert (no clientSosId) reports cancelled.
	rec = tsDo(mux, http.MethodPost, "/api/v1/live/sos", tsTok("b"), `{"trailId":"t1","reason":"lost","lat":45.4,"lon":25.5}`)
	if rec.Code != http.StatusOK {
		t.Fatalf("create plain = %d: %s", rec.Code, rec.Body.String())
	}
	var plain struct {
		Sos SosAlertDto `json:"sos"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &plain)
	rec = tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+plain.Sos.ID, tsTok("b"), `{"status":"cancelled"}`)
	if rec.Code != http.StatusOK {
		t.Fatalf("cancel plain = %d: %s", rec.Code, rec.Body.String())
	}
	rec = sosStatusGet(mux, plain.Sos.ID, viewer)
	if body := decodeSosStatus(t, rec); rec.Code != http.StatusOK || body["status"] != "cancelled" || body["clientSosId"] != "" {
		t.Fatalf("cancelled GET = %d %v", rec.Code, body)
	}

	// Tombstoned clientSosId (cancel arrived before any create) -> cancelled, empty id.
	const tombCid = "fedcba9876543210"
	rec = tsDo(mux, http.MethodPatch, "/api/v1/live/sos/"+tombCid, tsTok("c"),
		fmt.Sprintf(`{"status":"cancelled","sosClaimSecret":%q}`, secret))
	if rec.Code != http.StatusOK {
		t.Fatalf("cancel-before-create = %d: %s", rec.Code, rec.Body.String())
	}
	rec = sosStatusGet(mux, tombCid, viewer)
	if rec.Code != http.StatusOK {
		t.Fatalf("tombstoned GET = %d: %s", rec.Code, rec.Body.String())
	}
	if body := decodeSosStatus(t, rec); body["id"] != "" || body["clientSosId"] != tombCid || body["status"] != "cancelled" {
		t.Fatalf("tombstoned GET body = %v", body)
	}

	// Unknown id / unknown clientSosId -> 404 (still no-store).
	for _, key := range []string{"zzzzzzzzzzzzzzz", "aaaaaaaaaaaaaaaa"} {
		rec = sosStatusGet(mux, key, viewer)
		if rec.Code != http.StatusNotFound {
			t.Fatalf("unknown GET /sos/%s = %d, want 404: %s", key, rec.Code, rec.Body.String())
		}
		if got := rec.Header().Get("Cache-Control"); got != "no-store" {
			t.Fatalf("404 Cache-Control = %q, want no-store", got)
		}
	}
}

func TestPublicLiveSosStatusRequiresDeviceTokenRateLimitsAndKeepsMineRoute(t *testing.T) {
	mux, h, _, _ := tsBuild(t)
	viewer := tsTok("v")

	// Missing / invalid X-Device-Token -> 400.
	if rec := sosStatusGet(mux, "zzzzzzzzzzzzzzz", ""); rec.Code != http.StatusBadRequest {
		t.Fatalf("no token = %d, want 400: %s", rec.Code, rec.Body.String())
	}
	if rec := sosStatusGet(mux, "zzzzzzzzzzzzzzz", "short"); rec.Code != http.StatusBadRequest {
		t.Fatalf("bad token = %d, want 400: %s", rec.Code, rec.Body.String())
	}

	// /sos/mine still routes to MySos (lists {"active":[...]}) and is not swallowed by /sos/{id}.
	rec := sosStatusGet(mux, "mine", viewer)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"active"`) {
		t.Fatalf("GET /sos/mine = %d %s, want MySos list", rec.Code, rec.Body.String())
	}

	// Default limiter: 60/min per device, 61st -> 429 + Retry-After + no-store.
	if h.RateLimiters.SosStatus == nil {
		t.Fatal("LiveRateLimiterSet.SosStatus must be configured by default")
	}
	for i := 0; i < 60; i++ {
		if rec := sosStatusGet(mux, "zzzzzzzzzzzzzzz", viewer); rec.Code != http.StatusNotFound {
			t.Fatalf("status lookup #%d = %d, want 404", i+1, rec.Code)
		}
	}
	rec = sosStatusGet(mux, "zzzzzzzzzzzzzzz", viewer)
	if rec.Code != http.StatusTooManyRequests || rec.Header().Get("Retry-After") == "" {
		t.Fatalf("61st status lookup = %d (Retry-After=%q), want 429", rec.Code, rec.Header().Get("Retry-After"))
	}
	if got := rec.Header().Get("Cache-Control"); got != "no-store" {
		t.Fatalf("429 Cache-Control = %q, want no-store", got)
	}
	// The status limiter is independent of /sos/mine.
	if rec := sosStatusGet(mux, "mine", viewer); rec.Code != http.StatusOK {
		t.Fatalf("/sos/mine after status limit = %d, want 200", rec.Code)
	}
	// Another device is unaffected.
	if rec := sosStatusGet(mux, "zzzzzzzzzzzzzzz", tsTok("w")); rec.Code != http.StatusNotFound {
		t.Fatalf("other device = %d, want 404", rec.Code)
	}
}

func TestInternalLiveSosStatusRequiresSecretAndDeviceHash(t *testing.T) {
	mux, _, _, _ := tsBuild(t)
	owner := tsTok("a")
	rec := tsDo(mux, http.MethodPost, "/api/v1/live/sos", owner, tsCreateBody(tsCid, tsSecret))
	if rec.Code != http.StatusOK {
		t.Fatalf("create = %d: %s", rec.Code, rec.Body.String())
	}

	get := func(path, secret, deviceHash string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		if secret != "" {
			req.Header.Set("X-Internal-Secret", secret)
		}
		if deviceHash != "" {
			req.Header.Set("X-Device-Hash", deviceHash)
		}
		r := httptest.NewRecorder()
		mux.ServeHTTP(r, req)
		return r
	}

	if r := get("/live/sos/"+tsCid, "", "dev-x"); r.Code != http.StatusUnauthorized {
		t.Fatalf("internal without secret = %d, want 401", r.Code)
	}
	if r := get("/live/sos/"+tsCid, testLiveSecret, ""); r.Code != http.StatusBadRequest {
		t.Fatalf("internal without device hash = %d, want 400", r.Code)
	}
	r := get("/live/sos/"+tsCid, testLiveSecret, "dev-x")
	if r.Code != http.StatusOK || !strings.Contains(r.Body.String(), `"status":"active"`) {
		t.Fatalf("internal GET = %d %s", r.Code, r.Body.String())
	}
	if r := get("/live/sos/mine", testLiveSecret, "dev-x"); r.Code != http.StatusOK || !strings.Contains(r.Body.String(), `"active"`) {
		t.Fatalf("internal /sos/mine = %d %s", r.Code, r.Body.String())
	}
	if r := get("/live/sos/aaaaaaaaaaaaaaaa", testLiveSecret, "dev-x"); r.Code != http.StatusNotFound {
		t.Fatalf("internal unknown = %d, want 404", r.Code)
	}
}

func TestPublicLivePreviouslyUnthrottledRoutesAreRateLimited(t *testing.T) {
	mux, _ := buildPublicLiveTestMux(t, nil)

	doReq := func(method, path, token, remoteAddr, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		if body != "" {
			req.Header.Set("Content-Type", "application/json")
		}
		if token != "" {
			req.Header.Set("X-Device-Token", token)
		}
		if remoteAddr != "" {
			req.RemoteAddr = remoteAddr
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		return rec
	}

	// 1. DELETE /api/v1/live/heartbeat -> s.Heartbeat (6/min per device; 7th -> 429)
	hbTok := strings.Repeat("1", 64)
	for i := 0; i < 6; i++ {
		if rec := doReq(http.MethodDelete, "/api/v1/live/heartbeat", hbTok, "", ""); rec.Code != http.StatusOK {
			t.Fatalf("DELETE /heartbeat #%d = %d, want 200", i+1, rec.Code)
		}
	}
	if rec := doReq(http.MethodDelete, "/api/v1/live/heartbeat", hbTok, "", ""); rec.Code != http.StatusTooManyRequests || rec.Header().Get("Retry-After") == "" {
		t.Fatalf("7th DELETE /heartbeat = %d (Retry-After=%q), want 429", rec.Code, rec.Header().Get("Retry-After"))
	}

	// 2. GET /api/v1/live/street-preview -> s.Environment (20/min per device) + s.EnvironmentIP (60/min per IP)
	spTok := strings.Repeat("2", 64)
	for i := 0; i < 20; i++ {
		if rec := doReq(http.MethodGet, "/api/v1/live/street-preview", spTok, "198.51.100.30:1000", ""); rec.Code == http.StatusTooManyRequests {
			t.Fatalf("GET /street-preview #%d limited too early", i+1)
		}
	}
	if rec := doReq(http.MethodGet, "/api/v1/live/street-preview", spTok, "198.51.100.30:1000", ""); rec.Code != http.StatusTooManyRequests || rec.Header().Get("Retry-After") == "" {
		t.Fatalf("21st GET /street-preview per device = %d (Retry-After=%q), want 429", rec.Code, rec.Header().Get("Retry-After"))
	}
	for i := 0; i < 60; i++ {
		tok := fmt.Sprintf("3%063x", i+1)
		if rec := doReq(http.MethodGet, "/api/v1/live/street-preview", tok, "203.0.113.80:2000", ""); rec.Code == http.StatusTooManyRequests {
			t.Fatalf("GET /street-preview per-IP #%d limited too early", i+1)
		}
	}
	if rec := doReq(http.MethodGet, "/api/v1/live/street-preview", fmt.Sprintf("3%063x", 999), "203.0.113.80:2000", ""); rec.Code != http.StatusTooManyRequests {
		t.Fatalf("61st GET /street-preview from same IP = %d, want 429", rec.Code)
	}

	// Create a real group so GET /groups/{code}, POST /leave, POST/DELETE /watch exercise valid group paths.
	ownerTok := strings.Repeat("4", 64)
	createRec := doReq(http.MethodPost, "/api/v1/live/groups", ownerTok, "", `{"displayName":"Owner","lat":45.4,"lon":25.5}`)
	if createRec.Code != http.StatusOK {
		t.Fatalf("seed CreateGroup = %d: %s", createRec.Code, createRec.Body.String())
	}
	var grp GroupSessionDto
	if err := json.Unmarshal(createRec.Body.Bytes(), &grp); err != nil {
		t.Fatalf("unmarshal group: %v", err)
	}

	// 3. GET /api/v1/live/groups/{code} -> s.GroupPing (30/min per device; 31st -> 429)
	for i := 0; i < 30; i++ {
		if rec := doReq(http.MethodGet, "/api/v1/live/groups/"+grp.Code, ownerTok, "", ""); rec.Code != http.StatusOK {
			t.Fatalf("GET /groups/{code} #%d = %d, want 200", i+1, rec.Code)
		}
	}
	if rec := doReq(http.MethodGet, "/api/v1/live/groups/"+grp.Code, ownerTok, "", ""); rec.Code != http.StatusTooManyRequests || rec.Header().Get("Retry-After") == "" {
		t.Fatalf("31st GET /groups/{code} = %d (Retry-After=%q), want 429", rec.Code, rec.Header().Get("Retry-After"))
	}

	// 4. POST /api/v1/live/groups/{code}/leave -> s.GroupJoin (15/5m per device; 16th -> 429)
	leaveTok := strings.Repeat("5", 64)
	for i := 0; i < 15; i++ {
		if rec := doReq(http.MethodPost, "/api/v1/live/groups/"+grp.Code+"/leave", leaveTok, "", ""); rec.Code == http.StatusTooManyRequests {
			t.Fatalf("POST /leave #%d limited too early", i+1)
		}
	}
	if rec := doReq(http.MethodPost, "/api/v1/live/groups/"+grp.Code+"/leave", leaveTok, "", ""); rec.Code != http.StatusTooManyRequests || rec.Header().Get("Retry-After") == "" {
		t.Fatalf("16th POST /leave = %d (Retry-After=%q), want 429", rec.Code, rec.Header().Get("Retry-After"))
	}

	// 5. POST & DELETE /api/v1/live/groups/{code}/watch -> s.GroupJoin (15/5m per device; 16th -> 429)
	watchPostTok := strings.Repeat("6", 64)
	for i := 0; i < 15; i++ {
		if rec := doReq(http.MethodPost, "/api/v1/live/groups/"+grp.Code+"/watch", watchPostTok, "", ""); rec.Code == http.StatusTooManyRequests {
			t.Fatalf("POST /watch #%d limited too early", i+1)
		}
	}
	if rec := doReq(http.MethodPost, "/api/v1/live/groups/"+grp.Code+"/watch", watchPostTok, "", ""); rec.Code != http.StatusTooManyRequests || rec.Header().Get("Retry-After") == "" {
		t.Fatalf("16th POST /watch = %d (Retry-After=%q), want 429", rec.Code, rec.Header().Get("Retry-After"))
	}

	watchDelTok := strings.Repeat("7", 64)
	for i := 0; i < 15; i++ {
		if rec := doReq(http.MethodDelete, "/api/v1/live/groups/"+grp.Code+"/watch", watchDelTok, "", ""); rec.Code == http.StatusTooManyRequests {
			t.Fatalf("DELETE /watch #%d limited too early", i+1)
		}
	}
	if rec := doReq(http.MethodDelete, "/api/v1/live/groups/"+grp.Code+"/watch", watchDelTok, "", ""); rec.Code != http.StatusTooManyRequests || rec.Header().Get("Retry-After") == "" {
		t.Fatalf("16th DELETE /watch = %d (Retry-After=%q), want 429", rec.Code, rec.Header().Get("Retry-After"))
	}
}
