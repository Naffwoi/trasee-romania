package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(func(app core.App) error {
		if _, err := app.FindCollectionByNameOrId("device_sessions"); err == nil {
			return nil
		}

		usersCol, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}

		col := core.NewBaseCollection("device_sessions")
		col.ListRule = nil
		col.ViewRule = nil
		col.CreateRule = nil
		col.UpdateRule = nil
		col.DeleteRule = nil

		col.Fields.Add(
			&core.RelationField{
				Name:          "user",
				CollectionId:  usersCol.Id,
				Required:      true,
				MaxSelect:     1,
				CascadeDelete: true,
			},
			&core.TextField{
				Name:     "token_hash",
				Required: true,
				Hidden:   true,
			},
			&core.TextField{
				Name: "name",
				Max:  60,
			},
			&core.SelectField{
				Name:      "platform",
				Values:    []string{"ios", "android", "web"},
				MaxSelect: 1,
			},
			&core.DateField{Name: "last_used_at"},
			&core.DateField{Name: "revoked_at"},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)

		col.AddIndex("idx_device_sessions_token_hash", true, "`token_hash`", "")
		col.AddIndex("idx_device_sessions_user", false, "`user`", "")
		col.AddIndex("idx_device_sessions_user_revoked_at", false, "`user`, `revoked_at`", "")

		return app.Save(col)
	}, func(app core.App) error {
		col, err := app.FindCollectionByNameOrId("device_sessions")
		if err != nil || col == nil {
			return nil
		}
		return app.Delete(col)
	})
}
