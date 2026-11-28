package migrations

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"slices"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
)

func newAccountsRealSchemaTestApp(t *testing.T) *core.BaseApp {
	t.Helper()
	return realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{Origin: "https://trasee.skillfy.ro"})
}

func newAccountsTestMux(t *testing.T, app core.App) http.Handler {
	t.Helper()
	router, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("new router: %v", err)
	}
	mux, err := router.BuildMux()
	if err != nil {
		t.Fatalf("build mux: %v", err)
	}
	return mux
}

func accountsAPIRequest(t *testing.T, mux http.Handler, auth *core.Record, method, path string, body any) *httptest.ResponseRecorder {
	t.Helper()
	var payload []byte
	if body != nil {
		var err error
		if payload, err = json.Marshal(body); err != nil {
			t.Fatalf("marshal body: %v", err)
		}
	}
	req := httptest.NewRequest(method, path, bytes.NewReader(payload))
	req.Header.Set("Content-Type", "application/json")
	if auth != nil {
		token, err := auth.NewAuthToken()
		if err != nil {
			t.Fatalf("new auth token: %v", err)
		}
		req.Header.Set("Authorization", token)
	}
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

func createAccountsTestUser(t *testing.T, app core.App, username string) *core.Record {
	t.Helper()
	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users collection: %v", err)
	}
	user := core.NewRecord(usersCol)
	user.Set("username", username)
	user.Set("email", username+"@example.com")
	user.Set("password", "test-password-123")
	if err := app.Save(user); err != nil {
		t.Fatalf("save user %s: %v", username, err)
	}
	return user
}

