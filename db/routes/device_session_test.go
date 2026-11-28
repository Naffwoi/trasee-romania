package routes

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/security"
)

func setupDeviceSessionTestMux(t *testing.T) (*core.BaseApp, http.Handler) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	handler := NewAccountHandler()
	se := &core.ServeEvent{App: app, Router: pbRouter}
	se.Router.POST("/auth/token", AuthToken)
	registerAccountRoutesWithHandler(se, handler)
	RegisterDeviceSessionRoutes(se)
	RegisterLegalRoutes(se)

	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatal(err)
	}
	return app, mux
}

func doDeviceReq(
	mux http.Handler,
	method, path, token string,
	headers map[string]string,
	body any,
) *httptest.ResponseRecorder {
	var r io.Reader
	if body != nil {
		switch v := body.(type) {
		case string:
			r = strings.NewReader(v)
		default:
			b, _ := json.Marshal(body)
			r = bytes.NewReader(b)
		}
	}
	req := httptest.NewRequest(method, path, r)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	for k, v := range headers {
		if k == "RemoteAddr" {
			req.RemoteAddr = v
		} else {
			req.Header.Set(k, v)
		}
	}
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

func TestDeviceSessionCreateAuthValidationAndHashing(t *testing.T) {
	app, mux := setupDeviceSessionTestMux(t)
	user, jwt := createAccountTestUser(t, app, "devcreate", "devcreate@example.com", "StrongPass123!")

	// 1. Unauthenticated -> 401
	rec := doDeviceReq(mux, http.MethodPost, "/auth/device-session", "", nil, map[string]any{
		"name":     "iPhone 15",
		"platform": "ios",
	})
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("unauthenticated POST /auth/device-session = %d, want 401 (%s)", rec.Code, rec.Body.String())
	}

	// 2. hiiko_key API key and static JWT rejected -> 401
	rawKey := "hiiko_key_0123456789abcdef0123456789abcdef"
	apiTokensCol, err := app.FindCollectionByNameOrId("api_tokens")
	if err != nil {
		t.Fatal(err)
	}
	tokRec := core.NewRecord(apiTokensCol)
	tokRec.Set("name", "cli")
	tokRec.Set("token", security.SHA256(rawKey))
	tokRec.Set("user", user.Id)
	if err := app.Save(tokRec); err != nil {
		t.Fatal(err)
	}

	recKey := doDeviceReq(mux, http.MethodPost, "/auth/device-session", rawKey, nil, map[string]any{
		"name":     "CLI",
		"platform": "ios",
	})
	if recKey.Code != http.StatusUnauthorized {
		t.Fatalf("hiiko_key POST /auth/device-session = %d, want 401", recKey.Code)
	}

	staticJWT, err := user.NewStaticAuthToken(time.Hour)
	if err != nil {
		t.Fatal(err)
	}
	recStatic := doDeviceReq(mux, http.MethodPost, "/auth/device-session", staticJWT, nil, map[string]any{
		"name":     "Static",
		"platform": "ios",
	})
	if recStatic.Code != http.StatusUnauthorized {
		t.Fatalf("static JWT POST /auth/device-session = %d, want 401", recStatic.Code)
	}

	// 3. Name > 60 chars and invalid platform -> 400 bad_request
	recLongName := doDeviceReq(mux, http.MethodPost, "/auth/device-session", jwt, nil, map[string]any{
		"name":     strings.Repeat("ă", 61),
		"platform": "ios",
	})
	if recLongName.Code != http.StatusBadRequest {
		t.Fatalf("name > 60 runes = %d, want 400 (%s)", recLongName.Code, recLongName.Body.String())
	}

	for _, badPlatform := range []string{"", "windows", "macos"} {
		recBadPlat := doDeviceReq(mux, http.MethodPost, "/auth/device-session", jwt, nil, map[string]any{
			"name":     "Phone",
			"platform": badPlatform,
		})
		if recBadPlat.Code != http.StatusBadRequest {
			t.Fatalf("platform %q = %d, want 400 (%s)", badPlatform, recBadPlat.Code, recBadPlat.Body.String())
		}
	}

	// 4. Valid create -> 201 {id, token, created}, SHA-256 hash stored
	recOK := doDeviceReq(mux, http.MethodPost, "/auth/device-session", jwt, nil, map[string]any{
		"name":     "iPhone 15 Pro",
		"platform": "ios",
	})
	if recOK.Code != http.StatusCreated {
		t.Fatalf("valid POST /auth/device-session = %d, want 201 (%s)", recOK.Code, recOK.Body.String())
	}
	var created struct {
		ID      string `json:"id"`
		Token   string `json:"token"`
		Created string `json:"created"`
	}
	if err := json.Unmarshal(recOK.Body.Bytes(), &created); err != nil {
		t.Fatalf("unmarshal 201: %v", err)
	}
	if created.ID == "" || created.Created == "" {
		t.Fatalf("expected non-empty id and created, got %+v", created)
	}
	if !strings.HasPrefix(created.Token, "wds_") || len(created.Token) != 47 {
		t.Fatalf("expected wds_ + 43 chars (len 47), got len=%d token=%q", len(created.Token), created.Token)
	}
	rawBytes, err := base64.RawURLEncoding.DecodeString(strings.TrimPrefix(created.Token, "wds_"))
	if err != nil || len(rawBytes) != 32 {
		t.Fatalf("expected 32 base64url bytes after wds_, len=%d err=%v", len(rawBytes), err)
	}

	dbRec, err := app.FindRecordById("device_sessions", created.ID)
	if err != nil {
		t.Fatalf("find created device_session: %v", err)
	}
	wantHash := security.SHA256(created.Token)
	if gotHash := dbRec.GetString("token_hash"); gotHash != wantHash {
		t.Fatalf("token_hash = %q, want sha256 %q", gotHash, wantHash)
	}
}

