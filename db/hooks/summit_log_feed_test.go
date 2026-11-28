package hooks

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"pocketbase/federation"
	"pocketbase/util"

	pub "github.com/go-ap/activitypub"
	"github.com/meilisearch/meilisearch-go"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/security"
	"github.com/pocketbase/pocketbase/tools/types"
)

type summitLogFeedFixture struct {
	app           *core.BaseApp
	mux           http.Handler
	meiliClient   meilisearch.ServiceManager
	instanceActor *core.Record
	userA         *core.Record
	tokenA        string
	actorA        *core.Record
	userB         *core.Record
	tokenB        string
	actorB        *core.Record
	remoteActor   *core.Record
}

func newSummitLogFeedFixture(t *testing.T) *summitLogFeedFixture {
	t.Helper()

	t.Setenv("ORIGIN", "https://local.example")
	t.Setenv("POCKETBASE_ENCRYPTION_KEY", testEncryptionKey)

	meiliSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusAccepted)
		_, _ = w.Write([]byte(`{"taskUid":1,"indexUid":"trails","status":"enqueued","type":"documentAdditionOrUpdate"}`))
	}))
	t.Cleanup(meiliSrv.Close)
	meiliClient := meilisearch.New(meiliSrv.URL)

	app := core.NewBaseApp(core.BaseAppConfig{
		DataDir:       t.TempDir(),
		EncryptionEnv: "POCKETBASE_ENCRYPTION_KEY",
	})
	app.Settings().Logs.MaxDays = 0
	if err := app.Bootstrap(); err != nil {
		t.Fatalf("bootstrap app: %v", err)
	}
	t.Cleanup(func() {
		_ = app.ResetBootstrapState()
	})

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users collection: %v", err)
	}
	if usersCol.Fields.GetByName("username") == nil {
		usersCol.Fields.Add(&core.TextField{Name: "username", Required: true})
	}
	if err := app.Save(usersCol); err != nil {
		t.Fatalf("save users collection: %v", err)
	}

	actorsCol := core.NewBaseCollection("activitypub_actors")
	actorsCol.ListRule = types.Pointer("")
	actorsCol.ViewRule = types.Pointer("")
	actorsCol.Fields.Add(
		&core.RelationField{Name: "user", CollectionId: usersCol.Id, MaxSelect: 1, CascadeDelete: true},
		&core.TextField{Name: "username"},
		&core.TextField{Name: "preferred_username"},
		&core.TextField{Name: "domain"},
		&core.TextField{Name: "iri"},
		&core.TextField{Name: "inbox"},
		&core.TextField{Name: "followers"},
		&core.TextField{Name: "actor_type"},
		&core.TextField{Name: "private_key"},
		&core.TextField{Name: "public_key"},
		&core.BoolField{Name: "is_local"},
	)
	if err := app.Save(actorsCol); err != nil {
		t.Fatalf("save activitypub_actors: %v", err)
	}

	followsCol := core.NewBaseCollection("follows")
	followsCol.Fields.Add(
		&core.RelationField{Name: "follower", CollectionId: actorsCol.Id, MaxSelect: 1, CascadeDelete: true},
		&core.RelationField{Name: "followee", CollectionId: actorsCol.Id, MaxSelect: 1, CascadeDelete: true},
		&core.TextField{Name: "status"},
	)
	if err := app.Save(followsCol); err != nil {
		t.Fatalf("save follows: %v", err)
	}

	tagsCol := core.NewBaseCollection("tags")
	tagsCol.Fields.Add(&core.TextField{Name: "name"})
	if err := app.Save(tagsCol); err != nil {
		t.Fatalf("save tags: %v", err)
	}

	categoriesCol := core.NewBaseCollection("categories")
	categoriesCol.Fields.Add(&core.TextField{Name: "name"}, &core.TextField{Name: "icon"})
	if err := app.Save(categoriesCol); err != nil {
		t.Fatalf("save categories: %v", err)
	}

	trailsCol := core.NewBaseCollection("trails")
	trailsCol.Fields.Add(
		&core.TextField{Name: "name"},
		&core.TextField{Name: "iri"},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.RelationField{Name: "tags", CollectionId: tagsCol.Id, MaxSelect: 99},
		&core.RelationField{Name: "category", CollectionId: categoriesCol.Id, MaxSelect: 1},
		&core.BoolField{Name: "public"},
		&core.DateField{Name: "date"},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(trailsCol); err != nil {
		t.Fatalf("save trails: %v", err)
	}

	for _, name := range []string{"trail_share", "trail_like"} {
		c := core.NewBaseCollection(name)
		c.Fields.Add(
			&core.RelationField{Name: "actor", CollectionId: actorsCol.Id, MaxSelect: 1, CascadeDelete: true},
			&core.RelationField{Name: "trail", CollectionId: trailsCol.Id, MaxSelect: 1, CascadeDelete: true},
		)
		if err := app.Save(c); err != nil {
			t.Fatalf("save %s: %v", name, err)
		}
	}

	trailsCol.ListRule = types.Pointer(`public = true || (@request.auth.id != "" && (author.user = @request.auth.id || trail_share_via_trail.actor.user ?= @request.auth.id))`)
	trailsCol.ViewRule = types.Pointer(`public = true || (@request.auth.id != "" && (author.user = @request.auth.id || trail_share_via_trail.actor.user ?= @request.auth.id))`)
	if err := app.Save(trailsCol); err != nil {
		t.Fatalf("save trails rules: %v", err)
	}

	listsCol := core.NewBaseCollection("lists")
	listsCol.ListRule = types.Pointer(`public = true || (@request.auth.id != "" && author.user = @request.auth.id)`)
	listsCol.ViewRule = types.Pointer(`public = true || (@request.auth.id != "" && author.user = @request.auth.id)`)
	listsCol.Fields.Add(
		&core.TextField{Name: "name"},
		&core.TextField{Name: "iri"},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, MaxSelect: 1, CascadeDelete: true},
		&core.BoolField{Name: "public"},
	)
	if err := app.Save(listsCol); err != nil {
		t.Fatalf("save lists: %v", err)
	}

	summitLogsCol := core.NewBaseCollection("summit_logs")
	summitLogsCol.CreateRule = types.Pointer(`@request.auth.id != ""`)
	summitLogsCol.ListRule = types.Pointer(`(@request.auth.id != "" && (author.user = @request.auth.id || trail.author.user = @request.auth.id || trail.trail_share_via_trail.actor.user ?= @request.auth.id)) || trail.public = true`)
	summitLogsCol.ViewRule = types.Pointer(`(@request.auth.id != "" && (author.user = @request.auth.id || trail.author.user = @request.auth.id || trail.trail_share_via_trail.actor.user ?= @request.auth.id)) || trail.public = true`)
	summitLogsCol.DeleteRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	summitLogsCol.Fields.Add(
		&core.TextField{Name: "iri"},
		&core.TextField{Name: "text"},
		&core.DateField{Name: "date"},
		&core.NumberField{Name: "distance"},
		&core.NumberField{Name: "duration"},
		&core.NumberField{Name: "elevation_gain"},
		&core.NumberField{Name: "elevation_loss"},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.RelationField{Name: "trail", CollectionId: trailsCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.BoolField{Name: "federation_suppressed"},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(summitLogsCol); err != nil {
		t.Fatalf("save summit_logs: %v", err)
	}

	activitiesCol := core.NewBaseCollection("activitypub_activities")
	activitiesCol.Fields.Add(
		&core.TextField{Name: "iri"},
		&core.TextField{Name: "type"},
		&core.JSONField{Name: "to"},
		&core.JSONField{Name: "cc"},
		&core.JSONField{Name: "object"},
		&core.TextField{Name: "actor"},
		&core.TextField{Name: "published"},
		&core.BoolField{Name: "hidden"},
	)
	if err := app.Save(activitiesCol); err != nil {
		t.Fatalf("save activitypub_activities: %v", err)
	}

	notificationsCol := core.NewBaseCollection("notifications")
	notificationsCol.Fields.Add(
		&core.TextField{Name: "type"},
		&core.JSONField{Name: "metadata"},
		&core.BoolField{Name: "seen"},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, MaxSelect: 1, CascadeDelete: true},
		&core.RelationField{Name: "recipient", CollectionId: actorsCol.Id, MaxSelect: 1, CascadeDelete: true},
	)
	if err := app.Save(notificationsCol); err != nil {
		t.Fatalf("save notifications: %v", err)
	}

	feedCol := core.NewBaseCollection("feed")
	feedCol.ListRule = types.Pointer(`@request.auth.id != "" && actor.user = @request.auth.id`)
	feedCol.Fields.Add(
		&core.RelationField{Name: "actor", CollectionId: actorsCol.Id, MaxSelect: 1, CascadeDelete: true},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, MaxSelect: 1, CascadeDelete: true},
		&core.TextField{Name: "item"},
		&core.TextField{Name: "type"},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	feedCol.AddIndex("idx_feed_actor_type_item", true, "`actor`, `type`, `item`", "")
	if err := app.Save(feedCol); err != nil {
		t.Fatalf("save feed: %v", err)
	}

	// Bind real hooks.
	app.OnRecordCreateRequest("summit_logs").BindFunc(CreateSummitLogHandler(meiliClient))
	app.OnRecordAfterDeleteSuccess("summit_logs").BindFunc(DeleteSummitLogHandler(meiliClient))
	app.OnRecordsListRequest("feed").BindFunc(ListFeedHandler())

	createLocalUserAndActor := func(name string) (*core.Record, string, *core.Record) {
		u := core.NewRecord(usersCol)
		u.Set("username", name)
		u.SetEmail(name + "@local.example")
		u.SetPassword("StrongPass123!")
		u.Set("verified", true)
		if err := app.Save(u); err != nil {
			t.Fatalf("save user %s: %v", name, err)
		}
		tok, err := u.NewAuthToken()
		if err != nil {
			t.Fatalf("auth token %s: %v", name, err)
		}

		key, err := rsa.GenerateKey(rand.Reader, 2048)
		if err != nil {
			t.Fatalf("rsa key %s: %v", name, err)
		}
		encKey, err := security.Encrypt(x509.MarshalPKCS1PrivateKey(key), testEncryptionKey)
		if err != nil {
			t.Fatalf("encrypt key %s: %v", name, err)
		}

		actor := core.NewRecord(actorsCol)
		actor.Set("user", u.Id)
		actor.Set("username", name)
		actor.Set("preferred_username", name)
		actor.Set("domain", "local.example")
		actor.Set("iri", "https://local.example/api/v1/activitypub/user/"+name)
		actor.Set("inbox", "https://local.example/api/v1/activitypub/user/"+name+"/inbox")
		actor.Set("followers", "https://local.example/api/v1/activitypub/user/"+name+"/followers")
		actor.Set("actor_type", "user")
		actor.Set("private_key", encKey)
		actor.Set("is_local", true)
		if err := app.Save(actor); err != nil {
			t.Fatalf("save actor %s: %v", name, err)
		}
		return u, tok, actor
	}

	userA, tokenA, actorA := createLocalUserAndActor("alice")
	userB, tokenB, actorB := createLocalUserAndActor("bob")

	instanceActor := core.NewRecord(actorsCol)
	instanceActor.Set("username", "instance")
	instanceActor.Set("preferred_username", "instance")
	instanceActor.Set("domain", "local.example")
	instanceActor.Set("iri", "https://local.example/api/v1/activitypub/instance")
	instanceActor.Set("inbox", "https://local.example/api/v1/activitypub/instance/inbox")
	instanceActor.Set("actor_type", "instance")
	instanceActor.Set("is_local", true)
	if err := app.Save(instanceActor); err != nil {
		t.Fatalf("save instance actor: %v", err)
	}

	remoteActor := core.NewRecord(actorsCol)
	remoteActor.Set("username", "carol")
	remoteActor.Set("preferred_username", "carol")
	remoteActor.Set("domain", "remote.example")
	remoteActor.Set("iri", "https://remote.example/api/v1/activitypub/user/carol")
	remoteActor.Set("inbox", "https://remote.example/api/v1/activitypub/user/carol/inbox")
	remoteActor.Set("actor_type", "user")
	remoteActor.Set("is_local", false)
	if err := app.Save(remoteActor); err != nil {
		t.Fatalf("save remote actor: %v", err)
	}

	// A follows B (accepted).
	follow := core.NewRecord(followsCol)
	follow.Set("follower", actorA.Id)
	follow.Set("followee", actorB.Id)
	follow.Set("status", "accepted")
	if err := app.Save(follow); err != nil {
		t.Fatalf("save follow A->B: %v", err)
	}

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("new router: %v", err)
	}
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("build mux: %v", err)
	}

	return &summitLogFeedFixture{
		app:           app,
		mux:           mux,
		meiliClient:   meiliClient,
		instanceActor: instanceActor,
		userA:         userA,
		tokenA:        tokenA,
		actorA:        actorA,
		userB:         userB,
		tokenB:        tokenB,
		actorB:        actorB,
		remoteActor:   remoteActor,
	}
}

