package migrations

import (
	"bytes"
	"fmt"
	"log"
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
	"github.com/twpayne/go-polyline"
)

func buildZigZagGPX() (string, [2]float64, [2]float64) {
	var sb strings.Builder
	sb.WriteString(`<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg>`)
	baseLat := 45.50000
	baseLon := 25.50000
	// At lat 45.5, 1 deg lon ~ 77,895 m -> 0.00020 deg ~ 15.6 m off center line.
	const steps = 10
	var first, last [2]float64
	for i := 0; i <= steps; i++ {
		lat := baseLat + float64(i)*0.00090 // ~100 m north per step (~1 km total)
		lon := baseLon
		if i > 0 && i < steps {
			if i%2 == 1 {
				lon = baseLon + 0.00020
			} else {
				lon = baseLon - 0.00020
			}
		}
		if i == 0 {
			first = [2]float64{lat, lon}
		}
		last = [2]float64{lat, lon}
		fmt.Fprintf(&sb, `<trkpt lat="%.6f" lon="%.6f"></trkpt>`, lat, lon)
	}
	sb.WriteString(`</trkseg></trk></gpx>`)
	return sb.String(), first, last
}

func TestTrailLoopPhotoCreditsMigration(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://local.example",
		StopBefore: "1793500000_trail_loop_photo_credits.go",
	})

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	if trailsCol.Fields.GetByName("is_loop") != nil {
		t.Fatal("is_loop must not exist before migration")
	}
	if trailsCol.Fields.GetByName("photo_credits") != nil {
		t.Fatal("photo_credits must not exist before migration")
	}

	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find activitypub_actors: %v", err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "romania")
	actor.Set("preferred_username", "romania")
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/actors/romania")
	actor.Set("inbox", "https://local.example/actors/romania/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatalf("save actor: %v", err)
	}

	// 1. Trail with stored polyline whose ends are ~50 m apart -> is_loop = true.
	loopPoly := string(polyline.EncodeCoords([][]float64{
		{45.50000, 25.50000},
		{45.50200, 25.50200},
		{45.50045, 25.50000}, // ~50 m north of start
	}))
	loopTrail := core.NewRecord(trailsCol)
	loopTrail.Set("name", "Circuit Piatra Mare")
	loopTrail.Set("author", actor.Id)
	loopTrail.Set("public", true)
	loopTrail.Set("polyline", loopPoly)
	if err := app.Save(loopTrail); err != nil {
		t.Fatalf("save loopTrail: %v", err)
	}

	// 2. Trail with stored polyline whose ends are ~5 km apart -> is_loop = false.
	linearPoly := string(polyline.EncodeCoords([][]float64{
		{45.50000, 25.50000},
		{45.54500, 25.50000}, // ~5 km north of start
	}))
	linearTrail := core.NewRecord(trailsCol)
	linearTrail.Set("name", "Traversare liniară")
	linearTrail.Set("author", actor.Id)
	linearTrail.Set("public", true)
	linearTrail.Set("polyline", linearPoly)
	if err := app.Save(linearTrail); err != nil {
		t.Fatalf("save linearTrail: %v", err)
	}

	// 3. Trail WITH a GPX file whose stored polyline was old 2-point simplification of a 15 m zig-zag.
	gpxXML, firstPt, lastPt := buildZigZagGPX()
	gpxFile, err := filesystem.NewFileFromBytes([]byte(gpxXML), "zigzag.gpx")
	if err != nil {
		t.Fatalf("new gpx file: %v", err)
	}
	oldTwoPointPoly := string(polyline.EncodeCoords([][]float64{
		{firstPt[0], firstPt[1]},
		{lastPt[0], lastPt[1]},
	}))
	zigzagTrail := core.NewRecord(trailsCol)
	zigzagTrail.Set("name", "Serpentine GPX")
	zigzagTrail.Set("author", actor.Id)
	zigzagTrail.Set("public", true)
	zigzagTrail.Set("gpx", gpxFile)
	zigzagTrail.Set("polyline", oldTwoPointPoly)
	if err := app.Save(zigzagTrail); err != nil {
		t.Fatalf("save zigzagTrail: %v", err)
	}

	// 4. Trail whose GPX file is missing keeps old polyline and migration does not fail.
	missingGPXFile, err := filesystem.NewFileFromBytes([]byte(gpxXML), "missing.gpx")
	if err != nil {
		t.Fatalf("new missing gpx file: %v", err)
	}
	keptPoly := string(polyline.EncodeCoords([][]float64{
		{45.60000, 25.60000},
		{45.60500, 25.60500},
		{45.60050, 25.60000}, // ~55 m apart
	}))
	missingTrail := core.NewRecord(trailsCol)
	missingTrail.Set("name", "Missing GPX Trail")
	missingTrail.Set("author", actor.Id)
	missingTrail.Set("public", true)
	missingTrail.Set("gpx", missingGPXFile)
	missingTrail.Set("polyline", keptPoly)
	if err := app.Save(missingTrail); err != nil {
		t.Fatalf("save missingTrail: %v", err)
	}
	fsys, err := app.NewFilesystem()
	if err != nil {
		t.Fatalf("open filesystem: %v", err)
	}
	if err := fsys.Delete(missingTrail.BaseFilesPath() + "/" + missingTrail.GetString("gpx")); err != nil {
		_ = fsys.Close()
		t.Fatalf("delete gpx file to simulate missing blob: %v", err)
	}
	_ = fsys.Close()

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1793500000_trail_loop_photo_credits.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1793500000_trail_loop_photo_credits.go not registered")
	}

	var logBuf bytes.Buffer
	origLogOut := log.Writer()
	log.SetOutput(&logBuf)
	t.Cleanup(func() { log.SetOutput(origLogOut) })

	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up: %v", err)
	}

	if !strings.Contains(logBuf.String(), missingTrail.Id) {
		t.Fatalf("expected migration log to mention trail %s whose geometry could not be recomputed; got log:\n%s", missingTrail.Id, logBuf.String())
	}

	trailsCol, err = app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails after up: %v", err)
	}
	if _, ok := trailsCol.Fields.GetByName("is_loop").(*core.BoolField); !ok {
		t.Fatal("is_loop must be a BoolField")
	}
	creditsField, ok := trailsCol.Fields.GetByName("photo_credits").(*core.JSONField)
	if !ok || creditsField == nil {
		t.Fatal("photo_credits must be a JSONField")
	}
	if creditsField.MaxSize != 20000 {
		t.Fatalf("photo_credits MaxSize = %d, want 20000", creditsField.MaxSize)
	}

	reloadedLoop, err := app.FindRecordById("trails", loopTrail.Id)
	if err != nil {
		t.Fatalf("reload loopTrail: %v", err)
	}
	if !reloadedLoop.GetBool("is_loop") {
		t.Fatal("expected loopTrail (50m apart) to have is_loop = true")
	}

	reloadedLinear, err := app.FindRecordById("trails", linearTrail.Id)
	if err != nil {
		t.Fatalf("reload linearTrail: %v", err)
	}
	if reloadedLinear.GetBool("is_loop") {
		t.Fatal("expected linearTrail (5km apart) to have is_loop = false")
	}

	reloadedZigzag, err := app.FindRecordById("trails", zigzagTrail.Id)
	if err != nil {
		t.Fatalf("reload zigzagTrail: %v", err)
	}
	decodedZigzag, _, err := polyline.DecodeCoords([]byte(reloadedZigzag.GetString("polyline")))
	if err != nil {
		t.Fatalf("decode zigzag polyline: %v", err)
	}
	if len(decodedZigzag) <= 2 {
		t.Fatalf("expected recomputed zigzag polyline to have >2 points, got %d", len(decodedZigzag))
	}
	if reloadedZigzag.GetBool("is_loop") {
		t.Fatal("expected zigzagTrail (~1km apart) to have is_loop = false")
	}

	reloadedMissing, err := app.FindRecordById("trails", missingTrail.Id)
	if err != nil {
		t.Fatalf("reload missingTrail: %v", err)
	}
	if got := reloadedMissing.GetString("polyline"); got != keptPoly {
		t.Fatalf("missing GPX trail polyline changed: got %q, want %q", got, keptPoly)
	}
	if !reloadedMissing.GetBool("is_loop") {
		t.Fatal("expected missingTrail (~55m apart fallback) to have is_loop = true")
	}

	// Idempotent up
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up again: %v", err)
	}

	// Down removes both fields
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down: %v", err)
	}
	trailsCol, err = app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails after down: %v", err)
	}
	if trailsCol.Fields.GetByName("is_loop") != nil {
		t.Fatal("down must remove is_loop")
	}
	if trailsCol.Fields.GetByName("photo_credits") != nil {
		t.Fatal("down must remove photo_credits")
	}
}

