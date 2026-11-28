package routes

import (
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/live"
)

func buildWatchTestMux(t *testing.T, app core.App, nowFn func() time.Time) (http.Handler, *TrailLiveHandler) {
	t.Helper()
	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	handler.Now = nowFn
	handler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	registerTrailLiveRouterGroups(pbRouter, handler)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}
	return mux, handler
}

func TestTrailLiveGroupOffTrailPingAndSSE(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	curTime := time.Date(2026, 11, 20, 10, 0, 0, 0, time.UTC)
	mux, handler := buildWatchTestMux(t, app, func() time.Time { return curTime })

	devToken := strings.Repeat("a", 64)

	// Create group
	createReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups", strings.NewReader(`{"trailId":"trail-bucegi","displayName":"Mara","lat":45.408,"lon":25.542}`))
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", devToken)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK {
		t.Fatalf("create group status = %d: %s", createRec.Code, createRec.Body.String())
	}

	var session map[string]any
	if err := json.Unmarshal(createRec.Body.Bytes(), &session); err != nil {
		t.Fatalf("unmarshal create group: %v", err)
	}
	code, _ := session["code"].(string)
	if code == "" {
		t.Fatalf("expected non-empty group code, got %v", session)
	}
	watchActive, hasWatchActive := session["watchActive"].(bool)
	if !hasWatchActive || watchActive {
		t.Fatalf("expected watchActive=false on newly created group, got has=%v val=%v", hasWatchActive, session["watchActive"])
	}

	// Subscribe to group SSE stream
	devHash, err := live.ComputeDeviceHash(devToken, "")
	if err != nil {
		t.Fatalf("ComputeDeviceHash: %v", err)
	}
	sub, unsub := handler.liveHub().SubscribeWithGroup(45.408, 25.542, true, "trail-bucegi", devHash, code)
	defer unsub()

	readNextSSE := func() GroupMemberUpdateEventDto {
		t.Helper()
		select {
		case raw := <-sub.Ch:
			text := string(raw)
			if !strings.Contains(text, "event: group_member_update\n") {
				t.Fatalf("expected group_member_update SSE, got %s", text)
			}
			idx := strings.Index(text, "data: ")
			if idx < 0 {
				t.Fatalf("missing data line in SSE: %s", text)
			}
			line := strings.TrimSpace(strings.SplitN(text[idx+6:], "\n", 2)[0])
			var evt GroupMemberUpdateEventDto
			if err := json.Unmarshal([]byte(line), &evt); err != nil {
				t.Fatalf("unmarshal SSE payload %q: %v", line, err)
			}
			return evt
		case <-time.After(time.Second):
			t.Fatal("timed out waiting for group_member_update SSE")
			return GroupMemberUpdateEventDto{}
		}
	}

	// 1. Ping WITHOUT offTrail -> defaults to false in response and SSE
	curTime = curTime.Add(10 * time.Second)
	ping1 := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/ping", strings.NewReader(`{"lat":45.409,"lon":25.543,"inNavigation":true}`))
	ping1.Header.Set("Content-Type", "application/json")
	ping1.Header.Set("X-Device-Token", devToken)
	rec1 := httptest.NewRecorder()
	mux.ServeHTTP(rec1, ping1)
	if rec1.Code != http.StatusOK {
		t.Fatalf("ping1 status = %d: %s", rec1.Code, rec1.Body.String())
	}
	if !strings.Contains(rec1.Body.String(), `"offTrail":false`) {
		t.Fatalf("expected offTrail:false in ping1 response: %s", rec1.Body.String())
	}
	evt1 := readNextSSE()
	if evt1.Member.OffTrail {
		t.Fatalf("expected SSE member.offTrail=false on ping1, got %+v", evt1.Member)
	}

	// 2. Ping WITH offTrail: true -> persisted in store, returned in DTO & SSE
	curTime = curTime.Add(10 * time.Second)
	ping2 := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/ping", strings.NewReader(`{"lat":45.410,"lon":25.544,"inNavigation":true,"offTrail":true}`))
	ping2.Header.Set("Content-Type", "application/json")
	ping2.Header.Set("X-Device-Token", devToken)
	rec2 := httptest.NewRecorder()
	mux.ServeHTTP(rec2, ping2)
	if rec2.Code != http.StatusOK {
		t.Fatalf("ping2 status = %d: %s", rec2.Code, rec2.Body.String())
	}
	if !strings.Contains(rec2.Body.String(), `"offTrail":true`) {
		t.Fatalf("expected offTrail:true in ping2 response: %s", rec2.Body.String())
	}
	evt2 := readNextSSE()
	if !evt2.Member.OffTrail {
		t.Fatalf("expected SSE member.offTrail=true on ping2, got %+v", evt2.Member)
	}

	// 3. Ping WITH offTrail: false -> clears flag in store, DTO & SSE
	curTime = curTime.Add(10 * time.Second)
	ping3 := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/ping", strings.NewReader(`{"lat":45.411,"lon":25.545,"inNavigation":true,"offTrail":false}`))
	ping3.Header.Set("Content-Type", "application/json")
	ping3.Header.Set("X-Device-Token", devToken)
	rec3 := httptest.NewRecorder()
	mux.ServeHTTP(rec3, ping3)
	if rec3.Code != http.StatusOK {
		t.Fatalf("ping3 status = %d: %s", rec3.Code, rec3.Body.String())
	}
	if !strings.Contains(rec3.Body.String(), `"offTrail":false`) {
		t.Fatalf("expected offTrail:false in ping3 response: %s", rec3.Body.String())
	}
	evt3 := readNextSSE()
	if evt3.Member.OffTrail {
		t.Fatalf("expected SSE member.offTrail=false on ping3, got %+v", evt3.Member)
	}
}