func TestAccountsProfileConsentsMigrationSchemaAndSeeds(t *testing.T) {
	app := newAccountsRealSchemaTestApp(t)

	// 1. Verify users collection has new profile fields and preserves existing ones.
	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("users collection missing: %v", err)
	}
	for _, existing := range []string{"email", "username", "avatar"} {
		if usersCol.Fields.GetByName(existing) == nil {
			t.Fatalf("existing users field %q missing", existing)
		}
	}

	phoneField, ok := usersCol.Fields.GetByName("phone").(*core.TextField)
	if !ok || phoneField.Max != 32 || phoneField.Required {
		t.Fatalf("unexpected users.phone field: %#v", usersCol.Fields.GetByName("phone"))
	}
	cityField, ok := usersCol.Fields.GetByName("city").(*core.TextField)
	if !ok || cityField.Max != 80 || cityField.Required {
		t.Fatalf("unexpected users.city field: %#v", usersCol.Fields.GetByName("city"))
	}
	langField, ok := usersCol.Fields.GetByName("language").(*core.SelectField)
	if !ok || !slices.Equal(langField.Values, []string{"ro", "en"}) || langField.Required || langField.MaxSelect != 1 {
		t.Fatalf("unexpected users.language field: %#v", usersCol.Fields.GetByName("language"))
	}
	expField, ok := usersCol.Fields.GetByName("experience_level").(*core.SelectField)
	if !ok || !slices.Equal(expField.Values, []string{"beginner", "intermediate", "advanced"}) || expField.Required || expField.MaxSelect != 1 {
		t.Fatalf("unexpected users.experience_level field: %#v", usersCol.Fields.GetByName("experience_level"))
	}

	// Verify users record can be saved with empty optional fields and valid enum values.
	u := createAccountsTestUser(t, app, "hiker_one")
	if u.GetString("language") != "" || u.GetString("experience_level") != "" {
		t.Fatalf("expected empty defaults for language/experience_level, got %q / %q", u.GetString("language"), u.GetString("experience_level"))
	}
	u.Set("phone", "+40712345678")
	u.Set("city", "Brașov")
	u.Set("language", "ro")
	u.Set("experience_level", "intermediate")
	if err := app.Save(u); err != nil {
		t.Fatalf("save user with valid profile fields: %v", err)
	}

	// Invalid enum value must be rejected.
	u.Set("experience_level", "expert")
	if err := app.Save(u); err == nil {
		t.Fatal("expected invalid experience_level to fail validation")
	}

	// Verify users.deleteRule is locked (nil) so deletion only goes through /account/delete.
	if usersCol.DeleteRule != nil {
		t.Fatalf("expected users.deleteRule to be nil, got %q", *usersCol.DeleteRule)
	}

	// 2. Verify emergency_contacts collection schema and unique user constraint.
	ecCol, err := app.FindCollectionByNameOrId("emergency_contacts")
	if err != nil {
		t.Fatalf("emergency_contacts collection missing: %v", err)
	}
	if ecCol.CreateRule != nil || ecCol.UpdateRule != nil {
		t.Fatalf("expected emergency_contacts createRule/updateRule to be nil, got create=%v update=%v", ecCol.CreateRule, ecCol.UpdateRule)
	}
	ecUserField, ok := ecCol.Fields.GetByName("user").(*core.RelationField)
	if !ok || !ecUserField.Required || !ecUserField.CascadeDelete || ecUserField.MaxSelect != 1 || ecUserField.CollectionId != usersCol.Id {
		t.Fatalf("unexpected emergency_contacts.user field: %#v", ecCol.Fields.GetByName("user"))
	}
	for name, wantMax := range map[string]int{"name": 80, "phone": 32, "relation": 40, "medical_notes": 1000} {
		tf, ok := ecCol.Fields.GetByName(name).(*core.TextField)
		if !ok || tf.Max != wantMax {
			t.Fatalf("unexpected emergency_contacts.%s field: %#v", name, ecCol.Fields.GetByName(name))
		}
	}
	if !ecCol.Fields.GetByName("name").(*core.TextField).Required || !ecCol.Fields.GetByName("phone").(*core.TextField).Required {
		t.Fatal("expected emergency_contacts.name and phone to be required")
	}

	ec1 := core.NewRecord(ecCol)
	ec1.Set("user", u.Id)
	ec1.Set("name", "Ana Popescu")
	ec1.Set("phone", "+40700000001")
	ec1.Set("relation", "soție")
	ec1.Set("medical_notes", "Alergie penicilină")
	if err := app.Save(ec1); err != nil {
		t.Fatalf("save first emergency contact: %v", err)
	}
	ecDup := core.NewRecord(ecCol)
	ecDup.Set("user", u.Id)
	ecDup.Set("name", "Ion Popescu")
	ecDup.Set("phone", "+40700000002")
	if err := app.Save(ecDup); err == nil {
		t.Fatal("expected duplicate emergency_contacts.user to fail unique constraint")
	}

	// 3. Verify consents collection schema and accepted_at autodate.
	consentsCol, err := app.FindCollectionByNameOrId("consents")
	if err != nil {
		t.Fatalf("consents collection missing: %v", err)
	}
	if consentsCol.CreateRule != nil || consentsCol.UpdateRule != nil || consentsCol.DeleteRule != nil {
		t.Fatalf("expected consents write rules to be nil, got create=%v update=%v delete=%v",
			consentsCol.CreateRule, consentsCol.UpdateRule, consentsCol.DeleteRule)
	}
	cUserField, ok := consentsCol.Fields.GetByName("user").(*core.RelationField)
	if !ok || !cUserField.Required || !cUserField.CascadeDelete || cUserField.MaxSelect != 1 || cUserField.CollectionId != usersCol.Id {
		t.Fatalf("unexpected consents.user field: %#v", consentsCol.Fields.GetByName("user"))
	}
	cDocField, ok := consentsCol.Fields.GetByName("document").(*core.SelectField)
	if !ok || !cDocField.Required || cDocField.MaxSelect != 1 || !slices.Equal(cDocField.Values, []string{"privacy", "terms", "emergency_data"}) {
		t.Fatalf("unexpected consents.document field: %#v", consentsCol.Fields.GetByName("document"))
	}
	cVerField, ok := consentsCol.Fields.GetByName("version").(*core.TextField)
	if !ok || !cVerField.Required || cVerField.Max != 32 {
		t.Fatalf("unexpected consents.version field: %#v", consentsCol.Fields.GetByName("version"))
	}
	cAccField, ok := consentsCol.Fields.GetByName("accepted_at").(*core.AutodateField)
	if !ok || !cAccField.OnCreate {
		t.Fatalf("unexpected consents.accepted_at field: %#v", consentsCol.Fields.GetByName("accepted_at"))
	}

	consent := core.NewRecord(consentsCol)
	consent.Set("user", u.Id)
	consent.Set("document", "privacy")
	consent.Set("version", "0.1-draft")
	if err := app.Save(consent); err != nil {
		t.Fatalf("save consent: %v", err)
	}
	if consent.GetDateTime("accepted_at").IsZero() {
		t.Fatal("expected consents.accepted_at to be populated on create")
	}

	// 4. Verify legal_documents schema, seeded rows, and raw markdown preservation.
	legalCol, err := app.FindCollectionByNameOrId("legal_documents")
	if err != nil {
		t.Fatalf("legal_documents collection missing: %v", err)
	}
	if legalCol.ListRule == nil || *legalCol.ListRule != "" || legalCol.ViewRule == nil || *legalCol.ViewRule != "" {
		t.Fatalf("expected public list/view rules on legal_documents, got list=%v view=%v", legalCol.ListRule, legalCol.ViewRule)
	}
	if legalCol.CreateRule != nil || legalCol.UpdateRule != nil || legalCol.DeleteRule != nil {
		t.Fatalf("expected nil admin-only write rules on legal_documents")
	}

	wantSeeds := map[string]struct {
		version string
		title   string
		bodyMD  string
	}{
		"privacy": {
			version: "0.1-draft",
			title:   "Politica de confidențialitate",
			bodyMD:  "Textul politicii este în lucru.",
		},
		"terms": {
			version: "0.1-draft",
			title:   "Termeni și condiții",
			bodyMD:  "Textul politicii este în lucru.",
		},
	}
	for doc, want := range wantSeeds {
		rec, err := app.FindFirstRecordByFilter("legal_documents", "document = {:doc}", dbx.Params{"doc": doc})
		if err != nil {
			t.Fatalf("missing seeded legal document %q: %v", doc, err)
		}
		if rec.GetString("version") != want.version || rec.GetString("title") != want.title || rec.GetString("body_md") != want.bodyMD {
			t.Fatalf("seeded legal document %q = (%q, %q, %q), want (%q, %q, %q)",
				doc, rec.GetString("version"), rec.GetString("title"), rec.GetString("body_md"),
				want.version, want.title, want.bodyMD)
		}
	}

	// Verify markdown syntax is stored verbatim without HTML escaping or stripping.
	privacyRec, err := app.FindFirstRecordByFilter("legal_documents", "document = 'privacy'")
	if err != nil {
		t.Fatalf("find privacy doc: %v", err)
	}
	sampleMD := "# Politica\n\n> Notă importantă & detalii\n\n- **Date** colectate\n"
	privacyRec.Set("body_md", sampleMD)
	if err := app.Save(privacyRec); err != nil {
		t.Fatalf("update legal_documents.body_md with markdown: %v", err)
	}
	reloaded, err := app.FindRecordById("legal_documents", privacyRec.Id)
	if err != nil {
		t.Fatalf("reload privacy doc: %v", err)
	}
	if reloaded.GetString("body_md") != sampleMD {
		t.Fatalf("body_md mutated: got %q, want %q", reloaded.GetString("body_md"), sampleMD)
	}

	// 5. Re-running up migration is idempotent.
	if err := app.RunInTransaction(upAccountsProfileConsents1792500000); err != nil {
		t.Fatalf("re-run up migration: %v", err)
	}
	totalDocs, err := app.CountRecords("legal_documents")
	if err != nil || totalDocs != 2 {
		t.Fatalf("expected 2 legal_documents after idempotent re-run, got %d (err=%v)", totalDocs, err)
	}
}

