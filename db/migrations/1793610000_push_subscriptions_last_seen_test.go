package migrations

import (
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

const pushSubscriptionsLastSeenMigration = "1793610000_push_subscriptions_last_seen.go"

func TestPushSubscriptionsLastSeenMigrationAddsFieldBackfillsAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: pushSubscriptionsLastSeenMigration,
	})
	col, err := app.FindCollectionByNameOrId("push_subscriptions")
	if err != nil {
		t.Fatal(err)
	}
	if col.Fields.GetByName("last_seen") != nil {
		t.Fatal("last_seen must not exist before migration")
	}
	rec := core.NewRecord(col)
	rec.Set("device_hash", "dev-legacy")
	rec.Set("endpoint", "https://fcm.googleapis.com/fcm/send/legacy")
	rec.Set("p256dh", "k")
	rec.Set("auth", "a")
	if err := app.Save(rec); err != nil {
		t.Fatalf("seed: %v", err)
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == pushSubscriptionsLastSeenMigration {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatalf("migration %s not registered", pushSubscriptionsLastSeenMigration)
	}
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up: %v", err)
	}
	col, _ = app.FindCollectionByNameOrId("push_subscriptions")
	if _, ok := col.Fields.GetByName("last_seen").(*core.DateField); !ok {
		t.Fatal("last_seen must be a DateField")
	}
	if idx := col.GetIndex("idx_push_subscriptions_last_seen"); idx == "" {
		t.Fatal("expected idx_push_subscriptions_last_seen index")
	}
	got, err := app.FindRecordById("push_subscriptions", rec.Id)
	if err != nil {
		t.Fatal(err)
	}
	if got.GetDateTime("last_seen").IsZero() || !got.GetDateTime("last_seen").Time().Equal(got.GetDateTime("updated").Time()) {
		t.Fatalf("backfill: last_seen=%v updated=%v", got.GetDateTime("last_seen"), got.GetDateTime("updated"))
	}
	// Idempotent.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up again: %v", err)
	}
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down: %v", err)
	}
	col, _ = app.FindCollectionByNameOrId("push_subscriptions")
	if col.Fields.GetByName("last_seen") != nil {
		t.Fatal("down must remove last_seen")
	}
	if idx := col.GetIndex("idx_push_subscriptions_last_seen"); idx != "" {
		t.Fatal("down must remove idx_push_subscriptions_last_seen")
	}
}
