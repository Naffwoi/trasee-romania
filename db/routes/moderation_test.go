package routes

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"pocketbase/hooks"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
)

type moderationRoutesFixture struct {
	t      *testing.T
	app    *core.BaseApp
	mux    http.Handler
	users  map[string]*core.Record
	actors map[string]*core.Record
	tokens map[string]string
}

func newModerationRoutesFixture(t *testing.T) *moderationRoutesFixture {
	t.Helper()
	app := newRemoteRealSchemaApp(t)
	router, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	se := &core.ServeEvent{App: app, Router: router}
	RegisterModerationRoutes(se)
	se.Router.GET("/remote/trail/{id}/comments", RemoteTrailCommentsList)
	mux, err := router.BuildMux()
	if err != nil {
		t.Fatal(err)
	}

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatal(err)
	}

	f := &moderationRoutesFixture{
		t:      t,
		app:    app,
		mux:    mux,
		users:  map[string]*core.Record{},
		actors: map[string]*core.Record{},
		tokens: map[string]string{},
	}
	for _, name := range []string{"alice", "bob", "carol", "dave"} {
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
		a.Set("iri", "https://trasee.skillfy.ro/api/v1/activitypub/user/"+name)
		a.Set("is_local", true)
		if err := app.SaveNoValidate(a); err != nil {
			t.Fatal(err)
		}
		f.users[name] = u
		f.actors[name] = a
		f.tokens[name] = tok
	}
	return f
}

func (f *moderationRoutesFixture) req(userKey, method, path string, body any) *httptest.ResponseRecorder {
	f.t.Helper()
	var buf []byte
	if body != nil {
		var err error
		buf, err = json.Marshal(body)
		if err != nil {
			f.t.Fatal(err)
		}
	}
	r := httptest.NewRequest(method, path, bytes.NewReader(buf))
	r.Header.Set("Content-Type", "application/json")
	if userKey != "" {
		r.Header.Set("Authorization", "Bearer "+f.tokens[userKey])
	}
	w := httptest.NewRecorder()
	f.mux.ServeHTTP(w, r)
	return w
}

func (f *moderationRoutesFixture) createTrail(authorKey, name string) *core.Record {
	f.t.Helper()
	col, err := f.app.FindCollectionByNameOrId("trails")
	if err != nil {
		f.t.Fatal(err)
	}
	rec := core.NewRecord(col)
	rec.Set("name", name)
	rec.Set("author", f.actors[authorKey].Id)
	rec.Set("public", true)
	if err := f.app.SaveNoValidate(rec); err != nil {
		f.t.Fatal(err)
	}
	return rec
}

func (f *moderationRoutesFixture) createComment(authorKey, trailID, text string) *core.Record {
	f.t.Helper()
	col, err := f.app.FindCollectionByNameOrId("comments")
	if err != nil {
		f.t.Fatal(err)
	}
	rec := core.NewRecord(col)
	rec.Set("author", f.actors[authorKey].Id)
	rec.Set("trail", trailID)
	rec.Set("text", text)
	if err := f.app.SaveNoValidate(rec); err != nil {
		f.t.Fatal(err)
	}
	return rec
}

