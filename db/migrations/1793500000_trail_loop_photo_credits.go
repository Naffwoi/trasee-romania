package migrations

import (
	"fmt"
	"log"

	"pocketbase/util"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(upTrailLoopPhotoCredits1793500000, downTrailLoopPhotoCredits1793500000)
}

func upTrailLoopPhotoCredits1793500000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		return err
	}
	if col.Fields.GetByName("is_loop") == nil {
		col.Fields.Add(&core.BoolField{Name: "is_loop"})
	}
	if col.Fields.GetByName("photo_credits") == nil {
		col.Fields.Add(&core.JSONField{Name: "photo_credits", MaxSize: 20000})
	}
	if err := app.Save(col); err != nil {
		return err
	}

	const batchSize = 200
	cursor := ""
	var recomputed, kept, failed int

	for {
		records, err := app.FindRecordsByFilter(col, "id > {:cursor}", "id", batchSize, 0, dbx.Params{"cursor": cursor})
		if err != nil {
			return err
		}
		for _, r := range records {
			cursor = r.Id

			if r.GetString("gpx") != "" {
				if err := util.ApplyGeometryFields(app, r); err == nil {
					if err := app.UnsafeWithoutHooks().Save(r); err != nil {
						return fmt.Errorf("1793500000_trail_loop_photo_credits: save recomputed trail %s: %w", r.Id, err)
					}
					recomputed++
					continue
				} else {
					failed++
					log.Printf("1793500000_trail_loop_photo_credits: trail %s geometry not recomputed (%v), keeping stored polyline", r.Id, err)
				}
			}

			isLoop := false
			if first, last, ok := util.PolylineEnds(r.GetString("polyline")); ok {
				isLoop = util.HaversineDistanceMeters(first[0], first[1], last[0], last[1]) <= util.LoopThresholdMeters
			}
			r.Set("is_loop", isLoop)
			if err := app.UnsafeWithoutHooks().Save(r); err != nil {
				return fmt.Errorf("1793500000_trail_loop_photo_credits: save fallback trail %s: %w", r.Id, err)
			}
			kept++
		}
		if len(records) < batchSize {
			break
		}
	}

	log.Printf("1793500000_trail_loop_photo_credits: recomputed=%d kept=%d failed=%d", recomputed, kept, failed)
	return nil
}

func downTrailLoopPhotoCredits1793500000(app core.App) error {
	col, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		return nil
	}
	col.Fields.RemoveByName("is_loop")
	col.Fields.RemoveByName("photo_credits")
	return app.Save(col)
}