func TestAccountsProfileConsentsDownAndReapply(t *testing.T) {
	app := newAccountsRealSchemaTestApp(t)

	if err := app.RunInTransaction(downAccountsProfileConsents1792500000); err != nil {
		t.Fatalf("down migration failed: %v", err)
	}

	for _, name := range []string{"emergency_contacts", "consents", "legal_documents"} {
		if col, err := app.FindCollectionByNameOrId(name); err == nil && col != nil {
			t.Fatalf("expected collection %q to be deleted after down migration", name)
		}
	}

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("users collection missing after down migration: %v", err)
	}
	for _, removed := range []string{"phone", "city", "language", "experience_level"} {
		if usersCol.Fields.GetByName(removed) != nil {
			t.Fatalf("expected users field %q to be removed after down migration", removed)
		}
	}
	for _, preserved := range []string{"email", "username", "avatar"} {
		if usersCol.Fields.GetByName(preserved) == nil {
			t.Fatalf("existing users field %q unexpectedly removed by down migration", preserved)
		}
	}
	if usersCol.DeleteRule == nil || *usersCol.DeleteRule != "id = @request.auth.id" {
		t.Fatalf("expected users.deleteRule to be restored to %q after down migration, got %v",
			"id = @request.auth.id", usersCol.DeleteRule)
	}

	// Re-applying up migration after down recreates everything and seeds again.
	if err := app.RunInTransaction(upAccountsProfileConsents1792500000); err != nil {
		t.Fatalf("re-apply up after down failed: %v", err)
	}
	usersCol, err = app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("users collection missing after re-apply: %v", err)
	}
	if usersCol.DeleteRule != nil {
		t.Fatalf("expected users.deleteRule to be nil after re-apply, got %q", *usersCol.DeleteRule)
	}
	totalDocs, err := app.CountRecords("legal_documents")
	if err != nil || totalDocs != 2 {
		t.Fatalf("expected 2 seeded legal_documents after re-apply, got %d (err=%v)", totalDocs, err)
	}
}