func TestDeviceSessionMax20ActiveEvictsOldest(t *testing.T) {
	app, mux := setupDeviceSessionTestMux(t)
	user, jwt := createAccountTestUser(t, app, "devmax20", "devmax20@example.com", "StrongPass123!")

	type minted struct {
		ID    string `json:"id"`
		Token string `json:"token"`
	}
	sessions := make([]minted, 0, 21)
	for i := 0; i < 21; i++ {
		rec := doDeviceReq(mux, http.MethodPost, "/auth/device-session", jwt, nil, map[string]any{
			"name":     fmt.Sprintf("Device %d", i+1),
			"platform": "android",
		})
		if rec.Code != http.StatusCreated {
			t.Fatalf("create #%d = %d, want 201 (%s)", i+1, rec.Code, rec.Body.String())
		}
		var m minted
		if err := json.Unmarshal(rec.Body.Bytes(), &m); err != nil {
			t.Fatal(err)
		}
		sessions = append(sessions, m)
	}

	active, err := app.FindRecordsByFilter(
		"device_sessions",
		"user = {:uid} && revoked_at = ''",
		"",
		-1,
		0,
		dbx.Params{"uid": user.Id},
	)
	if err != nil {
		t.Fatal(err)
	}
	if len(active) != 20 {
		t.Fatalf("active sessions count = %d, want 20", len(active))
	}

	firstRec, err := app.FindRecordById("device_sessions", sessions[0].ID)
	if err != nil {
		t.Fatal(err)
	}
	if firstRec.GetDateTime("revoked_at").IsZero() {
		t.Fatalf("expected oldest session %s to be revoked when 21st was created", sessions[0].ID)
	}

	// Exchanging oldest (#1) fails with 401 session_revoked; #2 and #21 succeed.
	ex1 := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": sessions[0].Token})
	if ex1.Code != http.StatusUnauthorized {
		t.Fatalf("exchange evicted session #1 = %d, want 401 (%s)", ex1.Code, ex1.Body.String())
	}
	ex2 := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": sessions[1].Token})
	if ex2.Code != http.StatusOK {
		t.Fatalf("exchange session #2 = %d, want 200 (%s)", ex2.Code, ex2.Body.String())
	}
	ex21 := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": sessions[20].Token})
	if ex21.Code != http.StatusOK {
		t.Fatalf("exchange session #21 = %d, want 200 (%s)", ex21.Code, ex21.Body.String())
	}
}

