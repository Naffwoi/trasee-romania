package apierr_test

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"pocketbase/internal/apierr"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/router"
)

func newTestRequestEvent() (*core.RequestEvent, *httptest.ResponseRecorder) {
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/api/v1/test", nil)
	e := &core.RequestEvent{
		Event: router.Event{
			Request:  req,
			Response: rec,
		},
	}
	return e, rec
}

func TestWriteEnvelope(t *testing.T) {
	e, rec := newTestRequestEvent()
	err := apierr.Write(e, http.StatusConflict, "conflict", "Record changed", map[string]any{
		"server": map[string]any{"id": "trail123"},
	})
	if err != nil {
		t.Fatalf("Write returned error: %v", err)
	}
	if rec.Code != http.StatusConflict {
		t.Fatalf("expected status 409, got %d", rec.Code)
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("unmarshal response: %v", err)
	}
	if body["code"] != "conflict" {
		t.Fatalf("expected code=conflict, got %v", body["code"])
	}
	if body["error"] != "conflict" {
		t.Fatalf("expected legacy error=conflict, got %v", body["error"])
	}
	if body["message"] != "Record changed" {
		t.Fatalf("expected message, got %v", body["message"])
	}
	details, ok := body["details"].(map[string]any)
	if !ok {
		t.Fatalf("expected details object, got %T", body["details"])
	}
	srv, ok := details["server"].(map[string]any)
	if !ok || srv["id"] != "trail123" {
		t.Fatalf("expected details.server.id=trail123, got %v", details["server"])
	}
}

func TestWriteOmitsEmptyDetails(t *testing.T) {
	e, rec := newTestRequestEvent()
	if err := apierr.Write(e, http.StatusForbidden, "forbidden", "Denied", nil); err != nil {
		t.Fatalf("Write returned error: %v", err)
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("unmarshal response: %v", err)
	}
	if _, exists := body["details"]; exists {
		t.Fatalf("expected details to be omitted when nil, got %v", body["details"])
	}
}

func TestWriteRetryEnvelope(t *testing.T) {
	e, rec := newTestRequestEvent()
	err := apierr.WriteRetry(e, http.StatusTooManyRequests, "rate_limited", "Too many requests", 12500*time.Millisecond)
	if err != nil {
		t.Fatalf("WriteRetry returned error: %v", err)
	}
	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("expected 429, got %d", rec.Code)
	}
	if got := rec.Header().Get("Retry-After"); got != "13" {
		t.Fatalf("expected Retry-After=13, got %q", got)
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("unmarshal response: %v", err)
	}
	if body["code"] != "rate_limited" || body["error"] != "rate_limited" {
		t.Fatalf("unexpected code/error: %v", body)
	}
	if body["retryAfterSec"] != float64(13) {
		t.Fatalf("expected retryAfterSec=13, got %v", body["retryAfterSec"])
	}
}

func TestWriteWithLegacy(t *testing.T) {
	e, rec := newTestRequestEvent()
	err := apierr.WriteWithLegacy(
		e,
		http.StatusConflict,
		"already_exists",
		"Group code already taken",
		map[string]any{"code_taken": true},
		map[string]any{"code_taken": true, "error": "group_code_taken"},
	)
	if err != nil {
		t.Fatalf("WriteWithLegacy returned error: %v", err)
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("unmarshal response: %v", err)
	}
	if body["code"] != "already_exists" {
		t.Fatalf("expected code=already_exists, got %v", body["code"])
	}
	if body["code_taken"] != true {
		t.Fatalf("expected legacy code_taken=true, got %v", body["code_taken"])
	}
	if body["error"] != "group_code_taken" {
		t.Fatalf("expected legacy error preserved, got %v", body["error"])
	}
}
