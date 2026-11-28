package routes

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	validation "github.com/go-ozzo/ozzo-validation/v4"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/router"

	"github.com/pocketbase/dbx"

	"pocketbase/hooks"
	"pocketbase/internal/apierr"
)

func contractFixturesDir(t *testing.T) string {
	t.Helper()
	_, thisFile, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("failed to resolve caller path for contract_fixtures_test.go")
	}
	return filepath.Clean(filepath.Join(filepath.Dir(thisFile), "..", "..", "contracts", "fixtures"))
}

func canonicalizeFixtureJSON(t *testing.T, raw []byte) []byte {
	t.Helper()
	var parsed any
	if err := json.Unmarshal(raw, &parsed); err != nil {
		t.Fatalf("invalid JSON response: %v (%s)", err, string(raw))
	}
	formatted, err := json.MarshalIndent(parsed, "", "  ")
	if err != nil {
		t.Fatalf("marshal canonical JSON: %v", err)
	}
	return append(formatted, '\n')
}

func invokeDirectEnvelopeResponse(t *testing.T, fn func(*core.RequestEvent) error) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	ev := &core.RequestEvent{
		Event: router.Event{
			Request:  httptest.NewRequest(http.MethodPost, "/api/v1/contract-fixture", nil),
			Response: rec,
		},
	}
	if err := fn(ev); err != nil {
		t.Fatalf("envelope writer returned error: %v", err)
	}
	return rec
}

func TestContractFixtures(t *testing.T) {
	fixturesDir := contractFixturesDir(t)
	update := os.Getenv("UPDATE_CONTRACT_FIXTURES") == "1"

	pbMux, _ := buildErrorEnvelopeTestMux(t, func(r *router.Router[*core.RequestEvent]) {
		r.POST("/contract/pb-validation", func(e *core.RequestEvent) error {
			return e.BadRequestError("Failed to create record.", validation.Errors{
				"name": validation.NewError("validation_required", "Cannot be blank."),
			})
		})
	})

	type fixtureCase struct {
		code       string
		wantStatus int
		checkHdr   func(t *testing.T, hdr http.Header)
		produce    func(t *testing.T) *httptest.ResponseRecorder
	}

	cases := []fixtureCase{
		{
			code:       "already_exists",
			wantStatus: http.StatusConflict,
			produce: func(t *testing.T) *httptest.ResponseRecorder {
				return realClientIDGuardResponse(t, true)
			},
		},
		{
			code:       "id_taken",
			wantStatus: http.StatusConflict,
			produce: func(t *testing.T) *httptest.ResponseRecorder {
				return realClientIDGuardResponse(t, false)
			},
		},
		{
			code:       "conflict",
			wantStatus: http.StatusConflict,
			produce:    realUpdatePreconditionResponse,
		},
		{
			code:       "consent_required",
			wantStatus: http.StatusForbidden,
			produce:    realConsentRequiredResponse,
		},
		{
			code:       "session_revoked",
			wantStatus: http.StatusUnauthorized,
			produce:    realSessionRevokedResponse,
		},
		{
			code:       "rate_limited",
			wantStatus: http.StatusTooManyRequests,
			checkHdr: func(t *testing.T, hdr http.Header) {
				if got := hdr.Get("Retry-After"); got != "60" {
					t.Fatalf("rate_limited Retry-After = %q, want 60", got)
				}
			},
			produce: func(t *testing.T) *httptest.ResponseRecorder {
				return invokeDirectEnvelopeResponse(t, func(e *core.RequestEvent) error {
					return apierr.WriteRetry(e, http.StatusTooManyRequests, "rate_limited", "rate_limit_exceeded", 60*time.Second)
				})
			},
		},
		{
			code:       "bad_request",
			wantStatus: http.StatusBadRequest,
			produce: func(t *testing.T) *httptest.ResponseRecorder {
				rec := httptest.NewRecorder()
				req := httptest.NewRequest(http.MethodPost, "/contract/pb-validation", nil)
				pbMux.ServeHTTP(rec, req)
				return rec
			},
		},
	}

	for _, tc := range cases {
		t.Run(tc.code, func(t *testing.T) {
			rec := tc.produce(t)
			if rec.Code != tc.wantStatus {
				t.Fatalf("status = %d, want %d (body: %s)", rec.Code, tc.wantStatus, rec.Body.String())
			}
			if tc.checkHdr != nil {
				tc.checkHdr(t, rec.Header())
			}

			got := canonicalizeFixtureJSON(t, normalizeFixtureBody(t, rec.Body.Bytes()))
			fixturePath := filepath.Join(fixturesDir, "go_"+tc.code+".json")

			if update {
				if err := os.MkdirAll(fixturesDir, 0o755); err != nil {
					t.Fatalf("mkdir %s: %v", fixturesDir, err)
				}
				if err := os.WriteFile(fixturePath, got, 0o644); err != nil {
					t.Fatalf("write fixture %s: %v", fixturePath, err)
				}
				return
			}

			want, err := os.ReadFile(fixturePath)
			if err != nil {
				t.Fatalf("missing contract fixture %s (run with UPDATE_CONTRACT_FIXTURES=1 to generate): %v", fixturePath, err)
			}
			if !bytes.Equal(want, got) {
				t.Fatalf("contract fixture drift in %s:\n--- want ---\n%s--- got ---\n%s", fixturePath, string(want), string(got))
			}
		})
	}
}