func TestTrailLiveWatchLifecycleAuthRotationRevokeExpiryHeadersAndRateLimit(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	t.Setenv("ORIGIN", "https://trasee.skillfy.ro")

	// Seed an actor + trail so trailName is resolved on watch response.
	actorsCol, _ := app.FindCollectionByNameOrId("activitypub_actors")
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "watch-owner")
	actor.Set("preferred_username", "watch-owner")
	actor.Set("domain", "trasee.skillfy.ro")
	actor.Set("is_local", true)
	actor.Set("iri", "https://trasee.skillfy.ro/actors/watch-owner")
	actor.Set("inbox", "https://trasee.skillfy.ro/actors/watch-owner/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatalf("save actor: %v", err)
	}

	trailsCol, _ := app.FindCollectionByNameOrId("trails")
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Vf. Omu Test")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("lat", 45.4458)
	trail.Set("lon", 25.4563)
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}

	curTime := time.Date(2026, 11, 20, 10, 0, 0, 0, time.UTC)
	mux, _ := buildWatchTestMux(t, app, func() time.Time { return curTime })

	memberToken := strings.Repeat("1", 64)
	outsiderToken := strings.Repeat("2", 64)

	// 1. Create group as member
	createReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups", strings.NewReader(`{"trailId":"`+trail.Id+`","displayName":"Andrei","lat":45.4458,"lon":25.4563,"inNavigation":true,"stationary":true}`))
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", memberToken)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK {
		t.Fatalf("create group = %d: %s", createRec.Code, createRec.Body.String())
	}
	var created GroupSessionDto
	if err := json.Unmarshal(createRec.Body.Bytes(), &created); err != nil {
		t.Fatalf("unmarshal create: %v", err)
	}
	code := created.Code

	// Ping with offTrail=true so watch payload shows offTrail=true
	pingReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/ping", strings.NewReader(`{"lat":45.4460,"lon":25.4565,"inNavigation":true,"offTrail":true,"stationary":true}`))
	pingReq.Header.Set("Content-Type", "application/json")
	pingReq.Header.Set("X-Device-Token", memberToken)
	pingRec := httptest.NewRecorder()
	mux.ServeHTTP(pingRec, pingReq)
	if pingRec.Code != http.StatusOK {
		t.Fatalf("ping = %d: %s", pingRec.Code, pingRec.Body.String())
	}

	// 2. Non-member POST /watch -> 403 forbidden envelope
	forbidPost := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", nil)
	forbidPost.Header.Set("X-Device-Token", outsiderToken)
	forbidPostRec := httptest.NewRecorder()
	mux.ServeHTTP(forbidPostRec, forbidPost)
	if forbidPostRec.Code != http.StatusForbidden {
		t.Fatalf("non-member POST watch = %d, want 403: %s", forbidPostRec.Code, forbidPostRec.Body.String())
	}
	var errEnv map[string]any
	_ = json.Unmarshal(forbidPostRec.Body.Bytes(), &errEnv)
	if errEnv["code"] != "forbidden" {
		t.Fatalf("expected forbidden envelope, got %v", errEnv)
	}

	// Non-member DELETE /watch -> 403 forbidden envelope
	forbidDel := httptest.NewRequest(http.MethodDelete, "/api/v1/live/groups/"+code+"/watch", nil)
	forbidDel.Header.Set("X-Device-Token", outsiderToken)
	forbidDelRec := httptest.NewRecorder()
	mux.ServeHTTP(forbidDelRec, forbidDel)
	if forbidDelRec.Code != http.StatusForbidden {
		t.Fatalf("non-member DELETE watch = %d, want 403: %s", forbidDelRec.Code, forbidDelRec.Body.String())
	}

	// 3. Member POST /watch -> 201 {token, url, expiresAt}
	mintReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", nil)
	mintReq.Header.Set("X-Device-Token", memberToken)
	mintRec := httptest.NewRecorder()
	mux.ServeHTTP(mintRec, mintReq)
	if mintRec.Code != http.StatusCreated {
		t.Fatalf("member POST watch = %d, want 201: %s", mintRec.Code, mintRec.Body.String())
	}
	var mint1 struct {
		Token     string `json:"token"`
		URL       string `json:"url"`
		ExpiresAt string `json:"expiresAt"`
	}
	if err := json.Unmarshal(mintRec.Body.Bytes(), &mint1); err != nil {
		t.Fatalf("unmarshal mint1: %v", err)
	}
	decoded, err := base64.RawURLEncoding.DecodeString(mint1.Token)
	if err != nil || len(decoded) != 32 {
		t.Fatalf("expected 32-byte base64url token, got %q (len=%d, err=%v)", mint1.Token, len(decoded), err)
	}
	if mint1.URL != "https://trasee.skillfy.ro/unde/"+mint1.Token {
		t.Fatalf("unexpected watch url = %q", mint1.URL)
	}
	if mint1.ExpiresAt == "" {
		t.Fatal("expected non-empty expiresAt")
	}

	// Verify DB stores ONLY sha256 hash, never raw token.
	groupRec, err := app.FindFirstRecordByData("trail_groups", "code", code)
	if err != nil {
		t.Fatalf("find trail_groups: %v", err)
	}
	wantHashSum := sha256.Sum256([]byte(mint1.Token))
	wantHash := hex.EncodeToString(wantHashSum[:])
	if gotHash := groupRec.GetString("watch_token_hash"); gotHash != wantHash {
		t.Fatalf("db watch_token_hash = %q, want %q", gotHash, wantHash)
	}
	if groupRec.GetDateTime("watch_created_at").IsZero() {
		t.Fatal("expected db watch_created_at to be set")
	}

	// Verify GET /groups/{code} reports watchActive: true
	getGrpReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/groups/"+code, nil)
	getGrpReq.Header.Set("X-Device-Token", memberToken)
	getGrpRec := httptest.NewRecorder()
	mux.ServeHTTP(getGrpRec, getGrpReq)
	if getGrpRec.Code != http.StatusOK || !strings.Contains(getGrpRec.Body.String(), `"watchActive":true`) {
		t.Fatalf("expected watchActive:true in group session, got %d %s", getGrpRec.Code, getGrpRec.Body.String())
	}

	// 4. Public GET /api/v1/live/watch/{token} (no device token, headers, no memberId/device data, no cookie)
	getWatch := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+mint1.Token, nil)
	getWatch.RemoteAddr = "203.0.113.10:50000"
	getWatchRec := httptest.NewRecorder()
	mux.ServeHTTP(getWatchRec, getWatch)
	if getWatchRec.Code != http.StatusOK {
		t.Fatalf("GET watch = %d: %s", getWatchRec.Code, getWatchRec.Body.String())
	}
	if cc := getWatchRec.Header().Get("Cache-Control"); cc != "no-store" {
		t.Fatalf("Cache-Control = %q, want no-store", cc)
	}
	if robots := getWatchRec.Header().Get("X-Robots-Tag"); robots != "noindex" {
		t.Fatalf("X-Robots-Tag = %q, want noindex", robots)
	}
	if setCookie := getWatchRec.Header().Get("Set-Cookie"); setCookie != "" {
		t.Fatalf("expected NO Set-Cookie header, got %q", setCookie)
	}
	rawWatch := getWatchRec.Body.String()
	memberHash, _ := live.ComputeDeviceHash(memberToken, "")
	for _, forbidden := range []string{"memberId", "deviceHash", "device_hash", memberToken, memberHash, code} {
		if strings.Contains(rawWatch, forbidden) {
			t.Fatalf("PRIVACY VIOLATION: watch response leaked %q: %s", forbidden, rawWatch)
		}
	}
	var watchResp struct {
		TrailID   string `json:"trailId"`
		TrailName string `json:"trailName"`
		ExpiresAt string `json:"expiresAt"`
		Members   []struct {
			DisplayName  string  `json:"displayName"`
			ColorHex     string  `json:"colorHex"`
			Lat          float64 `json:"lat"`
			Lon          float64 `json:"lon"`
			UpdatedAt    string  `json:"updatedAt"`
			InNavigation bool    `json:"inNavigation"`
			OffTrail     bool    `json:"offTrail"`
			Stationary   bool    `json:"stationary"`
		} `json:"members"`
	}
	if err := json.Unmarshal(getWatchRec.Body.Bytes(), &watchResp); err != nil {
		t.Fatalf("unmarshal watchResp: %v", err)
	}
	if watchResp.TrailID != trail.Id || watchResp.TrailName != "Vf. Omu Test" {
		t.Fatalf("unexpected trail info: %+v", watchResp)
	}
	if len(watchResp.Members) != 1 {
		t.Fatalf("expected 1 watch member, got %d", len(watchResp.Members))
	}
	m0 := watchResp.Members[0]
	if m0.DisplayName != "Andrei" || m0.ColorHex == "" || !m0.InNavigation || !m0.OffTrail || !m0.Stationary || m0.UpdatedAt == "" {
		t.Fatalf("unexpected watch member: %+v", m0)
	}

	// Internal GET /live/watch/{token} also works
	intWatch := httptest.NewRequest(http.MethodGet, "/live/watch/"+mint1.Token, nil)
	intWatch.Header.Set("X-Internal-Secret", testLiveSecret)
	intWatchRec := httptest.NewRecorder()
	mux.ServeHTTP(intWatchRec, intWatch)
	if intWatchRec.Code != http.StatusOK {
		t.Fatalf("internal GET /live/watch = %d: %s", intWatchRec.Code, intWatchRec.Body.String())
	}

	// 5. Rotate token -> kills old token immediately
	mint2Req := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", nil)
	mint2Req.Header.Set("X-Device-Token", memberToken)
	mint2Rec := httptest.NewRecorder()
	mux.ServeHTTP(mint2Rec, mint2Req)
	if mint2Rec.Code != http.StatusCreated {
		t.Fatalf("rotate POST watch = %d: %s", mint2Rec.Code, mint2Rec.Body.String())
	}
	var mint2 struct {
		Token string `json:"token"`
	}
	_ = json.Unmarshal(mint2Rec.Body.Bytes(), &mint2)
	if mint2.Token == "" || mint2.Token == mint1.Token {
		t.Fatalf("expected new rotated token, got %q", mint2.Token)
	}

	oldReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+mint1.Token, nil)
	oldReq.RemoteAddr = "203.0.113.11:50000"
	oldRec := httptest.NewRecorder()
	mux.ServeHTTP(oldRec, oldReq)
	if oldRec.Code != http.StatusNotFound {
		t.Fatalf("rotated-out token status = %d, want 404: %s", oldRec.Code, oldRec.Body.String())
	}
	var nfEnv map[string]any
	_ = json.Unmarshal(oldRec.Body.Bytes(), &nfEnv)
	if nfEnv["code"] != "not_found" {
		t.Fatalf("expected not_found envelope on old token, got %v", nfEnv)
	}

	// New token works AND survives a fresh RAM store hydration (simulated restart)
	freshMux, _ := buildWatchTestMux(t, app, func() time.Time { return curTime })
	restartReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+mint2.Token, nil)
	restartReq.RemoteAddr = "203.0.113.12:50000"
	restartRec := httptest.NewRecorder()
	freshMux.ServeHTTP(restartRec, restartReq)
	if restartRec.Code != http.StatusOK {
		t.Fatalf("GET watch after restart hydration = %d, want 200: %s", restartRec.Code, restartRec.Body.String())
	}

	// 6. DELETE /watch -> 204, subsequent GET -> 404, watchActive -> false
	delReq := httptest.NewRequest(http.MethodDelete, "/api/v1/live/groups/"+code+"/watch", nil)
	delReq.Header.Set("X-Device-Token", memberToken)
	delRec := httptest.NewRecorder()
	mux.ServeHTTP(delRec, delReq)
	if delRec.Code != http.StatusNoContent {
		t.Fatalf("DELETE watch = %d, want 204: %s", delRec.Code, delRec.Body.String())
	}

	revokedReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+mint2.Token, nil)
	revokedReq.RemoteAddr = "203.0.113.13:50000"
	revokedRec := httptest.NewRecorder()
	mux.ServeHTTP(revokedRec, revokedReq)
	if revokedRec.Code != http.StatusNotFound {
		t.Fatalf("revoked token status = %d, want 404: %s", revokedRec.Code, revokedRec.Body.String())
	}
	_ = json.Unmarshal(revokedRec.Body.Bytes(), &nfEnv)
	if nfEnv["code"] != "not_found" {
		t.Fatalf("expected not_found envelope on revoked token, got %v", nfEnv)
	}

	getGrpAfterDel := httptest.NewRequest(http.MethodGet, "/api/v1/live/groups/"+code, nil)
	getGrpAfterDel.Header.Set("X-Device-Token", memberToken)
	getGrpAfterDelRec := httptest.NewRecorder()
	mux.ServeHTTP(getGrpAfterDelRec, getGrpAfterDel)
	if !strings.Contains(getGrpAfterDelRec.Body.String(), `"watchActive":false`) {
		t.Fatalf("expected watchActive:false after DELETE, got %s", getGrpAfterDelRec.Body.String())
	}

	// 7. Mint token3 and test IP rate limit (30/min -> 31st gets 429)
	mint3Req := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", nil)
	mint3Req.Header.Set("X-Device-Token", memberToken)
	mint3Rec := httptest.NewRecorder()
	mux.ServeHTTP(mint3Rec, mint3Req)
	if mint3Rec.Code != http.StatusCreated {
		t.Fatalf("mint3 = %d: %s", mint3Rec.Code, mint3Rec.Body.String())
	}
	var mint3 struct {
		Token string `json:"token"`
	}
	_ = json.Unmarshal(mint3Rec.Body.Bytes(), &mint3)

	const rlIP = "203.0.113.42:40000"
	for i := 1; i <= 30; i++ {
		r := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+mint3.Token, nil)
		r.RemoteAddr = rlIP
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != http.StatusOK {
			t.Fatalf("watch GET #%d from %s = %d, want 200: %s", i, rlIP, w.Code, w.Body.String())
		}
	}
	r31 := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+mint3.Token, nil)
	r31.RemoteAddr = rlIP
	w31 := httptest.NewRecorder()
	mux.ServeHTTP(w31, r31)
	if w31.Code != http.StatusTooManyRequests {
		t.Fatalf("31st watch GET from %s = %d, want 429: %s", rlIP, w31.Code, w31.Body.String())
	}
	if w31.Header().Get("Retry-After") == "" {
		t.Fatal("expected Retry-After header on 429")
	}

	// Another IP is still allowed.
	otherIP := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+mint3.Token, nil)
	otherIP.RemoteAddr = "203.0.113.99:40000"
	otherRec := httptest.NewRecorder()
	mux.ServeHTTP(otherRec, otherIP)
	if otherRec.Code != http.StatusOK {
		t.Fatalf("watch GET from different IP = %d, want 200", otherRec.Code)
	}

	// 8. Expired group -> 404 not_found envelope
	curTime = curTime.Add(13 * time.Hour)
	expReq := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+mint3.Token, nil)
	expReq.RemoteAddr = "203.0.113.77:40000"
	expRec := httptest.NewRecorder()
	mux.ServeHTTP(expRec, expReq)
	if expRec.Code != http.StatusNotFound {
		t.Fatalf("expired watch token status = %d, want 404: %s", expRec.Code, expRec.Body.String())
	}
	_ = json.Unmarshal(expRec.Body.Bytes(), &nfEnv)
	if nfEnv["code"] != "not_found" {
		t.Fatalf("expected not_found envelope on expired token, got %v", nfEnv)
	}
}

