package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(func(app core.App) error {
		col, err := app.FindCollectionByNameOrId("trail_groups")
		if err != nil {
			return err
		}

		if col.Fields.GetByName("watch_token_hash") == nil {
			col.Fields.Add(&core.TextField{
				Name:   "watch_token_hash",
				Max:    64,
				Hidden: true,
			})
		}
		if col.Fields.GetByName("watch_created_at") == nil {
			col.Fields.Add(&core.DateField{
				Name: "watch_created_at",
			})
		}

		col.AddIndex(
			"idx_trail_groups_watch_token_hash",
			true,
			"`watch_token_hash`",
			"watch_token_hash IS NOT NULL AND watch_token_hash != ''",
		)

		return app.Save(col)
	}, func(app core.App) error {
		col, err := app.FindCollectionByNameOrId("trail_groups")
		if err != nil {
			return nil
		}

		col.RemoveIndex("idx_trail_groups_watch_token_hash")
		col.Fields.RemoveByName("watch_token_hash")
		col.Fields.RemoveByName("watch_created_at")

		return app.Save(col)
	})
}
