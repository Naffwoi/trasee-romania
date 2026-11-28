package routes

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/core"
)

func waveDGroupWithWatch(t *testing.T) (http.Handler, core.App, string, string, string, string) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	curTime := time.Date(2026, 11, 20, 10, 0, 0, 0, time.UTC)
	mux, _ := buildWatchTestMux(t, app, func() time.Time { return curTime })

	ownerToken := strings.Repeat("3", 64)
	joinerToken := strings.Repeat("4", 64)
	createReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups", strings.NewReader(`{"displayName":"Ana","lat":45.4458,"lon":25.4563}`))
	createReq.Header.Set("Content-Type", "application/json")
	createReq.Header.Set("X-Device-Token", ownerToken)
	createRec := httptest.NewRecorder()
	mux.ServeHTTP(createRec, createReq)
	if createRec.Code != http.StatusOK {
		t.Fatalf("create group = %d: %s", createRec.Code, createRec.Body.String())
	}
	var created GroupSessionDto
	_ = json.Unmarshal(createRec.Body.Bytes(), &created)

	mintReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+created.Code+"/watch", nil)
	mintReq.Header.Set("X-Device-Token", ownerToken)
	mintRec := httptest.NewRecorder()
	mux.ServeHTTP(mintRec, mintReq)
	if mintRec.Code != http.StatusCreated {
		t.Fatalf("mint = %d: %s", mintRec.Code, mintRec.Body.String())
	}
	var mint struct {
		Token string `json:"token"`
	}
	_ = json.Unmarshal(mintRec.Body.Bytes(), &mint)
	return mux, app, created.Code, mint.Token, ownerToken, joinerToken
}

func TestWatchSkipsMembersWithoutRealFix(t *testing.T) {
	mux, _, code, token, _, joinerToken := waveDGroupWithWatch(t)

	joinReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/join", strings.NewReader(`{"displayName":"Fara GPS"}`))
	joinReq.Header.Set("Content-Type", "application/json")
	joinReq.Header.Set("X-Device-Token", joinerToken)
	joinRec := httptest.NewRecorder()
	mux.ServeHTTP(joinRec, joinReq)
	if joinRec.Code != http.StatusOK {
		t.Fatalf("join = %d: %s", joinRec.Code, joinRec.Body.String())
	}

	req := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+token, nil)
	req.RemoteAddr = "203.0.113.10:50000"
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("watch = %d: %s", rec.Code, rec.Body.String())
	}
	var resp struct {
		Members []struct {
			DisplayName string  `json:"displayName"`
			Lat         float64 `json:"lat"`
			Lon         float64 `json:"lon"`
		} `json:"members"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &resp)
	if len(resp.Members) != 1 || resp.Members[0].DisplayName != "Ana" {
		t.Fatalf("expected only the member with a real fix, got %s", rec.Body.String())
	}
}

func TestLeaveLastMemberRevokesWatchToken(t *testing.T) {
	mux, _, code, token, ownerToken, _ := waveDGroupWithWatch(t)

	leave := httptest.NewRequest(http.MethodPost, "/api/v1/live/groups/"+code+"/leave", nil)
	leave.Header.Set("X-Device-Token", ownerToken)
	leaveRec := httptest.NewRecorder()
	mux.ServeHTTP(leaveRec, leave)
	if leaveRec.Code != http.StatusOK {
		t.Fatalf("leave = %d: %s", leaveRec.Code, leaveRec.Body.String())
	}

	req := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+token, nil)
	req.RemoteAddr = "203.0.113.11:50000"
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusNotFound {
		t.Fatalf("watch after last member left = %d, want 404: %s", rec.Code, rec.Body.String())
	}
}

func TestWatchRateLimitedResponseIsNoStoreNoIndex(t *testing.T) {
	mux, _, _, token, _, _ := waveDGroupWithWatch(t)
	const ip = "203.0.113.50:40000"
	var last *httptest.ResponseRecorder
	for i := 0; i < 31; i++ {
		r := httptest.NewRequest(http.MethodGet, "/api/v1/live/watch/"+token, nil)
		r.RemoteAddr = ip
		last = httptest.NewRecorder()
		mux.ServeHTTP(last, r)
	}
	if last.Code != http.StatusTooManyRequests {
		t.Fatalf("expected 429, got %d", last.Code)
	}
	if last.Header().Get("Cache-Control") != "no-store" || last.Header().Get("X-Robots-Tag") != "noindex" {
		t.Fatalf("429 headers: Cache-Control=%q X-Robots-Tag=%q", last.Header().Get("Cache-Control"), last.Header().Get("X-Robots-Tag"))
	}
}

func TestLeaderboardHasOwnLimiter(t *testing.T) {
	mux, _ := buildPublicLiveTestMux(t, nil)
	tok := strings.Repeat("a", 64)
	for i := 0; i < 60; i++ {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/some-trail/summary", nil)
		req.Header.Set("X-Device-Token", tok)
		req.RemoteAddr = "198.51.100.9:1000"
		mux.ServeHTTP(httptest.NewRecorder(), req)
	}
	req := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/some-trail/leaderboard", nil)
	req.Header.Set("X-Device-Token", tok)
	req.RemoteAddr = "198.51.100.9:1000"
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code == http.StatusTooManyRequests {
		t.Fatalf("leaderboard must not share the summary limiter")
	}
}

func TestEnvironmentIsRateLimited(t *testing.T) {
	mux, _ := buildPublicLiveTestMux(t, nil)
	tok := strings.Repeat("b", 64)
	limited := false
	for i := 0; i < 200; i++ {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/some-trail/environment", nil)
		req.Header.Set("X-Device-Token", tok)
		req.RemoteAddr = "198.51.100.19:1000"
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code == http.StatusTooManyRequests {
			limited = true
			break
		}
	}
	if !limited {
		t.Fatal("environment endpoint is not rate limited")
	}
}
