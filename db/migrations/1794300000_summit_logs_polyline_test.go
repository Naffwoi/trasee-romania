package migrations

import (
	"strings"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestSummitLogsPolylineMigrationRealSchemaUpDownAndLegacyRecords(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1794300000_summit_logs_polyline.go",
	})

	logsBefore, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs before migration: %v", err)
	}
	if logsBefore.Fields.GetByName("polyline") != nil {
		t.Fatal("summit_logs.polyline must not exist before migration")
	}
	if logsBefore.Fields.GetByName("show_start") != nil {
		t.Fatal("summit_logs.show_start must not exist before migration")
	}

	// Seed a legacy summit_logs record before running the migration.
	user := createAccountsTestUser(t, app, "poly_legacy_user")
	actor := createModerationTestActor(t, app, user, "poly_legacy_user")
	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Legacy Polyline Trail")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	if err := app.SaveNoValidate(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}

	legacyLog := core.NewRecord(logsBefore)
	legacyLog.Set("trail", trail.Id)
	legacyLog.Set("author", actor.Id)
	legacyLog.Set("text", "Old ascent before RD6 polyline migration")
	if err := app.Save(legacyLog); err != nil {
		t.Fatalf("save legacy summit_log: %v", err)
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1794300000_summit_logs_polyline.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1794300000_summit_logs_polyline.go not registered")
	}

	// Up + idempotent re-run.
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
	polyField, ok := logsCol.Fields.GetByName("polyline").(*core.TextField)
	if !ok || polyField == nil || polyField.Max != 100000 || polyField.Required {
		t.Fatalf("unexpected summit_logs.polyline field: %#v", logsCol.Fields.GetByName("polyline"))
	}
	showStartField, ok := logsCol.Fields.GetByName("show_start").(*core.BoolField)
	if !ok || showStartField == nil || showStartField.Required {
		t.Fatalf("unexpected summit_logs.show_start field: %#v", logsCol.Fields.GetByName("show_start"))
	}

	// Legacy summit_logs record without polyline reads fine.
	reloadedLegacy, err := app.FindRecordById("summit_logs", legacyLog.Id)
	if err != nil {
		t.Fatalf("reload legacy summit_log: %v", err)
	}
	if reloadedLegacy.GetString("text") != "Old ascent before RD6 polyline migration" {
		t.Fatalf("legacy text corrupted: %q", reloadedLegacy.GetString("text"))
	}
	if reloadedLegacy.GetString("polyline") != "" {
		t.Fatalf("legacy polyline = %q, want empty", reloadedLegacy.GetString("polyline"))
	}
	if reloadedLegacy.GetBool("show_start") {
		t.Fatal("legacy show_start expected false default in SQLite")
	}

	// New summit_logs record persists polyline & show_start cleanly.
	newLog := core.NewRecord(logsCol)
	newLog.Set("trail", trail.Id)
	newLog.Set("author", actor.Id)
	newLog.Set("text", "Fresh ascent with encoded polyline")
	newLog.Set("polyline", "_p~iF~ps|U_ulLnnqC_mqNvxq`@")
	newLog.Set("show_start", true)
	if err := app.Save(newLog); err != nil {
		t.Fatalf("save new summit_log with polyline: %v", err)
	}
	reloadedNew, err := app.FindRecordById("summit_logs", newLog.Id)
	if err != nil {
		t.Fatalf("reload new summit_log: %v", err)
	}
	if reloadedNew.GetString("polyline") != "_p~iF~ps|U_ulLnnqC_mqNvxq`@" || !reloadedNew.GetBool("show_start") {
		t.Fatalf("unexpected persisted polyline/show_start: poly=%q show_start=%v", reloadedNew.GetString("polyline"), reloadedNew.GetBool("show_start"))
	}

	// Oversized polyline (> 100000 chars) rejected by field Max constraint.
	tooLong := core.NewRecord(logsCol)
	tooLong.Set("trail", trail.Id)
	tooLong.Set("author", actor.Id)
	tooLong.Set("polyline", strings.Repeat("a", 100001))
	if err := app.Save(tooLong); err == nil {
		t.Fatal("expected polyline exceeding 100000 chars to fail validation")
	}

	// Down + idempotent re-run cleanly removes both fields while preserving legacy rows.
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
	if logsAfterDown.Fields.GetByName("polyline") != nil || logsAfterDown.Fields.GetByName("show_start") != nil {
		t.Fatal("down must remove both polyline and show_start from summit_logs")
	}
	legacyAfterDown, err := app.FindRecordById("summit_logs", legacyLog.Id)
	if err != nil || legacyAfterDown.GetString("text") != "Old ascent before RD6 polyline migration" {
		t.Fatalf("legacy record unreadable after down: err=%v", err)
	}
}

func TestSummitLogsPolylineMigrationWithIsolatedApp(t *testing.T) {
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

	oldRec := core.NewRecord(logsCol)
	oldRec.Set("text", "pre-migration record")
	if err := app.Save(oldRec); err != nil {
		t.Fatalf("save old record: %v", err)
	}

	if err := upSummitLogsPolyline1794300000(app); err != nil {
		t.Fatalf("up failed: %v", err)
	}

	col, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs: %v", err)
	}
	if pf, ok := col.Fields.GetByName("polyline").(*core.TextField); !ok || pf.Max != 100000 {
		t.Fatalf("missing or invalid polyline field: %#v", col.Fields.GetByName("polyline"))
	}
	if _, ok := col.Fields.GetByName("show_start").(*core.BoolField); !ok {
		t.Fatalf("missing show_start field: %#v", col.Fields.GetByName("show_start"))
	}

	gotOld, err := app.FindRecordById("summit_logs", oldRec.Id)
	if err != nil {
		t.Fatalf("read old record after up: %v", err)
	}
	if gotOld.GetString("text") != "pre-migration record" || gotOld.GetString("polyline") != "" {
		t.Fatalf("unexpected old record values: text=%q polyline=%q", gotOld.GetString("text"), gotOld.GetString("polyline"))
	}

	if err := downSummitLogsPolyline1794300000(app); err != nil {
		t.Fatalf("down failed: %v", err)
	}
	col, err = app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs after down: %v", err)
	}
	if col.Fields.GetByName("polyline") != nil || col.Fields.GetByName("show_start") != nil {
		t.Fatal("fields still present after down")
	}
}
