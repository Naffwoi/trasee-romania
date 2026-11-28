package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

// last_seen is the last subscribe or heartbeat of the device owning a Web Push
// subscription. The live GC purges subscriptions not seen for 60 days, so
// abandoned browsers stop receiving (and costing) SOS fan-out.
func init() {
	m.Register(func(app core.App) error {
		col, err := app.FindCollectionByNameOrId("push_subscriptions")
		if err != nil {
			return err
		}
		changed := false
		if col.Fields.GetByName("last_seen") == nil {
			col.Fields.Add(&core.DateField{Name: "last_seen"})
			changed = true
		}
		if col.GetIndex("idx_push_subscriptions_last_seen") == "" {
			col.AddIndex("idx_push_subscriptions_last_seen", false, "`last_seen`", "")
			changed = true
		}
		if changed {
			if err := app.Save(col); err != nil {
				return err
			}
		}
		_, err = app.DB().NewQuery(
			"UPDATE push_subscriptions SET last_seen = COALESCE(NULLIF(updated, ''), created) WHERE last_seen IS NULL OR last_seen = ''",
		).Execute()
		return err
	}, func(app core.App) error {
		col, err := app.FindCollectionByNameOrId("push_subscriptions")
		if err != nil {
			return nil
		}
		col.RemoveIndex("idx_push_subscriptions_last_seen")
		col.Fields.RemoveByName("last_seen")
		return app.Save(col)
	})
}