func TestDeviceSessionExchangeSuccessConsentsThrottleExpiredRevokedAndRateLimit(t *testing.T) {
	app, mux := setupDeviceSessionTestMux(t)
	user, jwt := createAccountTestUser(t, app, "devexch", "devexch@example.com", "StrongPass123!")

	createRec := doDeviceReq(mux, http.MethodPost, "/auth/device-session", jwt, nil, map[string]any{
		"name":     "Pixel 9",
		"platform": "android",
	})
	if createRec.Code != http.StatusCreated {
		t.Fatalf("create = %d (%s)", createRec.Code, createRec.Body.String())
	}
	var created struct {
		ID    string `json:"id"`
		Token string `json:"token"`
	}
	_ = json.Unmarshal(createRec.Body.Bytes(), &created)

	// last_used_at is written with a conditional UPDATE (no record hooks), so
	// count writes by observing the stored value changing.
	var updateSaves int
	var lastSeenStored string
	countWrites := func() {
		var cur string
		_ = app.DB().NewQuery("SELECT last_used_at FROM device_sessions WHERE id = {:id}").
			Bind(dbx.Params{"id": created.ID}).Row(&cur)
		if cur != lastSeenStored {
			lastSeenStored = cur
			updateSaves++
		}
	}

	// 1st exchange -> 200, writes last_used_at once, returns refreshable JWT + missing_consents
	ex1 := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{
		"token": created.Token,
	})
	if ex1.Code != http.StatusOK {
		t.Fatalf("exchange #1 = %d, want 200 (%s)", ex1.Code, ex1.Body.String())
	}
	var exResp struct {
		Token           string         `json:"token"`
		Record          map[string]any `json:"record"`
		SessionID       string         `json:"session_id"`
		MissingConsents []string       `json:"missing_consents"`
	}
	if err := json.Unmarshal(ex1.Body.Bytes(), &exResp); err != nil {
		t.Fatalf("unmarshal exchange: %v", err)
	}
	if exResp.SessionID != created.ID {
		t.Fatalf("session_id = %q, want %q", exResp.SessionID, created.ID)
	}
	if exResp.Record["id"] != user.Id {
		t.Fatalf("record.id = %v, want %q", exResp.Record["id"], user.Id)
	}
	if len(exResp.MissingConsents) == 0 {
		t.Fatalf("expected missing_consents before accepting legal docs, got %v", exResp.MissingConsents)
	}
	countWrites()
	if updateSaves != 1 {
		t.Fatalf("updateSaves after 1st exchange = %d, want 1", updateSaves)
	}

	// Exchanged JWT must be refreshable and accepted by /account
	acctRec := doDeviceReq(mux, http.MethodGet, "/account", exResp.Token, nil, nil)
	if acctRec.Code != http.StatusOK {
		t.Fatalf("GET /account with exchanged JWT = %d, want 200 (%s)", acctRec.Code, acctRec.Body.String())
	}

	// 2nd exchange within 1 hour -> throttled (no DB write)
	ex2 := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{
		"token": created.Token,
	})
	if ex2.Code != http.StatusOK {
		t.Fatalf("exchange #2 = %d, want 200", ex2.Code)
	}
	countWrites()
	if updateSaves != 1 {
		t.Fatalf("updateSaves after 2nd exchange within 1h = %d, want 1", updateSaves)
	}

	// Backdate last_used_at to 2 hours ago -> 3rd exchange writes last_used_at again
	twoHoursAgo := time.Now().UTC().Add(-2 * time.Hour).Format("2006-01-02 15:04:05.000Z")
	if _, err := app.DB().NewQuery(
		"UPDATE device_sessions SET last_used_at = {:ts} WHERE id = {:id}",
	).Bind(dbx.Params{"ts": twoHoursAgo, "id": created.ID}).Execute(); err != nil {
		t.Fatal(err)
	}
	lastSeenStored = twoHoursAgo
	ex3 := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{
		"token": created.Token,
	})
	if ex3.Code != http.StatusOK {
		t.Fatalf("exchange #3 = %d, want 200", ex3.Code)
	}
	countWrites()
	if updateSaves != 2 {
		t.Fatalf("updateSaves after >1h = %d, want 2", updateSaves)
	}

	// Idle > 180 days (via last_used_at) -> 401 session_revoked
	staleDate := time.Now().UTC().Add(-181 * 24 * time.Hour).Format("2006-01-02 15:04:05.000Z")
	if _, err := app.DB().NewQuery(
		"UPDATE device_sessions SET last_used_at = {:ts} WHERE id = {:id}",
	).Bind(dbx.Params{"ts": staleDate, "id": created.ID}).Execute(); err != nil {
		t.Fatal(err)
	}
	exStale := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", map[string]string{
		"RemoteAddr": "198.51.100.10:1234",
	}, map[string]any{"token": created.Token})
	if exStale.Code != http.StatusUnauthorized {
		t.Fatalf("idle >180d exchange = %d, want 401 (%s)", exStale.Code, exStale.Body.String())
	}
	var errBody map[string]any
	_ = json.Unmarshal(exStale.Body.Bytes(), &errBody)
	if errBody["code"] != "session_revoked" {
		t.Fatalf("idle >180d error code = %v, want session_revoked (%s)", errBody["code"], exStale.Body.String())
	}

	// Idle > 180 days (never used: last_used_at == '', created > 180d ago) -> 401 session_revoked
	if _, err := app.DB().NewQuery(
		"UPDATE device_sessions SET last_used_at = '', created = {:ts} WHERE id = {:id}",
	).Bind(dbx.Params{"ts": staleDate, "id": created.ID}).Execute(); err != nil {
		t.Fatal(err)
	}
	exStaleCreated := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", map[string]string{
		"RemoteAddr": "198.51.100.11:1234",
	}, map[string]any{"token": created.Token})
	if exStaleCreated.Code != http.StatusUnauthorized {
		t.Fatalf("never-used >180d created exchange = %d, want 401", exStaleCreated.Code)
	}

	// Per-IP failed exchange rate limit: 10 failed exchanges -> 401, 11th -> 429 rate_limited + Retry-After
	ipHeaders := map[string]string{"RemoteAddr": "198.51.100.77:4321"}
	for i := 0; i < 10; i++ {
		bad := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", ipHeaders, map[string]any{
			"token": fmt.Sprintf("wds_bogus_%037d", i),
		})
		if bad.Code != http.StatusUnauthorized {
			t.Fatalf("failed exchange #%d = %d, want 401 (%s)", i+1, bad.Code, bad.Body.String())
		}
	}
	limited := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", ipHeaders, map[string]any{
		"token": "wds_bogus_overflow_attempt_0000000000000000",
	})
	if limited.Code != http.StatusTooManyRequests {
		t.Fatalf("11th failed exchange = %d, want 429 (%s)", limited.Code, limited.Body.String())
	}
	if limited.Header().Get("Retry-After") == "" {
		t.Fatal("expected Retry-After header on 429 exchange response")
	}
	var rlBody map[string]any
	_ = json.Unmarshal(limited.Body.Bytes(), &rlBody)
	if rlBody["code"] != "rate_limited" {
		t.Fatalf("429 code = %v, want rate_limited (%s)", rlBody["code"], limited.Body.String())
	}
}

