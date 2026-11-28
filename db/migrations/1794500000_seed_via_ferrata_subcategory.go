package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"

	"pocketbase/util"
)

func init() {
	m.Register(func(app core.App) error {
		return util.SeedDefaultSubcategories(app)
	}, func(app core.App) error {
		records, err := app.FindRecordsByFilter(
			"subcategories",
			"name = {:name}",
			"",
			0,
			0,
			map[string]any{"name": "Via Ferrata"},
		)
		if err != nil {
			return err
		}
		for _, rec := range records {
			if err := app.Delete(rec); err != nil {
				return err
			}
		}
		return nil
	})
}
