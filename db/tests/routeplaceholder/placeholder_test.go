package routeplaceholder

import (
	"strings"
	"testing"

	"pocketbase/hooks"
	"pocketbase/internal/realschema"
	"pocketbase/services/routeimage"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"

	_ "pocketbase/migrations"
)

const realSchemaTrackGPX = `<?xml version="1.0"?>
<gpx version="1.1" creator="test"><trk><trkseg>
<trkpt lat="45.50" lon="25.50"/><trkpt lat="45.51" lon="25.52"/><trkpt lat="45.53" lon="25.51"/>
</trkseg></trk></gpx>`

const realSchemaOtherGPX = `<?xml version="1.0"?>
<gpx version="1.1" creator="test"><trk><trkseg>
<trkpt lat="45.60" lon="25.60"/><trkpt lat="45.62" lon="25.61"/>
</trkseg></trk></gpx>`

// setupRealSchema runs every migration (so photos no longer allow SVG
// uploads) and binds the placeholder hooks exactly as main.go does.
func setupRealSchema(t *testing.T) (core.App, *core.Record) {
	t.Helper()
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{Origin: "https://local.example"})
	for _, c := range []string{"trails", "summit_logs"} {
		app.OnRecordCreate(c).BindFunc(hooks.RoutePlaceholderHandler())
		app.OnRecordUpdate(c).BindFunc(hooks.RoutePlaceholderHandler())
		app.OnRecordValidate(c).BindFunc(hooks.RoutePlaceholderValidateHandler())
	}

	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatal(err)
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
		t.Fatal(err)
	}
	return app, actor
}

func gpxUpload(t *testing.T, content string) *filesystem.File {
	t.Helper()
	f, err := filesystem.NewFileFromBytes([]byte(content), "track.gpx")
	if err != nil {
		t.Fatal(err)
	}
	return f
}

func onlyGeneratedSVG(t *testing.T, app core.App, collection, id string) string {
	t.Helper()
	fresh, err := app.FindRecordById(collection, id)
	if err != nil {
		t.Fatal(err)
	}
	photos := fresh.GetStringSlice("photos")
	if len(photos) != 1 || !routeimage.IsPlaceholder(photos[0]) || !strings.HasSuffix(photos[0], ".svg") {
		t.Fatalf("photos = %v, want one generated svg", photos)
	}
	return photos[0]
}

// Migration 1793600000 removed image/svg+xml from every file field. The
// generated route placeholder must still be saved, or every GPX-only trail
// and summit log would fail to save.
func TestPlaceholderSurvivesSvgUploadBan(t *testing.T) {
	app, actor := setupRealSchema(t)

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatal(err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Creasta Pietrei Craiului")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("gpx", gpxUpload(t, realSchemaTrackGPX))
	if err := app.Save(trail); err != nil {
		t.Fatalf("GPX-only trail create: %v", err)
	}
	first := onlyGeneratedSVG(t, app, "trails", trail.Id)

	// A new route renders a new placeholder on update.
	trail, _ = app.FindRecordById("trails", trail.Id)
	trail.Set("gpx", gpxUpload(t, realSchemaOtherGPX))
	if err := app.Save(trail); err != nil {
		t.Fatalf("GPX-only trail update: %v", err)
	}
	if second := onlyGeneratedSVG(t, app, "trails", trail.Id); second == first {
		t.Fatal("a new route kept the old placeholder")
	}

	logsCol, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatal(err)
	}
	log := core.NewRecord(logsCol)
	log.Set("author", actor.Id)
	log.Set("date", "2026-11-20 10:00:00.000Z")
	log.Set("gpx", gpxUpload(t, realSchemaTrackGPX))
	if err := app.Save(log); err != nil {
		t.Fatalf("GPX-only summit log create: %v", err)
	}
	onlyGeneratedSVG(t, app, "summit_logs", log.Id)
}

// The exemption covers only the file Apply rendered: an uploaded SVG is
// rejected, even one named like the placeholder.
func TestUploadedSvgPhotoStillRejected(t *testing.T) {
	app, actor := setupRealSchema(t)
	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatal(err)
	}
	svg := []byte(`<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>`)
	for _, name := range []string{"evil.svg", "wanderer_route_placeholder.svg"} {
		t.Run(name, func(t *testing.T) {
			upload, err := filesystem.NewFileFromBytes(svg, name)
			if err != nil {
				t.Fatal(err)
			}
			trail := core.NewRecord(trailsCol)
			trail.Set("name", "SVG upload")
			trail.Set("author", actor.Id)
			trail.Set("public", true)
			trail.Set("gpx", gpxUpload(t, realSchemaTrackGPX))
			trail.Set("photos", []any{upload})
			err = app.Save(trail)
			if err == nil || !strings.Contains(err.Error(), "mime type") {
				t.Fatalf("save with uploaded %s = %v, want mime type rejection", name, err)
			}
		})
	}
}
