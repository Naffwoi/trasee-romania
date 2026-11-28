package migrations

import (
	"slices"
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestTrailGooglePlaceIDMigrationUpIdempotentStoreAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1794600000_trail_google_place_id.go",
	})

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	if trailsCol.Fields.GetByName("google_place_id") != nil {
		t.Fatal("google_place_id must not exist before migration")
	}
	if trailsCol.GetIndex("idx_trails_google_place_id") != "" {
		t.Fatal("idx_trails_google_place_id must not exist before migration")
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1794600000_trail_google_place_id.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1794600000_trail_google_place_id.go not registered")
	}

	// Up + idempotent re-run.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #1 failed: %v", err)
	}
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #2 (idempotent) failed: %v", err)
	}

	trailsCol, err = app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails after up: %v", err)
	}

	placeField, ok := trailsCol.Fields.GetByName("google_place_id").(*core.TextField)
	if !ok || placeField == nil {
		t.Fatalf("google_place_id must be a TextField, got %T", trailsCol.Fields.GetByName("google_place_id"))
	}
	if placeField.Max != 256 {
		t.Fatalf("google_place_id Max = %d, want 256", placeField.Max)
	}

	idxSQL := trailsCol.GetIndex("idx_trails_google_place_id")
	if idxSQL == "" || !strings.Contains(idxSQL, "google_place_id") {
		t.Fatalf("expected idx_trails_google_place_id on google_place_id, got %q", idxSQL)
	}

	// Store google_place_id on a trail record and read back.
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find activitypub_actors: %v", err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "gplace_importer")
	actor.Set("preferred_username", "gplace_importer")
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/actors/gplace_importer")
	actor.Set("inbox", "https://local.example/actors/gplace_importer/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatalf("save actor: %v", err)
	}

	const wantPlaceID = "ChIJN1t_tDeuEmsRUsoyG83frY4"
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Via Ferrata Casa Zmeului")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("google_place_id", wantPlaceID)
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail with google_place_id: %v", err)
	}

	reloaded, err := app.FindRecordById("trails", trail.Id)
	if err != nil {
		t.Fatalf("reload trail: %v", err)
	}
	if reloaded.GetString("google_place_id") != wantPlaceID {
		t.Fatalf("google_place_id = %q, want %q", reloaded.GetString("google_place_id"), wantPlaceID)
	}

	// Clean down removes field and index.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down failed: %v", err)
	}
	trailsCol, err = app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails after down: %v", err)
	}
	if trailsCol.Fields.GetByName("google_place_id") != nil {
		t.Fatal("down must remove google_place_id")
	}
	if trailsCol.GetIndex("idx_trails_google_place_id") != "" {
		t.Fatal("down must remove idx_trails_google_place_id")
	}
	if slices.ContainsFunc(trailsCol.Indexes, func(s string) bool { return strings.Contains(s, "idx_trails_google_place_id") }) {
		t.Fatal("idx_trails_google_place_id still present in Indexes slice")
	}

	// Idempotent down.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down #2 (idempotent) failed: %v", err)
	}
}
