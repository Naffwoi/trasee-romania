package migrations

import (
	"slices"
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestDeviceSessionsMigrationSchemaRulesCascadeAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1793000000_device_sessions.go",
	})
	if _, err := app.FindCollectionByNameOrId("device_sessions"); err == nil {
		t.Fatal("device_sessions must not exist before migration")
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1793000000_device_sessions.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1793000000_device_sessions.go not registered")
	}

	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up: %v", err)
	}

	col, err := app.FindCollectionByNameOrId("device_sessions")
	if err != nil {
		t.Fatalf("find device_sessions: %v", err)
	}
	if !col.IsBase() {
		t.Fatalf("device_sessions must be a base collection, got type=%s", col.Type)
	}
	if col.ListRule != nil || col.ViewRule != nil || col.CreateRule != nil || col.UpdateRule != nil || col.DeleteRule != nil {
		t.Fatalf("all API rules must be nil (superuser only), got list=%v view=%v create=%v update=%v delete=%v",
			col.ListRule, col.ViewRule, col.CreateRule, col.UpdateRule, col.DeleteRule)
	}

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}

	userField, ok := col.Fields.GetByName("user").(*core.RelationField)
	if !ok {
		t.Fatalf("user field must be RelationField, got %T", col.Fields.GetByName("user"))
	}
	if userField.CollectionId != usersCol.Id || !userField.Required || !userField.CascadeDelete || userField.MaxSelect != 1 {
		t.Fatalf("unexpected user RelationField config: %+v", userField)
	}

	tokenHashField, ok := col.Fields.GetByName("token_hash").(*core.TextField)
	if !ok || !tokenHashField.Required {
		t.Fatalf("token_hash must be required TextField, got %+v", col.Fields.GetByName("token_hash"))
	}

	nameField, ok := col.Fields.GetByName("name").(*core.TextField)
	if !ok || nameField.Max != 60 {
		t.Fatalf("name must be TextField(Max=60), got %+v", col.Fields.GetByName("name"))
	}

	platformField, ok := col.Fields.GetByName("platform").(*core.SelectField)
	if !ok || !slices.Equal(platformField.Values, []string{"ios", "android", "web"}) || platformField.MaxSelect != 1 {
		t.Fatalf("platform must be SelectField(ios,android,web), got %+v", col.Fields.GetByName("platform"))
	}

	if _, ok := col.Fields.GetByName("last_used_at").(*core.DateField); !ok {
		t.Fatalf("last_used_at must be DateField, got %T", col.Fields.GetByName("last_used_at"))
	}
	if _, ok := col.Fields.GetByName("revoked_at").(*core.DateField); !ok {
		t.Fatalf("revoked_at must be DateField, got %T", col.Fields.GetByName("revoked_at"))
	}
	if cf, ok := col.Fields.GetByName("created").(*core.AutodateField); !ok || !cf.OnCreate {
		t.Fatalf("created must be AutodateField(OnCreate=true), got %+v", col.Fields.GetByName("created"))
	}
	if uf, ok := col.Fields.GetByName("updated").(*core.AutodateField); !ok || !uf.OnCreate || !uf.OnUpdate {
		t.Fatalf("updated must be AutodateField(OnCreate=true,OnUpdate=true), got %+v", col.Fields.GetByName("updated"))
	}

	var hasUniqueTokenHashIdx, hasUserIdx bool
	for _, ix := range col.Indexes {
		upper := strings.ToUpper(ix)
		if strings.Contains(upper, "UNIQUE") && strings.Contains(ix, "token_hash") {
			hasUniqueTokenHashIdx = true
		}
		if strings.Contains(ix, "user") {
			hasUserIdx = true
		}
	}
	if !hasUniqueTokenHashIdx {
		t.Fatalf("expected unique index on token_hash, got %v", col.Indexes)
	}
	if !hasUserIdx {
		t.Fatalf("expected index on user, got %v", col.Indexes)
	}

	// Verify unique constraint on token_hash and CascadeDelete on user deletion.
	u := core.NewRecord(usersCol)
	u.SetEmail("mig-dev@example.com")
	u.SetPassword("StrongPass123!")
	u.Set("username", "migdevuser")
	if err := app.Save(u); err != nil {
		t.Fatalf("save user: %v", err)
	}

	s1 := core.NewRecord(col)
	s1.Set("user", u.Id)
	s1.Set("token_hash", strings.Repeat("a", 64))
	s1.Set("name", "iPhone 15")
	s1.Set("platform", "ios")
	if err := app.Save(s1); err != nil {
		t.Fatalf("save device session: %v", err)
	}

	dup := core.NewRecord(col)
	dup.Set("user", u.Id)
	dup.Set("token_hash", strings.Repeat("a", 64))
	if err := app.Save(dup); err == nil {
		t.Fatal("expected duplicate token_hash save to fail")
	}

	if err := app.Delete(u); err != nil {
		t.Fatalf("delete user: %v", err)
	}
	if _, err := app.FindRecordById("device_sessions", s1.Id); err == nil {
		t.Fatal("expected device_sessions record to cascade-delete with user")
	}

	// Idempotent Up.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("idempotent up: %v", err)
	}

	// Down drops collection and is idempotent.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down: %v", err)
	}
	if _, err := app.FindCollectionByNameOrId("device_sessions"); err == nil {
		t.Fatal("device_sessions must be dropped by down")
	}
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("idempotent down: %v", err)
	}
}
