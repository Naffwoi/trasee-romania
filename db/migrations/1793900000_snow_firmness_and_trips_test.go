package migrations

import (
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestSnowFirmnessAndTripsMigrationUpDownAndNoSvg(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1793900000_snow_firmness_and_trips.go",
	})

	collectionNames := []string{
		"trail_surface_votes",
		"planned_trips",
		"planned_trip_members",
	}
	for _, name := range collectionNames {
		if _, err := app.FindCollectionByNameOrId(name); err == nil {
			t.Fatalf("collection %s must not exist before migration", name)
		}
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1793900000_snow_firmness_and_trips.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1793900000_snow_firmness_and_trips.go not registered")
	}

	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up failed: %v", err)
	}

	for _, name := range collectionNames {
		col, err := app.FindCollectionByNameOrId(name)
		if err != nil {
			t.Fatalf("find %s after up: %v", name, err)
		}
		if col.ListRule != nil || col.ViewRule != nil || col.CreateRule != nil || col.UpdateRule != nil || col.DeleteRule != nil {
			t.Fatalf("collection %s must have nil API rules", name)
		}
		for _, fld := range col.Fields {
			ff, ok := fld.(*core.FileField)
			if !ok {
				continue
			}
			for _, mt := range ff.MimeTypes {
				if strings.EqualFold(strings.TrimSpace(mt), "image/svg+xml") {
					t.Fatalf("collection %s field %s must not allow image/svg+xml", name, ff.Name)
				}
			}
		}
	}

	// Unique constraint on trail_surface_votes (trail_id, actor_key, voted_day).
	votesCol, err := app.FindCollectionByNameOrId("trail_surface_votes")
	if err != nil {
		t.Fatalf("find trail_surface_votes: %v", err)
	}
	v1 := core.NewRecord(votesCol)
	v1.Set("trail_id", "bucegi-1")
	v1.Set("actor_key", "actor-a")
	v1.Set("firmness", "icy")
	v1.Set("crampons_needed", true)
	v1.Set("voted_day", "2026-02-15")
	if err := app.Save(v1); err != nil {
		t.Fatalf("save first surface vote: %v", err)
	}
	vDup := core.NewRecord(votesCol)
	vDup.Set("trail_id", "bucegi-1")
	vDup.Set("actor_key", "actor-a")
	vDup.Set("firmness", "powder")
	vDup.Set("voted_day", "2026-02-15")
	if err := app.Save(vDup); err == nil {
		t.Fatal("expected duplicate vote on same (trail_id, actor_key, voted_day) to fail")
	}

	// Unique constraint on planned_trips (invite_code) and planned_trip_members (trip_id, actor_key).
	tripsCol, err := app.FindCollectionByNameOrId("planned_trips")
	if err != nil {
		t.Fatalf("find planned_trips: %v", err)
	}
	tr1 := core.NewRecord(tripsCol)
	tr1.Set("title", "Tura Iarna Bucegi")
	tr1.Set("start_date", "2026-02-20")
	tr1.Set("end_date", "2026-02-21")
	tr1.Set("owner_actor", "actor-a")
	tr1.Set("invite_code", "K7P4M2Q9")
	if err := app.Save(tr1); err != nil {
		t.Fatalf("save first planned trip: %v", err)
	}
	trDup := core.NewRecord(tripsCol)
	trDup.Set("title", "Alt Titlu")
	trDup.Set("start_date", "2026-02-22")
	trDup.Set("end_date", "2026-02-22")
	trDup.Set("owner_actor", "actor-b")
	trDup.Set("invite_code", "K7P4M2Q9")
	if err := app.Save(trDup); err == nil {
		t.Fatal("expected duplicate planned_trips invite_code to fail")
	}

	membersCol, err := app.FindCollectionByNameOrId("planned_trip_members")
	if err != nil {
		t.Fatalf("find planned_trip_members: %v", err)
	}
	m1 := core.NewRecord(membersCol)
	m1.Set("trip_id", tr1.Id)
	m1.Set("actor_key", "actor-a")
	m1.Set("display_name", "Ion")
	m1.Set("status", "going")
	if err := app.Save(m1); err != nil {
		t.Fatalf("save first member: %v", err)
	}
	mDup := core.NewRecord(membersCol)
	mDup.Set("trip_id", tr1.Id)
	mDup.Set("actor_key", "actor-a")
	mDup.Set("display_name", "Ion")
	mDup.Set("status", "invited")
	if err := app.Save(mDup); err == nil {
		t.Fatal("expected duplicate planned_trip_members (trip_id, actor_key) to fail")
	}

	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down failed: %v", err)
	}
	for _, name := range collectionNames {
		if _, err := app.FindCollectionByNameOrId(name); err == nil {
			t.Fatalf("collection %s must be removed by down migration", name)
		}
	}
}
