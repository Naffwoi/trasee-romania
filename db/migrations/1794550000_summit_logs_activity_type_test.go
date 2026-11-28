package migrations

import (
	"slices"
	"strconv"
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestAllMigrationTimestampsAreUnique(t *testing.T) {
	items := core.AppMigrations.Items()
	if len(items) == 0 {
		t.Fatal("expected registered app migrations, got none")
	}

	// Historical committed migrations that already shipped with shared timestamp
	// prefixes; renaming them would break existing _migrations tables. No new
	// timestamp collisions may be added anywhere, including under these prefixes.
	legacyDuplicateTimestamps := map[string][]string{
		"1789200000": {
			"1789200000_add_full_sync_completed.go",
			"1789200000_api_tokens_user_cascade_delete.go",
		},
		"1789200003": {
			"1789200003_guard_anonymous_write_rules.go",
			"1789200003_updated_summit_logs_link_share.go",
		},
		"1791713195": {
			"1791713195_activitypub_actors_user_lookup_index.go",
			"1791713195_add_activity_object_id_index.go",
		},
		"1791713196": {
			"1791713196_activitypub_actors_handle_lookup_index.go",
			"1791713196_add_feed_actor_type_item_unique_index.go",
		},
		"1792200000": {
			"1792200000_add_sos_relay_fields.go",
			"1792200000_add_trail_reports_photo.go",
		},
	}

	seenFiles := make(map[string]struct{}, len(items))
	byPrefix := make(map[string][]string, len(items))
	for _, mig := range items {
		if _, dupFile := seenFiles[mig.File]; dupFile {
			t.Errorf("duplicate migration file registered: %q", mig.File)
		}
		seenFiles[mig.File] = struct{}{}

		prefix, _, ok := strings.Cut(mig.File, "_")
		if !ok || prefix == "" {
			t.Errorf("migration %q is missing timestamp prefix before '_'", mig.File)
			continue
		}
		if _, err := strconv.ParseInt(prefix, 10, 64); err != nil {
			t.Errorf("migration %q has non-numeric timestamp prefix %q: %v", mig.File, prefix, err)
			continue
		}
		byPrefix[prefix] = append(byPrefix[prefix], mig.File)
	}

	for prefix, files := range byPrefix {
		if len(files) <= 1 {
			continue
		}
		slices.Sort(files)
		if allowed, ok := legacyDuplicateTimestamps[prefix]; ok && slices.Equal(files, allowed) {
			continue
		}
		t.Errorf("duplicate migration timestamp prefix %s shared by %v", prefix, files)
	}
}

func TestSummitLogsActivityTypeMigrationWithIsolatedApp(t *testing.T) {
	app := core.NewBaseApp(core.BaseAppConfig{DataDir: t.TempDir()})
	app.Settings().Logs.MaxDays = 0
	if err := app.Bootstrap(); err != nil {
		t.Fatalf("bootstrap app: %v", err)
	}
	t.Cleanup(func() { _ = app.ResetBootstrapState() })

	logsCol := core.NewBaseCollection("summit_logs")
	logsCol.Fields.Add(&core.TextField{Name: "text"})
	if err := app.Save(logsCol); err != nil {
		t.Fatalf("create summit_logs: %v", err)
	}

	// Legacy record created before activity_type exists.
	legacyRec := core.NewRecord(logsCol)
	legacyRec.Set("text", "Pre-migration legacy summit log")
	if err := app.Save(legacyRec); err != nil {
		t.Fatalf("save legacy summit_log: %v", err)
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1794550000_summit_logs_activity_type.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1794550000_summit_logs_activity_type.go not registered")
	}

	// Up + idempotent re-run.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #1 failed: %v", err)
	}
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #2 (idempotent) failed: %v", err)
	}

	col, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs after up: %v", err)
	}
	field, ok := col.Fields.GetByName("activity_type").(*core.SelectField)
	if !ok || field == nil {
		t.Fatalf("activity_type must be a SelectField, got %T", col.Fields.GetByName("activity_type"))
	}
	wantValues := []string{"hike", "ski_touring", "resort_ski", "snowshoe"}
	if !slices.Equal(field.Values, wantValues) || field.MaxSelect != 1 || field.Required {
		t.Fatalf("unexpected activity_type field config: values=%v maxSelect=%d required=%v", field.Values, field.MaxSelect, field.Required)
	}

	// Legacy record without activity_type reads cleanly.
	gotLegacy, err := app.FindRecordById("summit_logs", legacyRec.Id)
	if err != nil {
		t.Fatalf("reload legacy summit_log: %v", err)
	}
	if gotLegacy.GetString("text") != "Pre-migration legacy summit log" {
		t.Fatalf("legacy text = %q, want %q", gotLegacy.GetString("text"), "Pre-migration legacy summit log")
	}
	if gotLegacy.GetString("activity_type") != "" {
		t.Fatalf("legacy activity_type = %q, want empty", gotLegacy.GetString("activity_type"))
	}

	// All valid activity_type values pass validation and persist cleanly.
	for _, val := range wantValues {
		rec := core.NewRecord(col)
		rec.Set("text", "log-"+val)
		rec.Set("activity_type", val)
		if err := app.Save(rec); err != nil {
			t.Fatalf("expected valid activity_type %q to pass validation, got error: %v", val, err)
		}
		reloaded, err := app.FindRecordById("summit_logs", rec.Id)
		if err != nil {
			t.Fatalf("reload record for %q: %v", val, err)
		}
		if reloaded.GetString("activity_type") != val {
			t.Fatalf("reloaded activity_type = %q, want %q", reloaded.GetString("activity_type"), val)
		}
	}

	// Invalid activity_type value fails validation.
	invalidRec := core.NewRecord(col)
	invalidRec.Set("text", "invalid activity")
	invalidRec.Set("activity_type", "paragliding")
	if err := app.Save(invalidRec); err == nil {
		t.Fatal("expected invalid activity_type \"paragliding\" to fail validation")
	}

	// Down + idempotent re-run cleanly removes activity_type and keeps legacy records readable.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down #1 failed: %v", err)
	}
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down #2 (idempotent) failed: %v", err)
	}
	colAfterDown, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs after down: %v", err)
	}
	if colAfterDown.Fields.GetByName("activity_type") != nil {
		t.Fatal("down must remove activity_type from summit_logs")
	}
	legacyAfterDown, err := app.FindRecordById("summit_logs", legacyRec.Id)
	if err != nil || legacyAfterDown.GetString("text") != "Pre-migration legacy summit log" {
		t.Fatalf("legacy record unreadable after down: err=%v", err)
	}
}

