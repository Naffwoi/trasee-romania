package migrations

import (
	"net/http"
	"slices"
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
)

func TestTrailStartPhotosMigrationUpIdempotentSchemaRulesAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1794200000_trail_start_photos.go",
	})

	for _, name := range []string{"trail_start_photos", "trail_start_photo_reports"} {
		if _, err := app.FindCollectionByNameOrId(name); err == nil {
			t.Fatalf("collection %s must not exist before migration", name)
		}
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1794200000_trail_start_photos.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1794200000_trail_start_photos.go not registered")
	}

	// Up + idempotent re-run.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #1 failed: %v", err)
	}
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #2 (idempotent) failed: %v", err)
	}

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}

	// Verify trail_start_photos schema and rules.
	photosCol, err := app.FindCollectionByNameOrId("trail_start_photos")
	if err != nil {
		t.Fatalf("find trail_start_photos: %v", err)
	}
	if photosCol.ListRule == nil || *photosCol.ListRule != `status = "visible"` {
		t.Fatalf("trail_start_photos ListRule = %v, want status = \"visible\"", photosCol.ListRule)
	}
	if photosCol.ViewRule == nil || *photosCol.ViewRule != `status = "visible"` {
		t.Fatalf("trail_start_photos ViewRule = %v, want status = \"visible\"", photosCol.ViewRule)
	}
	if photosCol.CreateRule != nil || photosCol.UpdateRule != nil || photosCol.DeleteRule != nil {
		t.Fatalf("trail_start_photos write rules must be nil, got create=%v update=%v delete=%v", photosCol.CreateRule, photosCol.UpdateRule, photosCol.DeleteRule)
	}

	trailField, ok := photosCol.Fields.GetByName("trail").(*core.RelationField)
	if !ok || trailField.CollectionId != trailsCol.Id || !trailField.Required || trailField.MaxSelect != 1 || !trailField.CascadeDelete {
		t.Fatalf("unexpected trail field: %#v", photosCol.Fields.GetByName("trail"))
	}
	authorField, ok := photosCol.Fields.GetByName("author").(*core.RelationField)
	if !ok || authorField.CollectionId != usersCol.Id || !authorField.Required || authorField.MaxSelect != 1 || !authorField.CascadeDelete {
		t.Fatalf("unexpected author field: %#v", photosCol.Fields.GetByName("author"))
	}
	photoField, ok := photosCol.Fields.GetByName("photo").(*core.FileField)
	if !ok || !photoField.Required || photoField.MaxSelect != 1 || photoField.MaxSize != 5242880 ||
		!slices.Equal(photoField.MimeTypes, []string{"image/jpeg", "image/png", "image/webp"}) ||
		!slices.Equal(photoField.Thumbs, []string{"300x300", "600x0"}) {
		t.Fatalf("unexpected photo field: %#v", photosCol.Fields.GetByName("photo"))
	}
	statusField, ok := photosCol.Fields.GetByName("status").(*core.SelectField)
	if !ok || !statusField.Required || statusField.MaxSelect != 1 || !slices.Equal(statusField.Values, []string{"visible", "hidden"}) {
		t.Fatalf("unexpected status field: %#v", photosCol.Fields.GetByName("status"))
	}
	rcField, ok := photosCol.Fields.GetByName("report_count").(*core.NumberField)
	if !ok || rcField.Min == nil || *rcField.Min != 0 || !rcField.OnlyInt {
		t.Fatalf("unexpected report_count field: %#v", photosCol.Fields.GetByName("report_count"))
	}
	if _, ok := photosCol.Fields.GetByName("created").(*core.AutodateField); !ok {
		t.Fatal("missing created AutodateField")
	}
	if _, ok := photosCol.Fields.GetByName("updated").(*core.AutodateField); !ok {
		t.Fatal("missing updated AutodateField")
	}

	hasTrailAuthorIdx := false
	hasTrailStatusCreatedIdx := false
	for _, idx := range photosCol.Indexes {
		if strings.Contains(idx, "UNIQUE") && strings.Contains(idx, "`trail`") && strings.Contains(idx, "`author`") {
			hasTrailAuthorIdx = true
		}
		if strings.Contains(idx, "`trail`") && strings.Contains(idx, "`status`") && strings.Contains(idx, "`created`") {
			hasTrailStatusCreatedIdx = true
		}
	}
	if !hasTrailAuthorIdx || !hasTrailStatusCreatedIdx {
		t.Fatalf("missing expected indexes on trail_start_photos: %v", photosCol.Indexes)
	}

	// Verify trail_start_photo_reports schema and rules.
	reportsCol, err := app.FindCollectionByNameOrId("trail_start_photo_reports")
	if err != nil {
		t.Fatalf("find trail_start_photo_reports: %v", err)
	}
	if reportsCol.ListRule != nil || reportsCol.ViewRule != nil || reportsCol.CreateRule != nil || reportsCol.UpdateRule != nil || reportsCol.DeleteRule != nil {
		t.Fatal("trail_start_photo_reports rules must all be nil")
	}
	photoIDField, ok := reportsCol.Fields.GetByName("photo_id").(*core.RelationField)
	if !ok || photoIDField.CollectionId != photosCol.Id || !photoIDField.Required || photoIDField.MaxSelect != 1 || !photoIDField.CascadeDelete {
		t.Fatalf("unexpected photo_id field: %#v", reportsCol.Fields.GetByName("photo_id"))
	}
	reporterField, ok := reportsCol.Fields.GetByName("reporter").(*core.RelationField)
	if !ok || reporterField.CollectionId != usersCol.Id || !reporterField.Required || reporterField.MaxSelect != 1 || !reporterField.CascadeDelete {
		t.Fatalf("unexpected reporter field: %#v", reportsCol.Fields.GetByName("reporter"))
	}
	reasonField, ok := reportsCol.Fields.GetByName("reason").(*core.TextField)
	if !ok || reasonField.Max != 120 {
		t.Fatalf("unexpected reason field: %#v", reportsCol.Fields.GetByName("reason"))
	}
	if _, ok := reportsCol.Fields.GetByName("created").(*core.AutodateField); !ok {
		t.Fatal("missing created AutodateField on trail_start_photo_reports")
	}
	hasReportUniqueIdx := false
	for _, idx := range reportsCol.Indexes {
		if strings.Contains(idx, "UNIQUE") && strings.Contains(idx, "`photo_id`") && strings.Contains(idx, "`reporter`") {
			hasReportUniqueIdx = true
		}
	}
	if !hasReportUniqueIdx {
		t.Fatalf("missing unique index on (photo_id, reporter): %v", reportsCol.Indexes)
	}

	// Test unique index enforcement and ListRule/ViewRule via HTTP API.
	alice := createAccountsTestUser(t, app, "sp_alice")
	bob := createAccountsTestUser(t, app, "sp_bob")
	actorsCol, _ := app.FindCollectionByNameOrId("activitypub_actors")
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "sp_trail_author")
	actor.Set("preferred_username", "sp_trail_author")
	actor.Set("iri", "https://trasee.skillfy.ro/api/v1/activitypub/user/sp_trail_author")
	actor.Set("is_local", true)
	if err := app.SaveNoValidate(actor); err != nil {
		t.Fatal(err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Start Photo Mig Trail")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	if err := app.SaveNoValidate(trail); err != nil {
		t.Fatal(err)
	}

	f1, _ := filesystem.NewFileFromBytes(minimalTestJPEG(t), "p1.jpg")
	pVis := core.NewRecord(photosCol)
	pVis.Set("trail", trail.Id)
	pVis.Set("author", alice.Id)
	pVis.Set("photo", f1)
	pVis.Set("status", "visible")
	pVis.Set("report_count", 0)
	if err := app.Save(pVis); err != nil {
		t.Fatalf("save visible start photo: %v", err)
	}

	// Duplicate (trail, author) rejected.
	fDup, _ := filesystem.NewFileFromBytes(minimalTestJPEG(t), "pdup.jpg")
	pDup := core.NewRecord(photosCol)
	pDup.Set("trail", trail.Id)
	pDup.Set("author", alice.Id)
	pDup.Set("photo", fDup)
	pDup.Set("status", "visible")
	if err := app.Save(pDup); err == nil {
		t.Fatal("expected duplicate (trail, author) to fail unique index")
	}

	// Hidden photo excluded from public ListRule/ViewRule.
	f2, _ := filesystem.NewFileFromBytes(minimalTestJPEG(t), "p2.jpg")
	pHid := core.NewRecord(photosCol)
	pHid.Set("trail", trail.Id)
	pHid.Set("author", bob.Id)
	pHid.Set("photo", f2)
	pHid.Set("status", "hidden")
	pHid.Set("report_count", 2)
	if err := app.Save(pHid); err != nil {
		t.Fatalf("save hidden start photo: %v", err)
	}

	mux := newAccountsTestMux(t, app)
	if resp := accountsAPIRequest(t, mux, nil, http.MethodGet, "/api/collections/trail_start_photos/records/"+pHid.Id, nil); resp.Code != http.StatusNotFound {
		t.Fatalf("public view hidden photo = %d, want 404", resp.Code)
	}
	if resp := accountsAPIRequest(t, mux, nil, http.MethodGet, "/api/collections/trail_start_photos/records/"+pVis.Id, nil); resp.Code != http.StatusOK {
		t.Fatalf("public view visible photo = %d, want 200", resp.Code)
	}

	// Clean down removes both collections.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down failed: %v", err)
	}
	for _, name := range []string{"trail_start_photo_reports", "trail_start_photos"} {
		if _, err := app.FindCollectionByNameOrId(name); err == nil {
			t.Fatalf("collection %s must be removed by down migration", name)
		}
	}
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down #2 (idempotent) failed: %v", err)
	}
}
