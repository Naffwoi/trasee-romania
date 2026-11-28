package migrations

import (
	"database/sql"
	"errors"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
	"github.com/pocketbase/pocketbase/tools/types"
)

const trailViewPhotoMaxBytes int64 = 5242880 // 5 MB

func init() {
	m.Register(upTrailHighlightsAndTrailView1793800000, downTrailHighlightsAndTrailView1793800000)
}

func upTrailHighlightsAndTrailView1793800000(app core.App) error {
	if err := createTrailHighlightsCollection(app); err != nil {
		return err
	}
	if err := createTrailHighlightTipsCollection(app); err != nil {
		return err
	}
	if err := createTrailHighlightVotesCollection(app); err != nil {
		return err
	}
	return createTrailViewPhotosCollection(app)
}

func downTrailHighlightsAndTrailView1793800000(app core.App) error {
	names := []string{
		"trail_view_photos",
		"trail_highlight_votes",
		"trail_highlight_tips",
		"trail_highlights",
	}
	for _, name := range names {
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

func createTrailHighlightsCollection(app core.App) error {
	if _, err := app.FindCollectionByNameOrId("trail_highlights"); err == nil {
		return nil
	}

	col := core.NewBaseCollection("trail_highlights")
	col.ListRule = nil
	col.ViewRule = nil
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.TextField{Name: "trail_id", Required: true, Max: 128},
		&core.SelectField{
			Name:      "kind",
			MaxSelect: 1,
			Values:    []string{"point", "segment"},
		},
		&core.SelectField{
			Name:      "category",
			MaxSelect: 1,
			Values: []string{
				"summit",
				"viewpoint",
				"spring",
				"shelter",
				"scrambling",
				"exposed_ridge",
				"photo_spot",
				"hazard",
			},
		},
		&core.TextField{Name: "title", Max: 100},
		&core.TextField{Name: "description", Max: 400},
		&core.NumberField{Name: "lat"},
		&core.NumberField{Name: "lon"},
		&core.NumberField{Name: "ele"},
		&core.NumberField{Name: "along_track_start_m"},
		&core.NumberField{Name: "along_track_end_m"},
		&core.TextField{Name: "author", Max: 128},
		&core.TextField{Name: "device_hash", Hidden: true, Max: 128},
		&core.NumberField{Name: "upvotes", Min: types.Pointer(0.0), OnlyInt: true},
		&core.BoolField{Name: "gps_verified"},
		&core.BoolField{Name: "private_land_warning"},
		&core.NumberField{Name: "report_count", Min: types.Pointer(0.0), OnlyInt: true},
		&core.BoolField{Name: "hidden"},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)

	col.AddIndex("idx_trail_highlights_trail_hidden", false, "`trail_id`, `hidden`", "")
	col.AddIndex("idx_trail_highlights_trail_id", false, "`trail_id`", "")

	return app.Save(col)
}

func createTrailHighlightTipsCollection(app core.App) error {
	if _, err := app.FindCollectionByNameOrId("trail_highlight_tips"); err == nil {
		return nil
	}

	col := core.NewBaseCollection("trail_highlight_tips")
	col.ListRule = nil
	col.ViewRule = nil
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.TextField{Name: "highlight_id", Required: true, Max: 128},
		&core.TextField{Name: "author", Max: 128},
		&core.TextField{Name: "device_hash", Hidden: true, Max: 128},
		&core.TextField{Name: "tip", Required: true, Max: 280},
		&core.SelectField{
			Name:      "season_tag",
			MaxSelect: 1,
			Values:    []string{"spring", "summer", "autumn", "winter", "all"},
		},
		&core.NumberField{Name: "upvotes", Min: types.Pointer(0.0), OnlyInt: true},
		&core.NumberField{Name: "report_count", Min: types.Pointer(0.0), OnlyInt: true},
		&core.BoolField{Name: "hidden"},
		&core.BoolField{Name: "gps_verified"},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)

	col.AddIndex("idx_trail_highlight_tips_highlight_id", false, "`highlight_id`", "")
	col.AddIndex("idx_trail_highlight_tips_highlight_hidden", false, "`highlight_id`, `hidden`", "")

	return app.Save(col)
}

func createTrailHighlightVotesCollection(app core.App) error {
	if _, err := app.FindCollectionByNameOrId("trail_highlight_votes"); err == nil {
		return nil
	}

	col := core.NewBaseCollection("trail_highlight_votes")
	col.ListRule = nil
	col.ViewRule = nil
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.SelectField{
			Name:      "target_type",
			Required:  true,
			MaxSelect: 1,
			Values:    []string{"highlight", "tip", "photo"},
		},
		&core.TextField{Name: "target_id", Required: true, Max: 128},
		&core.TextField{Name: "actor_key", Required: true, Hidden: true, Max: 128},
		&core.SelectField{
			Name:      "vote",
			Required:  true,
			MaxSelect: 1,
			Values:    []string{"up", "report"},
		},
		&core.TextField{Name: "reason", Max: 120},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)

	col.AddIndex("idx_trail_highlight_votes_unique", true, "`target_type`, `target_id`, `actor_key`", "")
	col.AddIndex("idx_trail_highlight_votes_target", false, "`target_type`, `target_id`", "")

	return app.Save(col)
}

func createTrailViewPhotosCollection(app core.App) error {
	if _, err := app.FindCollectionByNameOrId("trail_view_photos"); err == nil {
		return nil
	}

	col := core.NewBaseCollection("trail_view_photos")
	col.ListRule = nil
	col.ViewRule = nil
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.TextField{Name: "trail_id", Required: true, Max: 128},
		&core.TextField{Name: "highlight_id", Max: 128},
		&core.FileField{
			Name:      "photo",
			MaxSelect: 1,
			MaxSize:   trailViewPhotoMaxBytes,
			MimeTypes: []string{"image/jpeg", "image/png", "image/webp"},
			Thumbs:    []string{"300x300", "600x0"},
			Protected: false,
		},
		&core.TextField{Name: "caption", Max: 160},
		&core.NumberField{Name: "lat"},
		&core.NumberField{Name: "lon"},
		&core.NumberField{Name: "ele"},
		&core.NumberField{Name: "along_track_m"},
		&core.NumberField{
			Name:     "captured_month",
			Required: true,
			Min:      types.Pointer(1.0),
			Max:      types.Pointer(12.0),
			OnlyInt:  true,
		},
		&core.BoolField{Name: "gps_verified"},
		&core.NumberField{Name: "upvotes", Min: types.Pointer(0.0), OnlyInt: true},
		&core.NumberField{Name: "report_count", Min: types.Pointer(0.0), OnlyInt: true},
		&core.BoolField{Name: "hidden"},
		&core.TextField{Name: "author", Max: 128},
		&core.TextField{Name: "device_hash", Hidden: true, Max: 128},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)

	col.AddIndex("idx_trail_view_photos_trail_month_hidden", false, "`trail_id`, `captured_month`, `hidden`", "")
	col.AddIndex("idx_trail_view_photos_trail_hidden", false, "`trail_id`, `hidden`", "")
	col.AddIndex("idx_trail_view_photos_highlight_id", false, "`highlight_id`", "")

	return app.Save(col)
}