func (f *summitLogFeedFixture) createTrail(t *testing.T, author *core.Record, name string, public bool, iri string) *core.Record {
	t.Helper()
	col, err := f.app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatal(err)
	}
	trail := core.NewRecord(col)
	trail.Set("name", name)
	trail.Set("author", author.Id)
	trail.Set("public", public)
	if iri != "" {
		trail.Set("iri", iri)
	}
	if err := f.app.Save(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}
	if iri == "" {
		trail.Set("iri", "https://local.example/api/v1/trail/"+trail.Id)
		if err := f.app.Save(trail); err != nil {
			t.Fatalf("set trail iri: %v", err)
		}
	}
	return trail
}

func (f *summitLogFeedFixture) createSummitLogHTTP(t *testing.T, token string, authorID, trailID, text string) *core.Record {
	t.Helper()
	body, _ := json.Marshal(map[string]any{
		"author": authorID,
		"trail":  trailID,
		"text":   text,
		"date":   time.Now().UTC().Format(time.RFC3339),
	})
	req := httptest.NewRequest(http.MethodPost, "/api/collections/summit_logs/records", strings.NewReader(string(body)))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	f.mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("POST summit_logs = %d: %s", rec.Code, rec.Body.String())
	}
	var resp struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
		t.Fatalf("decode create response: %v", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	if err := federation.WaitForDeliveries(ctx); err != nil {
		t.Fatalf("wait for deliveries: %v", err)
	}
	record, err := f.app.FindRecordById("summit_logs", resp.ID)
	if err != nil {
		t.Fatalf("find created summit log: %v", err)
	}
	return record
}

