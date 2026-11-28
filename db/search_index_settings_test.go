package main

import (
	"slices"
	"testing"

	"github.com/pocketbase/pocketbase/core"

	"pocketbase/util"
)

// Cluster tiles page through every public trail with limit/offset, so the
// trails index must allow paginating far past Meilisearch's default 1000 hits.
func TestTrailsIndexPaginationAllowsFullCatalogue(t *testing.T) {
	settings := searchIndexSettings()["trails"]
	if settings.Pagination == nil {
		t.Fatal("trails index must configure pagination")
	}
	if got := settings.Pagination.MaxTotalHits; got < 100_000 {
		t.Fatalf("trails MaxTotalHits = %d, want >= 100000", got)
	}
}

func TestTrailsIndexFilterableAndSortableAttributes(t *testing.T) {
	settings := searchIndexSettings()["trails"]
	if !slices.Contains(settings.FilterableAttributes, "duration") {
		t.Fatalf("trails FilterableAttributes missing %q: %v", "duration", settings.FilterableAttributes)
	}
	if !slices.Contains(settings.SortableAttributes, "_geo") {
		t.Fatalf("trails SortableAttributes missing %q: %v", "_geo", settings.SortableAttributes)
	}
}

func TestSearchIndexSettingsIsLoop(t *testing.T) {
	settings := searchIndexSettings()["trails"]
	if !slices.Contains(settings.FilterableAttributes, "is_loop") {
		t.Fatalf("trails FilterableAttributes missing %q: %v", "is_loop", settings.FilterableAttributes)
	}
	if got := util.SearchDocumentVersions["trails"]; got < 6 {
		t.Fatalf("SearchDocumentVersions[trails] = %d, want >= 6", got)
	}

	app := newMigratedEnvTestApp(t)

	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find actors col: %v", err)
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

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails col: %v", err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Circuit")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("is_loop", true)
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}

	doc, err := util.TrailSearchDocument(app, trail)
	if err != nil {
		t.Fatalf("TrailSearchDocument: %v", err)
	}
	val, exists := doc["is_loop"]
	if !exists {
		t.Fatalf("expected documentFromTrailRecord output to contain is_loop, got %v", doc)
	}
	if val != true {
		t.Fatalf("expected is_loop = true in search document, got %v", val)
	}
}
