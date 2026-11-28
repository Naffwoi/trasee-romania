package routes

import (
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	validation "github.com/go-ozzo/ozzo-validation/v4"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/router"

	"pocketbase/services/live"
)

func TestErrorEnvelopeMapsRawErrorsLikePocketBase(t *testing.T) {
	mux, _ := buildErrorEnvelopeTestMux(t, func(r *router.Router[*core.RequestEvent]) {
		r.GET("/test/raw-validation", func(e *core.RequestEvent) error {
			return validation.Errors{"name": validation.NewError("validation_required", "Cannot be blank.")}
		})
		r.GET("/test/raw-wrapped-validation", func(e *core.RequestEvent) error {
			return errors.Join(errors.New("save failed"), validation.Errors{"x": validation.NewError("validation_invalid", "bad")})
		})
		r.GET("/test/raw-norows", func(e *core.RequestEvent) error { return sql.ErrNoRows })
		r.GET("/test/raw-other", func(e *core.RequestEvent) error { return errors.New("boom") })
		r.GET("/test/status-405", func(e *core.RequestEvent) error {
			return router.NewApiError(http.StatusMethodNotAllowed, "nope", nil)
		})
		r.GET("/test/status-413", func(e *core.RequestEvent) error {
			return router.NewApiError(http.StatusRequestEntityTooLarge, "big", nil)
		})
	})

	cases := []struct {
		path        string
		wantStatus  int
		wantCode    string
		wantDetails string
	}{
		{"/test/raw-validation", 400, "bad_request", "name"},
		{"/test/raw-wrapped-validation", 400, "bad_request", "x"},
		{"/test/raw-norows", 404, "not_found", ""},
		{"/test/raw-other", 500, "internal_error", ""},
		{"/test/status-405", 405, "method_not_allowed", ""},
		{"/test/status-413", 413, "payload_too_large", ""},
	}
	for _, tc := range cases {
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, tc.path, nil))
		if rec.Code != tc.wantStatus {
			t.Fatalf("%s status = %d, want %d (%s)", tc.path, rec.Code, tc.wantStatus, rec.Body.String())
		}
		var body map[string]any
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
			t.Fatalf("%s: %v", tc.path, err)
		}
		if body["code"] != tc.wantCode {
			t.Fatalf("%s code = %v, want %s (%s)", tc.path, body["code"], tc.wantCode, rec.Body.String())
		}
		if tc.wantDetails != "" {
			d, _ := body["details"].(map[string]any)
			if _, ok := d[tc.wantDetails]; !ok {
				t.Fatalf("%s details missing %q: %s", tc.path, tc.wantDetails, rec.Body.String())
			}
		}
	}
}

type deviceFixture struct {
	app  *core.BaseApp
	mux  http.Handler
	user *core.Record
	jwt  string
}

func newDeviceFixture(t *testing.T, name string) deviceFixture {
	t.Helper()
	app, mux := setupDeviceSessionTestMux(t)
	user, jwt := createAccountTestUser(t, app, name, name+"@example.com", "StrongPass123!")
	return deviceFixture{app, mux, user, jwt}
}

func (f deviceFixture) mint(t *testing.T, platform string) (id, token string) {
	t.Helper()
	rec := doDeviceReq(f.mux, http.MethodPost, "/auth/device-session", f.jwt, nil, map[string]any{"name": "d", "platform": platform})
	if rec.Code != http.StatusCreated {
		t.Fatalf("mint = %d (%s)", rec.Code, rec.Body.String())
	}
	var out struct{ ID, Token string }
	var raw map[string]any
	_ = json.Unmarshal(rec.Body.Bytes(), &raw)
	out.ID, _ = raw["id"].(string)
	out.Token, _ = raw["token"].(string)
	return out.ID, out.Token
}

// Bug 2: a revocation that lands between the exchange's load and its
// last_used_at write must stay revoked.
func TestDeviceSessionExchangeDoesNotResurrectRevokedSession(t *testing.T) {
	f := newDeviceFixture(t, "devrace")
	id, tok := f.mint(t, "ios")

	fired := false
	// Simulate the concurrent revocation: it commits right after the exchange
	// loaded the session.
	testHookAfterDeviceSessionLoad = func() {
		if fired {
			return
		}
		fired = true
		if _, err := f.app.DB().NewQuery("UPDATE device_sessions SET revoked_at = {:ts} WHERE id = {:id}").
			Bind(dbx.Params{"ts": time.Now().UTC().Format("2006-01-02 15:04:05.000Z"), "id": id}).Execute(); err != nil {
			t.Fatal(err)
		}
	}
	defer func() { testHookAfterDeviceSessionLoad = nil }()

	rec := doDeviceReq(f.mux, http.MethodPost, "/auth/device-session/exchange", "", map[string]string{"RemoteAddr": "198.51.100.201:1"}, map[string]any{"token": tok})
	_ = rec // either outcome is acceptable for the in-flight request

	got, err := f.app.FindRecordById("device_sessions", id)
	if err != nil {
		t.Fatal(err)
	}
	if got.GetDateTime("revoked_at").IsZero() {
		t.Fatal("revocation committed between load and save was overwritten")
	}
	again := doDeviceReq(f.mux, http.MethodPost, "/auth/device-session/exchange", "", map[string]string{"RemoteAddr": "198.51.100.201:1"}, map[string]any{"token": tok})
	if again.Code != http.StatusUnauthorized {
		t.Fatalf("exchange after revocation = %d, want 401", again.Code)
	}
}

