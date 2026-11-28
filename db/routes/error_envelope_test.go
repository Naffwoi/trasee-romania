package routes

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	validation "github.com/go-ozzo/ozzo-validation/v4"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/router"

	"pocketbase/services/live"
)

func buildErrorEnvelopeTestMux(t *testing.T, register func(r *router.Router[*core.RequestEvent])) (http.Handler, core.App) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)
	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	pbRouter.BindFunc(ErrorEnvelopeMiddleware)
	if register != nil {
		register(pbRouter)
	}
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}
	return mux, app
}

func TestErrorEnvelopeMiddlewareValidationErrorPreservesDataAndAddsCode(t *testing.T) {
	mux, _ := buildErrorEnvelopeTestMux(t, func(r *router.Router[*core.RequestEvent]) {
		r.POST("/test/validate", func(e *core.RequestEvent) error {
			return e.BadRequestError("Failed to create record.", validation.Errors{
				"name": validation.NewError("validation_required", "Cannot be blank."),
			})
		})
	})

	req := httptest.NewRequest(http.MethodPost, "/test/validate", nil)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)

	if rec.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want 400 (body: %s)", rec.Code, rec.Body.String())
	}

	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("unmarshal: %v (%s)", err, rec.Body.String())
	}
	if body["code"] != "bad_request" {
		t.Fatalf("code = %v, want bad_request (body: %s)", body["code"], rec.Body.String())
	}
	if body["error"] != "bad_request" {
		t.Fatalf("legacy error = %v, want bad_request (body: %s)", body["error"], rec.Body.String())
	}
	if body["message"] != "Failed to create record." {
		t.Fatalf("message = %v, want 'Failed to create record.'", body["message"])
	}

	details, ok := body["details"].(map[string]any)
	if !ok {
		t.Fatalf("details missing or not map: %T (%s)", body["details"], rec.Body.String())
	}
	nameDetail, ok := details["name"].(map[string]any)
	if !ok || nameDetail["code"] != "validation_required" {
		t.Fatalf("details.name = %v, want validation_required", details["name"])
	}

	legacyData, ok := body["data"].(map[string]any)
	if !ok {
		t.Fatalf("legacy data missing or not map: %T (%s)", body["data"], rec.Body.String())
	}
	nameData, ok := legacyData["name"].(map[string]any)
	if !ok || nameData["code"] != "validation_required" {
		t.Fatalf("data.name = %v, want validation_required", legacyData["name"])
	}
}

func TestErrorEnvelopeMiddlewareNotFoundRoute(t *testing.T) {
	mux, _ := buildErrorEnvelopeTestMux(t, nil)

	req := httptest.NewRequest(http.MethodGet, "/api/v1/definitely-not-a-route", nil)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)

	if rec.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want 404 (body: %s)", rec.Code, rec.Body.String())
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("unmarshal: %v (%s)", err, rec.Body.String())
	}
	if body["code"] != "not_found" {
		t.Fatalf("code = %v, want not_found (body: %s)", body["code"], rec.Body.String())
	}
	if body["error"] != "not_found" {
		t.Fatalf("error = %v, want not_found", body["error"])
	}
	if msg, _ := body["message"].(string); strings.TrimSpace(msg) == "" {
		t.Fatalf("expected non-empty message, got %v", body["message"])
	}
	if _, ok := body["data"].(map[string]any); !ok {
		t.Fatalf("expected legacy data map, got %T (%s)", body["data"], rec.Body.String())
	}
}