func TestTrailLoopPhotoCreditsMigrationReturnsSaveError(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://local.example",
		StopBefore: "1793500000_trail_loop_photo_credits.go",
	})

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find activitypub_actors: %v", err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "romania_err")
	actor.Set("preferred_username", "romania_err")
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/actors/romania_err")
	actor.Set("inbox", "https://local.example/actors/romania_err/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatalf("save actor: %v", err)
	}

	poly := string(polyline.EncodeCoords([][]float64{
		{45.50000, 25.50000},
		{45.50045, 25.50000},
	}))
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Trigger Fail Trail")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("polyline", poly)
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}

	if _, err := app.DB().NewQuery(`
		CREATE TRIGGER fail_trails_update BEFORE UPDATE ON trails
		BEGIN
			SELECT RAISE(ABORT, 'simulated db save failure');
		END;
	`).Execute(); err != nil {
		t.Fatalf("create trigger: %v", err)
	}

	var up func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1793500000_trail_loop_photo_credits.go" {
			up = mig.Up
		}
	}
	if up == nil {
		t.Fatal("migration 1793500000_trail_loop_photo_credits.go not registered")
	}

	if err := app.RunInTransaction(up); err == nil {
		t.Fatal("expected migration up to fail and return error when Save fails, got nil")
	}
}
