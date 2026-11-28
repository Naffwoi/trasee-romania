package realschema

import (
	"fmt"
	"slices"
	"sort"
	"testing"

	"github.com/pocketbase/pocketbase/core"
)

// DefaultOrigin is used when Options.Origin is not set.
const DefaultOrigin = "https://example.com"

// Options customizes NewApp. All fields are optional.
type Options struct {
	// Origin sets the ORIGIN environment variable for the test (defaults to DefaultOrigin).
	Origin string
	// StopBefore, if non-empty, stops applying migrations once File >= StopBefore.
	StopBefore string
}

// IsSkipped reports whether a migration is skipped because it only configures
// external Meilisearch indexes.
func IsSkipped(file string) bool {
	switch file {
	case "1742167033_init_meilisearch.go",
		"1744651602_add_polyline.go",
		"1749831369_update_sortable_attributes.go":
		return true
	}
	return false
}

// Sorted returns a cloned slice of migrations sorted by File name.
func Sorted(migrations []*core.Migration) []*core.Migration {
	sorted := slices.Clone(migrations)
	sort.Slice(sorted, func(i, j int) bool {
		return sorted[i].File < sorted[j].File
	})
	return sorted
}

// ApplyOrdered runs the given migrations in the exact order provided, inside
// transactions on app, skipping external Meilisearch-only migrations and
// stopping before stopBefore when non-empty.
func ApplyOrdered(app core.App, migrations []*core.Migration, stopBefore string) error {
	for _, migration := range migrations {
		if stopBefore != "" && migration.File >= stopBefore {
			break
		}
		if IsSkipped(migration.File) {
			continue
		}
		if err := app.RunInTransaction(migration.Up); err != nil {
			return fmt.Errorf("apply %s: %w", migration.File, err)
		}
	}
	return nil
}

// Apply sorts migrations by File name and runs them via ApplyOrdered.
func Apply(app core.App, migrations []*core.Migration, stopBefore string) error {
	return ApplyOrdered(app, Sorted(migrations), stopBefore)
}

// NewApp bootstraps a temporary PocketBase app and applies migrations via Apply.
func NewApp(t testing.TB, migrations []*core.Migration, opts ...Options) *core.BaseApp {
	t.Helper()
	var opt Options
	if len(opts) > 0 {
		opt = opts[0]
	}
	origin := opt.Origin
	if origin == "" {
		origin = DefaultOrigin
	}
	t.Setenv("ORIGIN", origin)

	app := core.NewBaseApp(core.BaseAppConfig{DataDir: t.TempDir()})
	app.Settings().Logs.MaxDays = 0
	if err := app.Bootstrap(); err != nil {
		t.Fatalf("bootstrap test app: %v", err)
	}
	t.Cleanup(func() {
		if err := app.ResetBootstrapState(); err != nil {
			t.Error(err)
		}
	})

	if err := Apply(app, migrations, opt.StopBefore); err != nil {
		t.Fatal(err)
	}
	return app
}
