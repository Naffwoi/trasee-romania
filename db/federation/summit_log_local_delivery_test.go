package federation

import (
	"testing"

	pub "github.com/go-ap/activitypub"
)

// A missing summit log for a local delivery must not fail the whole delivery.
func TestLocalSummitLogDeliveryIgnoresMissingLog(t *testing.T) {
	f := setupAttachmentWireFixture(t)
	author := f.actor(t, "localauthor", true)
	recipient := f.actor(t, "recipient", false)
	object := &pub.Object{ID: pub.IRI("https://local.example/api/v1/summit-log/missing"), Type: pub.NoteType}
	activity := pub.Activity{Type: pub.CreateType, Actor: pub.IRI(author.GetString("iri")), Object: object}
	if err := processCreateOrUpdateSummitLogActivity(activity, f.app, author, recipient); err != nil {
		t.Fatalf("local delivery must not fail on iri lookup failure: %v", err)
	}
}