// Bug 3: device-session holders cannot mint further device sessions.
func TestDeviceSessionCreationRefusedForDeviceSessionAuth(t *testing.T) {
	f := newDeviceFixture(t, "devnest")
	id, tok := f.mint(t, "ios")

	ex := doDeviceReq(f.mux, http.MethodPost, "/auth/device-session/exchange", "", map[string]string{"RemoteAddr": "198.51.100.202:1"}, map[string]any{"token": tok})
	if ex.Code != http.StatusOK {
		t.Fatalf("exchange = %d", ex.Code)
	}
	var exResp struct{ Token string }
	_ = json.Unmarshal(ex.Body.Bytes(), &exResp)
	body := map[string]any{"name": "evil", "platform": "ios"}

	// exchanged JWT (carries the device claim)
	if rec := doDeviceReq(f.mux, http.MethodPost, "/auth/device-session", exResp.Token, nil, body); rec.Code != http.StatusForbidden {
		t.Fatalf("exchanged JWT create = %d, want 403 (%s)", rec.Code, rec.Body.String())
	}
	// proxy-forwarded header with a plain JWT
	if rec := doDeviceReq(f.mux, http.MethodPost, "/auth/device-session", f.jwt, map[string]string{"X-Device-Session-Id": id}, body); rec.Code != http.StatusForbidden {
		t.Fatalf("header create = %d, want 403 (%s)", rec.Code, rec.Body.String())
	}
	// Go-direct wds_ bearer
	if rec := doDeviceReq(f.mux, http.MethodPost, "/auth/device-session", tok, nil, body); rec.Code == http.StatusCreated {
		t.Fatalf("wds_ bearer create = %d, want refusal", rec.Code)
	}
	// normal session still works
	if rec := doDeviceReq(f.mux, http.MethodPost, "/auth/device-session", f.jwt, nil, body); rec.Code != http.StatusCreated {
		t.Fatalf("normal create = %d (%s)", rec.Code, rec.Body.String())
	}
}

// Bug 4: platform "web" is rejected.
func TestDeviceSessionRejectsWebPlatform(t *testing.T) {
	f := newDeviceFixture(t, "devweb")
	rec := doDeviceReq(f.mux, http.MethodPost, "/auth/device-session", f.jwt, nil, map[string]any{"name": "w", "platform": "web"})
	if rec.Code != http.StatusBadRequest || !strings.Contains(rec.Body.String(), "bad_request") {
		t.Fatalf("web platform = %d (%s), want 400 bad_request", rec.Code, rec.Body.String())
	}
}

// Bug 5: heartbeat presence:false clears the device's earlier presence.
func TestTrailLiveHeartbeatPresenceFalseClearsEarlierPresence(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	now := time.Date(2026, 11, 19, 11, 0, 0, 0, time.UTC)
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	handler.Now = func() time.Time { return now }

	hb := func(body string) {
		st, raw := invokeLiveHandler(t, app, handler.Heartbeat, liveCallOptions{
			method: http.MethodPost, target: "/live/heartbeat", body: body,
			secret: testLiveSecret, deviceHash: "dev-clear",
		})
		if st != http.StatusOK {
			t.Fatalf("heartbeat = %d: %s", st, raw)
		}
	}
	count := func() int {
		st, raw := invokeLiveHandler(t, app, handler.TrailSummary, liveCallOptions{
			method: http.MethodGet, target: "/live/trail/trail-bucegi/summary?lat=45.40&lon=25.54",
			secret: testLiveSecret, deviceHash: "observer", pathValues: map[string]string{"id": "trail-bucegi"},
		})
		if st != http.StatusOK {
			t.Fatalf("summary = %d", st)
		}
		var r struct {
			ActiveHikers30m int `json:"activeHikers30m"`
		}
		_ = json.Unmarshal(raw, &r)
		return r.ActiveHikers30m
	}
	hb(`{"trailId":"trail-bucegi","lat":45.40,"lon":25.54,"presence":true}`)
	if c := count(); c != 1 {
		t.Fatalf("after presence:true count = %d, want 1", c)
	}
	hb(`{"trailId":"trail-bucegi","lat":45.40,"lon":25.54,"presence":false}`)
	if c := count(); c != 0 {
		t.Fatalf("after presence:false count = %d, want 0", c)
	}
}