func TestAccountsProfileConsentsDownOnlyRemovesAddedFields(t *testing.T) {
	// Apply all migrations strictly BEFORE 1792500000_accounts_profile_consents.go.
	app := newAppBeforeAccountsMigration1792500000(t)

	// Simulate an existing database where "phone" already existed on users and deleteRule had a custom value.
	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}
	usersCol.Fields.Add(&core.TextField{Name: "phone", Max: 32})
	customDeleteRule := "id = @request.auth.id && verified = true"
	usersCol.DeleteRule = &customDeleteRule
	if err := app.Save(usersCol); err != nil {
		t.Fatalf("pre-seed phone field: %v", err)
	}

	// Run up migration twice (second call verifies idempotency does not overwrite saved pre-migration state).
	if err := app.RunInTransaction(upAccountsProfileConsents1792500000); err != nil {
		t.Fatalf("up migration #1: %v", err)
	}
	if err := app.RunInTransaction(upAccountsProfileConsents1792500000); err != nil {
		t.Fatalf("up migration #2: %v", err)
	}

	// Now run down migration.
	if err := app.RunInTransaction(downAccountsProfileConsents1792500000); err != nil {
		t.Fatalf("down migration: %v", err)
	}

	usersCol, err = app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users after down: %v", err)
	}
	if usersCol.Fields.GetByName("phone") == nil {
		t.Fatal("pre-existing users.phone field was unexpectedly removed by down migration")
	}
	if usersCol.Fields.GetByName("name") == nil {
		t.Fatal("pre-existing users.name field was unexpectedly removed by down migration")
	}
	for _, added := range []string{"city", "language", "experience_level"} {
		if usersCol.Fields.GetByName(added) != nil {
			t.Fatalf("migration-added users.%s field was not removed by down migration", added)
		}
	}
	if usersCol.DeleteRule == nil || *usersCol.DeleteRule != customDeleteRule {
		t.Fatalf("expected users.deleteRule to be restored to %q, got %v", customDeleteRule, usersCol.DeleteRule)
	}
}

