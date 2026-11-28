package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

// last_seen_at is the last time a live position/claim proof for the SOS owner
// reached the server. Active SOS alerts never expire; rescuers use this stamp
// to judge how stale the last known position is.
func init() {
	m.Register(func(app core.App) error {
		col, err := app.FindCollectionByNameOrId("sos_alerts")
		if err != nil {
			return err
		}
		if col.Fields.GetByName("last_seen_at") == nil {
			col.Fields.Add(&core.DateField{Name: "last_seen_at"})
			if err := app.Save(col); err != nil {
				return err
			}
		}
		_, err = app.DB().NewQuery(
			"UPDATE sos_alerts SET last_seen_at = updated WHERE last_seen_at IS NULL OR last_seen_at = ''",
		).Execute()
		return err
	}, func(app core.App) error {
		col, err := app.FindCollectionByNameOrId("sos_alerts")
		if err != nil {
			return nil
		}
		col.Fields.RemoveByName("last_seen_at")
		return app.Save(col)
	})
}
