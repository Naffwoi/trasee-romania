package migrations

import (
	"encoding/json"
	"net/http"
	"slices"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func createModerationTestActor(t *testing.T, app core.App, user *core.Record, handle string) *core.Record {
	t.Helper()
	col, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find activitypub_actors: %v", err)
	}
	rec := core.NewRecord(col)
	if user != nil {
		rec.Set("user", user.Id)
		rec.Set("is_local", true)
	}
	rec.Set("username", handle)
	rec.Set("preferred_username", handle)
	rec.Set("iri", "https://trasee.skillfy.ro/api/v1/activitypub/user/"+handle)
	if err := app.SaveNoValidate(rec); err != nil {
		t.Fatalf("save actor %s: %v", handle, err)
	}
	return rec
}

func TestContentReportsAndUserBlocksMigrationSchemaRulesAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1794000000_content_reports_user_blocks.go",
	})

	for _, name := range []string{"content_reports", "user_blocks"} {
		if _, err := app.FindCollectionByNameOrId(name); err == nil {
			t.Fatalf("collection %s must not exist before migration", name)
		}
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1794000000_content_reports_user_blocks.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1794000000_content_reports_user_blocks.go not registered")
	}

	// Idempotent up.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #1 failed: %v", err)
	}
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #2 failed: %v", err)
	}

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find activitypub_actors: %v", err)
	}

	// Verify content_reports schema.
	reportsCol, err := app.FindCollectionByNameOrId("content_reports")
	if err != nil {
		t.Fatalf("find content_reports: %v", err)
	}
	reporterField, ok := reportsCol.Fields.GetByName("reporter").(*core.RelationField)
	if !ok || reporterField.CollectionId != usersCol.Id || !reporterField.Required || !reporterField.CascadeDelete || reporterField.MaxSelect != 1 {
		t.Fatalf("unexpected content_reports.reporter: %#v", reportsCol.Fields.GetByName("reporter"))
	}
	targetTypeField, ok := reportsCol.Fields.GetByName("target_type").(*core.SelectField)
	if !ok || !targetTypeField.Required || !slices.Equal(targetTypeField.Values, []string{"trail", "summit_log", "list", "comment"}) {
		t.Fatalf("unexpected content_reports.target_type: %#v", reportsCol.Fields.GetByName("target_type"))
	}
	reasonField, ok := reportsCol.Fields.GetByName("reason").(*core.SelectField)
	if !ok || !reasonField.Required || !slices.Equal(reasonField.Values, []string{"inappropriate", "dangerous_info", "privacy", "spam", "harassment"}) {
		t.Fatalf("unexpected content_reports.reason: %#v", reportsCol.Fields.GetByName("reason"))
	}
	statusField, ok := reportsCol.Fields.GetByName("status").(*core.SelectField)
	if !ok || !statusField.Required || !slices.Equal(statusField.Values, []string{"open", "reviewed", "dismissed", "actioned"}) {
		t.Fatalf("unexpected content_reports.status: %#v", reportsCol.Fields.GetByName("status"))
	}
	if reportsCol.UpdateRule != nil || reportsCol.DeleteRule != nil {
		t.Fatalf("content_reports update/delete rules must be nil (admin-only), got update=%v delete=%v", reportsCol.UpdateRule, reportsCol.DeleteRule)
	}

	// Verify user_blocks schema.
	blocksCol, err := app.FindCollectionByNameOrId("user_blocks")
	if err != nil {
		t.Fatalf("find user_blocks: %v", err)
	}
	blockerField, ok := blocksCol.Fields.GetByName("blocker").(*core.RelationField)
	if !ok || blockerField.CollectionId != usersCol.Id || !blockerField.Required || !blockerField.CascadeDelete || blockerField.MaxSelect != 1 {
		t.Fatalf("unexpected user_blocks.blocker: %#v", blocksCol.Fields.GetByName("blocker"))
	}
	blockedField, ok := blocksCol.Fields.GetByName("blocked").(*core.RelationField)
	if !ok || blockedField.CollectionId != actorsCol.Id || !blockedField.Required || !blockedField.CascadeDelete || blockedField.MaxSelect != 1 {
		t.Fatalf("unexpected user_blocks.blocked: %#v", blocksCol.Fields.GetByName("blocked"))
	}
	if blocksCol.UpdateRule != nil {
		t.Fatalf("user_blocks updateRule must be nil, got %v", blocksCol.UpdateRule)
	}

	// Test PocketBase HTTP rules with real PocketBase router.
	alice := createAccountsTestUser(t, app, "mod_alice")
	bob := createAccountsTestUser(t, app, "mod_bob")
	aliceActor := createModerationTestActor(t, app, alice, "mod_alice")
	bobActor := createModerationTestActor(t, app, bob, "mod_bob")
	remoteActor := createModerationTestActor(t, app, nil, "remote_hiker")

	mux := newAccountsTestMux(t, app)

	// 1. Anonymous requests rejected on both collections (PocketBase returns 400 or 403 on rule failure).
	isDenied := func(code int) bool {
		return code == http.StatusBadRequest || code == http.StatusForbidden
	}
	if resp := accountsAPIRequest(t, mux, nil, http.MethodPost, "/api/collections/content_reports/records", map[string]any{
		"reporter":    alice.Id,
		"target_type": "comment",
		"target_id":   "cmt1",
		"reason":      "spam",
		"status":      "open",
	}); !isDenied(resp.Code) {
		t.Fatalf("anon create report = %d, want 400/403 (%s)", resp.Code, resp.Body.String())
	}
	if resp := accountsAPIRequest(t, mux, nil, http.MethodPost, "/api/collections/user_blocks/records", map[string]any{
		"blocker": alice.Id,
		"blocked": bobActor.Id,
	}); !isDenied(resp.Code) {
		t.Fatalf("anon create block = %d, want 400/403 (%s)", resp.Code, resp.Body.String())
	}
	anonBlocks := accountsAPIRequest(t, mux, nil, http.MethodGet, "/api/collections/user_blocks/records", nil)
	if anonBlocks.Code == http.StatusOK {
		var body struct {
			Items []any `json:"items"`
		}
		_ = json.Unmarshal(anonBlocks.Body.Bytes(), &body)
		if len(body.Items) != 0 {
			t.Fatalf("anon list blocks must return 0 items, got %d", len(body.Items))
		}
	}

	// 2. content_reports rules: create own with status=open allowed; spoofing reporter or status denied.
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/content_reports/records", map[string]any{
		"reporter":    bob.Id,
		"target_type": "comment",
		"target_id":   "cmt1",
		"reason":      "spam",
		"status":      "open",
	}); !isDenied(resp.Code) {
		t.Fatalf("spoofed reporter create = %d, want 400/403 (%s)", resp.Code, resp.Body.String())
	}
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/content_reports/records", map[string]any{
		"reporter":    alice.Id,
		"target_type": "comment",
		"target_id":   "cmt1",
		"reason":      "spam",
		"status":      "dismissed",
	}); !isDenied(resp.Code) {
		t.Fatalf("non-open report status create = %d, want 400/403 (%s)", resp.Code, resp.Body.String())
	}
	createRep := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/content_reports/records", map[string]any{
		"reporter":    alice.Id,
		"target_type": "comment",
		"target_id":   "cmt1",
		"reason":      "inappropriate",
		"note":        "Ofensator",
		"status":      "open",
	})
	if createRep.Code != http.StatusOK {
		t.Fatalf("alice create own report = %d, want 200 (%s)", createRep.Code, createRep.Body.String())
	}
	var createdReport struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(createRep.Body.Bytes(), &createdReport); err != nil || createdReport.ID == "" {
		t.Fatalf("decode created report: %v %s", err, createRep.Body.String())
	}

	// Duplicate (reporter, target_type, target_id) must fail unique index.
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/content_reports/records", map[string]any{
		"reporter":    alice.Id,
		"target_type": "comment",
		"target_id":   "cmt1",
		"reason":      "spam",
		"status":      "open",
	}); resp.Code != http.StatusBadRequest {
		t.Fatalf("duplicate report = %d, want 400 (%s)", resp.Code, resp.Body.String())
	}

	// Invalid reason enum rejected.
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/content_reports/records", map[string]any{
		"reporter":    alice.Id,
		"target_type": "comment",
		"target_id":   "cmt2",
		"reason":      "not_a_reason",
		"status":      "open",
	}); resp.Code != http.StatusBadRequest {
		t.Fatalf("invalid reason = %d, want 400 (%s)", resp.Code, resp.Body.String())
	}

	// Bob cannot view Alice's report; Alice cannot update or delete her report.
	if resp := accountsAPIRequest(t, mux, bob, http.MethodGet, "/api/collections/content_reports/records/"+createdReport.ID, nil); resp.Code != http.StatusNotFound {
		t.Fatalf("bob view alice report = %d, want 404", resp.Code)
	}
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPatch, "/api/collections/content_reports/records/"+createdReport.ID, map[string]any{"status": "dismissed"}); resp.Code != http.StatusForbidden {
		t.Fatalf("alice update report = %d, want 403", resp.Code)
	}
	if resp := accountsAPIRequest(t, mux, alice, http.MethodDelete, "/api/collections/content_reports/records/"+createdReport.ID, nil); resp.Code != http.StatusForbidden {
		t.Fatalf("alice delete report = %d, want 403", resp.Code)
	}

	// 3. user_blocks rules: create/list/delete own only; cannot block self; cannot touch other's blocks.
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/user_blocks/records", map[string]any{
		"blocker": alice.Id,
		"blocked": aliceActor.Id,
	}); !isDenied(resp.Code) {
		t.Fatalf("self-block = %d, want 400/403 (%s)", resp.Code, resp.Body.String())
	}
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/user_blocks/records", map[string]any{
		"blocker": bob.Id,
		"blocked": remoteActor.Id,
	}); !isDenied(resp.Code) {
		t.Fatalf("spoofed blocker = %d, want 400/403 (%s)", resp.Code, resp.Body.String())
	}

	createBlock := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/user_blocks/records", map[string]any{
		"blocker": alice.Id,
		"blocked": bobActor.Id,
	})
	if createBlock.Code != http.StatusOK {
		t.Fatalf("alice block bob = %d, want 200 (%s)", createBlock.Code, createBlock.Body.String())
	}
	var createdBlock struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(createBlock.Body.Bytes(), &createdBlock); err != nil || createdBlock.ID == "" {
		t.Fatalf("decode created block: %v", err)
	}

	// Blocking a remote actor (user == "") must also succeed.
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/user_blocks/records", map[string]any{
		"blocker": alice.Id,
		"blocked": remoteActor.Id,
	}); resp.Code != http.StatusOK {
		t.Fatalf("alice block remote actor = %d, want 200 (%s)", resp.Code, resp.Body.String())
	}

	// Duplicate (blocker, blocked) must fail unique index.
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/user_blocks/records", map[string]any{
		"blocker": alice.Id,
		"blocked": bobActor.Id,
	}); resp.Code != http.StatusBadRequest {
		t.Fatalf("duplicate block = %d, want 400 (%s)", resp.Code, resp.Body.String())
	}

	// List: Alice sees 2, Bob sees 0.
	aliceList := accountsAPIRequest(t, mux, alice, http.MethodGet, "/api/collections/user_blocks/records", nil)
	if aliceList.Code != http.StatusOK {
		t.Fatalf("alice list blocks = %d", aliceList.Code)
	}
	var listBody struct {
		Items []map[string]any `json:"items"`
	}
	_ = json.Unmarshal(aliceList.Body.Bytes(), &listBody)
	if len(listBody.Items) != 2 {
		t.Fatalf("alice blocks count = %d, want 2", len(listBody.Items))
	}

	bobList := accountsAPIRequest(t, mux, bob, http.MethodGet, "/api/collections/user_blocks/records", nil)
	if bobList.Code != http.StatusOK {
		t.Fatalf("bob list blocks = %d", bobList.Code)
	}
	listBody.Items = nil
	_ = json.Unmarshal(bobList.Body.Bytes(), &listBody)
	if len(listBody.Items) != 0 {
		t.Fatalf("bob blocks count = %d, want 0", len(listBody.Items))
	}

	// Bob cannot delete Alice's block; Alice CAN delete her own block.
	if resp := accountsAPIRequest(t, mux, bob, http.MethodDelete, "/api/collections/user_blocks/records/"+createdBlock.ID, nil); resp.Code != http.StatusNotFound {
		t.Fatalf("bob delete alice block = %d, want 404", resp.Code)
	}
	if resp := accountsAPIRequest(t, mux, alice, http.MethodDelete, "/api/collections/user_blocks/records/"+createdBlock.ID, nil); resp.Code != http.StatusNoContent {
		t.Fatalf("alice delete own block = %d, want 204 (%s)", resp.Code, resp.Body.String())
	}

	// Down migration removes both collections cleanly.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down failed: %v", err)
	}
	for _, name := range []string{"content_reports", "user_blocks"} {
		if _, err := app.FindCollectionByNameOrId(name); err == nil {
			t.Fatalf("collection %s must be removed by down migration", name)
		}
	}
}
