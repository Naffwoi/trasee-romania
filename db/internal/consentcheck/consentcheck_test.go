package consentcheck_test

import (
	"testing"

	"pocketbase/internal/consentcheck"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tests"
)

func newConsentTestApp(t *testing.T) *tests.TestApp {
	t.Helper()
	app, err := tests.NewTestApp(t.TempDir())
	if err != nil {
		t.Fatalf("new test app: %v", err)
	}
	t.Cleanup(app.Cleanup)

	legalCol := core.NewBaseCollection("legal_documents")
	legalCol.Fields.Add(
		&core.TextField{Name: "document", Required: true},
		&core.TextField{Name: "version"},
	)
	if err := app.Save(legalCol); err != nil {
		t.Fatalf("save legal_documents: %v", err)
	}

	consentsCol := core.NewBaseCollection("consents")
	consentsCol.Fields.Add(
		&core.TextField{Name: "user", Required: true},
		&core.TextField{Name: "document", Required: true},
		&core.TextField{Name: "version", Required: true},
	)
	if err := app.Save(consentsCol); err != nil {
		t.Fatalf("save consents: %v", err)
	}

	return app
}

func TestMissingRequiredConsents(t *testing.T) {
	app := newConsentTestApp(t)
	legalCol, _ := app.FindCollectionByNameOrId("legal_documents")
	consentsCol, _ := app.FindCollectionByNameOrId("consents")

	for _, doc := range [][2]string{{"privacy", "1.0"}, {"terms", "2.0"}} {
		r := core.NewRecord(legalCol)
		r.Set("document", doc[0])
		r.Set("version", doc[1])
		if err := app.Save(r); err != nil {
			t.Fatalf("seed legal doc %s: %v", doc[0], err)
		}
	}

	missing, err := consentcheck.MissingRequiredConsents(app, "user1")
	if err != nil {
		t.Fatalf("MissingRequiredConsents: %v", err)
	}
	if len(missing) != 2 || missing[0] != "privacy" || missing[1] != "terms" {
		t.Fatalf("expected [privacy terms], got %v", missing)
	}

	c := core.NewRecord(consentsCol)
	c.Set("user", "user1")
	c.Set("document", "privacy")
	c.Set("version", "1.0")
	if err := app.Save(c); err != nil {
		t.Fatalf("save consent: %v", err)
	}

	missing, err = consentcheck.MissingRequiredConsents(app, "user1")
	if err != nil {
		t.Fatalf("MissingRequiredConsents after privacy: %v", err)
	}
	if len(missing) != 1 || missing[0] != "terms" {
		t.Fatalf("expected [terms], got %v", missing)
	}
}
