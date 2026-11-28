package hooks

import (
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
)

func TestSetTrailCompletedAt(t *testing.T) {
	now := time.Date(2026, time.August, 10, 12, 30, 0, 0, time.FixedZone("CEST", 2*60*60))

	t.Run("sets timestamp when trail becomes completed", func(t *testing.T) {
		record := core.NewRecord(core.NewBaseCollection("trails"))
		record.Set("completed", true)

		setTrailCompletedAt(record, now)

		if got := record.GetDateTime("completed_at").Time(); !got.Equal(now.UTC()) {
			t.Fatalf("completed_at = %v, want %v", got, now.UTC())
		}
	})

	t.Run("preserves an existing completion timestamp", func(t *testing.T) {
		existing := time.Date(2025, time.June, 14, 0, 0, 0, 0, time.UTC)
		record := core.NewRecord(core.NewBaseCollection("trails"))
		record.Set("completed", true)
		record.Set("completed_at", existing)

		setTrailCompletedAt(record, now)

		if got := record.GetDateTime("completed_at").Time(); !got.Equal(existing) {
			t.Fatalf("completed_at = %v, want %v", got, existing)
		}
	})

	t.Run("clears timestamp when trail becomes incomplete", func(t *testing.T) {
		record := persistedTrail(t, true, now)
		record.Set("completed", false)

		setTrailCompletedAt(record, now)

		if !record.GetDateTime("completed_at").IsZero() {
			t.Fatalf("completed_at = %v, want zero value", record.Get("completed_at"))
		}
	})

	t.Run("clears timestamp when incomplete state is unchanged", func(t *testing.T) {
		record := persistedTrail(t, false, now)

		setTrailCompletedAt(record, now.Add(time.Hour))

		if !record.GetDateTime("completed_at").IsZero() {
			t.Fatalf("completed_at = %v, want zero value", record.Get("completed_at"))
		}
	})
}

func persistedTrail(t *testing.T, completed bool, completedAt time.Time) *core.Record {
	t.Helper()

	collection := core.NewBaseCollection("trails")
	collection.Fields.Add(
		&core.BoolField{Name: "completed"},
		&core.DateField{Name: "completed_at"},
	)
	record := core.NewRecord(collection)
	record.Id = "trail000000001"
	record.Set("completed", completed)
	record.Set("completed_at", completedAt)
	if err := record.PostScan(); err != nil {
		t.Fatalf("failed to persist test trail state: %v", err)
	}

	return record
}

func newPrepareTrailTestApp(t *testing.T) (*core.BaseApp, *core.Collection) {
	t.Helper()
	t.Setenv("ORIGIN", "https://local.example")

	app := core.NewBaseApp(core.BaseAppConfig{DataDir: t.TempDir()})
	app.Settings().Logs.MaxDays = 0
	if err := app.Bootstrap(); err != nil {
		t.Fatalf("bootstrap test app: %v", err)
	}
	t.Cleanup(func() {
		if err := app.ResetBootstrapState(); err != nil {
			t.Error(err)
		}
	})

	trailsCol := core.NewBaseCollection("trails")
	trailsCol.Fields.Add(
		&core.TextField{Name: "name"},
		&core.TextField{Name: "iri"},
		&core.FileField{Name: "gpx", MaxSelect: 1, MaxSize: 10 * 1024 * 1024},
		&core.TextField{Name: "polyline", Max: 5 * 1024 * 1024},
		&core.NumberField{Name: "lat"},
		&core.NumberField{Name: "lon"},
		&core.NumberField{Name: "min_lat"},
		&core.NumberField{Name: "max_lat"},
		&core.NumberField{Name: "min_lon"},
		&core.NumberField{Name: "max_lon"},
		&core.NumberField{Name: "bounding_box_diagonal"},
		&core.BoolField{Name: "is_loop"},
	)
	if err := app.Save(trailsCol); err != nil {
		t.Fatalf("save trails collection: %v", err)
	}

	app.OnRecordCreate("trails").BindFunc(PrepareTrailBeforeSaveHandler())
	app.OnRecordUpdate("trails").BindFunc(PrepareTrailBeforeSaveHandler())
	return app, trailsCol
}

