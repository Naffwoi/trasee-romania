package migrations

import (
	"slices"
	"testing"

	"pocketbase/internal/realschema"

	"github.com/pocketbase/pocketbase/core"
)

func ptrVal(s *string) string {
	if s == nil {
		return "<nil>"
	}
	return *s
}

func TestReviewsAscentsMigrationSchemaExistingCommentsAndDown(t *testing.T) {
	app := realschema.NewApp(t, core.AppMigrations.Items(), realschema.Options{
		Origin:     "https://trasee.skillfy.ro",
		StopBefore: "1793120000_reviews_ascents.go",
	})

	// Snapshot existing collection rules before migration.
	trailsBefore, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails before migration: %v", err)
	}
	wantTrailRules := [5]string{
		ptrVal(trailsBefore.ListRule),
		ptrVal(trailsBefore.ViewRule),
		ptrVal(trailsBefore.CreateRule),
		ptrVal(trailsBefore.UpdateRule),
		ptrVal(trailsBefore.DeleteRule),
	}

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}
	u := core.NewRecord(usersCol)
	u.SetEmail("mig-review@example.com")
	u.SetPassword("StrongPass123!")
	u.Set("username", "migreviewuser")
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
	actor.Set("username", "migreviewuser")
	actor.Set("preferred_username", "migreviewuser")
	actor.Set("domain", "trasee.skillfy.ro")
	actor.Set("is_local", true)
	actor.Set("iri", "https://trasee.skillfy.ro/api/v1/activitypub/user/migreviewuser")
	actor.Set("inbox", "https://trasee.skillfy.ro/api/v1/activitypub/user/migreviewuser/inbox")
	actor.Set("outbox", "https://trasee.skillfy.ro/api/v1/activitypub/user/migreviewuser/outbox")
	actor.Set("followers", "https://trasee.skillfy.ro/api/v1/activitypub/user/migreviewuser/followers")
	actor.Set("following", "https://trasee.skillfy.ro/api/v1/activitypub/user/migreviewuser/following")
	actor.Set("public_key", "-----BEGIN PUBLIC KEY-----\ntest\n-----END PUBLIC KEY-----")
	if err := app.Save(actor); err != nil {
		t.Fatalf("save actor: %v", err)
	}

	trail := core.NewRecord(trailsBefore)
	trail.Set("name", "Jepii Mici")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("difficulty", "difficult")
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail before migration: %v", err)
	}

	commentsBefore, err := app.FindCollectionByNameOrId("comments")
	if err != nil {
		t.Fatalf("find comments before migration: %v", err)
	}
	existingComment := core.NewRecord(commentsBefore)
	existingComment.Set("trail", trail.Id)
	existingComment.Set("author", actor.Id)
	existingComment.Set("text", "Legacy comment without rating")
	if err := app.Save(existingComment); err != nil {
		t.Fatalf("save legacy comment: %v", err)
	}

	var up, down func(core.App) error
	for _, mig := range core.AppMigrations.Items() {
		if mig.File == "1793120000_reviews_ascents.go" {
			up, down = mig.Up, mig.Down
		}
	}
	if up == nil || down == nil {
		t.Fatal("migration 1793120000_reviews_ascents.go not registered")
	}

	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("up: %v", err)
	}

	// 1. Verify comments fields (rating + conditions) and existing comment preservation.
	commentsCol, err := app.FindCollectionByNameOrId("comments")
	if err != nil {
		t.Fatalf("find comments: %v", err)
	}
	ratingField, ok := commentsCol.Fields.GetByName("rating").(*core.NumberField)
	if !ok {
		t.Fatalf("comments.rating must be NumberField, got %T", commentsCol.Fields.GetByName("rating"))
	}
	if ratingField.Required || !ratingField.OnlyInt || ratingField.Min == nil || *ratingField.Min != 1 || ratingField.Max == nil || *ratingField.Max != 5 {
		t.Fatalf("unexpected comments.rating config: %+v", ratingField)
	}

	wantConditions := []string{
		"marcaj_bun",
		"marcaj_sters",
		"noroi",
		"gheata",
		"zapada",
		"copac_cazut",
		"izvorul_curge",
		"aglomerat",
		"liniste",
	}
	condField, ok := commentsCol.Fields.GetByName("conditions").(*core.SelectField)
	if !ok {
		t.Fatalf("comments.conditions must be SelectField, got %T", commentsCol.Fields.GetByName("conditions"))
	}
	if condField.Required || condField.MaxSelect != 9 || !slices.Equal(condField.Values, wantConditions) {
		t.Fatalf("unexpected comments.conditions config: %+v", condField)
	}

	reloadedExisting, err := app.FindRecordById("comments", existingComment.Id)
	if err != nil {
		t.Fatalf("reload legacy comment: %v", err)
	}
	if got := reloadedExisting.GetInt("rating"); got != 0 {
		t.Fatalf("legacy comment rating = %d, want 0", got)
	}
	if got := reloadedExisting.GetStringSlice("conditions"); len(got) != 0 {
		t.Fatalf("legacy comment conditions = %v, want empty", got)
	}

	// Optional rating (omitted) still saves cleanly.
	unrated := core.NewRecord(commentsCol)
	unrated.Set("trail", trail.Id)
	unrated.Set("author", actor.Id)
	unrated.Set("text", "Just conditions")
	unrated.Set("conditions", []string{"marcaj_bun", "izvorul_curge"})
	if err := app.Save(unrated); err != nil {
		t.Fatalf("save comment without rating: %v", err)
	}

	// Valid rating 1..5 + all 9 conditions saves cleanly.
	rated := core.NewRecord(commentsCol)
	rated.Set("trail", trail.Id)
	rated.Set("author", actor.Id)
	rated.Set("rating", 5)
	rated.Set("conditions", wantConditions)
	if err := app.Save(rated); err != nil {
		t.Fatalf("save valid rated comment: %v", err)
	}

	// Invalid ratings (6, -1, 3.5) must be rejected.
	for _, badRating := range []float64{6, -1, 3.5} {
		bad := core.NewRecord(commentsCol)
		bad.Set("trail", trail.Id)
		bad.Set("author", actor.Id)
		bad.Set("rating", badRating)
		if err := app.Save(bad); err == nil {
			t.Fatalf("expected rating=%v to fail validation", badRating)
		}
	}

	// 2. Verify summit_logs fields.
	logsCol, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs: %v", err)
	}
	if f, ok := logsCol.Fields.GetByName("ascent_seconds").(*core.NumberField); !ok || f.Required {
		t.Fatalf("summit_logs.ascent_seconds must be optional NumberField, got %+v", logsCol.Fields.GetByName("ascent_seconds"))
	}
	if _, ok := logsCol.Fields.GetByName("ascent_verified").(*core.BoolField); !ok {
		t.Fatalf("summit_logs.ascent_verified must be BoolField, got %T", logsCol.Fields.GetByName("ascent_verified"))
	}

	// 3. Verify trails fields and unchanged rules.
	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	for _, fname := range []string{"rating_avg", "rating_count", "ascent_count"} {
		if _, ok := trailsCol.Fields.GetByName(fname).(*core.NumberField); !ok {
			t.Fatalf("trails.%s must be NumberField, got %T", fname, trailsCol.Fields.GetByName(fname))
		}
	}
	gotTrailRules := [5]string{
		ptrVal(trailsCol.ListRule),
		ptrVal(trailsCol.ViewRule),
		ptrVal(trailsCol.CreateRule),
		ptrVal(trailsCol.UpdateRule),
		ptrVal(trailsCol.DeleteRule),
	}
	if gotTrailRules != wantTrailRules {
		t.Fatalf("trails rules changed: got %v, want %v", gotTrailRules, wantTrailRules)
	}

	// Idempotent Up.
	if err := app.RunInTransaction(up); err != nil {
		t.Fatalf("idempotent up: %v", err)
	}

	// Down cleanly removes added fields and is idempotent.
	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("down: %v", err)
	}
	commentsAfterDown, _ := app.FindCollectionByNameOrId("comments")
	for _, fname := range []string{"rating", "conditions"} {
		if commentsAfterDown.Fields.GetByName(fname) != nil {
			t.Fatalf("comments.%s must be removed by down", fname)
		}
	}
	logsAfterDown, _ := app.FindCollectionByNameOrId("summit_logs")
	for _, fname := range []string{"ascent_seconds", "ascent_verified"} {
		if logsAfterDown.Fields.GetByName(fname) != nil {
			t.Fatalf("summit_logs.%s must be removed by down", fname)
		}
	}
	trailsAfterDown, _ := app.FindCollectionByNameOrId("trails")
	for _, fname := range []string{"rating_avg", "rating_count", "ascent_count"} {
		if trailsAfterDown.Fields.GetByName(fname) != nil {
			t.Fatalf("trails.%s must be removed by down", fname)
		}
	}

	if err := app.RunInTransaction(down); err != nil {
		t.Fatalf("idempotent down: %v", err)
	}
}