type feedListResponse struct {
	Items []struct {
		ID     string `json:"id"`
		Actor  string `json:"actor"`
		Author string `json:"author"`
		Type   string `json:"type"`
		Item   string `json:"item"`
		Expand struct {
			Item *struct {
				ID     string `json:"id"`
				Text   string `json:"text"`
				Expand struct {
					Trail *struct {
						ID   string `json:"id"`
						Name string `json:"name"`
					} `json:"trail"`
				} `json:"expand"`
			} `json:"item"`
		} `json:"expand"`
	} `json:"items"`
}

func (f *summitLogFeedFixture) getFeedHTTP(t *testing.T, token string) feedListResponse {
	t.Helper()
	req := httptest.NewRequest(http.MethodGet, "/api/collections/feed/records?perPage=100", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	f.mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET feed = %d: %s", rec.Code, rec.Body.String())
	}
	var resp feedListResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
		t.Fatalf("decode feed response: %v", err)
	}
	return resp
}

func (f *summitLogFeedFixture) countFeed(t *testing.T, actorID, itemID string) int {
	t.Helper()
	n, err := f.app.CountRecords("feed", dbx.HashExp{
		"actor": actorID,
		"type":  string(util.SummitLogFeed),
		"item":  itemID,
	})
	if err != nil {
		t.Fatalf("count feed: %v", err)
	}
	return int(n)
}