func TestErrorEnvelopeMiddlewareRateLimited429(t *testing.T) {
	mux, _ := buildErrorEnvelopeTestMux(t, func(r *router.Router[*core.RequestEvent]) {
		r.GET("/test/rl-default", func(e *core.RequestEvent) error {
			return e.TooManyRequestsError("Too many requests.", nil)
		})
		r.GET("/test/rl-existing", func(e *core.RequestEvent) error {
			e.Response.Header().Set("Retry-After", "17")
			return e.TooManyRequestsError("Slow down.", nil)
		})
	})

	// Default 60s when no Retry-After header was set.
	rec1 := httptest.NewRecorder()
	mux.ServeHTTP(rec1, httptest.NewRequest(http.MethodGet, "/test/rl-default", nil))
	if rec1.Code != http.StatusTooManyRequests {
		t.Fatalf("rl-default status = %d, want 429", rec1.Code)
	}
	if got := rec1.Header().Get("Retry-After"); got != "60" {
		t.Fatalf("rl-default Retry-After = %q, want 60", got)
	}
	var b1 map[string]any
	if err := json.Unmarshal(rec1.Body.Bytes(), &b1); err != nil {
		t.Fatalf("unmarshal rl-default: %v", err)
	}
	if b1["code"] != "rate_limited" || b1["retryAfterSec"] != float64(60) {
		t.Fatalf("rl-default body = %s, want code=rate_limited retryAfterSec=60", rec1.Body.String())
	}

	// Preserves existing Retry-After header when already set.
	rec2 := httptest.NewRecorder()
	mux.ServeHTTP(rec2, httptest.NewRequest(http.MethodGet, "/test/rl-existing", nil))
	if rec2.Code != http.StatusTooManyRequests {
		t.Fatalf("rl-existing status = %d, want 429", rec2.Code)
	}
	if got := rec2.Header().Get("Retry-After"); got != "17" {
		t.Fatalf("rl-existing Retry-After = %q, want 17", got)
	}
	var b2 map[string]any
	if err := json.Unmarshal(rec2.Body.Bytes(), &b2); err != nil {
		t.Fatalf("unmarshal rl-existing: %v", err)
	}
	if b2["code"] != "rate_limited" || b2["retryAfterSec"] != float64(17) {
		t.Fatalf("rl-existing body = %s, want code=rate_limited retryAfterSec=17", rec2.Body.String())
	}
}

func TestErrorEnvelopeMiddlewareGenericErrorAndNoDoubleWrite(t *testing.T) {
	mux, _ := buildErrorEnvelopeTestMux(t, func(r *router.Router[*core.RequestEvent]) {
		r.GET("/test/generic", func(e *core.RequestEvent) error {
			return errors.New("secret sqlite internal failure")
		})
		r.GET("/test/already-written", func(e *core.RequestEvent) error {
			if err := e.JSON(http.StatusOK, map[string]any{"ok": true}); err != nil {
				return err
			}
			return e.InternalServerError("late error after write", nil)
		})
	})

	recGen := httptest.NewRecorder()
	mux.ServeHTTP(recGen, httptest.NewRequest(http.MethodGet, "/test/generic", nil))
	if recGen.Code != http.StatusInternalServerError {
		t.Fatalf("generic error status = %d, want 500 (body: %s)", recGen.Code, recGen.Body.String())
	}
	if strings.Contains(recGen.Body.String(), "secret sqlite") {
		t.Fatalf("generic error leaked internal message: %s", recGen.Body.String())
	}
	var genBody map[string]any
	if err := json.Unmarshal(recGen.Body.Bytes(), &genBody); err != nil {
		t.Fatalf("unmarshal generic: %v", err)
	}
	if genBody["code"] != "internal_error" || genBody["error"] != "internal_error" {
		t.Fatalf("generic body = %s, want code=internal_error", recGen.Body.String())
	}

	recWritten := httptest.NewRecorder()
	mux.ServeHTTP(recWritten, httptest.NewRequest(http.MethodGet, "/test/already-written", nil))
	if recWritten.Code != http.StatusOK {
		t.Fatalf("already-written status = %d, want 200", recWritten.Code)
	}
	var writtenBody map[string]any
	if err := json.Unmarshal(recWritten.Body.Bytes(), &writtenBody); err != nil {
		t.Fatalf("already-written body should remain single valid JSON (no double write): %v (%q)", err, recWritten.Body.String())
	}
	if writtenBody["ok"] != true {
		t.Fatalf("already-written body = %v, want {ok:true}", writtenBody)
	}
}

func TestErrorEnvelopeMiddlewareRealPocketBaseRecordValidation(t *testing.T) {
	mux, _ := buildErrorEnvelopeTestMux(t, nil)

	// POST /api/collections/users/records with empty body triggers real PocketBase validation errors.
	req := httptest.NewRequest(http.MethodPost, "/api/collections/users/records", strings.NewReader(`{}`))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)

	if rec.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want 400 (body: %s)", rec.Code, rec.Body.String())
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("unmarshal: %v (%s)", err, rec.Body.String())
	}
	if body["code"] != "bad_request" || body["error"] != "bad_request" {
		t.Fatalf("unexpected code/error: %s", rec.Body.String())
	}
	dataMap, ok := body["data"].(map[string]any)
	if !ok || len(dataMap) == 0 {
		t.Fatalf("expected non-empty legacy PocketBase data map, got %s", rec.Body.String())
	}
	detailsMap, ok := body["details"].(map[string]any)
	if !ok || len(detailsMap) == 0 {
		t.Fatalf("expected non-empty unified details map, got %s", rec.Body.String())
	}
}

