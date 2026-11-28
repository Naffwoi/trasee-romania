package hooks

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/meilisearch/meilisearch-go"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/types"
)

type reviewMeiliReq struct {
	method string
	path   string
	body   []byte
}

type reviewMeiliCapture struct {
	mu   sync.Mutex
	reqs []reviewMeiliReq
}

func (c *reviewMeiliCapture) serveHTTP(w http.ResponseWriter, r *http.Request) {
	b, _ := io.ReadAll(r.Body)
	c.mu.Lock()
	c.reqs = append(c.reqs, reviewMeiliReq{method: r.Method, path: r.URL.Path, body: b})
	c.mu.Unlock()
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusAccepted)
	_, _ = w.Write([]byte(`{"taskUid":1,"indexUid":"trails","status":"enqueued","type":"documentAdditionOrUpdate","enqueuedAt":"2026-11-20T00:00:00Z"}`))
}

func (c *reviewMeiliCapture) snapshot() []reviewMeiliReq {
	c.mu.Lock()
	defer c.mu.Unlock()
	return slices.Clone(c.reqs)
}

type reviewTestFixture struct {
	t       *testing.T
	app     *core.BaseApp
	mux     http.Handler
	capture *reviewMeiliCapture
	userA   *core.Record
	tokenA  string
	actorA  *core.Record
	userB   *core.Record
	tokenB  string
	actorB  *core.Record
	userC   *core.Record
	tokenC  string
	actorC  *core.Record
}

