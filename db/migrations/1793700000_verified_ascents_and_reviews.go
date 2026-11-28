package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
	"github.com/pocketbase/pocketbase/tools/types"
)

func init() {
	m.Register(func(app core.App) error {
		commentsCol, err := app.FindCollectionByNameOrId("comments")
		if err != nil {
			return err
		}
		commentsChanged := false
		if commentsCol.Fields.GetByName("gps_verified") == nil {
			commentsCol.Fields.Add(&core.BoolField{Name: "gps_verified"})
			commentsChanged = true
		}
		if commentsCol.Fields.GetByName("coverage_ratio") == nil {
			commentsCol.Fields.Add(&core.NumberField{
				Name: "coverage_ratio",
				Min:  types.Pointer(0.0),
				Max:  types.Pointer(1.0),
			})
			commentsChanged = true
		}
		if commentsCol.Fields.GetByName("verified_summit_log_id") == nil {
			commentsCol.Fields.Add(&core.TextField{
				Name: "verified_summit_log_id",
				Max:  64,
			})
			commentsChanged = true
		}
		if commentsChanged {
			if err := app.Save(commentsCol); err != nil {
				return err
			}
		}

		logsCol, err := app.FindCollectionByNameOrId("summit_logs")
		if err != nil {
			return err
		}
		logsChanged := false
		if logsCol.Fields.GetByName("gps_verified") == nil {
			logsCol.Fields.Add(&core.BoolField{Name: "gps_verified"})
			logsChanged = true
		}
		if logsCol.Fields.GetByName("coverage_ratio") == nil {
			logsCol.Fields.Add(&core.NumberField{
				Name: "coverage_ratio",
				Min:  types.Pointer(0.0),
				Max:  types.Pointer(1.0),
			})
			logsChanged = true
		}
		if logsCol.GetIndex("idx_summit_logs_trail_author_created") == "" {
			logsCol.AddIndex("idx_summit_logs_trail_author_created", false, "`trail`, `author`, `created`", "")
			logsChanged = true
		}
		if logsChanged {
			return app.Save(logsCol)
		}
		return nil
	}, func(app core.App) error {
		if commentsCol, err := app.FindCollectionByNameOrId("comments"); err == nil && commentsCol != nil {
			commentsCol.Fields.RemoveByName("gps_verified")
			commentsCol.Fields.RemoveByName("coverage_ratio")
			commentsCol.Fields.RemoveByName("verified_summit_log_id")
			if err := app.Save(commentsCol); err != nil {
				return err
			}
		}

		if logsCol, err := app.FindCollectionByNameOrId("summit_logs"); err == nil && logsCol != nil {
			logsCol.RemoveIndex("idx_summit_logs_trail_author_created")
			logsCol.Fields.RemoveByName("gps_verified")
			logsCol.Fields.RemoveByName("coverage_ratio")
			if err := app.Save(logsCol); err != nil {
				return err
			}
		}

		return nil
	})
}