func TestAccountErrorCodeAndMissingRequiredConsentsExport(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	user, _ := createAccountTestUser(t, app, "consentexport", "consentexport@example.com", "strongpass123")

	missing, err := MissingRequiredConsents(app, user.Id)
	if err != nil {
		t.Fatalf("MissingRequiredConsents: %v", err)
	}
	if len(missing) != 2 || missing[0] != "privacy" || missing[1] != "terms" {
		t.Fatalf("MissingRequiredConsents = %v, want [privacy terms]", missing)
	}

	// Verify errorCode emits unified envelope + legacy keys + details.
	rec := httptest.NewRecorder()
	ev := &core.RequestEvent{
		Event: router.Event{
			Request:  httptest.NewRequest(http.MethodPost, "/account/consents", nil),
			Response: rec,
		},
	}
	if err := errorCode(ev, http.StatusConflict, "version_mismatch", "expected_version", "1.0"); err != nil {
		t.Fatalf("errorCode: %v", err)
	}
	if rec.Code != http.StatusConflict {
		t.Fatalf("status = %d, want 409", rec.Code)
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("unmarshal: %v", err)
	}
	if body["code"] != "version_mismatch" || body["error"] != "version_mismatch" {
		t.Fatalf("unexpected code/error: %s", rec.Body.String())
	}
	if body["expected_version"] != "1.0" {
		t.Fatalf("missing legacy expected_version: %s", rec.Body.String())
	}
	if msg, _ := body["message"].(string); strings.TrimSpace(msg) == "" {
		t.Fatalf("expected non-empty message: %s", rec.Body.String())
	}
	details, ok := body["details"].(map[string]any)
	if !ok || details["expected_version"] != "1.0" {
		t.Fatalf("expected details.expected_version=1.0, got %s", rec.Body.String())
	}

	// Verify 429 through errorCode sets Retry-After + retryAfterSec + code=rate_limited + legacy error.
	recRL := httptest.NewRecorder()
	evRL := &core.RequestEvent{
		Event: router.Event{
			Request:  httptest.NewRequest(http.MethodPost, "/account/delete", nil),
			Response: recRL,
		},
	}
	if err := errorCode(evRL, http.StatusTooManyRequests, "rate_limit_exceeded"); err != nil {
		t.Fatalf("errorCode 429: %v", err)
	}
	if recRL.Header().Get("Retry-After") == "" {
		t.Fatalf("expected Retry-After header on 429 from errorCode")
	}
	var bodyRL map[string]any
	if err := json.Unmarshal(recRL.Body.Bytes(), &bodyRL); err != nil {
		t.Fatalf("unmarshal 429: %v", err)
	}
	if bodyRL["code"] != "rate_limited" || bodyRL["error"] != "rate_limit_exceeded" {
		t.Fatalf("unexpected 429 body: %s", recRL.Body.String())
	}
	if secs, ok := bodyRL["retryAfterSec"].(float64); !ok || secs < 1 {
		t.Fatalf("expected positive retryAfterSec, got %s", recRL.Body.String())
	}
}

