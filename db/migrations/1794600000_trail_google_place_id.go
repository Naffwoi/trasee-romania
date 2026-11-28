package migrations

import (
	"database/sql"
	"errors"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(upTrailGooglePlaceID1794600000, downTrailGooglePlaceID1794600000)
}

func upTrailGooglePlaceID1794600000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		return err
	}
	if col.Fields.GetByName("google_place_id") == nil {
		col.Fields.Add(&core.TextField{Name: "google_place_id", Max: 256})
	}
	if col.GetIndex("idx_trails_google_place_id") == "" {
		col.AddIndex("idx_trails_google_place_id", false, "`google_place_id`", "")
	}
	return app.Save(col)
}

func downTrailGooglePlaceID1794600000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil
		}
		return err
	}
	col.RemoveIndex("idx_trails_google_place_id")
	col.Fields.RemoveByName("google_place_id")
	return app.Save(col)
}
