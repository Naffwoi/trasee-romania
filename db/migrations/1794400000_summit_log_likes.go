package migrations

import (
	"database/sql"
	"errors"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
	"github.com/pocketbase/pocketbase/tools/types"
)

func init() {
	m.Register(upSummitLogLikes1794400000, downSummitLogLikes1794400000)
}

func upSummitLogLikes1794400000(app core.App) error {
	if _, err := app.FindCollectionByNameOrId("summit_log_likes"); err == nil {
		return nil
	}

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		return err
	}
	summitLogsCol, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		return err
	}

	col := core.NewBaseCollection("summit_log_likes")
	col.ListRule = types.Pointer("")
	col.ViewRule = types.Pointer("")
	col.CreateRule = types.Pointer(`@request.auth.id != "" && user = @request.auth.id`)
	col.UpdateRule = nil
	col.DeleteRule = types.Pointer(`@request.auth.id != "" && user = @request.auth.id`)

	col.Fields.Add(
		&core.RelationField{
			Name:          "user",
			CollectionId:  usersCol.Id,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.RelationField{
			Name:          "summit_log",
			CollectionId:  summitLogsCol.Id,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.AutodateField{Name: "created", OnCreate: true},
	)

	col.AddIndex(
		"idx_summit_log_likes_unique_user_log",
		true,
		"`user`, `summit_log`",
		"",
	)
	col.AddIndex(
		"idx_summit_log_likes_summit_log",
		false,
		"`summit_log`",
		"",
	)

	return app.Save(col)
}

func downSummitLogLikes1794400000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("summit_log_likes")
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil
		}
		return err
	}
	if col == nil {
		return nil
	}
	return app.Delete(col)
}
