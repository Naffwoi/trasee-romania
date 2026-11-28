package migrations

import (
	"testing"

	"pocketbase/internal/realschema"
	"pocketbase/util"

	"github.com/pocketbase/pocketbase/core"
)

func TestSeedViaFerrataSubcategoryMigration(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1794500000_seed_via_ferrata_subcategory.go",
	})

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1794500000_seed_via_ferrata_subcategory.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1794500000_seed_via_ferrata_subcategory.go not registered")
	}

	// Simulate an existing production database that ran earlier migrations before
	// Via Ferrata was added to SeedDefaultSubcategories.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("pre-down reset failed: %v", err)
	}
	before, err := app.FindRecordsByFilter("subcategories", "name = 'Via Ferrata'", "", 0, 0, nil)
	if err != nil {
		t.Fatalf("find subcategories before migration: %v", err)
	}
	if len(before) != 0 {
		t.Fatalf("expected 0 Via Ferrata subcategories after reset, got %d", len(before))
	}

	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #1 failed: %v", err)
	}
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #2 (idempotent) failed: %v", err)
	}

	hiking, err := app.FindFirstRecordByFilter("categories", "name = 'Hiking'", nil)
	if err != nil {
		t.Fatalf("find Hiking category: %v", err)
	}
	after, err := app.FindRecordsByFilter("subcategories", "name = 'Via Ferrata'", "", 0, 0, nil)
	if err != nil {
		t.Fatalf("find Via Ferrata subcategory after migration: %v", err)
	}
	if len(after) != 1 {
		t.Fatalf("expected 1 Via Ferrata subcategory after up, got %d", len(after))
	}
	rec := after[0]
	if rec.GetString("category") != hiking.Id {
		t.Fatalf("expected category=%s, got %s", hiking.Id, rec.GetString("category"))
	}
	if rec.GetString("short_name") != "VF" {
		t.Fatalf("expected short_name=VF, got %q", rec.GetString("short_name"))
	}
	if rec.GetString("badge_icon") != "mountain" {
		t.Fatalf("expected badge_icon=mountain, got %q", rec.GetString("badge_icon"))
	}
	translations, err := util.ParseCategoryTranslations(rec.Get("translations"))
	if err != nil {
		t.Fatalf("parse translations: %v", err)
	}
	if translations["ro"].Name != "Via Ferrata" {
		t.Fatalf("expected ro translation 'Via Ferrata', got %q", translations["ro"].Name)
	}

	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down failed: %v", err)
	}
	reverted, err := app.FindRecordsByFilter("subcategories", "name = 'Via Ferrata'", "", 0, 0, nil)
	if err != nil {
		t.Fatalf("find after down: %v", err)
	}
	if len(reverted) != 0 {
		t.Fatalf("expected 0 Via Ferrata subcategories after down, got %d", len(reverted))
	}
}
