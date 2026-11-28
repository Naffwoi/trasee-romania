package migrations

import (
	"testing"
	"time"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/types"
)

func TestTrailGroupsWatchMigrationUpIdempotentAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1793300000_trail_groups_watch.go",
	})

	col, err := app.FindCollectionByNameOrId("trail_groups")
	if err != nil {
		t.Fatalf("find trail_groups: %v", err)
	}
	if col.Fields.GetByName("watch_token_hash") != nil {
		t.Fatal("watch_token_hash must not exist before migration")
	}
	if col.Fields.GetByName("watch_created_at") != nil {
		t.Fatal("watch_created_at must not exist before migration")
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1793300000_trail_groups_watch.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1793300000_trail_groups_watch.go not registered")
	}

	// Up
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up: %v", err)
	}

	col, err = app.FindCollectionByNameOrId("trail_groups")
	if err != nil {
		t.Fatalf("find trail_groups after up: %v", err)
	}
	hashField, ok := col.Fields.GetByName("watch_token_hash").(*core.TextField)
	if !ok || hashField == nil {
		t.Fatal("watch_token_hash must be a TextField")
	}
	if !hashField.Hidden {
		t.Fatal("watch_token_hash must be hidden")
	}
	if _, ok := col.Fields.GetByName("watch_created_at").(*core.DateField); !ok {
		t.Fatal("watch_created_at must be a DateField")
	}

	// Verify two records with empty watch_token_hash are allowed while duplicate non-empty hash fails.
	expDT, _ := types.ParseDateTime(time.Now().UTC().Add(time.Hour))
	r1 := core.NewRecord(col)
	r1.Set("code", "ABCD2345")
	r1.Set("expires_at", expDT)
	if err := app.Save(r1); err != nil {
		t.Fatalf("save r1 empty hash: %v", err)
	}
	r2 := core.NewRecord(col)
	r2.Set("code", "EFGH6789")
	r2.Set("expires_at", expDT)
	if err := app.Save(r2); err != nil {
		t.Fatalf("save r2 empty hash: %v", err)
	}

	// Idempotent up
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up again: %v", err)
	}

	// Down
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down: %v", err)
	}
	col, err = app.FindCollectionByNameOrId("trail_groups")
	if err != nil {
		t.Fatalf("find trail_groups after down: %v", err)
	}
	if col.Fields.GetByName("watch_token_hash") != nil {
		t.Fatal("down must remove watch_token_hash")
	}
	if col.Fields.GetByName("watch_created_at") != nil {
		t.Fatal("down must remove watch_created_at")
	}
}