func buildSummitLogCreateActivity(actID, actorIRI, logIRI, trailIRI, text string) pub.Activity {
	obj := pub.ObjectNew(pub.NoteType)
	obj.ID = pub.IRI(logIRI)
	obj.AttributedTo = pub.IRI(actorIRI)
	obj.InReplyTo = pub.IRI(trailIRI)
	obj.Content = pub.NaturalLanguageValuesNew(pub.LangRefValueNew(pub.NilLangRef, text))
	obj.StartTime = time.Now().UTC().Truncate(time.Second)

	act := pub.ActivityNew(pub.IRI(actID), pub.CreateType, obj)
	act.Actor = pub.IRI(actorIRI)
	return *act
}

func TestLocalSummitLogCreatePopulatesAuthorAndFollowerFeedsAndListExpandsTrail(t *testing.T) {
	f := newSummitLogFeedFixture(t)
	trail := f.createTrail(t, f.actorB, "Piatra Craiului", true, "")

	logRec := f.createSummitLogHTTP(t, f.tokenB, f.actorB.Id, trail.Id, "Great ridge hike")

	// B's own feed has (actor=B, author=B, type=summit_log, item=log).
	bRows, err := f.app.FindAllRecords("feed", dbx.HashExp{
		"actor": f.actorB.Id,
		"type":  string(util.SummitLogFeed),
		"item":  logRec.Id,
	})
	if err != nil {
		t.Fatalf("query B feed: %v", err)
	}
	if len(bRows) != 1 {
		t.Fatalf("B feed rows = %d, want 1", len(bRows))
	}
	if bRows[0].GetString("author") != f.actorB.Id {
		t.Fatalf("B feed author = %q, want %q", bRows[0].GetString("author"), f.actorB.Id)
	}

	// A's feed has (actor=A, author=B, type=summit_log, item=log).
	aRows, err := f.app.FindAllRecords("feed", dbx.HashExp{
		"actor": f.actorA.Id,
		"type":  string(util.SummitLogFeed),
		"item":  logRec.Id,
	})
	if err != nil {
		t.Fatalf("query A feed: %v", err)
	}
	if len(aRows) != 1 {
		t.Fatalf("A feed rows = %d, want 1", len(aRows))
	}
	if aRows[0].GetString("author") != f.actorB.Id {
		t.Fatalf("A feed author = %q, want %q", aRows[0].GetString("author"), f.actorB.Id)
	}

	// GET feed as A via real ListFeedHandler returns summit_log row with expand.item.expand.trail.
	resp := f.getFeedHTTP(t, f.tokenA)
	if len(resp.Items) != 1 {
		t.Fatalf("GET feed as A returned %d items, want 1", len(resp.Items))
	}
	got := resp.Items[0]
	if got.Type != string(util.SummitLogFeed) || got.Item != logRec.Id {
		t.Fatalf("feed row = (type=%q item=%q), want (summit_log %q)", got.Type, got.Item, logRec.Id)
	}
	if got.Expand.Item == nil {
		t.Fatalf("expected expand.item to be populated")
	}
	if got.Expand.Item.ID != logRec.Id {
		t.Fatalf("expand.item.id = %q, want %q", got.Expand.Item.ID, logRec.Id)
	}
	if got.Expand.Item.Expand.Trail == nil {
		t.Fatalf("expected expand.item.expand.trail to be populated")
	}
	if got.Expand.Item.Expand.Trail.ID != trail.Id || got.Expand.Item.Expand.Trail.Name != "Piatra Craiului" {
		t.Fatalf("expand.item.expand.trail = %+v, want id=%q name=%q", got.Expand.Item.Expand.Trail, trail.Id, "Piatra Craiului")
	}
}

