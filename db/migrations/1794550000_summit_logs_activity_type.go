package migrations

import (
	"database/sql"
	"errors"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(upSummitLogsActivityType1794550000, downSummitLogsActivityType1794550000)
}

func upSummitLogsActivityType1794550000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		return err
	}

	if col.Fields.GetByName("activity_type") != nil {
		return nil
	}

	col.Fields.Add(&core.SelectField{
		Name:      "activity_type",
		Values:    []string{"hike", "ski_touring", "resort_ski", "snowshoe"},
		MaxSelect: 1,
	})
	return app.Save(col)
}

func downSummitLogsActivityType1794550000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil
		}
		return err
	}
	if col == nil {
		return nil
	}

	if col.Fields.GetByName("activity_type") == nil {
		return nil
	}

	col.Fields.RemoveByName("activity_type")
	return app.Save(col)
}
