package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

// sos_tombstones remembers, for 6 hours, that a clientSosId was resolved or
// cancelled by its owner (valid claim secret) so that a create arriving later
// (offline owner, delayed BLE relay) can never resurrect a cancelled alert.
func init() {
	m.Register(func(app core.App) error {
		if _, err := app.FindCollectionByNameOrId("sos_tombstones"); err == nil {
			return nil
		}

		col := core.NewBaseCollection("sos_tombstones")
		// nil rules = superuser only.
		col.ListRule = nil
		col.ViewRule = nil
		col.CreateRule = nil
		col.UpdateRule = nil
		col.DeleteRule = nil

		col.Fields.Add(
			&core.TextField{Name: "client_sos_id", Required: true, Min: 16, Max: 16},
			&core.TextField{Name: "claim_hash", Required: true, Min: 16, Max: 16, Hidden: true},
			&core.DateField{Name: "resolved_at", Required: true},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		// One tombstone per (id, claim): a claim made up by an eavesdropper must not
		// collide with, or shadow, the owner's tombstone.
		col.AddIndex("idx_sos_tombstones_client_sos_id", true, "`client_sos_id`, `claim_hash`", "")
		col.AddIndex("idx_sos_tombstones_resolved_at", false, "`resolved_at`", "")

		return app.Save(col)
	}, func(app core.App) error {
		col, err := app.FindCollectionByNameOrId("sos_tombstones")
		if err != nil {
			return nil
		}
		return app.Delete(col)
	})
}