func TestPrivateTrailSummitLogHiddenFromFollowerFeed(t *testing.T) {
	f := newSummitLogFeedFixture(t)
	privateTrail := f.createTrail(t, f.actorB, "Secret Ridge", false, "")

	// 1. B creates a summit log on B's private trail: A gets no feed entry.
	privateLog := f.createSummitLogHTTP(t, f.tokenB, f.actorB.Id, privateTrail.Id, "Private climb")
	if got := f.countFeed(t, f.actorA.Id, privateLog.Id); got != 0 {
		t.Fatalf("A feed rows for private trail log = %d, want 0", got)
	}
	// B still gets their own feed entry.
	if got := f.countFeed(t, f.actorB.Id, privateLog.Id); got != 1 {
		t.Fatalf("B feed rows for own private trail log = %d, want 1", got)
	}

	// 2. Even if A has a feed row for a summit log whose trail is now private,
	// ListFeedHandler drops unreadable expand.item.
	publicThenPrivate := f.createTrail(t, f.actorB, "Later Private Trail", true, "")
	laterLog := f.createSummitLogHTTP(t, f.tokenB, f.actorB.Id, publicThenPrivate.Id, "Was public")
	if got := f.countFeed(t, f.actorA.Id, laterLog.Id); got != 1 {
		t.Fatalf("expected A feed row before trail became private, got %d", got)
	}

	publicThenPrivate.Set("public", false)
	if err := f.app.Save(publicThenPrivate); err != nil {
		t.Fatalf("make trail private: %v", err)
	}

	resp := f.getFeedHTTP(t, f.tokenA)
	for _, row := range resp.Items {
		if row.Item == privateLog.Id {
			t.Fatalf("A's feed should not contain log on originally-private trail")
		}
		if row.Item == laterLog.Id && row.Expand.Item != nil {
			t.Fatalf("ListFeedHandler must drop unreadable summit_log item for private trail, got %+v", row.Expand.Item)
		}
	}
}