func TestAccountsProfileConsentsAPIRules(t *testing.T) {
	app := newAccountsRealSchemaTestApp(t)
	mux := newAccountsTestMux(t, app)

	owner := createAccountsTestUser(t, app, "owner_user")
	stranger := createAccountsTestUser(t, app, "stranger_user")

	// --- emergency_contacts ---

	// Direct collection creates are locked (writes must go through /account/emergency).
	createBody := map[string]any{
		"user":          owner.Id,
		"name":          "Maria Ionescu",
		"phone":         "+40711111111",
		"relation":      "soră",
		"medical_notes": "Grupa A+",
	}
	for label, auth := range map[string]*core.Record{"anonymous": nil, "stranger": stranger, "owner": owner} {
		resp := accountsAPIRequest(t, mux, auth, http.MethodPost, "/api/collections/emergency_contacts/records", createBody)
		if resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
			t.Fatalf("%s direct create emergency_contacts: status %d, want 403/404: %s", label, resp.Code, resp.Body.String())
		}
	}

	// Seed owner's emergency contact server-side (as /account/emergency does).
	ecCol, err := app.FindCollectionByNameOrId("emergency_contacts")
	if err != nil {
		t.Fatalf("find emergency_contacts: %v", err)
	}
	ecRec := core.NewRecord(ecCol)
	ecRec.Set("user", owner.Id)
	ecRec.Set("name", "Maria Ionescu")
	ecRec.Set("phone", "+40711111111")
	ecRec.Set("relation", "soră")
	ecRec.Set("medical_notes", "Grupa A+")
	if err := app.Save(ecRec); err != nil {
		t.Fatalf("seed emergency_contacts: %v", err)
	}

	// Direct collection List and View are superuser-only (locked by migration 1792700000;
	// user reads go through /api/v1/account/emergency).
	for label, auth := range map[string]*core.Record{"anonymous": nil, "stranger": stranger, "owner": owner} {
		if resp := accountsAPIRequest(t, mux, auth, http.MethodGet, "/api/collections/emergency_contacts/records", nil); resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
			t.Fatalf("%s list emergency_contacts: status %d, want 403/404: %s", label, resp.Code, resp.Body.String())
		}
		if resp := accountsAPIRequest(t, mux, auth, http.MethodGet, "/api/collections/emergency_contacts/records/"+ecRec.Id, nil); resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
			t.Errorf("%s view owner emergency_contacts: status %d, want 403/404: %s", label, resp.Code, resp.Body.String())
		}
	}

	// Direct delete is locked for everyone (migration 1792700000); anonymous and stranger also cannot update.
	for label, auth := range map[string]*core.Record{"anonymous": nil, "stranger": stranger} {
		if resp := accountsAPIRequest(t, mux, auth, http.MethodPatch, "/api/collections/emergency_contacts/records/"+ecRec.Id, map[string]any{"name": "Hijacked"}); resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
			t.Errorf("%s update owner emergency_contacts: status %d, want 403/404: %s", label, resp.Code, resp.Body.String())
		}
		if resp := accountsAPIRequest(t, mux, auth, http.MethodDelete, "/api/collections/emergency_contacts/records/"+ecRec.Id, nil); resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
			t.Errorf("%s delete owner emergency_contacts: status %d, want 403/404: %s", label, resp.Code, resp.Body.String())
		}
	}

	// Owner cannot directly update emergency_contacts (must go through /account/emergency), and cannot delete it directly either.
	if resp := accountsAPIRequest(t, mux, owner, http.MethodPatch, "/api/collections/emergency_contacts/records/"+ecRec.Id, map[string]any{"phone": "+40722222222"}); resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
		t.Fatalf("owner direct update emergency_contacts: status %d, want 403/404: %s", resp.Code, resp.Body.String())
	}
	if resp := accountsAPIRequest(t, mux, owner, http.MethodDelete, "/api/collections/emergency_contacts/records/"+ecRec.Id, nil); resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
		t.Fatalf("owner delete emergency_contacts: status %d, want 403/404: %s", resp.Code, resp.Body.String())
	}

	// --- consents ---

	// Direct collection creates are locked (writes must go through /account/consents).
	consentBody := map[string]any{
		"user":     owner.Id,
		"document": "privacy",
		"version":  "0.1-draft",
	}
	for label, auth := range map[string]*core.Record{"anonymous": nil, "stranger": stranger, "owner": owner} {
		resp := accountsAPIRequest(t, mux, auth, http.MethodPost, "/api/collections/consents/records", consentBody)
		if resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
			t.Fatalf("%s direct create consent: status %d, want 403/404: %s", label, resp.Code, resp.Body.String())
		}
	}

	// Seed consent server-side (as /account/consents does).
	consentsCol, err := app.FindCollectionByNameOrId("consents")
	if err != nil {
		t.Fatalf("find consents: %v", err)
	}
	consentRec := core.NewRecord(consentsCol)
	consentRec.Set("user", owner.Id)
	consentRec.Set("document", "privacy")
	consentRec.Set("version", "0.1-draft")
	if err := app.Save(consentRec); err != nil {
		t.Fatalf("seed consent: %v", err)
	}
	// Direct collection list/view/update/delete on consents are all superuser-only (locked by 1792700000).
	for label, auth := range map[string]*core.Record{"anonymous": nil, "stranger": stranger, "owner": owner} {
		if resp := accountsAPIRequest(t, mux, auth, http.MethodGet, "/api/collections/consents/records", nil); resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
			t.Errorf("%s list consents: status %d, want 403/404", label, resp.Code)
		}
		if resp := accountsAPIRequest(t, mux, auth, http.MethodGet, "/api/collections/consents/records/"+consentRec.Id, nil); resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
			t.Errorf("%s view consent: status %d, want 403/404", label, resp.Code)
		}
	}
	if resp := accountsAPIRequest(t, mux, owner, http.MethodPatch, "/api/collections/consents/records/"+consentRec.Id, map[string]any{"version": "9.9"}); resp.Code != http.StatusForbidden {
		t.Errorf("owner update consent: status %d, want 403", resp.Code)
	}
	if resp := accountsAPIRequest(t, mux, owner, http.MethodDelete, "/api/collections/consents/records/"+consentRec.Id, nil); resp.Code != http.StatusForbidden {
		t.Errorf("owner delete consent: status %d, want 403", resp.Code)
	}

	// --- users direct delete locked ---

	for label, auth := range map[string]*core.Record{"anonymous": nil, "stranger": stranger, "owner": owner} {
		resp := accountsAPIRequest(t, mux, auth, http.MethodDelete, "/api/collections/users/records/"+owner.Id, nil)
		if resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
			t.Errorf("%s direct delete user: status %d, want 403/404: %s", label, resp.Code, resp.Body.String())
		}
	}

	// --- legal_documents ---

	// Public list and view work anonymously.
	legalListResp := accountsAPIRequest(t, mux, nil, http.MethodGet, "/api/collections/legal_documents/records", nil)
	if legalListResp.Code != http.StatusOK {
		t.Fatalf("anonymous list legal_documents: status %d: %s", legalListResp.Code, legalListResp.Body.String())
	}
	var legalList struct {
		TotalItems int `json:"totalItems"`
		Items      []struct {
			ID string `json:"id"`
		} `json:"items"`
	}
	if err := json.Unmarshal(legalListResp.Body.Bytes(), &legalList); err != nil || legalList.TotalItems != 2 {
		t.Fatalf("anonymous list legal_documents: totalItems=%d want 2 (err=%v)", legalList.TotalItems, err)
	}
	docID := legalList.Items[0].ID
	if resp := accountsAPIRequest(t, mux, nil, http.MethodGet, "/api/collections/legal_documents/records/"+docID, nil); resp.Code != http.StatusOK {
		t.Fatalf("anonymous view legal_documents: status %d, want 200", resp.Code)
	}
	// Regular authenticated user cannot create, update, or delete legal_documents.
	if resp := accountsAPIRequest(t, mux, owner, http.MethodPost, "/api/collections/legal_documents/records", map[string]any{"document": "privacy", "version": "1.0"}); resp.Code != http.StatusForbidden {
		t.Errorf("user create legal_documents: status %d, want 403", resp.Code)
	}
	if resp := accountsAPIRequest(t, mux, owner, http.MethodPatch, "/api/collections/legal_documents/records/"+docID, map[string]any{"version": "hacked"}); resp.Code != http.StatusForbidden {
		t.Errorf("user update legal_documents: status %d, want 403", resp.Code)
	}
	if resp := accountsAPIRequest(t, mux, owner, http.MethodDelete, "/api/collections/legal_documents/records/"+docID, nil); resp.Code != http.StatusForbidden {
		t.Errorf("user delete legal_documents: status %d, want 403", resp.Code)
	}
}

