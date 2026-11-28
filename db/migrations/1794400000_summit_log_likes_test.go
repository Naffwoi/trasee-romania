package migrations

import (
	"encoding/json"
	"net/http"
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestSummitLogLikesMigrationSchemaRulesAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1794400000_summit_log_likes.go",
	})

	if _, err := app.FindCollectionByNameOrId("summit_log_likes"); err == nil {
		t.Fatal("summit_log_likes must not exist before migration")
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1794400000_summit_log_likes.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1794400000_summit_log_likes.go not registered")
	}

	// Idempotent up.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #1 failed: %v", err)
	}
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #2 (idempotent) failed: %v", err)
	}

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}
	logsCol, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs: %v", err)
	}
	likesCol, err := app.FindCollectionByNameOrId("summit_log_likes")
	if err != nil {
		t.Fatalf("find summit_log_likes: %v", err)
	}

	// Verify schema & API rules.
	userField, ok := likesCol.Fields.GetByName("user").(*core.RelationField)
	if !ok || userField.CollectionId != usersCol.Id || !userField.Required || !userField.CascadeDelete || userField.MaxSelect != 1 {
		t.Fatalf("unexpected summit_log_likes.user: %#v", likesCol.Fields.GetByName("user"))
	}
	logField, ok := likesCol.Fields.GetByName("summit_log").(*core.RelationField)
	if !ok || logField.CollectionId != logsCol.Id || !logField.Required || !logField.CascadeDelete || logField.MaxSelect != 1 {
		t.Fatalf("unexpected summit_log_likes.summit_log: %#v", likesCol.Fields.GetByName("summit_log"))
	}
	if _, ok := likesCol.Fields.GetByName("created").(*core.AutodateField); !ok {
		t.Fatal("missing created AutodateField on summit_log_likes")
	}

	if likesCol.ListRule == nil || *likesCol.ListRule != "" {
		t.Fatalf("ListRule = %v, want empty public rule", likesCol.ListRule)
	}
	if likesCol.ViewRule == nil || *likesCol.ViewRule != "" {
		t.Fatalf("ViewRule = %v, want empty public rule", likesCol.ViewRule)
	}
	wantOwnRule := `@request.auth.id != "" && user = @request.auth.id`
	if likesCol.CreateRule == nil || *likesCol.CreateRule != wantOwnRule {
		t.Fatalf("CreateRule = %v, want %q", likesCol.CreateRule, wantOwnRule)
	}
	if likesCol.DeleteRule == nil || *likesCol.DeleteRule != wantOwnRule {
		t.Fatalf("DeleteRule = %v, want %q", likesCol.DeleteRule, wantOwnRule)
	}
	if likesCol.UpdateRule != nil {
		t.Fatalf("UpdateRule = %v, want nil", likesCol.UpdateRule)
	}

	hasUniqueIdx := false
	for _, idx := range likesCol.Indexes {
		if strings.Contains(idx, "UNIQUE") && strings.Contains(idx, "`user`") && strings.Contains(idx, "`summit_log`") {
			hasUniqueIdx = true
		}
	}
	if !hasUniqueIdx {
		t.Fatalf("missing unique composite index on (user, summit_log): %v", likesCol.Indexes)
	}

	// Seed users, actor, trail, and summit_log.
	alice := createAccountsTestUser(t, app, "like_alice")
	bob := createAccountsTestUser(t, app, "like_bob")
	aliceActor := createModerationTestActor(t, app, alice, "like_alice")
	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Summit Log Likes Trail")
	trail.Set("author", aliceActor.Id)
	trail.Set("public", true)
	if err := app.SaveNoValidate(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}
	logRec := core.NewRecord(logsCol)
	logRec.Set("trail", trail.Id)
	logRec.Set("author", aliceActor.Id)
	logRec.Set("text", "Sunrise on the ridge")
	if err := app.Save(logRec); err != nil {
		t.Fatalf("save summit_log: %v", err)
	}

	mux := newAccountsTestMux(t, app)
	isDenied := func(code int) bool {
		return code == http.StatusBadRequest || code == http.StatusForbidden
	}

	// Anonymous create rejected.
	if resp := accountsAPIRequest(t, mux, nil, http.MethodPost, "/api/collections/summit_log_likes/records", map[string]any{
		"user":       alice.Id,
		"summit_log": logRec.Id,
	}); !isDenied(resp.Code) {
		t.Fatalf("anon create like = %d, want 400/403 (%s)", resp.Code, resp.Body.String())
	}

	// Spoofed user (alice trying to create like for bob) rejected.
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/summit_log_likes/records", map[string]any{
		"user":       bob.Id,
		"summit_log": logRec.Id,
	}); !isDenied(resp.Code) {
		t.Fatalf("spoofed user create like = %d, want 400/403 (%s)", resp.Code, resp.Body.String())
	}

	// Alice creating own like succeeds.
	createResp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/summit_log_likes/records", map[string]any{
		"user":       alice.Id,
		"summit_log": logRec.Id,
	})
	if createResp.Code != http.StatusOK {
		t.Fatalf("alice create own like = %d, want 200 (%s)", createResp.Code, createResp.Body.String())
	}
	var created struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(createResp.Body.Bytes(), &created); err != nil || created.ID == "" {
		t.Fatalf("decode created like: %v (%s)", err, createResp.Body.String())
	}

	// Duplicate (user, summit_log) rejected by unique composite index.
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPost, "/api/collections/summit_log_likes/records", map[string]any{
		"user":       alice.Id,
		"summit_log": logRec.Id,
	}); resp.Code != http.StatusBadRequest {
		t.Fatalf("duplicate like = %d, want 400 (%s)", resp.Code, resp.Body.String())
	}

	// Public anonymous list & view succeed.
	listResp := accountsAPIRequest(t, mux, nil, http.MethodGet, "/api/collections/summit_log_likes/records", nil)
	if listResp.Code != http.StatusOK {
		t.Fatalf("public list likes = %d, want 200", listResp.Code)
	}
	var listBody struct {
		Items []map[string]any `json:"items"`
	}
	_ = json.Unmarshal(listResp.Body.Bytes(), &listBody)
	if len(listBody.Items) != 1 {
		t.Fatalf("public list items = %d, want 1", len(listBody.Items))
	}
	if resp := accountsAPIRequest(t, mux, nil, http.MethodGet, "/api/collections/summit_log_likes/records/"+created.ID, nil); resp.Code != http.StatusOK {
		t.Fatalf("public view like = %d, want 200", resp.Code)
	}

	// Update rejected (UpdateRule = nil).
	if resp := accountsAPIRequest(t, mux, alice, http.MethodPatch, "/api/collections/summit_log_likes/records/"+created.ID, map[string]any{
		"user": alice.Id,
	}); resp.Code != http.StatusForbidden {
		t.Fatalf("alice update like = %d, want 403 (%s)", resp.Code, resp.Body.String())
	}

	// Bob deleting Alice's like rejected.
	if resp := accountsAPIRequest(t, mux, bob, http.MethodDelete, "/api/collections/summit_log_likes/records/"+created.ID, nil); resp.Code != http.StatusNotFound && resp.Code != http.StatusForbidden {
		t.Fatalf("bob delete alice like = %d, want 404/403 (%s)", resp.Code, resp.Body.String())
	}

	// Alice deleting own like succeeds.
	if resp := accountsAPIRequest(t, mux, alice, http.MethodDelete, "/api/collections/summit_log_likes/records/"+created.ID, nil); resp.Code != http.StatusNoContent {
		t.Fatalf("alice delete own like = %d, want 204 (%s)", resp.Code, resp.Body.String())
	}

	// Verify cascade delete when summit_log is deleted.
	bobLike := accountsAPIRequest(t, mux, bob, http.MethodPost, "/api/collections/summit_log_likes/records", map[string]any{
		"user":       bob.Id,
		"summit_log": logRec.Id,
	})
	if bobLike.Code != http.StatusOK {
		t.Fatalf("bob create own like = %d, want 200", bobLike.Code)
	}
	if err := app.Delete(logRec); err != nil {
		t.Fatalf("delete summit_log: %v", err)
	}
	remaining, err := app.CountRecords("summit_log_likes")
	if err != nil {
		t.Fatalf("count remaining likes: %v", err)
	}
	if remaining != 0 {
		t.Fatalf("expected cascade delete to remove likes, got %d remaining", remaining)
	}

	// Down migration removes collection cleanly and is idempotent.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down #1 failed: %v", err)
	}
	if _, err := app.FindCollectionByNameOrId("summit_log_likes"); err == nil {
		t.Fatal("summit_log_likes must be removed by down migration")
	}
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down #2 (idempotent) failed: %v", err)
	}
}
