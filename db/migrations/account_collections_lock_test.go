package migrations

import (
	"encoding/json"
	"net/http"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func newAppBeforeAccountCollectionsLock1792700000(t *testing.T) *core.BaseApp {
	t.Helper()
	return realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1792700000_account_collections_lock.go",
	})
}

func TestAccountCollectionsLockMigrationUpDownAndAPIRules(t *testing.T) {
	app := newAppBeforeAccountCollectionsLock1792700000(t)

	owner := createAccountsTestUser(t, app, "lock_owner")
	stranger := createAccountsTestUser(t, app, "lock_stranger")

	ecCol, err := app.FindCollectionByNameOrId("emergency_contacts")
	if err != nil {
		t.Fatalf("find emergency_contacts: %v", err)
	}
	origECDeleteRule := ecCol.DeleteRule
	ecRec := core.NewRecord(ecCol)
	ecRec.Set("user", owner.Id)
	ecRec.Set("name", "Contact Medical")
	ecRec.Set("phone", "+40711000222")
	ecRec.Set("medical_notes", "Alergie sensibilă")
	if err := app.Save(ecRec); err != nil {
		t.Fatalf("seed emergency_contacts: %v", err)
	}

	consentsCol, err := app.FindCollectionByNameOrId("consents")
	if err != nil {
		t.Fatalf("find consents: %v", err)
	}
	consentRec := core.NewRecord(consentsCol)
	consentRec.Set("user", owner.Id)
	consentRec.Set("document", "emergency_data")
	consentRec.Set("version", "1.0")
	if err := app.Save(consentRec); err != nil {
		t.Fatalf("seed consents: %v", err)
	}

	// Apply migration 1792700000 twice to verify idempotency.
	if err := app.RunInTransaction(upAccountCollectionsLock1792700000); err != nil {
		t.Fatalf("up #1 failed: %v", err)
	}
	if err := app.RunInTransaction(upAccountCollectionsLock1792700000); err != nil {
		t.Fatalf("up #2 failed: %v", err)
	}

	ecCol, _ = app.FindCollectionByNameOrId("emergency_contacts")
	if ecCol.ListRule != nil || ecCol.ViewRule != nil || ecCol.CreateRule != nil || ecCol.UpdateRule != nil {
		t.Fatalf("emergency_contacts rules not locked: list=%v view=%v create=%v update=%v",
			ecCol.ListRule, ecCol.ViewRule, ecCol.CreateRule, ecCol.UpdateRule)
	}
	if ecCol.DeleteRule != nil {
		t.Fatalf("emergency_contacts deleteRule not locked: %v (was %v)", *ecCol.DeleteRule, origECDeleteRule)
	}

	consentsCol, _ = app.FindCollectionByNameOrId("consents")
	if consentsCol.ListRule != nil || consentsCol.ViewRule != nil || consentsCol.CreateRule != nil || consentsCol.UpdateRule != nil || consentsCol.DeleteRule != nil {
		t.Fatalf("consents rules not locked: list=%v view=%v create=%v update=%v delete=%v",
			consentsCol.ListRule, consentsCol.ViewRule, consentsCol.CreateRule, consentsCol.UpdateRule, consentsCol.DeleteRule)
	}

	mux := newAccountsTestMux(t, app)

	// User tokens (owner, stranger, anonymous) must get 403/404 on List and View for both collections.
	paths := []string{
		"/api/collections/emergency_contacts/records",
		"/api/collections/emergency_contacts/records/" + ecRec.Id,
		"/api/collections/consents/records",
		"/api/collections/consents/records/" + consentRec.Id,
	}
	for label, auth := range map[string]*core.Record{"owner": owner, "stranger": stranger, "anonymous": nil} {
		for _, p := range paths {
			resp := accountsAPIRequest(t, mux, auth, http.MethodGet, p, nil)
			if resp.Code != http.StatusForbidden && resp.Code != http.StatusNotFound {
				t.Fatalf("after up: %s GET %s = %d, want 403/404 (body: %s)", label, p, resp.Code, resp.Body.String())
			}
		}
	}

	// Down migration restores owner-scoped ListRule and ViewRule.
	if err := app.RunInTransaction(downAccountCollectionsLock1792700000); err != nil {
		t.Fatalf("down failed: %v", err)
	}

	for _, name := range []string{"emergency_contacts", "consents"} {
		col, err := app.FindCollectionByNameOrId(name)
		if err != nil {
			t.Fatalf("find %s after down: %v", name, err)
		}
		if col.ListRule == nil || *col.ListRule != accountOwnerRule ||
			col.ViewRule == nil || *col.ViewRule != accountOwnerRule {
			t.Fatalf("%s rules after down = list:%v view:%v, want %q",
				name, col.ListRule, col.ViewRule, accountOwnerRule)
		}
	}

	ecCol, _ = app.FindCollectionByNameOrId("emergency_contacts")
	if origECDeleteRule != nil && (ecCol.DeleteRule == nil || *ecCol.DeleteRule != *origECDeleteRule) {
		t.Fatalf("emergency_contacts deleteRule after down = %v, want %v", ecCol.DeleteRule, *origECDeleteRule)
	}

	// After down: owner can read own records again, stranger still cannot view them.
	if resp := accountsAPIRequest(t, mux, owner, http.MethodGet, "/api/collections/emergency_contacts/records/"+ecRec.Id, nil); resp.Code != http.StatusOK {
		t.Fatalf("after down: owner view emergency_contacts = %d, want 200", resp.Code)
	}
	if resp := accountsAPIRequest(t, mux, owner, http.MethodGet, "/api/collections/consents/records/"+consentRec.Id, nil); resp.Code != http.StatusOK {
		t.Fatalf("after down: owner view consents = %d, want 200", resp.Code)
	}
	if resp := accountsAPIRequest(t, mux, stranger, http.MethodGet, "/api/collections/emergency_contacts/records/"+ecRec.Id, nil); resp.Code != http.StatusNotFound {
		t.Fatalf("after down: stranger view emergency_contacts = %d, want 404", resp.Code)
	}
}

