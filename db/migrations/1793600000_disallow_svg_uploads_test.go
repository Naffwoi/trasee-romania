package migrations

import (
	"bytes"
	"image"
	"image/png"
	"slices"
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
)

func minimalMigrationPNG(t *testing.T) []byte {
	t.Helper()
	var buf bytes.Buffer
	if err := png.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 1, 1))); err != nil {
		t.Fatalf("png.Encode: %v", err)
	}
	return buf.Bytes()
}

func TestDisallowSvgUploadsMigration(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://local.example",
		StopBefore: "1793600000_disallow_svg_uploads.go",
	})

	// Seed a user with an SVG avatar BEFORE the migration runs to verify existing files stay intact.
	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}
	existingUser := core.NewRecord(usersCol)
	existingUser.SetEmail("legacy-svg@example.com")
	existingUser.SetPassword("strongpassword123")
	existingUser.Set("username", "legacysvg")
	svgBytes := []byte(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><rect width="10" height="10"/></svg>`)
	legacySvgFile, err := filesystem.NewFileFromBytes(svgBytes, "legacy.svg")
	if err != nil {
		t.Fatalf("NewFileFromBytes legacy svg: %v", err)
	}
	existingUser.Set("avatar", legacySvgFile)
	if err := app.Save(existingUser); err != nil {
		t.Fatalf("save existingUser with svg avatar before migration: %v", err)
	}
	existingSvgFilename := existingUser.GetString("avatar")
	if existingSvgFilename == "" {
		t.Fatal("expected existingUser avatar filename to be stored")
	}

	// Verify at least one file field lists image/svg+xml before migration.
	beforeCols, err := app.FindAllCollections()
	if err != nil {
		t.Fatalf("FindAllCollections before: %v", err)
	}
	foundSvgBefore := 0
	for _, col := range beforeCols {
		for _, fld := range col.Fields {
			if ff, ok := fld.(*core.FileField); ok && slices.Contains(ff.MimeTypes, "image/svg+xml") {
				foundSvgBefore++
			}
		}
	}
	if foundSvgBefore == 0 {
		t.Fatal("expected at least one file field with image/svg+xml before migration")
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1793600000_disallow_svg_uploads.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1793600000_disallow_svg_uploads.go not registered")
	}

	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("migration up failed: %v", err)
	}

	// 1. No file field in any collection may list image/svg+xml.
	afterCols, err := app.FindAllCollections()
	if err != nil {
		t.Fatalf("FindAllCollections after: %v", err)
	}
	for _, col := range afterCols {
		for _, fld := range col.Fields {
			ff, ok := fld.(*core.FileField)
			if !ok {
				continue
			}
			for _, mt := range ff.MimeTypes {
				if strings.EqualFold(strings.TrimSpace(mt), "image/svg+xml") {
					t.Errorf("collection %s field %s still allows %q after migration", col.Name, ff.Name, mt)
				}
			}
		}
	}

	// 2. Safe raster types remain allowed on trails.photos, users.avatar, waypoints.photos.
	for _, check := range []struct {
		col   string
		field string
	}{
		{"trails", "photos"},
		{"users", "avatar"},
		{"waypoints", "photos"},
	} {
		col, err := app.FindCollectionByNameOrId(check.col)
		if err != nil {
			t.Fatalf("find %s: %v", check.col, err)
		}
		ff, ok := col.Fields.GetByName(check.field).(*core.FileField)
		if !ok {
			t.Fatalf("%s.%s is not a FileField", check.col, check.field)
		}
		if !slices.Contains(ff.MimeTypes, "image/jpeg") || !slices.Contains(ff.MimeTypes, "image/png") {
			t.Errorf("%s.%s lost safe raster mime types: %v", check.col, check.field, ff.MimeTypes)
		}
	}

	// 3. New SVG upload to users.avatar is rejected; PNG upload succeeds.
	usersCol, err = app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users after up: %v", err)
	}
	newUserSvg := core.NewRecord(usersCol)
	newUserSvg.SetEmail("blocked-svg@example.com")
	newUserSvg.SetPassword("strongpassword123")
	newUserSvg.Set("username", "blockedsvg")
	blockedSvgFile, err := filesystem.NewFileFromBytes(svgBytes, "attack.svg")
	if err != nil {
		t.Fatalf("NewFileFromBytes attack svg: %v", err)
	}
	newUserSvg.Set("avatar", blockedSvgFile)
	if err := app.Save(newUserSvg); err == nil {
		t.Fatal("expected SVG upload to users.avatar to be rejected after migration, got nil")
	}

	newUserPng := core.NewRecord(usersCol)
	newUserPng.SetEmail("ok-png@example.com")
	newUserPng.SetPassword("strongpassword123")
	newUserPng.Set("username", "okpng")
	okPngFile, err := filesystem.NewFileFromBytes(minimalMigrationPNG(t), "avatar.png")
	if err != nil {
		t.Fatalf("NewFileFromBytes png: %v", err)
	}
	newUserPng.Set("avatar", okPngFile)
	if err := app.Save(newUserPng); err != nil {
		t.Fatalf("expected PNG upload to users.avatar to succeed after migration, got: %v", err)
	}

	// 4. New SVG upload to trails.photos is rejected.
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find activitypub_actors: %v", err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "svgtest")
	actor.Set("preferred_username", "svgtest")
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/actors/svgtest")
	actor.Set("inbox", "https://local.example/actors/svgtest/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatalf("save actor: %v", err)
	}

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	trailSvg := core.NewRecord(trailsCol)
	trailSvg.Set("name", "Blocked SVG Trail")
	trailSvg.Set("author", actor.Id)
	trailSvg.Set("public", true)
	trailSvgFile, err := filesystem.NewFileFromBytes(svgBytes, "xss.svg")
	if err != nil {
		t.Fatalf("NewFileFromBytes trail svg: %v", err)
	}
	trailSvg.Set("photos", []any{trailSvgFile})
	if err := app.Save(trailSvg); err == nil {
		t.Fatal("expected SVG upload to trails.photos to be rejected after migration, got nil")
	}

	// 5. Existing legacy SVG file remains intact on record & storage.
	reloaded, err := app.FindRecordById("users", existingUser.Id)
	if err != nil {
		t.Fatalf("reload existingUser: %v", err)
	}
	if reloaded.GetString("avatar") != existingSvgFilename {
		t.Fatalf("existing SVG avatar filename changed: got %q, want %q", reloaded.GetString("avatar"), existingSvgFilename)
	}
	fsys, err := app.NewFilesystem()
	if err != nil {
		t.Fatalf("NewFilesystem: %v", err)
	}
	defer fsys.Close()
	exists, err := fsys.Exists(reloaded.BaseFilesPath() + "/" + existingSvgFilename)
	if err != nil || !exists {
		t.Fatalf("expected legacy SVG blob to remain in storage, exists=%v err=%v", exists, err)
	}

	// 6. Idempotent up.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("idempotent up failed: %v", err)
	}

	// 7. Down restores image/svg+xml on known image fields.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down failed: %v", err)
	}
	trailsCol, err = app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails after down: %v", err)
	}
	if ff, ok := trailsCol.Fields.GetByName("photos").(*core.FileField); !ok || !slices.Contains(ff.MimeTypes, "image/svg+xml") {
		t.Fatalf("expected down to restore image/svg+xml on trails.photos, got %v", ff)
	}
}
