package migrations

import (
	"database/sql"
	"errors"

	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
	"github.com/pocketbase/pocketbase/tools/types"
)

func init() {
	m.Register(upSnowFirmnessAndTrips1793900000, downSnowFirmnessAndTrips1793900000)
}

func upSnowFirmnessAndTrips1793900000(app core.App) error {
	if err := createTrailSurfaceVotesCollection(app); err != nil {
		return err
	}
	if err := createPlannedTripsCollection(app); err != nil {
		return err
	}
	return createPlannedTripMembersCollection(app)
}

func downSnowFirmnessAndTrips1793900000(app core.App) error {
	names := []string{
		"planned_trip_members",
		"planned_trips",
		"trail_surface_votes",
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

func createTrailSurfaceVotesCollection(app core.App) error {
	if _, err := app.FindCollectionByNameOrId("trail_surface_votes"); err == nil {
		return nil
	}

	col := core.NewBaseCollection("trail_surface_votes")
	col.ListRule = nil
	col.ViewRule = nil
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.TextField{Name: "trail_id", Required: true, Max: 128},
		&core.TextField{Name: "actor_key", Required: true, Hidden: true, Max: 128},
		&core.SelectField{
			Name:      "firmness",
			Required:  true,
			MaxSelect: 1,
			Values:    []string{"powder", "packed", "granular", "icy", "wet", "mud"},
		},
		&core.NumberField{Name: "snow_depth_cm", Min: types.Pointer(0.0)},
		&core.BoolField{Name: "crampons_needed"},
		&core.TextField{Name: "voted_day", Required: true, Max: 16},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)

	col.AddIndex(
		"idx_trail_surface_votes_unique_day",
		true,
		"`trail_id`, `actor_key`, `voted_day`",
		"",
	)
	col.AddIndex("idx_trail_surface_votes_trail_created", false, "`trail_id`, `created`", "")

	return app.Save(col)
}

func createPlannedTripsCollection(app core.App) error {
	if _, err := app.FindCollectionByNameOrId("planned_trips"); err == nil {
		return nil
	}

	col := core.NewBaseCollection("planned_trips")
	col.ListRule = nil
	col.ViewRule = nil
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.TextField{Name: "title", Required: true, Max: 120},
		&core.TextField{Name: "trail_id", Max: 128},
		&core.TextField{Name: "massif_id", Max: 128},
		&core.TextField{Name: "start_date", Required: true, Max: 32},
		&core.TextField{Name: "end_date", Required: true, Max: 32},
		&core.TextField{Name: "owner_actor", Required: true, Hidden: true, Max: 128},
		&core.TextField{Name: "invite_code", Required: true, Max: 16},
		&core.TextField{Name: "live_group_code", Max: 16},
		&core.TextField{Name: "sport_mode", Max: 32},
		&core.TextField{Name: "notes", Max: 500},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)

	col.AddIndex("idx_planned_trips_invite_code", true, "`invite_code`", "")
	col.AddIndex("idx_planned_trips_owner_actor", false, "`owner_actor`", "")

	return app.Save(col)
}

func createPlannedTripMembersCollection(app core.App) error {
	if _, err := app.FindCollectionByNameOrId("planned_trip_members"); err == nil {
		return nil
	}

	col := core.NewBaseCollection("planned_trip_members")
	col.ListRule = nil
	col.ViewRule = nil
	col.CreateRule = nil
	col.UpdateRule = nil
	col.DeleteRule = nil

	col.Fields.Add(
		&core.TextField{Name: "trip_id", Required: true, Max: 128},
		&core.TextField{Name: "actor_key", Required: true, Hidden: true, Max: 128},
		&core.TextField{Name: "display_name", Required: true, Max: 32},
		&core.SelectField{
			Name:      "status",
			Required:  true,
			MaxSelect: 1,
			Values:    []string{"going", "invited"},
		},
		&core.AutodateField{Name: "created", OnCreate: true},
	)

	col.AddIndex(
		"idx_planned_trip_members_unique",
		true,
		"`trip_id`, `actor_key`",
		"",
	)

	return app.Save(col)
}