func TestPrepareTrailBeforeSaveIsLoop(t *testing.T) {
	app, trailsCol := newPrepareTrailTestApp(t)

	const loopGPX = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg>
		<trkpt lat="45.50000" lon="25.50000"></trkpt>
		<trkpt lat="45.51000" lon="25.51000"></trkpt>
		<trkpt lat="45.50000" lon="25.50000"></trkpt>
	</trkseg></trk></gpx>`

	const pointToPointGPX = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg>
		<trkpt lat="45.50000" lon="25.50000"></trkpt>
		<trkpt lat="45.52000" lon="25.52000"></trkpt>
		<trkpt lat="45.55000" lon="25.55000"></trkpt>
	</trkseg></trk></gpx>`

	t.Run("GPX starting and ending at same point sets is_loop = true", func(t *testing.T) {
		f, err := filesystem.NewFileFromBytes([]byte(loopGPX), "loop.gpx")
		if err != nil {
			t.Fatalf("new gpx file: %v", err)
		}
		rec := core.NewRecord(trailsCol)
		rec.Set("name", "Loop Trail")
		rec.Set("gpx", f)
		if err := app.Save(rec); err != nil {
			t.Fatalf("save loop trail: %v", err)
		}
		saved, err := app.FindRecordById("trails", rec.Id)
		if err != nil {
			t.Fatalf("reload loop trail: %v", err)
		}
		if !saved.GetBool("is_loop") {
			t.Fatal("expected is_loop = true for loop GPX")
		}
	})

	t.Run("point-to-point GPX sets is_loop = false", func(t *testing.T) {
		f, err := filesystem.NewFileFromBytes([]byte(pointToPointGPX), "linear.gpx")
		if err != nil {
			t.Fatalf("new gpx file: %v", err)
		}
		rec := core.NewRecord(trailsCol)
		rec.Set("name", "Point to Point")
		rec.Set("gpx", f)
		if err := app.Save(rec); err != nil {
			t.Fatalf("save linear trail: %v", err)
		}
		saved, err := app.FindRecordById("trails", rec.Id)
		if err != nil {
			t.Fatalf("reload linear trail: %v", err)
		}
		if saved.GetBool("is_loop") {
			t.Fatal("expected is_loop = false for point-to-point GPX")
		}
	})

	t.Run("client-sent is_loop true on point-to-point GPX is overwritten to false and update without GPX keeps stored false", func(t *testing.T) {
		f, err := filesystem.NewFileFromBytes([]byte(pointToPointGPX), "spoofed.gpx")
		if err != nil {
			t.Fatalf("new gpx file: %v", err)
		}
		rec := core.NewRecord(trailsCol)
		rec.Set("name", "Spoofed Loop")
		rec.Set("is_loop", true)
		rec.Set("gpx", f)
		if err := app.Save(rec); err != nil {
			t.Fatalf("save trail: %v", err)
		}
		saved, err := app.FindRecordById("trails", rec.Id)
		if err != nil {
			t.Fatalf("reload trail: %v", err)
		}
		if saved.GetBool("is_loop") {
			t.Fatal("expected client-sent is_loop=true to be overwritten to false on point-to-point GPX")
		}

		// Update WITHOUT a GPX part sending is_loop: true keeps stored false.
		saved.Set("name", "Spoofed Loop Renamed")
		saved.Set("is_loop", true)
		if err := app.Save(saved); err != nil {
			t.Fatalf("update trail without gpx: %v", err)
		}
		afterUpdate, err := app.FindRecordById("trails", rec.Id)
		if err != nil {
			t.Fatalf("reload updated trail: %v", err)
		}
		if afterUpdate.GetBool("is_loop") {
			t.Fatal("expected update without GPX sending is_loop=true to keep stored false")
		}
	})
}