func newReviewTestFixture(t *testing.T, bindCommentClientID bool) *reviewTestFixture {
	t.Helper()
	t.Setenv("ORIGIN", "https://trasee.skillfy.ro")
	t.Setenv("POCKETBASE_ENCRYPTION_KEY", "0123456789abcdef0123456789abcdef")

	app := core.NewBaseApp(core.BaseAppConfig{
		DataDir:       t.TempDir(),
		EncryptionEnv: "POCKETBASE_ENCRYPTION_KEY",
	})
	app.Settings().Logs.MaxDays = 0
	if err := app.Bootstrap(); err != nil {
		t.Fatalf("bootstrap: %v", err)
	}
	t.Cleanup(func() {
		if err := app.ResetBootstrapState(); err != nil {
			t.Error(err)
		}
	})

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users: %v", err)
	}
	if usersCol.Fields.GetByName("username") == nil {
		usersCol.Fields.Add(&core.TextField{Name: "username", Required: true})
	}
	usersCol.CreateRule = types.Pointer("")
	usersCol.UpdateRule = types.Pointer("id = @request.auth.id")
	if err := app.Save(usersCol); err != nil {
		t.Fatalf("save users: %v", err)
	}

	actorsCol := core.NewBaseCollection("activitypub_actors")
	actorsCol.Fields.Add(
		&core.RelationField{Name: "user", CollectionId: usersCol.Id, MaxSelect: 1, CascadeDelete: true},
		&core.TextField{Name: "username"},
		&core.TextField{Name: "preferred_username"},
		&core.BoolField{Name: "is_local"},
		&core.URLField{Name: "iri"},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(actorsCol); err != nil {
		t.Fatalf("save actors: %v", err)
	}

	trailsCol := core.NewBaseCollection("trails")
	trailsCol.ListRule = types.Pointer("")
	trailsCol.ViewRule = types.Pointer("")
	trailsCol.CreateRule = types.Pointer(`@request.auth.id != "" && @request.body.author.user = @request.auth.id`)
	trailsCol.UpdateRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	trailsCol.DeleteRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	trailsCol.Fields.Add(
		&core.TextField{Name: "name", Required: true},
		&core.TextField{Name: "description"},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1},
		&core.BoolField{Name: "public"},
		&core.NumberField{Name: "rating_avg"},
		&core.NumberField{Name: "rating_count"},
		&core.NumberField{Name: "ascent_count"},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(trailsCol); err != nil {
		t.Fatalf("save trails: %v", err)
	}

	commentsCol := core.NewBaseCollection("comments")
	commentsCol.ListRule = types.Pointer("")
	commentsCol.ViewRule = types.Pointer("")
	commentsCol.CreateRule = types.Pointer(`@request.auth.id != ""`)
	commentsCol.UpdateRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	commentsCol.DeleteRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	commentsCol.Fields.Add(
		&core.TextField{Name: "text"},
		&core.RelationField{Name: "trail", CollectionId: trailsCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1},
		&core.NumberField{Name: "rating", Min: types.Pointer(1.0), Max: types.Pointer(5.0), OnlyInt: true},
		&core.SelectField{
			Name:      "conditions",
			MaxSelect: 9,
			Values: []string{
				"marcaj_bun", "marcaj_sters", "noroi", "gheata", "zapada",
				"copac_cazut", "izvorul_curge", "aglomerat", "liniste",
			},
		},
		&core.BoolField{Name: "gps_verified"},
		&core.NumberField{Name: "coverage_ratio", Min: types.Pointer(0.0), Max: types.Pointer(1.0)},
		&core.TextField{Name: "verified_summit_log_id", Max: 64},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(commentsCol); err != nil {
		t.Fatalf("save comments: %v", err)
	}

	logsCol := core.NewBaseCollection("summit_logs")
	logsCol.Fields.Add(
		&core.TextField{Name: "text"},
		&core.RelationField{Name: "trail", CollectionId: trailsCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1},
		&core.TextField{Name: "date"},
		&core.NumberField{Name: "ascent_seconds"},
		&core.BoolField{Name: "ascent_verified"},
		&core.BoolField{Name: "gps_verified"},
		&core.NumberField{Name: "coverage_ratio", Min: types.Pointer(0.0), Max: types.Pointer(1.0)},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(logsCol); err != nil {
		t.Fatalf("save summit_logs: %v", err)
	}

	capture := &reviewMeiliCapture{}
	srv := httptest.NewServer(http.HandlerFunc(capture.serveHTTP))
	t.Cleanup(srv.Close)
	meiliClient := meilisearch.New(srv.URL)

	if bindCommentClientID {
		app.OnRecordCreateRequest("trails", "waypoints", "summit_logs", "comments").BindFunc(ClientIDCreateGuard())
	} else {
		app.OnRecordCreateRequest("trails", "waypoints", "summit_logs").BindFunc(ClientIDCreateGuard())
	}
	app.OnRecordCreateRequest("trails").BindFunc(GuardTrailServerFields())
	app.OnRecordUpdateRequest("trails").BindFunc(GuardTrailServerFields())
	app.OnRecordCreateRequest("comments").BindFunc(GuardCommentVerificationFields())
	app.OnRecordUpdateRequest("comments").BindFunc(GuardCommentVerificationFields())

	app.OnRecordAfterCreateSuccess("comments").BindFunc(UpdateTrailRatingOnCommentHandler(meiliClient))
	app.OnRecordAfterUpdateSuccess("comments").BindFunc(UpdateTrailRatingOnCommentHandler(meiliClient))
	app.OnRecordAfterDeleteSuccess("comments").BindFunc(UpdateTrailRatingOnCommentHandler(meiliClient))

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}

	f := &reviewTestFixture{t: t, app: app, mux: mux, capture: capture}
	f.userA, f.tokenA, f.actorA = f.createActor("alice")
	f.userB, f.tokenB, f.actorB = f.createActor("bob")
	f.userC, f.tokenC, f.actorC = f.createActor("carol")
	return f
}

func (f *reviewTestFixture) createActor(name string) (*core.Record, string, *core.Record) {
	f.t.Helper()
	usersCol, _ := f.app.FindCollectionByNameOrId("users")
	u := core.NewRecord(usersCol)
	u.Set("username", name)
	u.SetEmail(name + "@example.com")
	u.SetPassword("StrongPass123!")
	u.Set("verified", true)
	if err := f.app.Save(u); err != nil {
		f.t.Fatalf("save user %s: %v", name, err)
	}
	tok, err := u.NewAuthToken()
	if err != nil {
		f.t.Fatalf("token %s: %v", name, err)
	}
	actorsCol, _ := f.app.FindCollectionByNameOrId("activitypub_actors")
	a := core.NewRecord(actorsCol)
	a.Set("user", u.Id)
	a.Set("username", name)
	a.Set("preferred_username", name)
	a.Set("is_local", true)
	a.Set("iri", "https://trasee.skillfy.ro/api/v1/activitypub/user/"+name)
	if err := f.app.Save(a); err != nil {
		f.t.Fatalf("save actor %s: %v", name, err)
	}
	return u, tok, a
}

func TestTrailReviewRecomputeAndAuthorDedup(t *testing.T) {
	f := newReviewTestFixture(t, true)
	trailsCol, _ := f.app.FindCollectionByNameOrId("trails")
	commentsCol, _ := f.app.FindCollectionByNameOrId("comments")

	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Piatra Craiului")
	trail.Set("author", f.actorA.Id)
	trail.Set("public", true)
	if err := f.app.Save(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}

	saveComment := func(actor *core.Record, rating int, text string) *core.Record {
		t.Helper()
		c := core.NewRecord(commentsCol)
		c.Set("trail", trail.Id)
		c.Set("author", actor.Id)
		if rating > 0 {
			c.Set("rating", rating)
		}
		c.Set("text", text)
		if err := f.app.Save(c); err != nil {
			t.Fatalf("save comment: %v", err)
		}
		return c
	}

	assertTrailRating := func(wantAvg float64, wantCount int) {
		t.Helper()
		reloaded, err := f.app.FindRecordById("trails", trail.Id)
		if err != nil {
			t.Fatalf("reload trail: %v", err)
		}
		if gotAvg, gotCnt := reloaded.GetFloat("rating_avg"), reloaded.GetInt("rating_count"); gotAvg != wantAvg || gotCnt != wantCount {
			t.Fatalf("trail rating = (%v, %d), want (%v, %d)", gotAvg, gotCnt, wantAvg, wantCount)
		}
	}

	// 1. Two authors rate (4, 5) -> 4.5 / 2 + partial Meilisearch update.
	cA1 := saveComment(f.actorA, 4, "Frumos")
	cB1 := saveComment(f.actorB, 5, "Excelent")
	assertTrailRating(4.5, 2)

	reqs := f.capture.snapshot()
	if len(reqs) < 2 {
		t.Fatalf("expected >= 2 Meili partial updates, got %d", len(reqs))
	}
	var lastMeili []map[string]any
	if err := json.Unmarshal(reqs[len(reqs)-1].body, &lastMeili); err != nil {
		t.Fatalf("unmarshal meili: %v", err)
	}
	if len(lastMeili) != 1 || lastMeili[0]["id"] != trail.Id || lastMeili[0]["rating_avg"] != 4.5 || lastMeili[0]["rating_count"] != float64(2) {
		t.Fatalf("unexpected meili payload: %#v", lastMeili)
	}

	// 2. Same author (Alice) rates 2 then 5 -> only latest (5) counts -> (5 + 5) / 2 = 5.0 / 2.
	_ = cA1
	saveComment(f.actorA, 2, "Noroi azi")
	assertTrailRating(3.5, 2)
	cA3 := saveComment(f.actorA, 5, "Curat acum")
	assertTrailRating(5.0, 2)

	// Unrated follow-up comment does not erase Alice's latest rated review.
	saveComment(f.actorA, 0, "Intrebare despre izvor")
	assertTrailRating(5.0, 2)

	// 3. Carol rates 3 -> (5 + 5 + 3)/3 = 4.333... -> rounded 4.3 / 3.
	cC1 := saveComment(f.actorC, 3, "Aglomerat")
	assertTrailRating(4.3, 3)

	// 4. Delete Carol's comment -> back to 5.0 / 2; delete Alice's latest rated comment (5) -> falls back to Alice's prior rated comment (2) -> (2 + 5)/2 = 3.5 / 2.
	if err := f.app.Delete(cC1); err != nil {
		t.Fatalf("delete cC1: %v", err)
	}
	assertTrailRating(5.0, 2)

	if err := f.app.Delete(cA3); err != nil {
		t.Fatalf("delete cA3: %v", err)
	}
	assertTrailRating(3.5, 2)

	// 5. Delete Bob's comment -> only Alice's 2 remains -> 2.0 / 1.
	if err := f.app.Delete(cB1); err != nil {
		t.Fatalf("delete cB1: %v", err)
	}
	assertTrailRating(2.0, 1)

	// Cascade delete of trail must succeed cleanly without failing on missing trail.
	if err := f.app.Delete(trail); err != nil {
		t.Fatalf("delete trail with cascading comments: %v", err)
	}
}

func TestTrailReviewGuardServerFields(t *testing.T) {
	f := newReviewTestFixture(t, true)

	// 1. Create request attempting to spoof rating_avg, rating_count, ascent_count -> forced to 0.
	createBody := `{"name":"Vf Omu","author":"` + f.actorA.Id + `","public":true,"rating_avg":4.9,"rating_count":99,"ascent_count":42}`
	reqCreate := httptest.NewRequest(http.MethodPost, "/api/collections/trails/records", strings.NewReader(createBody))
	reqCreate.Header.Set("Content-Type", "application/json")
	reqCreate.Header.Set("Authorization", "Bearer "+f.tokenA)
	recCreate := httptest.NewRecorder()
	f.mux.ServeHTTP(recCreate, reqCreate)
	if recCreate.Code != http.StatusOK {
		t.Fatalf("create trail status = %d, body = %s", recCreate.Code, recCreate.Body.String())
	}
	var created map[string]any
	if err := json.Unmarshal(recCreate.Body.Bytes(), &created); err != nil {
		t.Fatalf("unmarshal created: %v", err)
	}
	trailID, _ := created["id"].(string)
	if created["rating_avg"] != float64(0) || created["rating_count"] != float64(0) || created["ascent_count"] != float64(0) {
		t.Fatalf("spoofed create fields survived: %#v", created)
	}

	// 2. Server sets canonical values via UnsafeWithoutHooks; owner PATCHes rating_avg -> ignored/kept at Original.
	trailRec, err := f.app.FindRecordById("trails", trailID)
	if err != nil {
		t.Fatalf("find trail: %v", err)
	}
	trailRec.Set("rating_avg", 4.6)
	trailRec.Set("rating_count", 5)
	trailRec.Set("ascent_count", 12)
	if err := f.app.UnsafeWithoutHooks().Save(trailRec); err != nil {
		t.Fatalf("server save trail: %v", err)
	}

	patchBody := `{"description":"Updated desc","rating_avg":1.2,"rating_count":999,"ascent_count":0}`
	reqPatch := httptest.NewRequest(http.MethodPatch, "/api/collections/trails/records/"+trailID, strings.NewReader(patchBody))
	reqPatch.Header.Set("Content-Type", "application/json")
	reqPatch.Header.Set("Authorization", "Bearer "+f.tokenA)
	recPatch := httptest.NewRecorder()
	f.mux.ServeHTTP(recPatch, reqPatch)
	if recPatch.Code != http.StatusOK {
		t.Fatalf("patch trail status = %d, body = %s", recPatch.Code, recPatch.Body.String())
	}

	afterPatch, err := f.app.FindRecordById("trails", trailID)
	if err != nil {
		t.Fatalf("reload trail after patch: %v", err)
	}
	if afterPatch.GetString("description") != "Updated desc" {
		t.Fatalf("description not updated: %q", afterPatch.GetString("description"))
	}
	if afterPatch.GetFloat("rating_avg") != 4.6 || afterPatch.GetInt("rating_count") != 5 || afterPatch.GetInt("ascent_count") != 12 {
		t.Fatalf("owner PATCH spoofed server fields: avg=%v count=%d ascents=%d, want 4.6, 5, 12",
			afterPatch.GetFloat("rating_avg"), afterPatch.GetInt("rating_count"), afterPatch.GetInt("ascent_count"))
	}
}

func TestCommentClientIDReplayReturns409AlreadyExists(t *testing.T) {
	if !slices.Contains(ClientIDCreateGuardCollections, "comments") {
		t.Fatalf("ClientIDCreateGuardCollections missing comments: %v", ClientIDCreateGuardCollections)
	}
	f := newReviewTestFixture(t, true)
	trailsCol, _ := f.app.FindCollectionByNameOrId("trails")
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Ciucas")
	trail.Set("author", f.actorA.Id)
	trail.Set("public", true)
	if err := f.app.Save(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}

	commentID := "cmmntreplay0001"
	payload := `{"id":"` + commentID + `","trail":"` + trail.Id + `","author":"` + f.actorA.Id + `","rating":5,"text":"Super traseu"}`

	postComment := func(token string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodPost, "/api/collections/comments/records", strings.NewReader(payload))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		f.mux.ServeHTTP(rec, req)
		return rec
	}

	first := postComment(f.tokenA)
	if first.Code != http.StatusOK {
		t.Fatalf("first create status = %d, body = %s", first.Code, first.Body.String())
	}

	replay := postComment(f.tokenA)
	if replay.Code != http.StatusConflict {
		t.Fatalf("replay status = %d, want 409 (body: %s)", replay.Code, replay.Body.String())
	}
	var replayBody map[string]any
	if err := json.Unmarshal(replay.Body.Bytes(), &replayBody); err != nil {
		t.Fatalf("unmarshal replay: %v", err)
	}
	if replayBody["code"] != "already_exists" {
		t.Fatalf("replay code = %v, want already_exists (body: %s)", replayBody["code"], replay.Body.String())
	}

	other := postComment(f.tokenB)
	if other.Code != http.StatusConflict {
		t.Fatalf("other user collision status = %d, want 409", other.Code)
	}
	var otherBody map[string]any
	_ = json.Unmarshal(other.Body.Bytes(), &otherBody)
	if otherBody["code"] != "id_taken" {
		t.Fatalf("other user code = %v, want id_taken", otherBody["code"])
	}
}

