package migrations

import (
	"database/sql"
	"errors"
	"slices"
	"strings"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

const svgMimeType1793600000 = "image/svg+xml"

var svgRestoreTargets1793600000 = []struct {
	collection string
	field      string
}{
	{"trails", "photos"},
	{"users", "avatar"},
	{"waypoints", "photos"},
	{"summit_logs", "photos"},
	{"activitypub_actors", "avatar"},
}

func init() {
	m.Register(upDisallowSvgUploads1793600000, downDisallowSvgUploads1793600000)
}

func upDisallowSvgUploads1793600000(app core.App) error {
	collections, err := app.FindAllCollections()
	if err != nil {
		return err
	}

	for _, col := range collections {
		changed := false
		for _, fld := range col.Fields {
			ff, ok := fld.(*core.FileField)
			if !ok || len(ff.MimeTypes) == 0 {
				continue
			}
			filtered := make([]string, 0, len(ff.MimeTypes))
			removed := false
			for _, mt := range ff.MimeTypes {
				if strings.EqualFold(strings.TrimSpace(mt), svgMimeType1793600000) {
					removed = true
					continue
				}
				filtered = append(filtered, mt)
			}
			if removed {
				ff.MimeTypes = filtered
				changed = true
			}
		}
		if changed {
			if err := app.Save(col); err != nil {
				return err
			}
		}
	}

	return nil
}

func downDisallowSvgUploads1793600000(app core.App) error {
	for _, target := range svgRestoreTargets1793600000 {
		col, err := app.FindCollectionByNameOrId(target.collection)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				continue
			}
			return err
		}
		ff, ok := col.Fields.GetByName(target.field).(*core.FileField)
		if !ok || len(ff.MimeTypes) == 0 {
			continue
		}
		if slices.ContainsFunc(ff.MimeTypes, func(mt string) bool {
			return strings.EqualFold(strings.TrimSpace(mt), svgMimeType1793600000)
		}) {
			continue
		}
		ff.MimeTypes = append(ff.MimeTypes, svgMimeType1793600000)
		if err := app.Save(col); err != nil {
			return err
		}
	}
	return nil
}
