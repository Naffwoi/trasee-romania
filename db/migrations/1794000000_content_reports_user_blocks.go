package migrations

import (
	"database/sql"
	"errors"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
	"github.com/pocketbase/pocketbase/tools/types"
)

func init() {
	m.Register(upContentReportsAndUserBlocks1794000000, downContentReportsAndUserBlocks1794000000)
}

func upContentReportsAndUserBlocks1794000000(app core.App) error {
	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		return err
	}
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		return err
	}

	if err := createContentReportsCollection(app, usersCol.Id); err != nil {
		return err
	}
	return createUserBlocksCollection(app, usersCol.Id, actorsCol.Id)
}

func downContentReportsAndUserBlocks1794000000(app core.App) error {
	for _, name := range []string{"user_blocks", "content_reports"} {
		col, err := app.FindCollectionByNameOrId(name)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				continue
			}
			return err
		}
		if col == nil {
			continue
		}
		if err := app.Delete(col); err != nil {
			return err
		}
	}
	return nil
}

func createContentReportsCollection(app core.App, usersColID string) error {
	if _, err := app.FindCollectionByNameOrId("content_reports"); err == nil {
		return nil
	}

	col := core.NewBaseCollection("content_reports")
	col.ListRule = types.Pointer(`@request.auth.id != "" && reporter = @request.auth.id`)
	col.ViewRule = types.Pointer(`@request.auth.id != "" && reporter = @request.auth.id`)
	col.CreateRule = types.Pointer(`@request.auth.id != "" && @request.body.reporter = @request.auth.id && (@request.body.status:isset = false || @request.body.status = "open")`)
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.RelationField{
			Name:          "reporter",
			CollectionId:  usersColID,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.SelectField{
			Name:      "target_type",
			Required:  true,
			MaxSelect: 1,
			Values:    []string{"trail", "summit_log", "list", "comment"},
		},
		&core.TextField{
			Name:     "target_id",
			Required: true,
			Max:      128,
		},
		&core.SelectField{
			Name:      "reason",
			Required:  true,
			MaxSelect: 1,
			Values:    []string{"inappropriate", "dangerous_info", "privacy", "spam", "harassment"},
		},
		&core.TextField{
			Name:     "note",
			Required: false,
			Max:      500,
		},
		&core.SelectField{
			Name:      "status",
			Required:  true,
			MaxSelect: 1,
			Values:    []string{"open", "reviewed", "dismissed", "actioned"},
		},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)

	col.AddIndex(
		"idx_content_reports_unique_reporter_target",
		true,
		"`reporter`, `target_type`, `target_id`",
		"",
	)
	col.AddIndex(
		"idx_content_reports_target_status",
		false,
		"`target_type`, `target_id`, `status`",
		"",
	)
	col.AddIndex(
		"idx_content_reports_reporter_created",
		false,
		"`reporter`, `created`",
		"",
	)

	return app.Save(col)
}

func createUserBlocksCollection(app core.App, usersColID, actorsColID string) error {
	if _, err := app.FindCollectionByNameOrId("user_blocks"); err == nil {
		return nil
	}

	col := core.NewBaseCollection("user_blocks")
	col.ListRule = types.Pointer(`@request.auth.id != "" && blocker = @request.auth.id`)
	col.ViewRule = types.Pointer(`@request.auth.id != "" && blocker = @request.auth.id`)
	col.CreateRule = types.Pointer(`@request.auth.id != "" && @request.body.blocker = @request.auth.id && blocked.user != @request.auth.id`)
	col.UpdateRule = nil
	col.DeleteRule = types.Pointer(`@request.auth.id != "" && blocker = @request.auth.id`)

	col.Fields.Add(
		&core.RelationField{
			Name:          "blocker",
			CollectionId:  usersColID,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.RelationField{
			Name:          "blocked",
			CollectionId:  actorsColID,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.AutodateField{Name: "created", OnCreate: true},
	)

	col.AddIndex(
		"idx_user_blocks_unique_pair",
		true,
		"`blocker`, `blocked`",
		"",
	)
	col.AddIndex(
		"idx_user_blocks_blocker",
		false,
		"`blocker`",
		"",
	)

	return app.Save(col)
}
