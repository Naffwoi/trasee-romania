package migrations

import (
	"database/sql"
	"errors"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
	"github.com/pocketbase/pocketbase/tools/types"
)

const trailStartPhotoMaxBytes int64 = 5242880 // 5 MB

func init() {
	m.Register(upTrailStartPhotos1794200000, downTrailStartPhotos1794200000)
}

func upTrailStartPhotos1794200000(app core.App) error {
	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		return err
	}
	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		return err
	}

	photosCol, err := createTrailStartPhotosCollection(app, trailsCol.Id, usersCol.Id)
	if err != nil {
		return err
	}
	return createTrailStartPhotoReportsCollection(app, photosCol.Id, usersCol.Id)
}

func downTrailStartPhotos1794200000(app core.App) error {
	for _, name := range []string{"trail_start_photo_reports", "trail_start_photos"} {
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

func createTrailStartPhotosCollection(app core.App, trailsColID, usersColID string) (*core.Collection, error) {
	if existing, err := app.FindCollectionByNameOrId("trail_start_photos"); err == nil && existing != nil {
		return existing, nil
	}

	col := core.NewBaseCollection("trail_start_photos")
	col.ListRule = types.Pointer(`status = "visible"`)
	col.ViewRule = types.Pointer(`status = "visible"`)
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.RelationField{
			Name:          "trail",
			CollectionId:  trailsColID,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.RelationField{
			Name:          "author",
			CollectionId:  usersColID,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.FileField{
			Name:      "photo",
			Required:  true,
			MaxSelect: 1,
			MaxSize:   trailStartPhotoMaxBytes,
			MimeTypes: []string{"image/jpeg", "image/png", "image/webp"},
			Thumbs:    []string{"300x300", "600x0"},
		},
		&core.SelectField{
			Name:      "status",
			Required:  true,
			MaxSelect: 1,
			Values:    []string{"visible", "hidden"},
		},
		&core.NumberField{
			Name:    "report_count",
			Min:     types.Pointer(0.0),
			OnlyInt: true,
		},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)

	col.AddIndex(
		"idx_trail_start_photos_unique_trail_author",
		true,
		"`trail`, `author`",
		"",
	)
	col.AddIndex(
		"idx_trail_start_photos_trail_status_created",
		false,
		"`trail`, `status`, `created`",
		"",
	)

	if err := app.Save(col); err != nil {
		return nil, err
	}
	return col, nil
}

func createTrailStartPhotoReportsCollection(app core.App, photosColID, usersColID string) error {
	if _, err := app.FindCollectionByNameOrId("trail_start_photo_reports"); err == nil {
		return nil
	}

	col := core.NewBaseCollection("trail_start_photo_reports")
	col.ListRule = nil
	col.ViewRule = nil
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.RelationField{
			Name:          "photo_id",
			CollectionId:  photosColID,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.RelationField{
			Name:          "reporter",
			CollectionId:  usersColID,
			Required:      true,
			MaxSelect:     1,
			CascadeDelete: true,
		},
		&core.TextField{
			Name: "reason",
			Max:  120,
		},
		&core.AutodateField{Name: "created", OnCreate: true},
	)

	col.AddIndex(
		"idx_trail_start_photo_reports_unique",
		true,
		"`photo_id`, `reporter`",
		"",
	)

	return app.Save(col)
}