func TestModerationReportRouteLifecycleAndRateLimit(t *testing.T) {
	f := newModerationRoutesFixture(t)
	now := time.Date(2026, 11, 26, 12, 0, 0, 0, time.UTC)
	prev := hooks.ModerationNow
	hooks.ModerationNow = func() time.Time { return now }
	t.Cleanup(func() { hooks.ModerationNow = prev })

	trail := f.createTrail("bob", "Bucegi Test")

	// Unauthenticated -> 401.
	if resp := f.req("", http.MethodPost, "/moderation/reports", map[string]any{
		"target_type": "trail",
		"target_id":   trail.Id,
		"reason":      "spam",
	}); resp.Code != http.StatusUnauthorized {
		t.Fatalf("anon POST /moderation/reports = %d, want 401", resp.Code)
	}

	// Invalid reason -> 400.
	if resp := f.req("alice", http.MethodPost, "/moderation/reports", map[string]any{
		"target_type": "trail",
		"target_id":   trail.Id,
		"reason":      "bogus",
	}); resp.Code != http.StatusBadRequest {
		t.Fatalf("bad reason = %d, want 400", resp.Code)
	}

	// Non-existent target -> 404.
	if resp := f.req("alice", http.MethodPost, "/moderation/reports", map[string]any{
		"target_type": "trail",
		"target_id":   "nonexistent1234",
		"reason":      "spam",
	}); resp.Code != http.StatusNotFound {
		t.Fatalf("missing target = %d, want 404 (%s)", resp.Code, resp.Body.String())
	}

	// 1st unique report -> 201, count 1, hidden false.
	r1 := f.req("alice", http.MethodPost, "/moderation/reports", map[string]any{
		"target_type": "trail",
		"target_id":   trail.Id,
		"reason":      "dangerous_info",
		"note":        "Pod rupt",
	})
	if r1.Code != http.StatusCreated {
		t.Fatalf("1st report = %d, want 201 (%s)", r1.Code, r1.Body.String())
	}
	var out struct {
		ID              string `json:"id"`
		OpenReportCount int    `json:"open_report_count"`
		Hidden          bool   `json:"hidden"`
		AlreadyReported bool   `json:"already_reported"`
	}
	_ = json.Unmarshal(r1.Body.Bytes(), &out)
	if out.OpenReportCount != 1 || out.Hidden || out.AlreadyReported {
		t.Fatalf("unexpected 1st report body: %+v", out)
	}

	// Duplicate by alice -> 200 idempotent, still count 1.
	rDup := f.req("alice", http.MethodPost, "/moderation/reports", map[string]any{
		"target_type": "trail",
		"target_id":   trail.Id,
		"reason":      "spam",
	})
	if rDup.Code != http.StatusOK {
		t.Fatalf("duplicate report = %d, want 200 (%s)", rDup.Code, rDup.Body.String())
	}
	out = struct {
		ID              string `json:"id"`
		OpenReportCount int    `json:"open_report_count"`
		Hidden          bool   `json:"hidden"`
		AlreadyReported bool   `json:"already_reported"`
	}{}
	_ = json.Unmarshal(rDup.Body.Bytes(), &out)
	if out.OpenReportCount != 1 || !out.AlreadyReported || out.Hidden {
		t.Fatalf("unexpected duplicate body: %+v", out)
	}

	// 2nd and 3rd unique reporters trigger hidden=true at 3.
	r2 := f.req("carol", http.MethodPost, "/moderation/reports", map[string]any{
		"target_type": "trail",
		"target_id":   trail.Id,
		"reason":      "dangerous_info",
	})
	if r2.Code != http.StatusCreated {
		t.Fatalf("2nd report = %d", r2.Code)
	}
	r3 := f.req("dave", http.MethodPost, "/moderation/reports", map[string]any{
		"target_type": "trail",
		"target_id":   trail.Id,
		"reason":      "dangerous_info",
	})
	if r3.Code != http.StatusCreated {
		t.Fatalf("3rd report = %d", r3.Code)
	}
	_ = json.Unmarshal(r3.Body.Bytes(), &out)
	if out.OpenReportCount != 3 || !out.Hidden {
		t.Fatalf("3rd report must auto-hide: %+v", out)
	}

	// Rate limit 20/day for alice (already used 1 report above -> 19 more succeed, 21st gets 429).
	for i := 0; i < hooks.ContentReportDailyLimit-1; i++ {
		tr := f.createTrail("bob", fmt.Sprintf("Extra Trail %d", i))
		resp := f.req("alice", http.MethodPost, "/moderation/reports", map[string]any{
			"target_type": "trail",
			"target_id":   tr.Id,
			"reason":      "spam",
		})
		if resp.Code != http.StatusCreated {
			t.Fatalf("report #%d = %d, want 201 (%s)", i+2, resp.Code, resp.Body.String())
		}
	}
	extra := f.createTrail("bob", "Trail #21")
	rOver := f.req("alice", http.MethodPost, "/moderation/reports", map[string]any{
		"target_type": "trail",
		"target_id":   extra.Id,
		"reason":      "spam",
	})
	if rOver.Code != http.StatusTooManyRequests {
		t.Fatalf("21st report = %d, want 429 (%s)", rOver.Code, rOver.Body.String())
	}
}

