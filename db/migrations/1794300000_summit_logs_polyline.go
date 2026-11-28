package migrations

import (
	"database/sql"
	"errors"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

const summitLogPolylineMaxLen1794300000 = 100000

func init() {
	m.Register(upSummitLogsPolyline1794300000, downSummitLogsPolyline1794300000)
}

func upSummitLogsPolyline1794300000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		return err
	}

	changed := false
	if col.Fields.GetByName("polyline") == nil {
		col.Fields.Add(&core.TextField{
			Name: "polyline",
			Max:  summitLogPolylineMaxLen1794300000,
		})
		changed = true
	}
	if col.Fields.GetByName("show_start") == nil {
		col.Fields.Add(&core.BoolField{
			Name: "show_start",
		})
		changed = true
	}
	if !changed {
		return nil
	}
	return app.Save(col)
}

func downSummitLogsPolyline1794300000(app core.App) error {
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

	changed := false
	if col.Fields.GetByName("polyline") != nil {
		col.Fields.RemoveByName("polyline")
		changed = true
	}
	if col.Fields.GetByName("show_start") != nil {
		col.Fields.RemoveByName("show_start")
		changed = true
	}
	if !changed {
		return nil
	}
	return app.Save(col)
}