func TestLiveRoutesErrorResponsesUseUnifiedEnvelope(t *testing.T) {
	mux, handler := buildPublicLiveTestMux(t, nil)
	now := time.Date(2026, 11, 19, 12, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return now }

	// 1. Public live invalid_device_token -> 400 with code=bad_request and message=invalid_device_token.
	badTokReq := httptest.NewRequest(http.MethodPost, "/api/v1/live/heartbeat", strings.NewReader(`{"lat":45.4,"lon":25.5}`))
	badTokReq.Header.Set("Content-Type", "application/json")
	badTokRec := httptest.NewRecorder()
	mux.ServeHTTP(badTokRec, badTokReq)
	if badTokRec.Code != http.StatusBadRequest {
		t.Fatalf("invalid token status = %d, want 400", badTokRec.Code)
	}
	var badTokBody map[string]any
	if err := json.Unmarshal(badTokRec.Body.Bytes(), &badTokBody); err != nil {
		t.Fatalf("unmarshal invalid token: %v", err)
	}
	if badTokBody["code"] != "bad_request" || badTokBody["message"] != "invalid_device_token" {
		t.Fatalf("invalid token body = %s, want code=bad_request message=invalid_device_token", badTokRec.Body.String())
	}

	// 2. Public live heartbeat 429 -> code=rate_limited, message=rate_limit_exceeded, retryAfterSec, Retry-After.
	tok := strings.Repeat("a", 64)
	for i := 0; i < 6; i++ {
		req := httptest.NewRequest(http.MethodPost, "/api/v1/live/heartbeat", strings.NewReader(`{"lat":45.4,"lon":25.5}`))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Device-Token", tok)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("heartbeat #%d = %d", i+1, rec.Code)
		}
	}
	req7 := httptest.NewRequest(http.MethodPost, "/api/v1/live/heartbeat", strings.NewReader(`{"lat":45.4,"lon":25.5}`))
	req7.Header.Set("Content-Type", "application/json")
	req7.Header.Set("X-Device-Token", tok)
	rec7 := httptest.NewRecorder()
	mux.ServeHTTP(rec7, req7)
	if rec7.Code != http.StatusTooManyRequests {
		t.Fatalf("7th heartbeat = %d, want 429", rec7.Code)
	}
	var rlBody map[string]any
	if err := json.Unmarshal(rec7.Body.Bytes(), &rlBody); err != nil {
		t.Fatalf("unmarshal 429: %v", err)
	}
	if rlBody["code"] != "rate_limited" || rlBody["error"] != "rate_limited" || rlBody["message"] != "rate_limit_exceeded" {
		t.Fatalf("heartbeat 429 body = %s", rec7.Body.String())
	}
	if secs, ok := rlBody["retryAfterSec"].(float64); !ok || secs < 1 {
		t.Fatalf("heartbeat 429 missing retryAfterSec: %s", rec7.Body.String())
	}

	// 3. Public live SOS 429 -> code=rate_limited, retryAfterSec, Retry-After.
	handler.RateLimiters.Sos = live.NewSlidingWindowLimiter(1, time.Minute)
	sosTok := strings.Repeat("b", 64)
	for i := 0; i < 2; i++ {
		req := httptest.NewRequest(http.MethodPost, "/api/v1/live/sos", strings.NewReader(`{"reason":"injury","lat":45.4,"lon":25.5}`))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Device-Token", sosTok)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if i == 0 && rec.Code != http.StatusOK {
			t.Fatalf("sos #1 = %d: %s", rec.Code, rec.Body.String())
		}
		if i == 1 {
			if rec.Code != http.StatusTooManyRequests {
				t.Fatalf("sos #2 = %d, want 429", rec.Code)
			}
			var sosRL map[string]any
			if err := json.Unmarshal(rec.Body.Bytes(), &sosRL); err != nil {
				t.Fatalf("unmarshal sos 429: %v", err)
			}
			if sosRL["code"] != "rate_limited" || sosRL["error"] != "rate_limited" || sosRL["retryAfterSec"] == nil {
				t.Fatalf("sos 429 body = %s", rec.Body.String())
			}
			if rec.Header().Get("Retry-After") == "" {
				t.Fatalf("sos 429 missing Retry-After header")
			}
		}
	}

	// 4. Group failed-lookup 429 -> code=rate_limited, retryAfterSec, Retry-After.
	handler.RateLimiters.GroupLookupFail = live.NewSlidingWindowLimiter(1, time.Minute)
	grpTok := strings.Repeat("c", 64)
	for i := 0; i < 2; i++ {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/live/groups/ZZZZ9999", nil)
		req.Header.Set("X-Device-Token", grpTok)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if i == 1 {
			if rec.Code != http.StatusTooManyRequests {
				t.Fatalf("group lookup #2 = %d, want 429", rec.Code)
			}
			var grpRL map[string]any
			if err := json.Unmarshal(rec.Body.Bytes(), &grpRL); err != nil {
				t.Fatalf("unmarshal group 429: %v", err)
			}
			if grpRL["code"] != "rate_limited" || grpRL["error"] != "rate_limited" || grpRL["retryAfterSec"] == nil {
				t.Fatalf("group 429 body = %s", rec.Body.String())
			}
			if rec.Header().Get("Retry-After") == "" {
				t.Fatalf("group 429 missing Retry-After header")
			}
		}
	}
}