func TestAccountsCascadeDeleteOnUserRemoval(t *testing.T) {
	app := newAccountsRealSchemaTestApp(t)

	user1 := createAccountsTestUser(t, app, "cascade_user1")
	user2 := createAccountsTestUser(t, app, "cascade_user2")

	ecCol, err := app.FindCollectionByNameOrId("emergency_contacts")
	if err != nil {
		t.Fatal(err)
	}
	consentsCol, err := app.FindCollectionByNameOrId("consents")
	if err != nil {
		t.Fatal(err)
	}

	saveEC := func(user *core.Record, name string) *core.Record {
		rec := core.NewRecord(ecCol)
		rec.Set("user", user.Id)
		rec.Set("name", name)
		rec.Set("phone", "+40700000000")
		if err := app.Save(rec); err != nil {
			t.Fatalf("save emergency contact: %v", err)
		}
		return rec
	}
	saveConsent := func(user *core.Record, doc, version string) *core.Record {
		rec := core.NewRecord(consentsCol)
		rec.Set("user", user.Id)
		rec.Set("document", doc)
		rec.Set("version", version)
		if err := app.Save(rec); err != nil {
			t.Fatalf("save consent: %v", err)
		}
		return rec
	}

	ec1 := saveEC(user1, "Contact 1")
	c1a := saveConsent(user1, "privacy", "0.1-draft")
	c1b := saveConsent(user1, "emergency_data", "0.1-draft")

	ec2 := saveEC(user2, "Contact 2")
	c2 := saveConsent(user2, "terms", "0.1-draft")

	if err := app.Delete(user1); err != nil {
		t.Fatalf("delete user1: %v", err)
	}

	// user1's emergency_contacts and consents must be removed by cascade delete.
	if _, err := app.FindRecordById("emergency_contacts", ec1.Id); err == nil {
		t.Fatal("expected user1 emergency_contacts record to be cascade-deleted")
	}
	if _, err := app.FindRecordById("consents", c1a.Id); err == nil {
		t.Fatal("expected user1 privacy consent to be cascade-deleted")
	}
	if _, err := app.FindRecordById("consents", c1b.Id); err == nil {
		t.Fatal("expected user1 emergency_data consent to be cascade-deleted")
	}

	// user2's records must remain untouched.
	if _, err := app.FindRecordById("emergency_contacts", ec2.Id); err != nil {
		t.Fatalf("expected user2 emergency_contacts record to remain: %v", err)
	}
	if _, err := app.FindRecordById("consents", c2.Id); err != nil {
		t.Fatalf("expected user2 consent record to remain: %v", err)
	}
}

