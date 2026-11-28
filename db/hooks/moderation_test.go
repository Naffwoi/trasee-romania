package hooks

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/types"
)

type moderationHooksFixture struct {
	t      *testing.T
	app    *core.BaseApp
	mux    http.Handler
	users  map[string]*core.Record
	actors map[string]*core.Record
	tokens map[string]string
}

func newModerationHooksFixture(t *testing.T) *moderationHooksFixture {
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
		if err := app.Save(usersCol); err != nil {
			t.Fatal(err)
		}
	}

	actorsCol := core.NewBaseCollection("activitypub_actors")
	actorsCol.ListRule = types.Pointer("")
	actorsCol.ViewRule = types.Pointer("")
	actorsCol.Fields.Add(
		&core.RelationField{Name: "user", CollectionId: usersCol.Id, MaxSelect: 1},
		&core.TextField{Name: "username"},
		&core.TextField{Name: "preferred_username"},
		&core.BoolField{Name: "is_local"},
	)
	if err := app.Save(actorsCol); err != nil {
		t.Fatal(err)
	}

	categoriesCol := core.NewBaseCollection("categories")
	categoriesCol.ListRule = types.Pointer("")
	categoriesCol.ViewRule = types.Pointer("")
	categoriesCol.Fields.Add(&core.TextField{Name: "name"})
	if err := app.Save(categoriesCol); err != nil {
		t.Fatal(err)
	}

	trailsCol := core.NewBaseCollection("trails")
	trailsCol.ListRule = types.Pointer("public = true")
	trailsCol.ViewRule = types.Pointer("public = true")
	trailsCol.Fields.Add(
		&core.TextField{Name: "name"},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, MaxSelect: 1},
		&core.RelationField{Name: "category", CollectionId: categoriesCol.Id, MaxSelect: 1},
		&core.BoolField{Name: "public"},
	)
	if err := app.Save(trailsCol); err != nil {
		t.Fatal(err)
	}

	commentsCol := core.NewBaseCollection("comments")
	commentsCol.ListRule = types.Pointer("")
	commentsCol.ViewRule = types.Pointer("")
	commentsCol.Fields.Add(
		&core.TextField{Name: "text"},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, MaxSelect: 1},
		&core.RelationField{Name: "trail", CollectionId: trailsCol.Id, MaxSelect: 1},
		&core.AutodateField{Name: "created", OnCreate: true},
	)
	if err := app.Save(commentsCol); err != nil {
		t.Fatal(err)
	}

	feedCol := core.NewBaseCollection("feed")
	feedCol.ListRule = types.Pointer("")
	feedCol.ViewRule = types.Pointer("")
	feedCol.Fields.Add(
		&core.RelationField{Name: "actor", CollectionId: actorsCol.Id, MaxSelect: 1},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, MaxSelect: 1},
		&core.TextField{Name: "type"},
		&core.TextField{Name: "item"},
		&core.AutodateField{Name: "created", OnCreate: true},
	)
	if err := app.Save(feedCol); err != nil {
		t.Fatal(err)
	}

	reportsCol := core.NewBaseCollection("content_reports")
	reportsCol.ListRule = types.Pointer(`@request.auth.id != "" && reporter = @request.auth.id`)
	reportsCol.ViewRule = types.Pointer(`@request.auth.id != "" && reporter = @request.auth.id`)
	reportsCol.CreateRule = types.Pointer(`@request.auth.id != "" && @request.body.reporter = @request.auth.id && (@request.body.status:isset = false || @request.body.status = "open")`)
	reportsCol.Fields.Add(
		&core.RelationField{Name: "reporter", CollectionId: usersCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.SelectField{Name: "target_type", Required: true, MaxSelect: 1, Values: []string{"trail", "summit_log", "list", "comment"}},
		&core.TextField{Name: "target_id", Required: true, Max: 128},
		&core.SelectField{Name: "reason", Required: true, MaxSelect: 1, Values: []string{"inappropriate", "dangerous_info", "privacy", "spam", "harassment"}},
		&core.TextField{Name: "note", Max: 500},
		&core.SelectField{Name: "status", Required: true, MaxSelect: 1, Values: []string{"open", "reviewed", "dismissed", "actioned"}},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	reportsCol.AddIndex("idx_content_reports_unique_reporter_target", true, "`reporter`, `target_type`, `target_id`", "")
	if err := app.Save(reportsCol); err != nil {
		t.Fatal(err)
	}

	blocksCol := core.NewBaseCollection("user_blocks")
	blocksCol.ListRule = types.Pointer(`@request.auth.id != "" && blocker = @request.auth.id`)
	blocksCol.ViewRule = types.Pointer(`@request.auth.id != "" && blocker = @request.auth.id`)
	blocksCol.CreateRule = types.Pointer(`@request.auth.id != "" && @request.body.blocker = @request.auth.id && blocked.user != @request.auth.id`)
	blocksCol.DeleteRule = types.Pointer(`@request.auth.id != "" && blocker = @request.auth.id`)
	blocksCol.Fields.Add(
		&core.RelationField{Name: "blocker", CollectionId: usersCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.RelationField{Name: "blocked", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.AutodateField{Name: "created", OnCreate: true},
	)
	blocksCol.AddIndex("idx_user_blocks_unique_pair", true, "`blocker`, `blocked`", "")
	if err := app.Save(blocksCol); err != nil {
		t.Fatal(err)
	}

	app.OnRecordCreateRequest("content_reports").BindFunc(CreateContentReportGuard())
	app.OnRecordCreateRequest("user_blocks").BindFunc(CreateUserBlockGuard())
	app.OnRecordsListRequest("feed", "profile_feed").BindFunc(ListFeedHandler())
	app.OnRecordsListRequest("comments").BindFunc(FilterModeratedCommentsHandler())

	router, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	mux, err := router.BuildMux()
	if err != nil {
		t.Fatal(err)
	}

	f := &moderationHooksFixture{
		t:      t,
		app:    app,
		mux:    mux,
		users:  map[string]*core.Record{},
		actors: map[string]*core.Record{},
		tokens: map[string]string{},
	}
	for _, name := range []string{"viewer", "author1", "author2", "reporter1", "reporter2", "reporter3"} {
		u := core.NewRecord(usersCol)
		u.Set("username", name)
		u.Set("email", name+"@example.com")
		u.Set("password", "secret-pass-123")
		if err := app.Save(u); err != nil {
			t.Fatal(err)
		}
		tok, err := u.NewAuthToken()
		if err != nil {
			t.Fatal(err)
		}
		a := core.NewRecord(actorsCol)
		a.Set("user", u.Id)
		a.Set("username", name)
		a.Set("preferred_username", name)
		a.Set("is_local", true)
		if err := app.Save(a); err != nil {
			t.Fatal(err)
		}
		f.users[name] = u
		f.actors[name] = a
		f.tokens[name] = tok
	}
	return f
}

func (f *moderationHooksFixture) request(userKey, method, path string, body any) *httptest.ResponseRecorder {
	f.t.Helper()
	var buf []byte
	if body != nil {
		var err error
		buf, err = json.Marshal(body)
		if err != nil {
			f.t.Fatal(err)
		}
	}
	req := httptest.NewRequest(method, path, bytes.NewReader(buf))
	req.Header.Set("Content-Type", "application/json")
	if userKey != "" {
		req.Header.Set("Authorization", f.tokens[userKey])
	}
	rec := httptest.NewRecorder()
	f.mux.ServeHTTP(rec, req)
	return rec
}

func TestContentReportDailyRateLimitAndDuplicateGuard(t *testing.T) {
	f := newModerationHooksFixture(t)
	now := time.Now().UTC().Truncate(time.Second)
	prevNow := ModerationNow
	ModerationNow = func() time.Time { return now }
	t.Cleanup(func() { ModerationNow = prevNow })

	// 20 distinct reports within 24h succeed.
	for i := 0; i < ContentReportDailyLimit; i++ {
		resp := f.request("reporter1", http.MethodPost, "/api/collections/content_reports/records", map[string]any{
			"reporter":    f.users["reporter1"].Id,
			"target_type": "comment",
			"target_id":   fmt.Sprintf("cmt-%02d", i),
			"reason":      "spam",
			"status":      "open",
		})
		if resp.Code != http.StatusOK {
			t.Fatalf("report #%d failed with %d: %s", i+1, resp.Code, resp.Body.String())
		}
	}

	// Duplicate report on already reported target returns 409 already_reported.
	dupResp := f.request("reporter2", http.MethodPost, "/api/collections/content_reports/records", map[string]any{
		"reporter":    f.users["reporter2"].Id,
		"target_type": "comment",
		"target_id":   "cmt-00",
		"reason":      "spam",
		"status":      "open",
	})
	if dupResp.Code != http.StatusOK {
		t.Fatalf("reporter2 first report = %d: %s", dupResp.Code, dupResp.Body.String())
	}
	dupResp2 := f.request("reporter2", http.MethodPost, "/api/collections/content_reports/records", map[string]any{
		"reporter":    f.users["reporter2"].Id,
		"target_type": "comment",
		"target_id":   "cmt-00",
		"reason":      "inappropriate",
		"status":      "open",
	})
	if dupResp2.Code != http.StatusConflict {
		t.Fatalf("duplicate report = %d, want 409 (%s)", dupResp2.Code, dupResp2.Body.String())
	}

	// 21st report for reporter1 within 24h returns 429 rate_limited.
	overResp := f.request("reporter1", http.MethodPost, "/api/collections/content_reports/records", map[string]any{
		"reporter":    f.users["reporter1"].Id,
		"target_type": "comment",
		"target_id":   "cmt-21",
		"reason":      "spam",
		"status":      "open",
	})
	if overResp.Code != http.StatusTooManyRequests {
		t.Fatalf("21st report = %d, want 429 (%s)", overResp.Code, overResp.Body.String())
	}

	// Advance clock by 25h -> reporter1 can report again.
	now = now.Add(25 * time.Hour)
	afterWindow := f.request("reporter1", http.MethodPost, "/api/collections/content_reports/records", map[string]any{
		"reporter":    f.users["reporter1"].Id,
		"target_type": "comment",
		"target_id":   "cmt-22",
		"reason":      "spam",
		"status":      "open",
	})
	if afterWindow.Code != http.StatusOK {
		t.Fatalf("report after 24h window = %d, want 200 (%s)", afterWindow.Code, afterWindow.Body.String())
	}
}

func TestFeedAndCommentsExcludeBlockedAuthorsAndThreeOpenReports(t *testing.T) {
	f := newModerationHooksFixture(t)
	trailsCol, _ := f.app.FindCollectionByNameOrId("trails")
	commentsCol, _ := f.app.FindCollectionByNameOrId("comments")
	feedCol, _ := f.app.FindCollectionByNameOrId("feed")
	reportsCol, _ := f.app.FindCollectionByNameOrId("content_reports")
	blocksCol, _ := f.app.FindCollectionByNameOrId("user_blocks")

	saveTrail := func(name, authorKey string) *core.Record {
		rec := core.NewRecord(trailsCol)
		rec.Set("name", name)
		rec.Set("author", f.actors[authorKey].Id)
		rec.Set("public", true)
		if err := f.app.Save(rec); err != nil {
			t.Fatal(err)
		}
		return rec
	}
	tClean := saveTrail("Clean Trail", "author1")
	tBlocked := saveTrail("Blocked Author Trail", "author2")
	tReported3 := saveTrail("Three Reports Trail", "author1")
	tReported2 := saveTrail("Two Reports Trail", "author1")

	for _, tr := range []*core.Record{tClean, tBlocked, tReported3, tReported2} {
		row := core.NewRecord(feedCol)
		row.Set("actor", f.actors["viewer"].Id)
		row.Set("author", tr.GetString("author"))
		row.Set("type", "trail")
		row.Set("item", tr.Id)
		if err := f.app.Save(row); err != nil {
			t.Fatal(err)
		}
	}

	saveComment := func(text, authorKey string) *core.Record {
		rec := core.NewRecord(commentsCol)
		rec.Set("text", text)
		rec.Set("author", f.actors[authorKey].Id)
		rec.Set("trail", tClean.Id)
		if err := f.app.Save(rec); err != nil {
			t.Fatal(err)
		}
		return rec
	}
	cClean := saveComment("Nice trail", "author1")
	cBlocked := saveComment("From blocked author", "author2")
	cReported3 := saveComment("Abusive comment", "author1")
	cReported2Dismissed1 := saveComment("Only two open reports", "author1")

	addReport := func(reporterKey, targetType, targetID, status string) {
		rec := core.NewRecord(reportsCol)
		rec.Set("reporter", f.users[reporterKey].Id)
		rec.Set("target_type", targetType)
		rec.Set("target_id", targetID)
		rec.Set("reason", "inappropriate")
		rec.Set("status", status)
		if err := f.app.Save(rec); err != nil {
			t.Fatal(err)
		}
	}

	// 3 open reports on tReported3 and cReported3 -> hidden for everyone.
	for _, rk := range []string{"reporter1", "reporter2", "reporter3"} {
		addReport(rk, "trail", tReported3.Id, "open")
		addReport(rk, "comment", cReported3.Id, "open")
	}
	// Only 2 open reports (+ 1 dismissed) -> stays visible.
	addReport("reporter1", "trail", tReported2.Id, "open")
	addReport("reporter2", "trail", tReported2.Id, "open")
	addReport("reporter3", "trail", tReported2.Id, "dismissed")

	addReport("reporter1", "comment", cReported2Dismissed1.Id, "open")
	addReport("reporter2", "comment", cReported2Dismissed1.Id, "open")
	addReport("reporter3", "comment", cReported2Dismissed1.Id, "dismissed")

	// viewer blocks author2.
	blk := core.NewRecord(blocksCol)
	blk.Set("blocker", f.users["viewer"].Id)
	blk.Set("blocked", f.actors["author2"].Id)
	if err := f.app.Save(blk); err != nil {
		t.Fatal(err)
	}

	// Check feed for viewer: must exclude tBlocked (blocked author) AND tReported3 (>= 3 open reports),
	// keeping tClean and tReported2.
	feedResp := f.request("viewer", http.MethodGet, "/api/collections/feed/records?perPage=50", nil)
	if feedResp.Code != http.StatusOK {
		t.Fatalf("feed list = %d: %s", feedResp.Code, feedResp.Body.String())
	}
	var feedBody struct {
		TotalItems int `json:"totalItems"`
		Items      []struct {
			Item string `json:"item"`
		} `json:"items"`
	}
	if err := json.Unmarshal(feedResp.Body.Bytes(), &feedBody); err != nil {
		t.Fatal(err)
	}
	seenFeed := map[string]bool{}
	for _, it := range feedBody.Items {
		seenFeed[it.Item] = true
	}
	if !seenFeed[tClean.Id] || !seenFeed[tReported2.Id] || seenFeed[tBlocked.Id] || seenFeed[tReported3.Id] {
		t.Fatalf("unexpected feed items for viewer: %+v (clean=%s rep2=%s blocked=%s rep3=%s)",
			seenFeed, tClean.Id, tReported2.Id, tBlocked.Id, tReported3.Id)
	}

	// Another user who did NOT block author2 STILL sees tBlocked, but NOT tReported3.
	otherFeedResp := f.request("reporter1", http.MethodGet, "/api/collections/feed/records?perPage=50", nil)
	var otherFeedBody struct {
		Items []struct {
			Item string `json:"item"`
		} `json:"items"`
	}
	_ = json.Unmarshal(otherFeedResp.Body.Bytes(), &otherFeedBody)
	seenOtherFeed := map[string]bool{}
	for _, it := range otherFeedBody.Items {
		seenOtherFeed[it.Item] = true
	}
	if !seenOtherFeed[tBlocked.Id] || seenOtherFeed[tReported3.Id] {
		t.Fatalf("unexpected feed items for reporter1: %+v", seenOtherFeed)
	}

	// Check comments for viewer: excludes cBlocked AND cReported3, keeps cClean and cReported2Dismissed1.
	cmtResp := f.request("viewer", http.MethodGet, "/api/collections/comments/records?perPage=50", nil)
	if cmtResp.Code != http.StatusOK {
		t.Fatalf("comments list = %d: %s", cmtResp.Code, cmtResp.Body.String())
	}
	var cmtBody struct {
		Items []struct {
			ID string `json:"id"`
		} `json:"items"`
	}
	_ = json.Unmarshal(cmtResp.Body.Bytes(), &cmtBody)
	seenCmt := map[string]bool{}
	for _, c := range cmtBody.Items {
		seenCmt[c.ID] = true
	}
	if !seenCmt[cClean.Id] || !seenCmt[cReported2Dismissed1.Id] || seenCmt[cBlocked.Id] || seenCmt[cReported3.Id] {
		t.Fatalf("unexpected comments for viewer: %+v", seenCmt)
	}
}