func TestTrailLiveWatchExtendEtaOwnerAuthCapAndPublicView(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	t.Setenv("ORIGIN", "https://trasee.skillfy.ro")

	curTime := time.Date(2026, 11, 20, 12, 0, 0, 0, time.UTC)
	mux, _ := buildWatchTestMux(t, app, func() time.Time { return curTime })

	ownerToken := strings.Repeat("a", 64)
	peerToken := strings.Repeat("b", 64)
	outsiderToken := strings.Repeat("c", 64)

	// 1. Owner creates group & peer joins
	createReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups", strings.NewReader(`{"trailId":"trail-eta","displayName":"Radu","lat":45.408,"lon":25.542,"inNavigation":true}`))
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", ownerToken)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK {
		t.Fatalf("create group = %d: %s", createRec.Code, createRec.Body.String())
	}
	var created GroupSessionDto
	if err := json.Unmarshal(createRec.Body.Bytes(), &created); err != nil {
		t.Fatalf("unmarshal create: %v", err)
	}
	code := created.Code

	joinReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/join", strings.NewReader(`{"displayName":"Ioana"}`))
	joinReq.Header.Set("Content-Type", "application/json")
	joinReq.Header.Set("X-Device-Token", peerToken)
	joinRec := httptest.NewRecorder()
	mux.ServeHTTP(joinRec, joinReq)
	if joinRec.Code != http.StatusOK {
		t.Fatalf("peer join = %d: %s", joinRec.Code, joinRec.Body.String())
	}

	// 2. Owner mints watch link with initial eta_at = 15:00 UTC
	initialEta := time.Date(2026, 11, 20, 15, 0, 0, 0, time.UTC)
	mintReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", strings.NewReader(`{"eta_at":"`+initialEta.Format(time.RFC3339)+`"}`))
	mintReq.Header.Set("Content-Type", "application/json")
	mintReq.Header.Set("X-Device-Token", ownerToken)
	mintRec := httptest.NewRecorder()
	mux.ServeHTTP(mintRec, mintReq)
	if mintRec.Code != http.StatusCreated {
		t.Fatalf("mint watch with eta_at = %d: %s", mintRec.Code, mintRec.Body.String())
	}
	var minted struct {
		Token string `json:"token"`
		EtaAt string `json:"eta_at"`
	}
	if err := json.Unmarshal(mintRec.Body.Bytes(), &minted); err != nil {
		t.Fatalf("unmarshal minted: %v", err)
	}

	// 3. Non-owner peer & outsider are strictly rejected with 403 when trying to extend ETA
	for _, badTok := range []string{peerToken, outsiderToken} {
		badReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", strings.NewReader(`{"extendMinutes":30}`))
		badReq.Header.Set("Content-Type", "application/json")
		badReq.Header.Set("X-Device-Token", badTok)
		badRec := httptest.NewRecorder()
		mux.ServeHTTP(badRec, badReq)
		if badRec.Code != http.StatusForbidden {
			t.Fatalf("non-owner extend status = %d, want 403: %s", badRec.Code, badRec.Body.String())
		}
	}

	// 4. Owner extends +30 min -> succeeds (200 OK), eta_at becomes 15:30 UTC, token is NOT rotated
	extReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", strings.NewReader(`{"extendMinutes":30}`))
	extReq.Header.Set("Content-Type", "application/json")
	extReq.Header.Set("X-Device-Token", ownerToken)
	extRec := httptest.NewRecorder()
	mux.ServeHTTP(extRec, extReq)
	if extRec.Code != http.StatusOK {
		t.Fatalf("owner extend +30m status = %d, want 200: %s", extRec.Code, extRec.Body.String())
	}

	// Public watcher GET /api/v1/live/watch/{token} sees updated eta_at (15:30) and statusBanner!
	getWatch := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+minted.Token, nil)
	getWatch.RemoteAddr = "203.0.113.88:50000"
	getWatchRec := httptest.NewRecorder()
	mux.ServeHTTP(getWatchRec, getWatch)
	if getWatchRec.Code != http.StatusOK {
		t.Fatalf("public GET watch = %d: %s", getWatchRec.Code, getWatchRec.Body.String())
	}
	var pubWatch struct {
		EtaAt           string `json:"eta_at"`
		ExtendedMinutes int    `json:"extendedMinutes"`
		StatusBanner    string `json:"statusBanner"`
	}
	if err := json.Unmarshal(getWatchRec.Body.Bytes(), &pubWatch); err != nil {
		t.Fatalf("unmarshal pubWatch: %v", err)
	}
	wantEta := initialEta.Add(30 * time.Minute).Format(time.RFC3339)
	if pubWatch.EtaAt != wantEta {
		t.Fatalf("pubWatch.EtaAt = %q, want %q", pubWatch.EtaAt, wantEta)
	}
	if pubWatch.ExtendedMinutes != 30 || pubWatch.StatusBanner == "" {
		t.Fatalf("expected extendedMinutes=30 and non-empty statusBanner, got %+v", pubWatch)
	}

	// 5. Cumulative cap at +240 min: 7 more +30m extensions succeed (total 240m), 9th fails with 400!
	for i := 2; i <= 8; i++ {
		r := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", strings.NewReader(`{"extendMinutes":30}`))
		r.Header.Set("Content-Type", "application/json")
		r.Header.Set("X-Device-Token", ownerToken)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != http.StatusOK {
			t.Fatalf("extend #%d (total %dm) = %d, want 200: %s", i, i*30, w.Code, w.Body.String())
		}
	}
	overCapReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", strings.NewReader(`{"extendMinutes":30}`))
	overCapReq.Header.Set("Content-Type", "application/json")
	overCapReq.Header.Set("X-Device-Token", ownerToken)
	overCapRec := httptest.NewRecorder()
	mux.ServeHTTP(overCapRec, overCapReq)
	if overCapRec.Code != http.StatusBadRequest {
		t.Fatalf("9th extend (+270m > +240m cap) = %d, want 400: %s", overCapRec.Code, overCapRec.Body.String())
	}
}