func TestDeviceSessionListDeleteCurrentDeleteByIdAndRevokeOthers(t *testing.T) {
	app, mux := setupDeviceSessionTestMux(t)
	_, jwtA := createAccountTestUser(t, app, "devusera", "devusera@example.com", "StrongPass123!")
	_, jwtB := createAccountTestUser(t, app, "devuserb", "devuserb@example.com", "StrongPass123!")

	mint := func(jwt, name, platform string) (id, tok string) {
		t.Helper()
		rec := doDeviceReq(mux, http.MethodPost, "/auth/device-session", jwt, nil, map[string]any{
			"name":     name,
			"platform": platform,
		})
		if rec.Code != http.StatusCreated {
			t.Fatalf("mint %s = %d (%s)", name, rec.Code, rec.Body.String())
		}
		var out struct {
			ID    string `json:"id"`
			Token string `json:"token"`
		}
		_ = json.Unmarshal(rec.Body.Bytes(), &out)
		return out.ID, out.Token
	}

	s1ID, s1Tok := mint(jwtA, "Phone 1", "ios")
	s2ID, s2Tok := mint(jwtA, "Phone 2", "android")
	s3ID, s3Tok := mint(jwtA, "Web App", "ios")
	b1ID, b1Tok := mint(jwtB, "Bob Phone", "ios")

	// GET /account/devices marks X-Device-Session-Id as current
	listRec := doDeviceReq(mux, http.MethodGet, "/account/devices", jwtA, map[string]string{
		"X-Device-Session-Id": s2ID,
	}, nil)
	if listRec.Code != http.StatusOK {
		t.Fatalf("GET /account/devices = %d (%s)", listRec.Code, listRec.Body.String())
	}
	var items []struct {
		ID         string `json:"id"`
		Name       string `json:"name"`
		Platform   string `json:"platform"`
		Created    string `json:"created"`
		LastUsedAt string `json:"last_used_at"`
		Current    bool   `json:"current"`
	}
	if err := json.Unmarshal(listRec.Body.Bytes(), &items); err != nil {
		t.Fatalf("unmarshal devices: %v", err)
	}
	if len(items) != 3 {
		t.Fatalf("expected 3 devices for user A, got %d (%+v)", len(items), items)
	}
	currentCount := 0
	for _, it := range items {
		if it.ID == b1ID {
			t.Fatal("user B device leaked into user A device list")
		}
		if it.Current {
			currentCount++
			if it.ID != s2ID {
				t.Fatalf("wrong session marked current: %s, want %s", it.ID, s2ID)
			}
		}
	}
	if currentCount != 1 {
		t.Fatalf("expected 1 current device, got %d", currentCount)
	}

	// DELETE another user's device id -> 404 not_found (and B's token still works)
	delOther := doDeviceReq(mux, http.MethodDelete, "/account/devices/"+b1ID, jwtA, nil, nil)
	if delOther.Code != http.StatusNotFound {
		t.Fatalf("DELETE another user's device = %d, want 404 (%s)", delOther.Code, delOther.Body.String())
	}
	if exB := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": b1Tok}); exB.Code != http.StatusOK {
		t.Fatalf("user B token should stay valid, got %d", exB.Code)
	}

	// DELETE /account/devices/{id} -> 204
	delS1 := doDeviceReq(mux, http.MethodDelete, "/account/devices/"+s1ID, jwtA, nil, nil)
	if delS1.Code != http.StatusNoContent {
		t.Fatalf("DELETE s1 = %d, want 204 (%s)", delS1.Code, delS1.Body.String())
	}
	if exS1 := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": s1Tok}); exS1.Code != http.StatusUnauthorized {
		t.Fatalf("revoked s1 exchange = %d, want 401", exS1.Code)
	}

	// DELETE /account/devices/current: missing header -> 404; another user's id -> 404; valid -> 204
	if delNoHdr := doDeviceReq(mux, http.MethodDelete, "/account/devices/current", jwtA, nil, nil); delNoHdr.Code != http.StatusNotFound {
		t.Fatalf("DELETE /account/devices/current without header = %d, want 404", delNoHdr.Code)
	}
	if delOtherCur := doDeviceReq(mux, http.MethodDelete, "/account/devices/current", jwtA, map[string]string{"X-Device-Session-Id": b1ID}, nil); delOtherCur.Code != http.StatusNotFound {
		t.Fatalf("DELETE /account/devices/current with B's id = %d, want 404", delOtherCur.Code)
	}
	if delCur := doDeviceReq(mux, http.MethodDelete, "/account/devices/current", jwtA, map[string]string{"X-Device-Session-Id": s3ID}, nil); delCur.Code != http.StatusNoContent {
		t.Fatalf("DELETE /account/devices/current s3 = %d, want 204 (%s)", delCur.Code, delCur.Body.String())
	}
	if exS3 := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": s3Tok}); exS3.Code != http.StatusUnauthorized {
		t.Fatalf("revoked s3 exchange = %d, want 401", exS3.Code)
	}

	// POST /account/devices/revoke-others with X-Device-Session-Id keeps current and revokes others
	_, s4Tok := mint(jwtA, "Tablet 4", "ios")
	_, s5Tok := mint(jwtA, "Tablet 5", "android")
	revOthers := doDeviceReq(mux, http.MethodPost, "/account/devices/revoke-others", jwtA, map[string]string{
		"X-Device-Session-Id": s2ID,
	}, nil)
	if revOthers.Code != http.StatusNoContent {
		t.Fatalf("POST /account/devices/revoke-others = %d, want 204 (%s)", revOthers.Code, revOthers.Body.String())
	}
	if exS2 := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": s2Tok}); exS2.Code != http.StatusOK {
		t.Fatalf("current s2 should remain active, got %d", exS2.Code)
	}
	for _, tok := range []string{s4Tok, s5Tok} {
		if ex := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": tok}); ex.Code != http.StatusUnauthorized {
			t.Fatalf("other device should be revoked, got %d", ex.Code)
		}
	}

	// POST /account/devices/revoke-others WITHOUT X-Device-Session-Id (web browser cookie session) revokes ALL active sessions
	_, s6Tok := mint(jwtA, "Tablet 6", "ios")
	revAll := doDeviceReq(mux, http.MethodPost, "/account/devices/revoke-others", jwtA, nil, nil)
	if revAll.Code != http.StatusNoContent {
		t.Fatalf("POST /account/devices/revoke-others (empty header) = %d, want 204 (%s)", revAll.Code, revAll.Body.String())
	}
	for _, tok := range []string{s2Tok, s6Tok} {
		if ex := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": tok}); ex.Code != http.StatusUnauthorized {
			t.Fatalf("expected all sessions revoked when X-Device-Session-Id is empty, got %d", ex.Code)
		}
	}
	listEmpty := doDeviceReq(mux, http.MethodGet, "/account/devices", jwtA, nil, nil)
	if strings.TrimSpace(listEmpty.Body.String()) != "[]" {
		t.Fatalf("expected empty JSON array [] after revoking all, got %s", listEmpty.Body.String())
	}
}