func TestDeleteSummitLogRemovesAuthorAndFollowerFeedRows(t *testing.T) {
	f := newSummitLogFeedFixture(t)
	trail := f.createTrail(t, f.actorB, "Bucegi", true, "")
	logRec := f.createSummitLogHTTP(t, f.tokenB, f.actorB.Id, trail.Id, "To be deleted")

	if got := f.countFeed(t, f.actorB.Id, logRec.Id); got != 1 {
		t.Fatalf("pre-delete B feed rows = %d, want 1", got)
	}
	if got := f.countFeed(t, f.actorA.Id, logRec.Id); got != 1 {
		t.Fatalf("pre-delete A feed rows = %d, want 1", got)
	}

	req := httptest.NewRequest(http.MethodDelete, "/api/collections/summit_logs/records/"+logRec.Id, nil)
	req.Header.Set("Authorization", "Bearer "+f.tokenB)
	rec := httptest.NewRecorder()
	f.mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusNoContent {
		t.Fatalf("DELETE summit_logs = %d: %s", rec.Code, rec.Body.String())
	}

	if got := f.countFeed(t, f.actorB.Id, logRec.Id); got != 0 {
		t.Fatalf("post-delete B feed rows = %d, want 0", got)
	}
	if got := f.countFeed(t, f.actorA.Id, logRec.Id); got != 0 {
		t.Fatalf("post-delete A feed rows = %d, want 0", got)
	}
}

func TestDeliveringSameSummitLogCreateTwiceIsIdempotent(t *testing.T) {
	f := newSummitLogFeedFixture(t)
	trail := f.createTrail(t, f.actorB, "Fagaras", true, "")
	logRec := f.createSummitLogHTTP(t, f.tokenB, f.actorB.Id, trail.Id, "Idempotent test")

	act := buildSummitLogCreateActivity(
		"https://local.example/api/v1/activitypub/activity/repeat-local-1",
		f.actorB.GetString("iri"),
		logRec.GetString("iri"),
		trail.GetString("iri"),
		"Idempotent test",
	)
	for i := range 2 {
		if err := federation.ProcessCreateOrUpdateActivity(f.app, f.actorB, f.actorA, act); err != nil {
			t.Fatalf("local delivery %d failed: %v", i+1, err)
		}
	}

	if got := f.countFeed(t, f.actorA.Id, logRec.Id); got != 1 {
		t.Fatalf("A feed rows after duplicate local delivery = %d, want 1", got)
	}
}

func TestRemoteSummitLogCreateFeedsFollowerNotInstanceActor(t *testing.T) {
	cases := []struct {
		name  string
		order func(f *summitLogFeedFixture) []*core.Record
	}{
		{
			name: "instance inbox first then follower twice",
			order: func(f *summitLogFeedFixture) []*core.Record {
				return []*core.Record{f.instanceActor, f.actorA, f.actorA}
			},
		},
		{
			name: "follower inbox first then instance inbox",
			order: func(f *summitLogFeedFixture) []*core.Record {
				return []*core.Record{f.actorA, f.instanceActor, f.actorA}
			},
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			f := newSummitLogFeedFixture(t)
			trailIRI := "https://remote.example/api/v1/trail/remote-trail-1"
			logIRI := "https://remote.example/api/v1/summit-log/remote-log-1"
			f.createTrail(t, f.remoteActor, "Remote Peak", true, trailIRI)

			act := buildSummitLogCreateActivity(
				"https://remote.example/api/v1/activitypub/activity/remote-create-1",
				f.remoteActor.GetString("iri"),
				logIRI,
				trailIRI,
				"Remote ascent",
			)

			for _, recipient := range tc.order(f) {
				if err := federation.ProcessCreateOrUpdateActivity(f.app, f.remoteActor, recipient, act); err != nil {
					t.Fatalf("deliver to %s: %v", recipient.GetString("iri"), err)
				}
			}

			logRec, err := f.app.FindFirstRecordByData("summit_logs", "iri", logIRI)
			if err != nil {
				t.Fatalf("find remote summit log: %v", err)
			}

			if got := f.countFeed(t, f.actorA.Id, logRec.Id); got != 1 {
				t.Fatalf("A feed rows = %d, want 1", got)
			}
			if got := f.countFeed(t, f.instanceActor.Id, logRec.Id); got != 0 {
				t.Fatalf("instance actor feed rows = %d, want 0", got)
			}

			// Verify author is remoteActor.
			row, err := f.app.FindFirstRecordByFilter("feed", "actor = {:a} && type = 'summit_log' && item = {:i}", dbx.Params{
				"a": f.actorA.Id,
				"i": logRec.Id,
			})
			if err != nil {
				t.Fatalf("find A feed row: %v", err)
			}
			if row.GetString("author") != f.remoteActor.Id {
				t.Fatalf("feed row author = %q, want %q", row.GetString("author"), f.remoteActor.Id)
			}
		})
	}
}
