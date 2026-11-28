package main

import (
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

// newRealSchemaApp builds the full schema from the migrations, skipping only
// those that configure Meilisearch.
func newRealSchemaApp(t *testing.T) *core.BaseApp {
	t.Helper()
	return realschema.NewApp(t, core.AppMigrations.Items())
}
