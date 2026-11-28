package permissions_test

import (
	"testing"

	"pocketbase/internal/realschema"
	_ "pocketbase/migrations"

	"github.com/pocketbase/pocketbase/core"
)

// newRulesTestApp builds the current schema in a temporary database.
// Only migrations that exclusively configure external Meilisearch indexes are
// excluded; all schema and data migrations are applied.
func newRulesTestApp(t *testing.T) *core.BaseApp {
	t.Helper()
	return realschema.NewApp(t, core.AppMigrations.Items())
}

func saveRulesTestRecord(t *testing.T, app core.App, collection string, data map[string]any) *core.Record {
	t.Helper()
	col, err := app.FindCollectionByNameOrId(collection)
	if err != nil {
		t.Fatal(err)
	}
	record := core.NewRecord(col)
	record.Load(data)
	if err := app.Save(record); err != nil {
		t.Fatalf("save %s: %v", collection, err)
	}
	return record
}