func TestTrailLiveWatchEtaCleanedOnLeaveGroupAndExpiry(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	curTime := time.Date(2026, 11, 25, 10, 0, 0, 0, time.UTC)
	mux, handler := buildWatchTestMux(t, app, func() time.Time { return curTime })
	ownerToken := strings.Repeat("d", 64)

	// 1. Create group & mint watch with initial ETA.
	createReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups", strings.NewReader(`{"displayName":"Elena","lat":45.408,"lon":25.542}`))
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", ownerToken)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK {
		t.Fatalf("create group = %d: %s", createRec.Code, createRec.Body.String())
	}
	var created GroupSessionDto
	_ = json.Unmarshal(createRec.Body.Bytes(), &created)
	code := created.Code

	initialEta := curTime.Add(3 * time.Hour)
	mintReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", strings.NewReader(`{"eta_at":"`+initialEta.Format(time.RFC3339)+`"}`))
	mintReq.Header.Set("Content-Type", "application/json")
	mintReq.Header.Set("X-Device-Token", ownerToken)
	mintRec := httptest.NewRecorder()
	mux.ServeHTTP(mintRec, mintReq)
	if mintRec.Code != http.StatusCreated {
		t.Fatalf("mint watch = %d: %s", mintRec.Code, mintRec.Body.String())
	}
	var minted WatchTokenResponseDto
	_ = json.Unmarshal(mintRec.Body.Bytes(), &minted)
	tokenHash := hashWatchToken(minted.Token)

	if _, ok := handler.memoryStore().GetGroupWatchEta(code, tokenHash); !ok {
		t.Fatal("expected watch ETA state to be stored in LiveMemoryStore after mint")
	}

	// 2. Last member leaves -> revokes watch token AND clears watch ETA state.
	leaveReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/leave", nil)
	leaveReq.Header.Set("X-Device-Token", ownerToken)
	leaveRec := httptest.NewRecorder()
	mux.ServeHTTP(leaveRec, leaveReq)
	if leaveRec.Code != http.StatusOK {
		t.Fatalf("leave group = %d: %s", leaveRec.Code, leaveRec.Body.String())
	}
	if _, ok := handler.memoryStore().GetGroupWatchEta(code, tokenHash); ok {
		t.Fatal("expected watch ETA state to be cleared when last member leaves group")
	}

	// 3. Re-join, mint watch with ETA, then expire group via cleanTrailGroupsGC.
	joinReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/join", strings.NewReader(`{"displayName":"Elena","lat":45.408,"lon":25.542}`))
	joinReq.Header.Set("Content-Type", "application/json")
	joinReq.Header.Set("X-Device-Token", ownerToken)
	joinRec := httptest.NewRecorder()
	mux.ServeHTTP(joinRec, joinReq)
	if joinRec.Code != http.StatusOK {
		t.Fatalf("re-join group = %d: %s", joinRec.Code, joinRec.Body.String())
	}
	mint2Req := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/watch", strings.NewReader(`{"eta_at":"`+initialEta.Format(time.RFC3339)+`"}`))
	mint2Req.Header.Set("Content-Type", "application/json")
	mint2Req.Header.Set("X-Device-Token", ownerToken)
	mint2Rec := httptest.NewRecorder()
	mux.ServeHTTP(mint2Rec, mint2Req)
	if mint2Rec.Code != http.StatusCreated {
		t.Fatalf("mint2 watch = %d: %s", mint2Rec.Code, mint2Rec.Body.String())
	}
	var minted2 WatchTokenResponseDto
	_ = json.Unmarshal(mint2Rec.Body.Bytes(), &minted2)
	tokenHash2 := hashWatchToken(minted2.Token)
	if _, ok := handler.memoryStore().GetGroupWatchEta(code, tokenHash2); !ok {
		t.Fatal("expected watch ETA state after second mint")
	}

	// Advance clock past 12h TTL and run cleanTrailGroupsGC.
	if err := cleanTrailGroupsGC(app, handler.memoryStore(), curTime.Add(24*time.Hour)); err != nil {
		t.Fatalf("cleanTrailGroupsGC: %v", err)
	}
	if _, ok := handler.memoryStore().GetGroupWatchEta(code, tokenHash2); ok {
		t.Fatal("expected watch ETA state to be cleared after group expiry GC")
	}
}
