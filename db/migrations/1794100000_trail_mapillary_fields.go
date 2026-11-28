package migrations

import (
	"database/sql"
	"errors"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(upTrailMapillaryFields1794100000, downTrailMapillaryFields1794100000)
}

func upTrailMapillaryFields1794100000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		return err
	}
	if col.Fields.GetByName("mapillary_start") == nil {
		col.Fields.Add(&core.JSONField{Name: "mapillary_start", MaxSize: 4096})
	}
	if col.Fields.GetByName("mapillary_end") == nil {
		col.Fields.Add(&core.JSONField{Name: "mapillary_end", MaxSize: 4096})
	}
	if col.Fields.GetByName("import_batch") == nil {
		col.Fields.Add(&core.TextField{Name: "import_batch", Max: 128})
	}
	if col.GetIndex("idx_trails_import_batch") == "" {
		col.AddIndex("idx_trails_import_batch", false, "`import_batch`", "")
	}
	return app.Save(col)
}

func downTrailMapillaryFields1794100000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil
		}
		return err
	}
	col.RemoveIndex("idx_trails_import_batch")
	col.Fields.RemoveByName("mapillary_start")
	col.Fields.RemoveByName("mapillary_end")
	col.Fields.RemoveByName("import_batch")
	return app.Save(col)
}