func TestDeviceSessionRevokedOnPasswordChangePasswordResetAndUserDelete(t *testing.T) {
	app, mux := setupDeviceSessionTestMux(t)

	mint := func(jwt string) string {
		t.Helper()
		rec := doDeviceReq(mux, http.MethodPost, "/auth/device-session", jwt, nil, map[string]any{
			"name":     "Hiker Phone",
			"platform": "ios",
		})
		if rec.Code != http.StatusCreated {
			t.Fatalf("mint = %d (%s)", rec.Code, rec.Body.String())
		}
		var out struct {
			Token string `json:"token"`
		}
		_ = json.Unmarshal(rec.Body.Bytes(), &out)
		return out.Token
	}

	// 1. Password change via PATCH /api/collections/users/records/{id}
	user1, jwt1 := createAccountTestUser(t, app, "pwdchange", "pwdchange@example.com", "OldPass123!")
	wds1 := mint(jwt1)

	// Warm wds_ in-process cache before password change
	warmReq1 := httptest.NewRequest(http.MethodGet, "/api/v1/live/reports", nil)
	warmReq1.Header.Set("Authorization", "Bearer "+wds1)
	if got := ResolveAuthUserRecordFromRequest(app, warmReq1); got == nil || got.Id != user1.Id {
		t.Fatalf("expected warm wds1 to resolve user1, got %v", got)
	}

	// Failed password update (wrong oldPassword) MUST NOT revoke session
	badPatch := doDeviceReq(mux, http.MethodPatch, "/api/collections/users/records/"+user1.Id, jwt1, nil, map[string]any{
		"oldPassword":     "WrongOldPass!",
		"password":        "NewPass456!",
		"passwordConfirm": "NewPass456!",
	})
	if badPatch.Code == http.StatusOK {
		t.Fatal("expected wrong oldPassword PATCH to fail")
	}
	if got := ResolveAuthUserRecordFromRequest(app, warmReq1); got == nil || got.Id != user1.Id {
		t.Fatal("failed password change must not revoke active device session")
	}

	// Successful password update revokes session AND evicts wds_ cache
	okPatch := doDeviceReq(mux, http.MethodPatch, "/api/collections/users/records/"+user1.Id, jwt1, nil, map[string]any{
		"oldPassword":     "OldPass123!",
		"password":        "NewPass456!",
		"passwordConfirm": "NewPass456!",
	})
	if okPatch.Code != http.StatusOK {
		t.Fatalf("valid password PATCH = %d (%s)", okPatch.Code, okPatch.Body.String())
	}
	if ex := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": wds1}); ex.Code != http.StatusUnauthorized {
		t.Fatalf("exchange after password change = %d, want 401", ex.Code)
	}
	if got := ResolveAuthUserRecordFromRequest(app, warmReq1); got != nil {
		t.Fatalf("expected wds1 cache evicted after password change, got user %s", got.Id)
	}

	// 2. Password reset confirmation via POST /api/collections/users/confirm-password-reset
	user2, jwt2 := createAccountTestUser(t, app, "pwdreset", "pwdreset@example.com", "OldReset123!")
	wds2 := mint(jwt2)
	warmReq2 := httptest.NewRequest(http.MethodGet, "/api/v1/live/reports", nil)
	warmReq2.Header.Set("Authorization", "Bearer "+wds2)
	if got := ResolveAuthUserRecordFromRequest(app, warmReq2); got == nil || got.Id != user2.Id {
		t.Fatalf("expected warm wds2 to resolve user2, got %v", got)
	}

	resetToken, err := user2.NewPasswordResetToken()
	if err != nil {
		t.Fatal(err)
	}
	confirmRec := doDeviceReq(mux, http.MethodPost, "/api/collections/users/confirm-password-reset", "", nil, map[string]any{
		"token":           resetToken,
		"password":        "ResetPass789!",
		"passwordConfirm": "ResetPass789!",
	})
	if confirmRec.Code != http.StatusNoContent {
		t.Fatalf("confirm-password-reset = %d, want 204 (%s)", confirmRec.Code, confirmRec.Body.String())
	}
	if ex := doDeviceReq(mux, http.MethodPost, "/auth/device-session/exchange", "", nil, map[string]any{"token": wds2}); ex.Code != http.StatusUnauthorized {
		t.Fatalf("exchange after password reset = %d, want 401", ex.Code)
	}
	if got := ResolveAuthUserRecordFromRequest(app, warmReq2); got != nil {
		t.Fatalf("expected wds2 cache evicted after password reset, got user %s", got.Id)
	}

	// 3. User deletion evicts wds_ cache immediately
	user3, jwt3 := createAccountTestUser(t, app, "usrdel", "usrdel@example.com", "DelPass123!")
	wds3 := mint(jwt3)
	warmReq3 := httptest.NewRequest(http.MethodGet, "/api/v1/live/reports", nil)
	warmReq3.Header.Set("Authorization", "Bearer "+wds3)
	if got := ResolveAuthUserRecordFromRequest(app, warmReq3); got == nil || got.Id != user3.Id {
		t.Fatalf("expected warm wds3 to resolve user3, got %v", got)
	}
	if err := app.Delete(user3); err != nil {
		t.Fatal(err)
	}
	if got := ResolveAuthUserRecordFromRequest(app, warmReq3); got != nil {
		t.Fatalf("expected wds3 cache evicted after user delete, got user %s", got.Id)
	}
}