func TestModerationBlocksRoutesAndRemoteCommentsFiltering(t *testing.T) {
	f := newModerationRoutesFixture(t)
	trail := f.createTrail("bob", "Fagaras Ridge")
	cBob := f.createComment("bob", trail.Id, "Comment by bob")
	cCarol := f.createComment("carol", trail.Id, "Comment by carol")
	cAbusive := f.createComment("dave", trail.Id, "Reported 3 times")

	// 3 open reports on cAbusive.
	for _, u := range []string{"alice", "bob", "carol"} {
		resp := f.req(u, http.MethodPost, "/moderation/reports", map[string]any{
			"target_type": "comment",
			"target_id":   cAbusive.Id,
			"reason":      "harassment",
		})
		if resp.Code != http.StatusCreated {
			t.Fatalf("report comment by %s = %d: %s", u, resp.Code, resp.Body.String())
		}
	}

	// Self-block fails with 400.
	if resp := f.req("alice", http.MethodPost, "/moderation/blocks", map[string]any{
		"blocked": f.actors["alice"].Id,
	}); resp.Code != http.StatusBadRequest {
		t.Fatalf("self block = %d, want 400 (%s)", resp.Code, resp.Body.String())
	}

	// Alice blocks bob.
	bResp := f.req("alice", http.MethodPost, "/moderation/blocks", map[string]any{
		"blocked": f.actors["bob"].Id,
	})
	if bResp.Code != http.StatusCreated {
		t.Fatalf("block bob = %d, want 201 (%s)", bResp.Code, bResp.Body.String())
	}
	// Duplicate block is idempotent 200.
	bDup := f.req("alice", http.MethodPost, "/moderation/blocks", map[string]any{
		"blocked": f.actors["bob"].Id,
	})
	if bDup.Code != http.StatusOK {
		t.Fatalf("duplicate block = %d, want 200", bDup.Code)
	}

	// GET /moderation/blocks lists only own blocks.
	listResp := f.req("alice", http.MethodGet, "/moderation/blocks", nil)
	if listResp.Code != http.StatusOK {
		t.Fatalf("GET /moderation/blocks = %d", listResp.Code)
	}
	var blocksOut struct {
		BlockedActorIDs []string `json:"blocked_actor_ids"`
		Items           []struct {
			Blocked string `json:"blocked"`
		} `json:"items"`
	}
	_ = json.Unmarshal(listResp.Body.Bytes(), &blocksOut)
	if len(blocksOut.BlockedActorIDs) != 1 || blocksOut.BlockedActorIDs[0] != f.actors["bob"].Id {
		t.Fatalf("unexpected alice blocks: %+v", blocksOut)
	}

	// GET /remote/trail/{id}/comments for Alice excludes cBob (blocked) AND cAbusive (3 reports), keeping only cCarol.
	cmtResp := f.req("alice", http.MethodGet, "/remote/trail/"+trail.Id+"/comments?expand=author", nil)
	if cmtResp.Code != http.StatusOK {
		t.Fatalf("remote comments = %d: %s", cmtResp.Code, cmtResp.Body.String())
	}
	var cmtOut struct {
		TotalItems int `json:"totalItems"`
		Items      []struct {
			ID string `json:"id"`
		} `json:"items"`
	}
	_ = json.Unmarshal(cmtResp.Body.Bytes(), &cmtOut)
	if cmtOut.TotalItems != 1 || len(cmtOut.Items) != 1 || cmtOut.Items[0].ID != cCarol.Id {
		t.Fatalf("alice remote comments = total:%d items:%+v, want only carol (%s); bob=%s abusive=%s",
			cmtOut.TotalItems, cmtOut.Items, cCarol.Id, cBob.Id, cAbusive.Id)
	}

	// GET /remote/trail/{id}/comments for Carol excludes cAbusive (3 reports), keeps cBob and cCarol.
	carolResp := f.req("carol", http.MethodGet, "/remote/trail/"+trail.Id+"/comments?expand=author", nil)
	var carolOut struct {
		TotalItems int `json:"totalItems"`
		Items      []struct {
			ID string `json:"id"`
		} `json:"items"`
	}
	_ = json.Unmarshal(carolResp.Body.Bytes(), &carolOut)
	if carolOut.TotalItems != 2 || len(carolOut.Items) != 2 {
		t.Fatalf("carol remote comments = total:%d items:%+v, want 2", carolOut.TotalItems, carolOut.Items)
	}

	// GET /moderation/hidden returns blocked_actor_ids for alice and hidden_trail_ids for trails with >=3 open reports.
	for _, u := range []string{"alice", "carol", "dave"} {
		_ = f.req(u, http.MethodPost, "/moderation/reports", map[string]any{
			"target_type": "trail",
			"target_id":   trail.Id,
			"reason":      "spam",
		})
	}
	hidResp := f.req("alice", http.MethodGet, "/moderation/hidden", nil)
	if hidResp.Code != http.StatusOK {
		t.Fatalf("GET /moderation/hidden = %d", hidResp.Code)
	}
	var hidOut struct {
		BlockedActorIDs []string `json:"blocked_actor_ids"`
		HiddenTrailIDs  []string `json:"hidden_trail_ids"`
	}
	_ = json.Unmarshal(hidResp.Body.Bytes(), &hidOut)
	if len(hidOut.BlockedActorIDs) != 1 || hidOut.BlockedActorIDs[0] != f.actors["bob"].Id {
		t.Fatalf("unexpected hidden blocked_actor_ids: %+v", hidOut)
	}
	if len(hidOut.HiddenTrailIDs) != 1 || hidOut.HiddenTrailIDs[0] != trail.Id {
		t.Fatalf("unexpected hidden_trail_ids: %+v", hidOut)
	}

	// DELETE /moderation/blocks/{blockedId} unblocks bob.
	delResp := f.req("alice", http.MethodDelete, "/moderation/blocks/"+f.actors["bob"].Id, nil)
	if delResp.Code != http.StatusOK {
		t.Fatalf("DELETE /moderation/blocks = %d (%s)", delResp.Code, delResp.Body.String())
	}
	// After unblock, Alice sees cBob again (cAbusive still hidden).
	afterUnblock := f.req("alice", http.MethodGet, "/remote/trail/"+trail.Id+"/comments?expand=author", nil)
	var afterOut struct {
		TotalItems int `json:"totalItems"`
	}
	_ = json.Unmarshal(afterUnblock.Body.Bytes(), &afterOut)
	if afterOut.TotalItems != 2 {
		t.Fatalf("after unblock comments totalItems = %d, want 2", afterOut.TotalItems)
	}
}
