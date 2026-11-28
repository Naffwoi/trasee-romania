package migrations

import (
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestDropTrailPresenceMigrationUpIdempotentAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1793310000_drop_trail_presence.go",
	})

	if _, err := app.FindCollectionByNameOrId("trail_presence"); err != nil {
		t.Fatalf("trail_presence must exist before migration: %v", err)
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1793310000_drop_trail_presence.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1793310000_drop_trail_presence.go not registered")
	}

	// Up drops collection.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up: %v", err)
	}
	if _, err := app.FindCollectionByNameOrId("trail_presence"); err == nil {
		t.Fatal("trail_presence must be dropped after up")
	}

	// Idempotent up.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up again: %v", err)
	}

	// Down recreates trail_presence with original locked rules and fields.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down: %v", err)
	}
	col, err := app.FindCollectionByNameOrId("trail_presence")
	if err != nil {
		t.Fatalf("trail_presence must be recreated by down: %v", err)
	}
	if col.ListRule != nil || col.ViewRule != nil || col.CreateRule != nil || col.UpdateRule != nil || col.DeleteRule != nil {
		t.Fatal("recreated trail_presence must keep all API rules nil")
	}
	dh, ok := col.Fields.GetByName("device_hash").(*core.TextField)
	if !ok || dh == nil || !dh.Required || !dh.Hidden {
		t.Fatal("recreated trail_presence.device_hash must be required & hidden TextField")
	}
	for _, name := range []string{"trail_id", "lat", "lon", "ele", "in_navigation", "last_seen"} {
		if col.Fields.GetByName(name) == nil {
			t.Fatalf("recreated trail_presence missing field %q", name)
		}
	}
}