func TestSummitLogsActivityTypeMigrationRealSchemaUpDownAndValidation(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1794550000_summit_logs_activity_type.go",
	})

	logsBefore, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs before migration: %v", err)
	}
	if logsBefore.Fields.GetByName("activity_type") != nil {
		t.Fatal("summit_logs.activity_type must not exist before migration")
	}

	user := createAccountsTestUser(t, app, "act_type_legacy_user")
	actor := createModerationTestActor(t, app, user, "act_type_legacy_user")
	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Legacy Activity Type Trail")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	if err := app.SaveNoValidate(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}

	legacyLog := core.NewRecord(logsBefore)
	legacyLog.Set("trail", trail.Id)
	legacyLog.Set("author", actor.Id)
	legacyLog.Set("text", "Old ascent before RD12 activity_type migration")
	if err := app.Save(legacyLog); err != nil {
		t.Fatalf("save legacy summit_log: %v", err)
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1794550000_summit_logs_activity_type.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1794550000_summit_logs_activity_type.go not registered")
	}

	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #1 failed: %v", err)
	}
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up #2 (idempotent) failed: %v", err)
	}

	logsCol, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs after up: %v", err)
	}
	field, ok := logsCol.Fields.GetByName("activity_type").(*core.SelectField)
	wantValues := []string{"hike", "ski_touring", "resort_ski", "snowshoe"}
	if !ok || field == nil || !slices.Equal(field.Values, wantValues) || field.MaxSelect != 1 || field.Required {
		t.Fatalf("unexpected summit_logs.activity_type field: %#v", logsCol.Fields.GetByName("activity_type"))
	}

	reloadedLegacy, err := app.FindRecordById("summit_logs", legacyLog.Id)
	if err != nil {
		t.Fatalf("reload legacy summit_log: %v", err)
	}
	if reloadedLegacy.GetString("text") != "Old ascent before RD12 activity_type migration" {
		t.Fatalf("legacy text corrupted: %q", reloadedLegacy.GetString("text"))
	}
	if reloadedLegacy.GetString("activity_type") != "" {
		t.Fatalf("legacy activity_type = %q, want empty", reloadedLegacy.GetString("activity_type"))
	}

	for _, val := range wantValues {
		rec := core.NewRecord(logsCol)
		rec.Set("trail", trail.Id)
		rec.Set("author", actor.Id)
		rec.Set("text", "Ascent "+val)
		rec.Set("activity_type", val)
		if err := app.Save(rec); err != nil {
			t.Fatalf("save summit_log with valid activity_type %q: %v", val, err)
		}
		reloaded, err := app.FindRecordById("summit_logs", rec.Id)
		if err != nil {
			t.Fatalf("reload summit_log %q: %v", val, err)
		}
		if reloaded.GetString("activity_type") != val {
			t.Fatalf("activity_type = %q, want %q", reloaded.GetString("activity_type"), val)
		}
	}

	invalidLog := core.NewRecord(logsCol)
	invalidLog.Set("trail", trail.Id)
	invalidLog.Set("author", actor.Id)
	invalidLog.Set("text", "Invalid sport")
	invalidLog.Set("activity_type", "paragliding")
	if err := app.Save(invalidLog); err == nil {
		t.Fatal("expected activity_type \"paragliding\" to fail validation")
	}

	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down #1 failed: %v", err)
	}
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down #2 (idempotent) failed: %v", err)
	}
	logsAfterDown, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs after down: %v", err)
	}
	if logsAfterDown.Fields.GetByName("activity_type") != nil {
		t.Fatal("down must remove activity_type from summit_logs")
	}
	legacyAfterDown, err := app.FindRecordById("summit_logs", legacyLog.Id)
	if err != nil || legacyAfterDown.GetString("text") != "Old ascent before RD12 activity_type migration" {
		t.Fatalf("legacy record unreadable after down: err=%v", err)
	}
}
