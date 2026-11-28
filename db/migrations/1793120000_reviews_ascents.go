package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
	"github.com/pocketbase/pocketbase/tools/types"
)

var reviewConditionValues = []string{
	"marcaj_bun",
	"marcaj_sters",
	"noroi",
	"gheata",
	"zapada",
	"copac_cazut",
	"izvorul_curge",
	"aglomerat",
	"liniste",
}

func init() {
	m.Register(func(app core.App) error {
		commentsCol, err := app.FindCollectionByNameOrId("comments")
		if err != nil {
			return err
		}
		if commentsCol.Fields.GetByName("rating") == nil {
			commentsCol.Fields.Add(&core.NumberField{
				Name:    "rating",
				Min:     types.Pointer(1.0),
				Max:     types.Pointer(5.0),
				OnlyInt: true,
			})
		}
		if commentsCol.Fields.GetByName("conditions") == nil {
			commentsCol.Fields.Add(&core.SelectField{
				Name:      "conditions",
				MaxSelect: 9,
				Values:    reviewConditionValues,
			})
		}
		commentsCol.AddIndex("idx_comments_trail_created", false, "`trail`, `created`", "")
		if err := app.Save(commentsCol); err != nil {
			return err
		}

		logsCol, err := app.FindCollectionByNameOrId("summit_logs")
		if err != nil {
			return err
		}
		if logsCol.Fields.GetByName("ascent_seconds") == nil {
			logsCol.Fields.Add(&core.NumberField{Name: "ascent_seconds"})
		}
		if logsCol.Fields.GetByName("ascent_verified") == nil {
			logsCol.Fields.Add(&core.BoolField{Name: "ascent_verified"})
		}
		logsCol.AddIndex("idx_summit_logs_trail_verified_seconds", false, "`trail`, `ascent_verified`, `ascent_seconds`", "")
		if err := app.Save(logsCol); err != nil {
			return err
		}

		trailsCol, err := app.FindCollectionByNameOrId("trails")
		if err != nil {
			return err
		}
		if trailsCol.Fields.GetByName("rating_avg") == nil {
			trailsCol.Fields.Add(&core.NumberField{Name: "rating_avg"})
		}
		if trailsCol.Fields.GetByName("rating_count") == nil {
			trailsCol.Fields.Add(&core.NumberField{Name: "rating_count"})
		}
		if trailsCol.Fields.GetByName("ascent_count") == nil {
			trailsCol.Fields.Add(&core.NumberField{Name: "ascent_count"})
		}
		return app.Save(trailsCol)
	}, func(app core.App) error {
		if commentsCol, err := app.FindCollectionByNameOrId("comments"); err == nil && commentsCol != nil {
			commentsCol.RemoveIndex("idx_comments_trail_created")
			commentsCol.Fields.RemoveByName("rating")
			commentsCol.Fields.RemoveByName("conditions")
			if err := app.Save(commentsCol); err != nil {
				return err
			}
		}

		if logsCol, err := app.FindCollectionByNameOrId("summit_logs"); err == nil && logsCol != nil {
			logsCol.RemoveIndex("idx_summit_logs_trail_verified_seconds")
			logsCol.Fields.RemoveByName("ascent_seconds")
			logsCol.Fields.RemoveByName("ascent_verified")
			if err := app.Save(logsCol); err != nil {
				return err
			}
		}

		if trailsCol, err := app.FindCollectionByNameOrId("trails"); err == nil && trailsCol != nil {
			trailsCol.Fields.RemoveByName("rating_avg")
			trailsCol.Fields.RemoveByName("rating_count")
			trailsCol.Fields.RemoveByName("ascent_count")
			if err := app.Save(trailsCol); err != nil {
				return err
			}
		}

		return nil
	})
}