// normalizeFixtureBody strips values that legitimately vary between runs and
// collections (the full record echoed in conflict.details.server).
func normalizeFixtureBody(t *testing.T, raw []byte) []byte {
	t.Helper()
	var body map[string]any
	if err := json.Unmarshal(raw, &body); err != nil {
		t.Fatalf("invalid JSON response: %v (%s)", err, string(raw))
	}
	if details, ok := body["details"].(map[string]any); ok {
		if server, ok := details["server"].(map[string]any); ok {
			details["server"] = map[string]any{
				"id":      server["id"],
				"name":    server["name"],
				"updated": server["updated"],
			}
		}
	}
	out, err := json.Marshal(body)
	if err != nil {
		t.Fatal(err)
	}
	return out
}

// assertFixtureEqualsResponse compares a real handler response with the
// recorded go_<code>.json fixture.
func assertFixtureEqualsResponse(t *testing.T, code string, body []byte) {
	t.Helper()
	got := canonicalizeFixtureJSON(t, normalizeFixtureBody(t, body))
	want, err := os.ReadFile(filepath.Join(contractFixturesDir(t), "go_"+code+".json"))
	if err != nil {
		t.Fatalf("missing fixture go_%s.json: %v", code, err)
	}
	if !bytes.Equal(want, got) {
		t.Fatalf("fixture go_%s.json drifted from real output:\n--- want ---\n%s--- got ---\n%s", code, want, got)
	}
}

const fixtureTrailID = "trail0000000001"

// guardFixtureEnv creates two users with local actors and a trail owned by
// the first one, with deterministic name/updated values.
func guardFixtureEnv(t *testing.T) (app core.App, owner, other *core.Record, trail *core.Record) {
	t.Helper()
	base := newRemoteRealSchemaApp(t)
	owner, _ = createAccountTestUser(t, base, "fixowner", "fixowner@example.com", "StrongPass123!")
	other, _ = createAccountTestUser(t, base, "fixother", "fixother@example.com", "StrongPass123!")

	actorsCol, err := base.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatal(err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("user", owner.Id)
	actor.Set("username", "fixowner")
	actor.Set("preferred_username", "fixowner")
	actor.Set("is_local", true)
	if err := base.SaveNoValidate(actor); err != nil {
		t.Fatalf("save actor: %v", err)
	}

	trailsCol, err := base.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatal(err)
	}
	trail = core.NewRecord(trailsCol)
	trail.Id = fixtureTrailID
	trail.Set("name", "Server Trail")
	trail.Set("author", actor.Id)
	if err := base.SaveNoValidate(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}
	if _, err := base.DB().NewQuery("UPDATE trails SET updated = '2026-11-19 10:00:00.000Z' WHERE id = {:id}").
		Bind(dbx.Params{"id": fixtureTrailID}).Execute(); err != nil {
		t.Fatal(err)
	}
	trail, err = base.FindRecordById("trails", fixtureTrailID)
	if err != nil {
		t.Fatal(err)
	}
	return base, owner, other, trail
}

func guardEvent(app core.App, auth *core.Record, method string, rec *core.Record, hdr map[string]string) (*core.RecordRequestEvent, *httptest.ResponseRecorder) {
	rr := httptest.NewRecorder()
	req := httptest.NewRequest(method, "/api/collections/"+rec.Collection().Name+"/records", nil)
	for k, v := range hdr {
		req.Header.Set(k, v)
	}
	re := &core.RequestEvent{
		App:   app,
		Auth:  auth,
		Event: router.Event{Request: req, Response: rr},
	}
	ev := &core.RecordRequestEvent{RequestEvent: re, Record: rec}
	ev.Collection = rec.Collection()
	return ev, rr
}

func realClientIDGuardResponse(t *testing.T, asOwner bool) *httptest.ResponseRecorder {
	t.Helper()
	app, owner, other, trail := guardFixtureEnv(t)
	caller := other
	if asOwner {
		caller = owner
	}
	dup := core.NewRecord(trail.Collection())
	dup.Id = fixtureTrailID
	ev, rr := guardEvent(app, caller, http.MethodPost, dup, nil)
	if err := hooks.ClientIDCreateGuard()(ev); err != nil {
		t.Fatalf("ClientIDCreateGuard: %v", err)
	}
	return rr
}

func realUpdatePreconditionResponse(t *testing.T) *httptest.ResponseRecorder {
	t.Helper()
	app, owner, _, trail := guardFixtureEnv(t)
	trail.Set("name", "Client edit")
	ev, rr := guardEvent(app, owner, http.MethodPatch, trail, map[string]string{
		"X-Expected-Updated": "2026-01-01 00:00:00.000Z",
	})
	if err := hooks.UpdatePreconditionGuard()(ev); err != nil {
		t.Fatalf("UpdatePreconditionGuard: %v", err)
	}
	return rr
}

func realConsentRequiredResponse(t *testing.T) *httptest.ResponseRecorder {
	t.Helper()
	t.Setenv("CONSENT_ENFORCE_WRITES", "true")
	app, owner, _, trail := guardFixtureEnv(t)
	dup := core.NewRecord(trail.Collection())
	ev, rr := guardEvent(app, owner, http.MethodPost, dup, nil)
	if err := hooks.ConsentWriteGuard()(ev); err != nil {
		t.Fatalf("ConsentWriteGuard: %v", err)
	}
	return rr
}

func realSessionRevokedResponse(t *testing.T) *httptest.ResponseRecorder {
	t.Helper()
	f := newDeviceFixture(t, "fixrevoked")
	_, tok := f.mint(t, "ios")
	if _, err := f.app.DB().NewQuery("UPDATE device_sessions SET revoked_at = {:ts}").
		Bind(dbx.Params{"ts": time.Now().UTC().Format("2006-01-02 15:04:05.000Z")}).Execute(); err != nil {
		t.Fatal(err)
	}
	return doDeviceReq(f.mux, http.MethodPost, "/auth/device-session/exchange", "", map[string]string{"RemoteAddr": "198.51.100.203:1"}, map[string]any{"token": tok})
}
