package hooks

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// A feed insertion failure after the log is committed must not surface as a client error
// (the outbox would retry and hit already_exists).
func TestCreateSummitLogSucceedsWhenFeedInsertFails(t *testing.T) {
	f := newSummitLogFeedFixture(t)
	trail := f.createTrail(t, f.actorB, "Trail", true, "")

	feedCol, err := f.app.FindCollectionByNameOrId("feed")
	if err != nil {
		t.Fatal(err)
	}
	if err := f.app.Delete(feedCol); err != nil {
		t.Fatalf("drop feed: %v", err)
	}

	body, _ := json.Marshal(map[string]any{
		"author": f.actorA.Id,
		"trail":  trail.Id,
		"text":   "hi",
		"date":   time.Now().UTC().Format(time.RFC3339),
	})
	req := httptest.NewRequest(http.MethodPost, "/api/collections/summit_logs/records", strings.NewReader(string(body)))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+f.tokenA)
	rec := httptest.NewRecorder()
	f.mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("POST summit_logs = %d, want 200 even if feed insert fails: %s", rec.Code, rec.Body.String())
	}
}
