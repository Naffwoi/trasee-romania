package migrations

import (
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestSosLastSeenMigrationAddsFieldBackfillsUpdatedAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1792900000_sos_last_seen.go",
	})
	col, err := app.FindCollectionByNameOrId("sos_alerts")
	if err != nil {
		t.Fatal(err)
	}
	if col.Fields.GetByName("last_seen_at") != nil {
		t.Fatal("last_seen_at must not exist before migration")
	}
	rec := core.NewRecord(col)
	rec.Set("status", "active")
	rec.Set("reason", "injury")
	rec.Set("lat", 45.4)
	rec.Set("lon", 25.5)
	if err := app.Save(rec); err != nil {
		t.Fatalf("seed: %v", err)
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1792900000_sos_last_seen.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1792900000_sos_last_seen.go not registered")
	}
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up: %v", err)
	}
	col, _ = app.FindCollectionByNameOrId("sos_alerts")
	if _, ok := col.Fields.GetByName("last_seen_at").(*core.DateField); !ok {
		t.Fatal("last_seen_at must be a DateField")
	}
	got, err := app.FindRecordById("sos_alerts", rec.Id)
	if err != nil {
		t.Fatal(err)
	}
	if got.GetDateTime("last_seen_at").IsZero() || !got.GetDateTime("last_seen_at").Time().Equal(got.GetDateTime("updated").Time()) {
		t.Fatalf("backfill: last_seen_at=%v updated=%v", got.GetDateTime("last_seen_at"), got.GetDateTime("updated"))
	}
	// Idempotent.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up again: %v", err)
	}
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down: %v", err)
	}
	col, _ = app.FindCollectionByNameOrId("sos_alerts")
	if col.Fields.GetByName("last_seen_at") != nil {
		t.Fatal("down must remove last_seen_at")
	}
}
