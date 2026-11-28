package routes

import (
	"encoding/json"
	"net/http"
	"testing"
)

func TestLegalDocumentRoutes(t *testing.T) {
	_, mux, _ := setupAccountTestMux(t)

	for _, doc := range []string{"privacy", "terms"} {
		rec := doJSONReq(mux, http.MethodGet, "/legal/"+doc, "", nil)

		if rec.Code != http.StatusOK {
			t.Fatalf("GET /legal/%s = %d: %s", doc, rec.Code, rec.Body.String())
		}

		var got legalDocumentResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
			t.Fatalf("decode /legal/%s: %v", doc, err)
		}
		if got.Document != doc {
			t.Errorf("document = %q, want %q", got.Document, doc)
		}
		if got.Version != "0.1-draft" {
			t.Errorf("version = %q, want %q", got.Version, "0.1-draft")
		}
		if got.Title == "" {
			t.Errorf("title for %s is empty", doc)
		}
		if got.BodyMD != "Textul politicii este în lucru." {
			t.Errorf("body_md = %q, want placeholder text", got.BodyMD)
		}
	}

	// Unknown legal doc returns 404.
	rec := doJSONReq(mux, http.MethodGet, "/legal/unknown", "", nil)
	if rec.Code != http.StatusNotFound {
		t.Fatalf("GET /legal/unknown = %d, want 404", rec.Code)
	}
}
