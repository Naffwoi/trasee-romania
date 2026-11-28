package migrations

import (
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func newAppBeforeStrongAuthMigration1792600000(t *testing.T) *core.BaseApp {
	t.Helper()
	return realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1792600000_users_strong_auth.go",
	})
}

func TestUsersStrongAuthMigrationSchemaBackfillAndDown(t *testing.T) {
	app := newAppBeforeStrongAuthMigration1792600000(t)

	// Create two existing users BEFORE migration 1792600000.
	u1 := createAccountsTestUser(t, app, "pre_mig_user1")
	u2 := createAccountsTestUser(t, app, "pre_mig_user2")

	// Apply migration 1792600000.
	if err := app.RunInTransaction(upUsersStrongAuth1792600000); err != nil {
		t.Fatalf("up migration failed: %v", err)
	}

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}

	pwSetField, ok := usersCol.Fields.GetByName("password_set").(*core.BoolField)
	if !ok || !pwSetField.Hidden {
		t.Fatalf("expected hidden BoolField users.password_set, got %#v", usersCol.Fields.GetByName("password_set"))
	}
	lastAuthField, ok := usersCol.Fields.GetByName("last_strong_auth_at").(*core.DateField)
	if !ok || !lastAuthField.Hidden {
		t.Fatalf("expected hidden DateField users.last_strong_auth_at, got %#v", usersCol.Fields.GetByName("last_strong_auth_at"))
	}

	// Verify both pre-existing users were backfilled to password_set = true.
	for _, id := range []string{u1.Id, u2.Id} {
		rec, err := app.FindRecordById("users", id)
		if err != nil {
			t.Fatalf("reload user %s: %v", id, err)
		}
		if !rec.GetBool("password_set") {
			t.Fatalf("expected existing user %s to have password_set=true after backfill", id)
		}
		// Hidden fields must not appear in PublicExport.
		pub := rec.PublicExport()
		if _, leaked := pub["password_set"]; leaked {
			t.Fatalf("password_set leaked into PublicExport: %v", pub)
		}
		if _, leaked := pub["last_strong_auth_at"]; leaked {
			t.Fatalf("last_strong_auth_at leaked into PublicExport: %v", pub)
		}
	}

	// Mark u2 as OAuth-only (password_set=false) and verify idempotent re-run does NOT overwrite it.
	u2Reloaded, err := app.FindRecordById("users", u2.Id)
	if err != nil {
		t.Fatal(err)
	}
	u2Reloaded.Set("password_set", false)
	if err := app.Save(u2Reloaded); err != nil {
		t.Fatal(err)
	}
	if err := app.RunInTransaction(upUsersStrongAuth1792600000); err != nil {
		t.Fatalf("idempotent re-run up failed: %v", err)
	}
	u2AfterRerun, err := app.FindRecordById("users", u2.Id)
	if err != nil {
		t.Fatal(err)
	}
	if u2AfterRerun.GetBool("password_set") {
		t.Fatal("idempotent re-run clobbered OAuth-only user's password_set=false")
	}

	// Down migration removes the added fields cleanly.
	if err := app.RunInTransaction(downUsersStrongAuth1792600000); err != nil {
		t.Fatalf("down migration failed: %v", err)
	}
	usersCol, err = app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	if usersCol.Fields.GetByName("password_set") != nil {
		t.Fatal("password_set was not removed by down migration")
	}
	if usersCol.Fields.GetByName("last_strong_auth_at") != nil {
		t.Fatal("last_strong_auth_at was not removed by down migration")
	}
}

func TestUsersStrongAuthDownOnlyRemovesAddedFields(t *testing.T) {
	app := newAppBeforeStrongAuthMigration1792600000(t)

	// Simulate password_set already existing before migration.
	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	usersCol.Fields.Add(&core.BoolField{Name: "password_set", Hidden: true})
	if err := app.Save(usersCol); err != nil {
		t.Fatal(err)
	}

	if err := app.RunInTransaction(upUsersStrongAuth1792600000); err != nil {
		t.Fatalf("up: %v", err)
	}
	if err := app.RunInTransaction(downUsersStrongAuth1792600000); err != nil {
		t.Fatalf("down: %v", err)
	}

	usersCol, err = app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	if usersCol.Fields.GetByName("password_set") == nil {
		t.Fatal("pre-existing password_set was unexpectedly removed by down migration")
	}
	if usersCol.Fields.GetByName("last_strong_auth_at") != nil {
		t.Fatal("migration-added last_strong_auth_at was not removed by down migration")
	}
}
