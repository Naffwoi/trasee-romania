package routes

import (
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/live"
)

func TestHydrateLiveMemoryStorePropagatesSQLiteErrorsAndRetries(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	store := live.NewLiveMemoryStore()

	// Seed an active SOS alert so we can confirm successful retry hydrates it.
	sosCol, err := app.FindCollectionByNameOrId("sos_alerts")
	if err != nil {
		t.Fatalf("find sos_alerts: %v", err)
	}
	sosRec := core.NewRecord(sosCol)
	sosRec.Set("status", "active")
	sosRec.Set("device_hash", "dev-hydrate-1")
	sosRec.Set("lat", 45.41)
	sosRec.Set("lon", 25.54)
	sosRec.Set("reason", "injured")
	sosRec.Set("expires_at", time.Now().UTC().Add(2*time.Hour))
	if err := app.Save(sosRec); err != nil {
		t.Fatalf("save sos alert: %v", err)
	}

	// Simulate a SQLite query failure on an existing collection by temporarily
	// renaming the underlying table while collection metadata still exists.
	if _, err := app.DB().NewQuery("ALTER TABLE trail_reports RENAME TO trail_reports_hidden_test").Execute(); err != nil {
		t.Fatalf("rename trail_reports: %v", err)
	}

	if err := HydrateLiveMemoryStore(app, store); err == nil {
		t.Fatal("expected HydrateLiveMemoryStore to return an error when trail_reports query fails, got nil")
	}

	// Restore table: store must NOT have been marked permanently hydrated, so retry succeeds!
	if _, err := app.DB().NewQuery("ALTER TABLE trail_reports_hidden_test RENAME TO trail_reports").Execute(); err != nil {
		t.Fatalf("restore trail_reports: %v", err)
	}
	if err := HydrateLiveMemoryStore(app, store); err != nil {
		t.Fatalf("expected HydrateLiveMemoryStore retry to succeed after table restore, got %v", err)
	}
	alerts, _ := store.QueryActiveSos("", 45.41, 25.54, true, "dev-hydrate-1", time.Now().UTC())
	if len(alerts) != 1 || alerts[0].ID != sosRec.Id {
		t.Fatalf("expected hydrated store to contain SOS %s, got %+v", sosRec.Id, alerts)
	}
}
