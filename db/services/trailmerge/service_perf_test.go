package trailmerge

import (
	"testing"

	"github.com/pocketbase/pocketbase/core"
	pbtests "github.com/pocketbase/pocketbase/tests"
	"github.com/twpayne/go-polyline"
)

func TestManualSuggestBatchedCountsAndCachedCoords(t *testing.T) {
	app, err := pbtests.NewTestApp(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(app.Cleanup)

	actors := core.NewBaseCollection("activitypub_actors")
	actors.Fields.Add(&core.TextField{Name: "preferred_username"}, &core.BoolField{Name: "is_local"}, &core.TextField{Name: "domain"})
	if err := app.Save(actors); err != nil {
		t.Fatal(err)
	}

	trails := core.NewBaseCollection("trails")
	trails.Fields.Add(
		&core.TextField{Name: "name"},
		&core.TextField{Name: "description"},
		&core.TextField{Name: "polyline"},
		&core.TextField{Name: "gpx"},
		&core.RelationField{Name: "author", CollectionId: actors.Id, MaxSelect: 1},
		&core.DateField{Name: "created"},
	)
	if err := app.Save(trails); err != nil {
		t.Fatal(err)
	}

	for _, name := range []string{"summit_logs", "comments", "trail_like", "trail_external_reference", "waypoints", "trail_share"} {
		col := core.NewBaseCollection(name)
		col.Fields.Add(
			&core.RelationField{Name: "trail", CollectionId: trails.Id, MaxSelect: 1},
			&core.RelationField{Name: "author", CollectionId: actors.Id, MaxSelect: 1},
			&core.RelationField{Name: "actor", CollectionId: actors.Id, MaxSelect: 1},
			&core.TextField{Name: "text"},
			&core.TextField{Name: "permission"},
		)
		if err := app.Save(col); err != nil {
			t.Fatal(err)
		}
	}

	actor := core.NewRecord(actors)
	actor.Set("preferred_username", "merge-owner")
	actor.Set("is_local", true)
	if err := app.Save(actor); err != nil {
		t.Fatal(err)
	}

	poly := string(polyline.EncodeCoords([][]float64{{45.408, 25.542}, {45.420, 25.550}}))

	t1 := core.NewRecord(trails)
	t1.Set("name", "Trail A")
	t1.Set("author", actor.Id)
	t1.Set("polyline", poly)
	if err := app.Save(t1); err != nil {
		t.Fatal(err)
	}

	t2 := core.NewRecord(trails)
	t2.Set("name", "Trail B")
	t2.Set("author", actor.Id)
	t2.Set("polyline", poly)
	if err := app.Save(t2); err != nil {
		t.Fatal(err)
	}

	// Add a comment on t2 so batched counts rank t2 above t1.
	commentsCol, err := app.FindCollectionByNameOrId("comments")
	if err != nil {
		t.Fatal(err)
	}
	comment := core.NewRecord(commentsCol)
	comment.Set("trail", t2.Id)
	comment.Set("author", actor.Id)
	comment.Set("text", "Great trail conditions")
	if err := app.Save(comment); err != nil {
		t.Fatal(err)
	}

	resp, err := Suggest(app, actor.Id, SuggestRequest{
		Mode:     SuggestModeManualSelection,
		TrailIDs: []string{t1.Id, t2.Id},
	})
	if err != nil {
		t.Fatalf("Suggest error: %v", err)
	}
	if resp.TargetTrailID != t2.Id {
		t.Fatalf("TargetTrailID = %q, want %q", resp.TargetTrailID, t2.Id)
	}
	if len(resp.Candidates) != 2 {
		t.Fatalf("expected 2 candidates, got %d", len(resp.Candidates))
	}
	for _, c := range resp.Candidates {
		if len(c.Warnings) != 0 {
			t.Fatalf("expected 0 geometry warnings for identical polylines, got %v", c.Warnings)
		}
	}
}