func TestCommentAntiSpoofingAndServerSideVerification(t *testing.T) {
	f := newReviewTestFixture(t, true)
	trailsCol, _ := f.app.FindCollectionByNameOrId("trails")
	logsCol, _ := f.app.FindCollectionByNameOrId("summit_logs")

	makeTrail := func(name string) *core.Record {
		tr := core.NewRecord(trailsCol)
		tr.Set("name", name)
		tr.Set("author", f.actorA.Id)
		tr.Set("public", true)
		if err := f.app.Save(tr); err != nil {
			t.Fatalf("save trail %s: %v", name, err)
		}
		return tr
	}

	t1 := makeTrail("Retezat - Peleaga")
	t2 := makeTrail("Fagaras - Moldoveanu")

	postComment := func(token, body string) map[string]any {
		t.Helper()
		req := httptest.NewRequest(http.MethodPost, "/api/collections/comments/records", strings.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		f.mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("post comment = %d, body = %s", rec.Code, rec.Body.String())
		}
		var resp map[string]any
		if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
			t.Fatalf("unmarshal post comment: %v", err)
		}
		return resp
	}

	// 1. Anti-spoofing: Alice sends gps_verified=true, coverage_ratio=0.99 without any summit_log -> forced false / 0.
	spoofResp := postComment(f.tokenA, `{"trail":"`+t1.Id+`","author":"`+f.actorA.Id+`","rating":5,"text":"Spoofed","gps_verified":true,"coverage_ratio":0.99,"verified_summit_log_id":"fake00000000001"}`)
	if spoofResp["gps_verified"] != false || spoofResp["coverage_ratio"] != float64(0) || spoofResp["verified_summit_log_id"] != "" {
		t.Fatalf("spoofed verification survived: %#v", spoofResp)
	}
	spoofID, _ := spoofResp["id"].(string)
	spoofRec, _ := f.app.FindRecordById("comments", spoofID)
	if spoofRec.GetBool("gps_verified") || spoofRec.GetFloat("coverage_ratio") != 0 || spoofRec.GetString("verified_summit_log_id") != "" {
		t.Fatalf("DB persisted spoofed verification: verified=%v ratio=%v log=%q",
			spoofRec.GetBool("gps_verified"), spoofRec.GetFloat("coverage_ratio"), spoofRec.GetString("verified_summit_log_id"))
	}

	// 2. Unverified summit_log on t1 -> comment still unverified.
	unverifiedLog := core.NewRecord(logsCol)
	unverifiedLog.Set("trail", t1.Id)
	unverifiedLog.Set("author", f.actorB.Id)
	unverifiedLog.Set("gps_verified", false)
	unverifiedLog.Set("ascent_verified", false)
	unverifiedLog.Set("coverage_ratio", 0.40)
	if err := f.app.Save(unverifiedLog); err != nil {
		t.Fatalf("save unverifiedLog: %v", err)
	}
	bobResp := postComment(f.tokenB, `{"trail":"`+t1.Id+`","author":"`+f.actorB.Id+`","rating":4,"text":"Partial","gps_verified":true,"coverage_ratio":0.95}`)
	if bobResp["gps_verified"] != false || bobResp["coverage_ratio"] != float64(0) {
		t.Fatalf("unverified log must not verify comment: %#v", bobResp)
	}

	// 3. Stale (> 30 days) verified summit_log -> comment NOT verified.
	staleLog := core.NewRecord(logsCol)
	staleLog.Set("trail", t1.Id)
	staleLog.Set("author", f.actorB.Id)
	staleLog.Set("gps_verified", true)
	staleLog.Set("coverage_ratio", 0.92)
	if err := f.app.Save(staleLog); err != nil {
		t.Fatalf("save staleLog: %v", err)
	}
	oldCreated := time.Now().UTC().Add(-31 * 24 * time.Hour).Format("2006-01-02 15:04:05.000Z")
	if _, err := f.app.DB().NewQuery("UPDATE summit_logs SET created = {:c} WHERE id = {:id}").
		Bind(map[string]any{"c": oldCreated, "id": staleLog.Id}).Execute(); err != nil {
		t.Fatalf("backdate staleLog: %v", err)
	}
	bobStaleResp := postComment(f.tokenB, `{"trail":"`+t1.Id+`","author":"`+f.actorB.Id+`","rating":4,"text":"Stale","gps_verified":true,"verified_summit_log_id":"`+staleLog.Id+`"}`)
	if bobStaleResp["gps_verified"] != false || bobStaleResp["coverage_ratio"] != float64(0) {
		t.Fatalf("stale >30d summit_log must not verify comment: %#v", bobStaleResp)
	}

	// 4. Verified summit_log on t2 does NOT verify comment on t1.
	t2Log := core.NewRecord(logsCol)
	t2Log.Set("trail", t2.Id)
	t2Log.Set("author", f.actorA.Id)
	t2Log.Set("gps_verified", true)
	t2Log.Set("coverage_ratio", 0.91)
	if err := f.app.Save(t2Log); err != nil {
		t.Fatalf("save t2Log: %v", err)
	}
	crossTrailResp := postComment(f.tokenA, `{"trail":"`+t1.Id+`","author":"`+f.actorA.Id+`","rating":5,"text":"Wrong trail","gps_verified":true,"verified_summit_log_id":"`+t2Log.Id+`"}`)
	if crossTrailResp["gps_verified"] != false || crossTrailResp["coverage_ratio"] != float64(0) {
		t.Fatalf("different trail summit_log must not verify comment: %#v", crossTrailResp)
	}

	// 5. Recent (<= 30 days) verified summit_log on t1 -> server derives gps_verified=true & coverage_ratio=0.88 (and rejects client inflation to 1.0).
	aliceLog := core.NewRecord(logsCol)
	aliceLog.Set("trail", t1.Id)
	aliceLog.Set("author", f.actorA.Id)
	aliceLog.Set("gps_verified", true)
	aliceLog.Set("coverage_ratio", 0.88)
	if err := f.app.Save(aliceLog); err != nil {
		t.Fatalf("save aliceLog: %v", err)
	}

	// Bob tries to hijack Alice's verified_summit_log_id -> rejected (remains unverified).
	hijackResp := postComment(f.tokenB, `{"trail":"`+t1.Id+`","author":"`+f.actorB.Id+`","rating":5,"text":"Hijack","gps_verified":true,"verified_summit_log_id":"`+aliceLog.Id+`"}`)
	if hijackResp["gps_verified"] != false || hijackResp["verified_summit_log_id"] != "" {
		t.Fatalf("another author's summit_log must not verify Bob's comment: %#v", hijackResp)
	}

	aliceResp := postComment(f.tokenA, `{"trail":"`+t1.Id+`","author":"`+f.actorA.Id+`","rating":5,"text":"Real verified","gps_verified":false,"coverage_ratio":1.0}`)
	if aliceResp["gps_verified"] != true || aliceResp["coverage_ratio"] != 0.88 || aliceResp["verified_summit_log_id"] != aliceLog.Id {
		t.Fatalf("expected server-derived verification (true, 0.88, %s), got %#v", aliceLog.Id, aliceResp)
	}

	// 6. Legacy ascent_verified=true (with coverage_ratio=0) also verifies comment.
	carolLog := core.NewRecord(logsCol)
	carolLog.Set("trail", t1.Id)
	carolLog.Set("author", f.actorC.Id)
	carolLog.Set("ascent_verified", true)
	carolLog.Set("gps_verified", true)
	carolLog.Set("coverage_ratio", 0)
	if err := f.app.Save(carolLog); err != nil {
		t.Fatalf("save carolLog: %v", err)
	}
	carolResp := postComment(f.tokenC, `{"trail":"`+t1.Id+`","author":"`+f.actorC.Id+`","rating":5,"text":"Summit verified"}`)
	if carolResp["gps_verified"] != true || carolResp["verified_summit_log_id"] != carolLog.Id {
		t.Fatalf("ascent_verified summit_log should verify comment: %#v", carolResp)
	}

	// 7. PATCH anti-spoofing: Bob patches his unverified comment with gps_verified=true -> overwritten back to false.
	bobCommentID, _ := bobResp["id"].(string)
	reqPatch := httptest.NewRequest(
		http.MethodPatch,
		"/api/collections/comments/records/"+bobCommentID,
		strings.NewReader(`{"text":"Edited","gps_verified":true,"coverage_ratio":0.99}`),
	)
	reqPatch.Header.Set("Content-Type", "application/json")
	reqPatch.Header.Set("Authorization", "Bearer "+f.tokenB)
	recPatch := httptest.NewRecorder()
	f.mux.ServeHTTP(recPatch, reqPatch)
	if recPatch.Code != http.StatusOK {
		t.Fatalf("patch comment = %d, body = %s", recPatch.Code, recPatch.Body.String())
	}
	var patchResp map[string]any
	_ = json.Unmarshal(recPatch.Body.Bytes(), &patchResp)
	if patchResp["gps_verified"] != false || patchResp["coverage_ratio"] != float64(0) {
		t.Fatalf("PATCH anti-spoof failed: %#v", patchResp)
	}
}