func newAppBeforeAccountsMigration1792500000(t *testing.T) *core.BaseApp {
	t.Helper()
	return realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1792500000_accounts_profile_consents.go",
	})
}

func TestAccountsProfileConsentsDownOnlyDeletesCreatedCollections(t *testing.T) {
	app := newAppBeforeAccountsMigration1792500000(t)

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}

	// Pre-create emergency_contacts BEFORE running migration 1792500000.
	preEC := core.NewBaseCollection("emergency_contacts")
	preEC.Fields.Add(
		&core.RelationField{Name: "user", CollectionId: usersCol.Id, Required: true, MaxSelect: 1},
		&core.TextField{Name: "name", Required: true, Max: 80},
		&core.TextField{Name: "phone", Required: true, Max: 32},
	)
	if err := app.Save(preEC); err != nil {
		t.Fatalf("pre-create emergency_contacts: %v", err)
	}

	// Run up migration twice to also verify idempotency preserves initial state.
	if err := app.RunInTransaction(upAccountsProfileConsents1792500000); err != nil {
		t.Fatalf("up #1: %v", err)
	}
	if err := app.RunInTransaction(upAccountsProfileConsents1792500000); err != nil {
		t.Fatalf("up #2: %v", err)
	}

	// Run down migration.
	if err := app.RunInTransaction(downAccountsProfileConsents1792500000); err != nil {
		t.Fatalf("down: %v", err)
	}

	// Pre-existing emergency_contacts MUST survive.
	if col, err := app.FindCollectionByNameOrId("emergency_contacts"); err != nil || col == nil {
		t.Fatalf("pre-existing emergency_contacts collection was unexpectedly deleted by down migration (err=%v)", err)
	}
	// Collections created by this migration MUST be deleted.
	for _, name := range []string{"consents", "legal_documents"} {
		if col, err := app.FindCollectionByNameOrId(name); err == nil && col != nil {
			t.Fatalf("migration-created collection %q was not deleted by down migration", name)
		}
	}
}

func TestAccountsProfileConsentsDownWithoutSavedStatePreservesDeleteRuleAndCollections(t *testing.T) {
	app := newAccountsRealSchemaTestApp(t)

	// Set a custom users.deleteRule and wipe saved _params state.
	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}
	customRule := "id = @request.auth.id && verified = true"
	usersCol.DeleteRule = &customRule
	if err := app.Save(usersCol); err != nil {
		t.Fatalf("save custom users.deleteRule: %v", err)
	}
	if err := deleteAccountsMigrationState1792500000(app); err != nil {
		t.Fatalf("clear saved state: %v", err)
	}

	if err := app.RunInTransaction(downAccountsProfileConsents1792500000); err != nil {
		t.Fatalf("down without state: %v", err)
	}

	usersCol, err = app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("reload users: %v", err)
	}
	if usersCol.DeleteRule == nil || *usersCol.DeleteRule != customRule {
		t.Fatalf("expected users.deleteRule to remain %q when no saved state exists, got %v", customRule, usersCol.DeleteRule)
	}
	// Without saved state knowing which collections were created by this migration, none should be blindly deleted.
	for _, name := range []string{"emergency_contacts", "consents", "legal_documents"} {
		if col, err := app.FindCollectionByNameOrId(name); err != nil || col == nil {
			t.Fatalf("collection %q was deleted despite missing saved state (err=%v)", name, err)
		}
	}
}
