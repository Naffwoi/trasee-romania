package routes

import (
	"database/sql"
	"errors"
	"net/http"
	"slices"
	"strings"

	"github.com/pocketbase/pocketbase/core"
)

const (
	legalDocPrivacy = "privacy"
	legalDocTerms   = "terms"
)

var requiredLegalDocs = []string{legalDocPrivacy, legalDocTerms}

type legalDocumentResponse struct {
	Document string `json:"document"`
	Version  string `json:"version"`
	Title    string `json:"title"`
	BodyMD   string `json:"body_md"`
}

func isValidLegalDoc(doc string) bool {
	return slices.Contains(requiredLegalDocs, doc)
}

func findLegalDocument(app core.App, doc string) (*core.Record, error) {
	return app.FindFirstRecordByData("legal_documents", "document", doc)
}

// RegisterLegalRoutes mounts the public legal document endpoint on se.Router.
func RegisterLegalRoutes(se *core.ServeEvent) {
	se.Router.GET("/legal/{doc}", LegalDocumentGet)
}

// LegalDocumentGet handles GET /legal/{doc} (public).
func LegalDocumentGet(e *core.RequestEvent) error {
	doc := strings.TrimSpace(e.Request.PathValue("doc"))
	if !isValidLegalDoc(doc) {
		return e.NotFoundError("Legal document not found", nil)
	}

	rec, err := findLegalDocument(e.App, doc)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return e.NotFoundError("Legal document not found", nil)
		}
		return e.InternalServerError("Failed to load legal document", err)
	}

	return e.JSON(http.StatusOK, legalDocumentResponse{
		Document: rec.GetString("document"),
		Version:  rec.GetString("version"),
		Title:    rec.GetString("title"),
		BodyMD:   rec.GetString("body_md"),
	})
}
