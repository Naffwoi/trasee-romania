package migrations

import (
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func TestVerifiedAscentsAndReviewsMigrationAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1793700000_verified_ascents_and_reviews.go",
	})

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}
	u := core.NewRecord(usersCol)
	u.SetEmail("mig-verified@example.com")
	u.SetPassword("StrongPass123!")
	u.Set("username", "migverifieduser")
	if err := app.Save(u); err != nil {
		t.Fatalf("save user: %v", err)
	}

	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find actors: %v", err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("actor_type", "person")
	actor.Set("user", u.Id)
	actor.Set("username", "migverifieduser")
	actor.Set("preferred_username", "migverifieduser")
	actor.Set("domain", "trasee.skillfy.ro")
	actor.Set("is_local", true)
	actor.Set("iri", "https://trasee.skillfy.ro/api/v1/activitypub/user/migverifieduser")
	actor.Set("inbox", "https://trasee.skillfy.ro/api/v1/activitypub/user/migverifieduser/inbox")
	actor.Set("outbox", "https://trasee.skillfy.ro/api/v1/activitypub/user/migverifieduser/outbox")
	actor.Set("followers", "https://trasee.skillfy.ro/api/v1/activitypub/user/migverifieduser/followers")
	actor.Set("following", "https://trasee.skillfy.ro/api/v1/activitypub/user/migverifieduser/following")
	actor.Set("public_key", "-----BEGIN PUBLIC KEY-----\ntest\n-----END PUBLIC KEY-----")
	if err := app.Save(actor); err != nil {
		t.Fatalf("save actor: %v", err)
	}

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Babele - Omu")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("difficulty", "moderate")
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}

	commentsBefore, err := app.FindCollectionByNameOrId("comments")
	if err != nil {
		t.Fatalf("find comments before: %v", err)
	}
	legacyComment := core.NewRecord(commentsBefore)
	legacyComment.Set("trail", trail.Id)
	legacyComment.Set("author", actor.Id)
	legacyComment.Set("rating", 5)
	legacyComment.Set("text", "Pre-migration review")
	if err := app.Save(legacyComment); err != nil {
		t.Fatalf("save legacy comment: %v", err)
	}

	logsBefore, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs before: %v", err)
	}
	legacyLog := core.NewRecord(logsBefore)
	legacyLog.Set("trail", trail.Id)
	legacyLog.Set("author", actor.Id)
	legacyLog.Set("date", "2026-11-20 10:00:00.000Z")
	legacyLog.Set("ascent_seconds", 5400)
	legacyLog.Set("ascent_verified", true)
	if err := app.Save(legacyLog); err != nil {
		t.Fatalf("save legacy log: %v", err)
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1793700000_verified_ascents_and_reviews.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1793700000_verified_ascents_and_reviews.go not registered")
	}

	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up: %v", err)
	}

	// Verify comments schema.
	commentsCol, err := app.FindCollectionByNameOrId("comments")
	if err != nil {
		t.Fatalf("find comments: %v", err)
	}
	if f, ok := commentsCol.Fields.GetByName("gps_verified").(*core.BoolField); !ok || f.Required {
		t.Fatalf("comments.gps_verified must be optional BoolField, got %+v", commentsCol.Fields.GetByName("gps_verified"))
	}
	if f, ok := commentsCol.Fields.GetByName("coverage_ratio").(*core.NumberField); !ok || f.Required || f.Min == nil || *f.Min != 0 || f.Max == nil || *f.Max != 1 {
		t.Fatalf("comments.coverage_ratio must be NumberField[0..1], got %+v", commentsCol.Fields.GetByName("coverage_ratio"))
	}
	if f, ok := commentsCol.Fields.GetByName("verified_summit_log_id").(*core.TextField); !ok || f.Required || f.Max != 64 {
		t.Fatalf("comments.verified_summit_log_id must be TextField(max=64), got %+v", commentsCol.Fields.GetByName("verified_summit_log_id"))
	}

	// Verify summit_logs schema (and ascent_* untouched).
	logsCol, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs: %v", err)
	}
	if _, ok := logsCol.Fields.GetByName("ascent_seconds").(*core.NumberField); !ok {
		t.Fatal("summit_logs.ascent_seconds missing after migration")
	}
	if _, ok := logsCol.Fields.GetByName("ascent_verified").(*core.BoolField); !ok {
		t.Fatal("summit_logs.ascent_verified missing after migration")
	}
	if f, ok := logsCol.Fields.GetByName("gps_verified").(*core.BoolField); !ok || f.Required {
		t.Fatalf("summit_logs.gps_verified must be optional BoolField, got %+v", logsCol.Fields.GetByName("gps_verified"))
	}
	if f, ok := logsCol.Fields.GetByName("coverage_ratio").(*core.NumberField); !ok || f.Required || f.Min == nil || *f.Min != 0 || f.Max == nil || *f.Max != 1 {
		t.Fatalf("summit_logs.coverage_ratio must be NumberField[0..1], got %+v", logsCol.Fields.GetByName("coverage_ratio"))
	}

	// Legacy records intact.
	reloadedComment, err := app.FindRecordById("comments", legacyComment.Id)
	if err != nil {
		t.Fatalf("reload legacy comment: %v", err)
	}
	if reloadedComment.GetBool("gps_verified") || reloadedComment.GetFloat("coverage_ratio") != 0 {
		t.Fatalf("unexpected legacy comment verification defaults: %v %v", reloadedComment.GetBool("gps_verified"), reloadedComment.GetFloat("coverage_ratio"))
	}

	reloadedLog, err := app.FindRecordById("summit_logs", legacyLog.Id)
	if err != nil {
		t.Fatalf("reload legacy log: %v", err)
	}
	if !reloadedLog.GetBool("ascent_verified") || reloadedLog.GetInt("ascent_seconds") != 5400 {
		t.Fatalf("legacy ascent fields corrupted: sec=%d verified=%v", reloadedLog.GetInt("ascent_seconds"), reloadedLog.GetBool("ascent_verified"))
	}

	// Bounds checks for coverage_ratio [0, 1].
	validComment := core.NewRecord(commentsCol)
	validComment.Set("trail", trail.Id)
	validComment.Set("author", actor.Id)
	validComment.Set("gps_verified", true)
	validComment.Set("coverage_ratio", 0.85)
	validComment.Set("verified_summit_log_id", legacyLog.Id)
	if err := app.Save(validComment); err != nil {
		t.Fatalf("save valid verified comment: %v", err)
	}

	for _, bad := range []float64{-0.1, 1.05} {
		badComment := core.NewRecord(commentsCol)
		badComment.Set("trail", trail.Id)
		badComment.Set("author", actor.Id)
		badComment.Set("coverage_ratio", bad)
		if err := app.Save(badComment); err == nil {
			t.Fatalf("expected comments.coverage_ratio=%v to fail validation", bad)
		}

		badLog := core.NewRecord(logsCol)
		badLog.Set("trail", trail.Id)
		badLog.Set("author", actor.Id)
		badLog.Set("date", "2026-11-20 10:00:00.000Z")
		badLog.Set("coverage_ratio", bad)
		if err := app.Save(badLog); err == nil {
			t.Fatalf("expected summit_logs.coverage_ratio=%v to fail validation", bad)
		}
	}

	// Idempotent Up.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("idempotent up: %v", err)
	}

	// Clean Down + idempotent Down.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down: %v", err)
	}
	commentsAfterDown, _ := app.FindCollectionByNameOrId("comments")
	for _, fname := range []string{"gps_verified", "coverage_ratio", "verified_summit_log_id"} {
		if commentsAfterDown.Fields.GetByName(fname) != nil {
			t.Fatalf("comments.%s must be removed by down", fname)
		}
	}
	logsAfterDown, _ := app.FindCollectionByNameOrId("summit_logs")
	for _, fname := range []string{"gps_verified", "coverage_ratio"} {
		if logsAfterDown.Fields.GetByName(fname) != nil {
			t.Fatalf("summit_logs.%s must be removed by down", fname)
		}
	}
	if logsAfterDown.Fields.GetByName("ascent_verified") == nil {
		t.Fatal("down must NOT remove summit_logs.ascent_verified")
	}

	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("idempotent down: %v", err)
	}
}
