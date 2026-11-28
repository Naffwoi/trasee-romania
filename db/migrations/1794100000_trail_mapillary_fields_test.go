package migrations

import (
	"slices"
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestTrailMapillaryFieldsMigrationUpIdempotentStoreAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1794100000_trail_mapillary_fields.go",
	})

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	for _, field := range []string{"mapillary_start", "mapillary_end", "import_batch"} {
		if trailsCol.Fields.GetByName(field) != nil {
			t.Fatalf("field %s must not exist before migration", field)
		}
	}
	if trailsCol.GetIndex("idx_trails_import_batch") != "" {
		t.Fatal("idx_trails_import_batch must not exist before migration")
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1794100000_trail_mapillary_fields.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1794100000_trail_mapillary_fields.go not registered")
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

	for _, name := range []string{"mapillary_start", "mapillary_end"} {
		jf, ok := trailsCol.Fields.GetByName(name).(*core.JSONField)
		if !ok || jf == nil {
			t.Fatalf("%s must be a JSONField, got %T", name, trailsCol.Fields.GetByName(name))
		}
		if jf.MaxSize != 4096 {
			t.Fatalf("%s MaxSize = %d, want 4096", name, jf.MaxSize)
		}
	}

	batchField, ok := trailsCol.Fields.GetByName("import_batch").(*core.TextField)
	if !ok || batchField == nil {
		t.Fatalf("import_batch must be a TextField, got %T", trailsCol.Fields.GetByName("import_batch"))
	}
	if batchField.Max != 128 {
		t.Fatalf("import_batch Max = %d, want 128", batchField.Max)
	}

	idxSQL := trailsCol.GetIndex("idx_trails_import_batch")
	if idxSQL == "" || !strings.Contains(idxSQL, "import_batch") {
		t.Fatalf("expected idx_trails_import_batch on import_batch, got %q", idxSQL)
	}

	// Store JSON + import_batch on a trail record and read back.
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find activitypub_actors: %v", err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "mpl_importer")
	actor.Set("preferred_username", "mpl_importer")
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/actors/mpl_importer")
	actor.Set("inbox", "https://local.example/actors/mpl_importer/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatalf("save actor: %v", err)
	}

	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Bucegi Mapillary Test")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("mapillary_start", map[string]any{
		"image_id":         "123456789",
		"lat":              45.4012,
		"lon":              25.5123,
		"captured_at":      "2024-06-10",
		"is_pano":          true,
		"creator_username": "hiker_ro",
	})
	trail.Set("mapillary_end", map[string]any{
		"image_id": "987654321",
		"lat":      45.4200,
		"lon":      25.5300,
	})
	trail.Set("import_batch", "mn8_batch_01")
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail with mapillary fields: %v", err)
	}

	reloaded, err := app.FindRecordById("trails", trail.Id)
	if err != nil {
		t.Fatalf("reload trail: %v", err)
	}
	var gotStart map[string]any
	if err := reloaded.UnmarshalJSONField("mapillary_start", &gotStart); err != nil {
		t.Fatalf("unmarshal mapillary_start: %v", err)
	}
	if gotStart["image_id"] != "123456789" || gotStart["creator_username"] != "hiker_ro" {
		t.Fatalf("unexpected mapillary_start: %+v", gotStart)
	}
	var gotEnd map[string]any
	if err := reloaded.UnmarshalJSONField("mapillary_end", &gotEnd); err != nil {
		t.Fatalf("unmarshal mapillary_end: %v", err)
	}
	if gotEnd["image_id"] != "987654321" {
		t.Fatalf("unexpected mapillary_end: %+v", gotEnd)
	}
	if reloaded.GetString("import_batch") != "mn8_batch_01" {
		t.Fatalf("import_batch = %q, want mn8_batch_01", reloaded.GetString("import_batch"))
	}

	// Clean down removes fields and index.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down failed: %v", err)
	}
	trailsCol, err = app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails after down: %v", err)
	}
	for _, field := range []string{"mapillary_start", "mapillary_end", "import_batch"} {
		if trailsCol.Fields.GetByName(field) != nil {
			t.Fatalf("down must remove %s", field)
		}
	}
	if trailsCol.GetIndex("idx_trails_import_batch") != "" {
		t.Fatal("down must remove idx_trails_import_batch")
	}
	if slices.ContainsFunc(trailsCol.Indexes, func(s string) bool { return strings.Contains(s, "idx_trails_import_batch") }) {
		t.Fatal("idx_trails_import_batch still present in Indexes slice")
	}

	// Idempotent down.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down #2 (idempotent) failed: %v", err)
	}
}
