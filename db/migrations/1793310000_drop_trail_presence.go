package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(func(app core.App) error {
		col, err := app.FindCollectionByNameOrId("trail_presence")
		if err != nil {
			return nil
		}
		return app.Delete(col)
	}, func(app core.App) error {
		if _, err := app.FindCollectionByNameOrId("trail_presence"); err == nil {
			return nil
		}

		col := core.NewBaseCollection("trail_presence")
		col.ListRule = nil
		col.ViewRule = nil
		col.CreateRule = nil
		col.UpdateRule = nil
		col.DeleteRule = nil

		col.Fields.Add(
			&core.TextField{Name: "device_hash", Required: true, Hidden: true},
			&core.TextField{Name: "trail_id"},
			&core.NumberField{Name: "lat"},
			&core.NumberField{Name: "lon"},
			&core.NumberField{Name: "ele"},
			&core.BoolField{Name: "in_navigation"},
			&core.DateField{Name: "last_seen"},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)

		col.AddIndex("idx_trail_presence_device_hash", true, "`device_hash`", "")
		col.AddIndex("idx_trail_presence_last_seen", false, "`last_seen`", "")
		col.AddIndex("idx_trail_presence_trail_last_seen", false, "`trail_id`, `last_seen`", "")

		return app.Save(col)
	})
}
