package migrations

import (
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestSosTombstonesMigrationSchemaRulesAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1792800000_sos_tombstones.go",
	})
	if _, err := app.FindCollectionByNameOrId("sos_tombstones"); err == nil {
		t.Fatal("sos_tombstones must not exist before migration")
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1792800000_sos_tombstones.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1792800000_sos_tombstones.go not registered")
	}
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up: %v", err)
	}
	col, err := app.FindCollectionByNameOrId("sos_tombstones")
	if err != nil {
		t.Fatalf("find: %v", err)
	}
	if col.ListRule != nil || col.ViewRule != nil || col.CreateRule != nil || col.UpdateRule != nil || col.DeleteRule != nil {
		t.Fatal("all rules must be nil (superuser only)")
	}
	for _, f := range []string{"client_sos_id", "claim_hash", "resolved_at"} {
		if col.Fields.GetByName(f) == nil {
			t.Fatalf("missing field %s", f)
		}
	}
	if h, ok := col.Fields.GetByName("claim_hash").(*core.TextField); !ok || !h.Hidden {
		t.Fatal("claim_hash must be hidden")
	}
	found := false
	for _, ix := range col.Indexes {
		if len(ix) > 0 && containsAll(ix, "UNIQUE", "idx_sos_tombstones_client_sos_id") {
			found = true
		}
	}
	if !found {
		t.Fatalf("expected unique index on client_sos_id, got %v", col.Indexes)
	}

	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down: %v", err)
	}
	if _, err := app.FindCollectionByNameOrId("sos_tombstones"); err == nil {
		t.Fatal("collection must be removed by down")
	}
}

func containsAll(s string, parts ...string) bool {
	for _, p := range parts {
		found := false
		for i := 0; i+len(p) <= len(s); i++ {
			if s[i:i+len(p)] == p {
				found = true
				break
			}
		}
		if !found {
			return false
		}
	}
	return true
}