func TestAccountCollectionsLockHidesUserProfileFields(t *testing.T) {
	app := newAppBeforeAccountCollectionsLock1792700000(t)
	owner := createAccountsTestUser(t, app, "hidden_owner")
	owner.Set("phone", "+40700111222")
	owner.Set("city", "Brasov")
	owner.Set("name", "Ion Popescu")
	owner.Set("experience_level", "advanced")
	owner.Set("language", "ro")
	if err := app.Save(owner); err != nil {
		t.Fatalf("seed profile: %v", err)
	}
	mux := newAccountsTestMux(t, app)
	profile := []string{"phone", "city", "name", "experience_level"}
	fetch := func() map[string]any {
		resp := accountsAPIRequest(t, mux, owner, http.MethodGet, "/api/collections/users/records/"+owner.Id, nil)
		if resp.Code != http.StatusOK {
			t.Fatalf("view user = %d: %s", resp.Code, resp.Body.String())
		}
		var out map[string]any
		if err := json.Unmarshal(resp.Body.Bytes(), &out); err != nil {
			t.Fatal(err)
		}
		return out
	}

	if err := app.RunInTransaction(upAccountCollectionsLock1792700000); err != nil {
		t.Fatalf("up: %v", err)
	}
	if err := app.RunInTransaction(upAccountCollectionsLock1792700000); err != nil {
		t.Fatalf("up #2: %v", err)
	}
	got := fetch()
	for _, f := range profile {
		if _, ok := got[f]; ok {
			t.Fatalf("users.%s still exposed after up: %v", f, got[f])
		}
	}
	if got["language"] != "ro" {
		t.Fatalf("language must stay visible, got %v", got["language"])
	}
	fresh, err := app.FindRecordById("users", owner.Id)
	if err != nil || fresh.GetString("phone") != "+40700111222" {
		t.Fatalf("hidden phone must stay readable server-side: %v %q", err, fresh.GetString("phone"))
	}

	if err := app.RunInTransaction(downAccountCollectionsLock1792700000); err != nil {
		t.Fatalf("down: %v", err)
	}
	got = fetch()
	for _, f := range profile {
		if _, ok := got[f]; !ok {
			t.Fatalf("users.%s not restored after down", f)
		}
	}
}
