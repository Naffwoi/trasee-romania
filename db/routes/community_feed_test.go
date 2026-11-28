package routes

import (
	"bytes"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"pocketbase/hooks"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
	"github.com/pocketbase/pocketbase/tools/hook"
	"github.com/pocketbase/pocketbase/tools/types"
)

type communityFeedFixture struct {
	t      *testing.T
	app    *core.BaseApp
	mux    http.Handler
	users  map[string]*core.Record
	actors map[string]*core.Record
	tokens map[string]string
}

func newCommunityFeedFixture(t *testing.T) *communityFeedFixture {
	t.Helper()
	app := newRemoteRealSchemaApp(t)
	router, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	se := &core.ServeEvent{App: app, Router: router}
	RegisterCommunityFeedRoutes(se)
	RegisterModerationRoutes(se)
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

	f := &communityFeedFixture{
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
		u.Set("password", "StrongPass123!")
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

func (f *communityFeedFixture) req(userKey, method, path string, body any) *httptest.ResponseRecorder {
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

func (f *communityFeedFixture) createTrail(
	authorKey string,
	name string,
	location string,
	public bool,
	lat float64,
	lon float64,
	withCoverPhoto bool,
) *core.Record {
	f.t.Helper()
	col, err := f.app.FindCollectionByNameOrId("trails")
	if err != nil {
		f.t.Fatal(err)
	}
	rec := core.NewRecord(col)
	rec.Set("name", name)
	rec.Set("location", location)
	rec.Set("author", f.actors[authorKey].Id)
	rec.Set("public", public)
	rec.Set("lat", lat)
	rec.Set("lon", lon)
	rec.Set("distance", 12500.0)
	rec.Set("elevation_gain", 850.0)
	rec.Set("duration", 14400.0)
	if withCoverPhoto {
		cover, err := filesystem.NewFileFromBytes(makeSampleJpeg(f.t, 80, 60), "cover.jpg")
		if err != nil {
			f.t.Fatal(err)
		}
		rec.Set("photos", []*filesystem.File{cover})
	}
	if err := f.app.SaveNoValidate(rec); err != nil {
		f.t.Fatal(err)
	}
	return rec
}

func (f *communityFeedFixture) createSummitLog(
	authorKey string,
	trailID string,
	text string,
	poly string,
	showStart bool,
	created time.Time,
	photoNames ...string,
) *core.Record {
	f.t.Helper()
	col, err := f.app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		f.t.Fatal(err)
	}
	rec := core.NewRecord(col)
	rec.Set("author", f.actors[authorKey].Id)
	rec.Set("trail", trailID)
	rec.Set("text", text)
	rec.Set("polyline", poly)
	rec.Set("show_start", showStart)
	rec.Set("distance", 11200.0)
	rec.Set("elevation_gain", 740.0)
	rec.Set("duration", 10800.0)
	if len(photoNames) > 0 {
		files := make([]*filesystem.File, 0, len(photoNames))
		for _, pn := range photoNames {
			file, err := filesystem.NewFileFromBytes(makeSampleJpeg(f.t, 64, 48), pn)
			if err != nil {
				f.t.Fatal(err)
			}
			files = append(files, file)
		}
		rec.Set("photos", files)
	}
	if err := f.app.Save(rec); err != nil {
		f.t.Fatal(err)
	}
	// Pin exact created timestamp in SQLite for deterministic newest-first ordering.
	if dt, err := types.ParseDateTime(created.UTC()); err == nil && !dt.IsZero() {
		if _, execErr := f.app.DB().NewQuery("UPDATE summit_logs SET created = {:c} WHERE id = {:id}").
			Bind(map[string]any{"c": dt.String(), "id": rec.Id}).
			Execute(); execErr != nil {
			f.t.Fatal(execErr)
		}
	}
	reloaded, err := f.app.FindRecordById("summit_logs", rec.Id)
	if err != nil {
		f.t.Fatal(err)
	}
	return reloaded
}

func (f *communityFeedFixture) addComment(authorKey, trailID, text string) *core.Record {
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

func (f *communityFeedFixture) addFollow(followerKey, followeeKey, status string) {
	f.t.Helper()
	col, err := f.app.FindCollectionByNameOrId("follows")
	if err != nil {
		f.t.Fatal(err)
	}
	rec := core.NewRecord(col)
	rec.Set("follower", f.actors[followerKey].Id)
	rec.Set("followee", f.actors[followeeKey].Id)
	rec.Set("status", status)
	if err := f.app.Save(rec); err != nil {
		f.t.Fatal(err)
	}
}

func TestCommunityReelsFlatteningCoverFallbackCursorAndFields(t *testing.T) {
	f := newCommunityFeedFixture(t)
	baseTime := time.Date(2026, 11, 20, 10, 0, 0, 0, time.UTC)

	trailWithCover := f.createTrail("bob", "Omu Peak", "Bucegi", true, 45.4458, 25.4563, true)
	trailNoCover := f.createTrail("carol", "Quiet Ridge", "Fagaras", true, 45.6000, 24.7300, false)
	privateTrail := f.createTrail("bob", "Secret Crag", "Bucegi", false, 45.4500, 25.4600, true)

	f.addComment("alice", trailWithCover.Id, "Awesome ridge!")
	f.addComment("carol", trailWithCover.Id, "Clear trail markers")

	// Oldest: 0 log photos + trail has cover photo -> 1 fallback reel item (empty polyline for old log!).
	logCoverFallback := f.createSummitLog("bob", trailWithCover.Id, "Legacy log without polyline", "", false, baseTime)
	// Middle: 0 log photos + trail has 0 photos -> skipped!
	_ = f.createSummitLog("carol", trailNoCover.Id, "No photos anywhere", "", true, baseTime.Add(1*time.Hour))
	// Private trail log -> must NEVER appear in public reels!
	_ = f.createSummitLog("bob", privateTrail.Id, "Private log", "_p~iF~ps|U", true, baseTime.Add(2*time.Hour), "priv.jpg")
	// Newest: 3 photos on log -> flattens into 3 reel items with photoIndex 0, 1, 2.
	logMulti := f.createSummitLog("carol", trailWithCover.Id, "Three summit shots", "_p~iF~ps|U_ulLnnqC", true, baseTime.Add(3*time.Hour), "p1.jpg", "p2.jpg", "p3.jpg")

	// Page 1 with limit=2 -> [logMulti:0, logMulti:1], hasMore=true.
	r1 := f.req("alice", http.MethodGet, "/community/reels?limit=2", nil)
	if r1.Code != http.StatusOK {
		t.Fatalf("GET page 1 = %d: %s", r1.Code, r1.Body.String())
	}
	var page1 CommunityReelsResponse
	if err := json.Unmarshal(r1.Body.Bytes(), &page1); err != nil {
		t.Fatalf("decode page 1: %v", err)
	}
	if len(page1.Items) != 2 || !page1.HasMore || page1.NextCursor == "" {
		t.Fatalf("unexpected page 1 envelope: len=%d hasMore=%v cursor=%q", len(page1.Items), page1.HasMore, page1.NextCursor)
	}
	if page1.Items[0].SummitLogID != logMulti.Id || page1.Items[0].PhotoIndex != 0 || page1.Items[0].PhotoCount != 3 {
		t.Fatalf("unexpected item[0]: %+v", page1.Items[0])
	}
	if page1.Items[1].SummitLogID != logMulti.Id || page1.Items[1].PhotoIndex != 1 || page1.Items[1].PhotoCount != 3 {
		t.Fatalf("unexpected item[1]: %+v", page1.Items[1])
	}
	if page1.Items[0].TrailName != "Omu Peak" || page1.Items[0].Location != "Bucegi" {
		t.Fatalf("missing joined trail fields: %+v", page1.Items[0])
	}
	if page1.Items[0].AuthorHandle != "carol" || page1.Items[0].AuthorID != f.actors["carol"].Id {
		t.Fatalf("missing joined actor fields: %+v", page1.Items[0])
	}
	if page1.Items[0].Polyline != "_p~iF~ps|U_ulLnnqC" || !page1.Items[0].ShowStart {
		t.Fatalf("unexpected polyline/showStart: poly=%q showStart=%v", page1.Items[0].Polyline, page1.Items[0].ShowStart)
	}
	if page1.Items[0].CommentCount != 2 {
		t.Fatalf("commentCount = %d, want 2", page1.Items[0].CommentCount)
	}
	if !strings.HasPrefix(page1.Items[0].PhotoURL, "/api/v1/files/summit_logs/"+logMulti.Id+"/") {
		t.Fatalf("unexpected photoUrl: %q", page1.Items[0].PhotoURL)
	}

	// Page 2 using cursor -> [logMulti:2, logCoverFallback:0], hasMore=false (exact boundary, no duplicates or skips!).
	r2 := f.req("alice", http.MethodGet, "/api/v1/community/reels?limit=2&cursor="+page1.NextCursor, nil)
	if r2.Code != http.StatusOK {
		t.Fatalf("GET page 2 = %d: %s", r2.Code, r2.Body.String())
	}
	var page2 CommunityReelsResponse
	if err := json.Unmarshal(r2.Body.Bytes(), &page2); err != nil {
		t.Fatalf("decode page 2: %v", err)
	}
	if len(page2.Items) != 2 || page2.HasMore || page2.NextCursor != "" {
		t.Fatalf("unexpected page 2 envelope: len=%d hasMore=%v cursor=%q", len(page2.Items), page2.HasMore, page2.NextCursor)
	}
	if page2.Items[0].SummitLogID != logMulti.Id || page2.Items[0].PhotoIndex != 2 {
		t.Fatalf("page2 item[0] should resume at logMulti:2, got %+v", page2.Items[0])
	}
	if page2.Items[1].SummitLogID != logCoverFallback.Id || page2.Items[1].PhotoIndex != 0 || page2.Items[1].PhotoCount != 1 {
		t.Fatalf("page2 item[1] should be trail cover fallback, got %+v", page2.Items[1])
	}
	if !strings.HasPrefix(page2.Items[1].PhotoURL, "/api/v1/files/trails/"+trailWithCover.Id+"/") {
		t.Fatalf("expected trail cover photoUrl, got %q", page2.Items[1].PhotoURL)
	}
	if page2.Items[1].Polyline != "" {
		t.Fatalf("legacy log without polyline must keep empty polyline, got %q", page2.Items[1].Polyline)
	}
}

func TestCommunityReelsModerationBlocksReportsAndTabs(t *testing.T) {
	f := newCommunityFeedFixture(t)
	baseTime := time.Date(2026, 11, 21, 10, 0, 0, 0, time.UTC)

	trailBucegi := f.createTrail("bob", "Bucegi Good", "Bucegi", true, 45.4458, 25.4563, true)
	trailReported := f.createTrail("dave", "Bad Trail", "Bucegi", true, 45.4460, 25.4565, true)
	trailFar := f.createTrail("carol", "Retezat Far", "Retezat", true, 45.3667, 22.8833, true)

	logByBob := f.createSummitLog("bob", trailBucegi.Id, "Bob blocked log", "", true, baseTime, "b1.jpg")
	logByCarol := f.createSummitLog("carol", trailBucegi.Id, "Carol clean log", "", true, baseTime.Add(1*time.Hour), "c1.jpg")
	logReported3x := f.createSummitLog("dave", trailBucegi.Id, "Spam log", "", true, baseTime.Add(2*time.Hour), "d1.jpg")
	logOnReportedTrail := f.createSummitLog("carol", trailReported.Id, "On bad trail", "", true, baseTime.Add(3*time.Hour), "t1.jpg")
	logFar := f.createSummitLog("carol", trailFar.Id, "Far away", "", true, baseTime.Add(4*time.Hour), "f1.jpg")

	// Alice blocks Bob.
	if resp := f.req("alice", http.MethodPost, "/moderation/blocks", map[string]any{
		"blocked": f.actors["bob"].Id,
	}); resp.Code != http.StatusCreated {
		t.Fatalf("block bob = %d: %s", resp.Code, resp.Body.String())
	}

	// 3 open reports on logReported3x -> auto-hidden.
	for _, reporter := range []string{"alice", "bob", "carol"} {
		if resp := f.req(reporter, http.MethodPost, "/moderation/reports", map[string]any{
			"target_type": "summit_log",
			"target_id":   logReported3x.Id,
			"reason":      "spam",
		}); resp.Code != http.StatusCreated {
			t.Fatalf("report log by %s = %d: %s", reporter, resp.Code, resp.Body.String())
		}
	}
	// 3 open reports on trailReported -> logs on that trail auto-hidden too!
	for _, reporter := range []string{"alice", "bob", "carol"} {
		if resp := f.req(reporter, http.MethodPost, "/moderation/reports", map[string]any{
			"target_type": "trail",
			"target_id":   trailReported.Id,
			"reason":      "dangerous_info",
		}); resp.Code != http.StatusCreated {
			t.Fatalf("report trail by %s = %d: %s", reporter, resp.Code, resp.Body.String())
		}
	}

	// Country tab as Alice: excludes logByBob (blocked), logReported3x (3 reports), logOnReportedTrail (trail 3 reports).
	// Leaves logFar and logByCarol!
	countryResp := f.req("alice", http.MethodGet, "/community/reels?tab=country", nil)
	if countryResp.Code != http.StatusOK {
		t.Fatalf("GET country = %d: %s", countryResp.Code, countryResp.Body.String())
	}
	var countryOut CommunityReelsResponse
	_ = json.Unmarshal(countryResp.Body.Bytes(), &countryOut)
	if len(countryOut.Items) != 2 {
		t.Fatalf("alice country items = %d (%+v), want 2 [logFar, logByCarol]", len(countryOut.Items), countryOut.Items)
	}
	if countryOut.Items[0].SummitLogID != logFar.Id || countryOut.Items[1].SummitLogID != logByCarol.Id {
		t.Fatalf("unexpected alice country order: [%s, %s], want [%s, %s]",
			countryOut.Items[0].SummitLogID, countryOut.Items[1].SummitLogID, logFar.Id, logByCarol.Id)
	}

	// Anonymous country tab: still excludes logReported3x & logOnReportedTrail, DOES include logByBob.
	anonResp := f.req("", http.MethodGet, "/community/reels?tab=country", nil)
	var anonOut CommunityReelsResponse
	_ = json.Unmarshal(anonResp.Body.Bytes(), &anonOut)
	if len(anonOut.Items) != 3 {
		t.Fatalf("anon country items = %d, want 3 (bob + carol + far)", len(anonOut.Items))
	}
	foundBob := false
	for _, it := range anonOut.Items {
		if it.SummitLogID == logReported3x.Id || it.SummitLogID == logOnReportedTrail.Id {
			t.Fatalf("auto-hidden target leaked to anon: %s", it.SummitLogID)
		}
		if it.SummitLogID == logByBob.Id {
			foundBob = true
		}
	}
	if !foundBob {
		t.Fatal("expected anon viewer to see bob's unblocked log")
	}

	// Nearby tab around Bucegi (45.4458, 25.4563) for Alice: excludes Retezat (~200km away), leaves only logByCarol.
	nearbyResp := f.req("alice", http.MethodGet, "/community/reels?tab=nearby&lat=45.4458&lon=25.4563", nil)
	if nearbyResp.Code != http.StatusOK {
		t.Fatalf("GET nearby = %d: %s", nearbyResp.Code, nearbyResp.Body.String())
	}
	var nearbyOut CommunityReelsResponse
	_ = json.Unmarshal(nearbyResp.Body.Bytes(), &nearbyOut)
	if len(nearbyOut.Items) != 1 || nearbyOut.Items[0].SummitLogID != logByCarol.Id {
		t.Fatalf("alice nearby items = %+v, want only logByCarol (%s)", nearbyOut.Items, logByCarol.Id)
	}

	// Friends tab: anonymous -> empty; Alice follows Carol (accepted) & Dave (pending) -> sees Carol only.
	anonFriends := f.req("", http.MethodGet, "/community/reels?tab=friends", nil)
	if anonFriends.Code != http.StatusOK {
		t.Fatalf("anon friends = %d, want 200", anonFriends.Code)
	}
	var anonFriendsOut CommunityReelsResponse
	_ = json.Unmarshal(anonFriends.Body.Bytes(), &anonFriendsOut)
	if len(anonFriendsOut.Items) != 0 {
		t.Fatalf("anon friends items = %d, want 0", len(anonFriendsOut.Items))
	}

	f.addFollow("alice", "carol", "accepted")
	f.addFollow("alice", "bob", "accepted") // bob is blocked by alice -> still excluded!
	friendsResp := f.req("alice", http.MethodGet, "/community/reels?tab=friends", nil)
	if friendsResp.Code != http.StatusOK {
		t.Fatalf("alice friends = %d: %s", friendsResp.Code, friendsResp.Body.String())
	}
	var friendsOut CommunityReelsResponse
	_ = json.Unmarshal(friendsResp.Body.Bytes(), &friendsOut)
	if len(friendsOut.Items) != 2 || friendsOut.Items[0].SummitLogID != logFar.Id || friendsOut.Items[1].SummitLogID != logByCarol.Id {
		t.Fatalf("alice friends items = %+v, want carol's 2 logs only", friendsOut.Items)
	}
}

func TestCommunitySummitLogLikeToggleAndReelsSync(t *testing.T) {
	f := newCommunityFeedFixture(t)
	trail := f.createTrail("bob", "Piatra Craiului", "Carpati", true, 45.52, 25.21, true)
	logRec := f.createSummitLog("bob", trail.Id, "Epic ridge", "", true, time.Date(2026, 11, 22, 9, 0, 0, 0, time.UTC), "ridge.jpg")

	// Unauthenticated like/unlike rejected with 401.
	if resp := f.req("", http.MethodPut, "/community/summit-log-like", map[string]any{"summitLogId": logRec.Id}); resp.Code != http.StatusUnauthorized {
		t.Fatalf("anon PUT like = %d, want 401", resp.Code)
	}
	if resp := f.req("", http.MethodPost, "/api/v1/community/summit-log-like/delete", map[string]any{"summitLogId": logRec.Id}); resp.Code != http.StatusUnauthorized {
		t.Fatalf("anon POST unlike = %d, want 401", resp.Code)
	}

	// Non-existent summit log -> 404.
	if resp := f.req("alice", http.MethodPut, "/community/summit-log-like", map[string]any{"summitLogId": "nonexistent1234"}); resp.Code != http.StatusNotFound {
		t.Fatalf("missing log PUT like = %d, want 404", resp.Code)
	}

	// Alice likes logRec (idempotent double PUT stays count=1).
	for i := range 2 {
		resp := f.req("alice", http.MethodPut, "/community/summit-log-like", map[string]any{"summitLogId": logRec.Id})
		if resp.Code != http.StatusOK {
			t.Fatalf("alice PUT like #%d = %d: %s", i+1, resp.Code, resp.Body.String())
		}
		var out SummitLogLikeResponse
		_ = json.Unmarshal(resp.Body.Bytes(), &out)
		if out.SummitLogID != logRec.Id || !out.LikedByMe || out.LikeCount != 1 {
			t.Fatalf("alice PUT like #%d body = %+v, want likedByMe=true likeCount=1", i+1, out)
		}
	}

	// Carol likes logRec via /api/v1 prefix -> count=2.
	carolLike := f.req("carol", http.MethodPut, "/api/v1/community/summit-log-like", map[string]any{"summitLogId": logRec.Id})
	if carolLike.Code != http.StatusOK {
		t.Fatalf("carol PUT like = %d: %s", carolLike.Code, carolLike.Body.String())
	}
	var carolOut SummitLogLikeResponse
	_ = json.Unmarshal(carolLike.Body.Bytes(), &carolOut)
	if !carolOut.LikedByMe || carolOut.LikeCount != 2 {
		t.Fatalf("carol PUT like = %+v, want likedByMe=true likeCount=2", carolOut)
	}

	// Reels reflects likeCount=2, likedByMe=true for Alice, likedByMe=false for Bob.
	aliceReels := f.req("alice", http.MethodGet, "/community/reels", nil)
	var aOut CommunityReelsResponse
	_ = json.Unmarshal(aliceReels.Body.Bytes(), &aOut)
	if len(aOut.Items) != 1 || aOut.Items[0].LikeCount != 2 || !aOut.Items[0].LikedByMe {
		t.Fatalf("alice reels like state = %+v, want likeCount=2 likedByMe=true", aOut.Items)
	}

	bobReels := f.req("bob", http.MethodGet, "/community/reels", nil)
	var bOut CommunityReelsResponse
	_ = json.Unmarshal(bobReels.Body.Bytes(), &bOut)
	if len(bOut.Items) != 1 || bOut.Items[0].LikeCount != 2 || bOut.Items[0].LikedByMe {
		t.Fatalf("bob reels like state = %+v, want likeCount=2 likedByMe=false", bOut.Items)
	}

	// Bob calling delete does NOT delete Alice's or Carol's like (count remains 2).
	bobDel := f.req("bob", http.MethodPost, "/community/summit-log-like/delete", map[string]any{"summitLogId": logRec.Id})
	if bobDel.Code != http.StatusOK {
		t.Fatalf("bob POST unlike = %d: %s", bobDel.Code, bobDel.Body.String())
	}
	var bobDelOut SummitLogLikeResponse
	_ = json.Unmarshal(bobDel.Body.Bytes(), &bobDelOut)
	if bobDelOut.LikedByMe || bobDelOut.LikeCount != 2 {
		t.Fatalf("bob POST unlike = %+v, want likedByMe=false likeCount=2", bobDelOut)
	}

	// Alice unlikes -> count drops to 1, likedByMe=false.
	aliceDel := f.req("alice", http.MethodPost, "/api/v1/community/summit-log-like/delete", map[string]any{"summitLogId": logRec.Id})
	if aliceDel.Code != http.StatusOK {
		t.Fatalf("alice POST unlike = %d: %s", aliceDel.Code, aliceDel.Body.String())
	}
	var aliceDelOut SummitLogLikeResponse
	_ = json.Unmarshal(aliceDel.Body.Bytes(), &aliceDelOut)
	if aliceDelOut.LikedByMe || aliceDelOut.LikeCount != 1 {
		t.Fatalf("alice POST unlike = %+v, want likedByMe=false likeCount=1", aliceDelOut)
	}
}

func TestCommunityReelsActivityTypeLegacyDefaultAndWinterLogs(t *testing.T) {
	f := newCommunityFeedFixture(t)
	baseTime := time.Date(2026, 11, 25, 8, 0, 0, 0, time.UTC)

	trail := f.createTrail("bob", "Postavarul Winter", "Brasov", true, 45.5700, 25.5650, true)

	// Legacy log with empty activity_type in SQLite -> reels must normalize to "hike".
	legacyLog := f.createSummitLog("bob", trail.Id, "Legacy blank activity", "", true, baseTime, "legacy.jpg")
	if legacyLog.GetString("activity_type") != "" {
		t.Fatalf("expected legacy test record to have blank activity_type in DB, got %q", legacyLog.GetString("activity_type"))
	}

	setActivityType := func(rec *core.Record, activityType string) {
		t.Helper()
		rec.Set("activity_type", activityType)
		if err := f.app.Save(rec); err != nil {
			t.Fatalf("save activity_type=%q: %v", activityType, err)
		}
	}

	hikeLog := f.createSummitLog("carol", trail.Id, "Summer hike", "", true, baseTime.Add(1*time.Hour), "hike.jpg")
	setActivityType(hikeLog, "hike")

	skiTouringLog := f.createSummitLog("carol", trail.Id, "Dawn skin track", "", true, baseTime.Add(2*time.Hour), "touring.jpg")
	setActivityType(skiTouringLog, "ski_touring")

	resortSkiLog := f.createSummitLog("dave", trail.Id, "Groomer laps", "", true, baseTime.Add(3*time.Hour), "resort.jpg")
	setActivityType(resortSkiLog, "resort_ski")

	snowshoeLog := f.createSummitLog("alice", trail.Id, "Forest snowshoe", "", true, baseTime.Add(4*time.Hour), "snowshoe.jpg")
	setActivityType(snowshoeLog, "snowshoe")

	resp := f.req("alice", http.MethodGet, "/community/reels?limit=10", nil)
	if resp.Code != http.StatusOK {
		t.Fatalf("GET /community/reels = %d: %s", resp.Code, resp.Body.String())
	}

	var out CommunityReelsResponse
	if err := json.Unmarshal(resp.Body.Bytes(), &out); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	if len(out.Items) != 5 {
		t.Fatalf("items len = %d, want 5", len(out.Items))
	}

	wantByLogID := map[string]string{
		legacyLog.Id:     "hike",
		hikeLog.Id:       "hike",
		skiTouringLog.Id: "ski_touring",
		resortSkiLog.Id:  "resort_ski",
		snowshoeLog.Id:   "snowshoe",
	}
	for _, item := range out.Items {
		want, ok := wantByLogID[item.SummitLogID]
		if !ok {
			t.Fatalf("unexpected summitLogId %q", item.SummitLogID)
		}
		if item.ActivityType != want {
			t.Fatalf("summitLogId=%s activityType = %q, want %q", item.SummitLogID, item.ActivityType, want)
		}
	}

	// Verify exact JSON field name "activityType" in serialized output.
	var raw struct {
		Items []map[string]any `json:"items"`
	}
	if err := json.Unmarshal(resp.Body.Bytes(), &raw); err != nil {
		t.Fatalf("decode raw JSON: %v", err)
	}
	if len(raw.Items) != 5 {
		t.Fatalf("raw items len = %d, want 5", len(raw.Items))
	}
	if got, _ := raw.Items[0]["activityType"].(string); got != "snowshoe" {
		t.Fatalf("newest raw item activityType = %q, want %q", got, "snowshoe")
	}
	if got, _ := raw.Items[4]["activityType"].(string); got != "hike" {
		t.Fatalf("legacy raw item activityType = %q, want %q", got, "hike")
	}
}

func TestCreateSummitLogHandlerDefaultsBlankActivityTypeToHike(t *testing.T) {
	f := newCommunityFeedFixture(t)
	trail := f.createTrail("bob", "Ciucas Ridge", "Carpati", true, 45.52, 25.92, true)
	col, err := f.app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatalf("find summit_logs: %v", err)
	}

	sentinel := errors.New("stop-after-pre-save")
	cases := []struct {
		name      string
		input     string
		wantValue string
		wantValid bool
	}{
		{name: "empty defaults to hike", input: "", wantValue: "hike", wantValid: true},
		{name: "whitespace defaults to hike", input: "   ", wantValue: "hike", wantValid: true},
		{name: "explicit hike preserved", input: "hike", wantValue: "hike", wantValid: true},
		{name: "explicit ski_touring preserved", input: "ski_touring", wantValue: "ski_touring", wantValid: true},
		{name: "explicit resort_ski preserved", input: "resort_ski", wantValue: "resort_ski", wantValid: true},
		{name: "explicit snowshoe preserved", input: "snowshoe", wantValue: "snowshoe", wantValid: true},
		{name: "invalid value not overwritten and fails save", input: "paragliding", wantValue: "paragliding", wantValid: false},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := core.NewRecord(col)
			rec.Set("author", f.actors["bob"].Id)
			rec.Set("trail", trail.Id)
			rec.Set("text", tc.name)
			if tc.input != "" {
				rec.Set("activity_type", tc.input)
			}

			var chain hook.Hook[*core.RecordRequestEvent]
			chain.BindFunc(hooks.CreateSummitLogHandler(nil))

			var saveErr error
			ev := &core.RecordRequestEvent{
				RequestEvent: &core.RequestEvent{App: f.app},
				Record:       rec,
			}
			err := chain.Trigger(ev, func(e *core.RecordRequestEvent) error {
				saveErr = f.app.Save(e.Record)
				return sentinel
			})
			if !errors.Is(err, sentinel) {
				t.Fatalf("unexpected hook error: %v", err)
			}
			if got := rec.GetString("activity_type"); got != tc.wantValue {
				t.Fatalf("activity_type after hook = %q, want %q", got, tc.wantValue)
			}
			if tc.wantValid && saveErr != nil {
				t.Fatalf("expected valid save for %q, got error: %v", tc.wantValue, saveErr)
			}
			if !tc.wantValid && saveErr == nil {
				t.Fatalf("expected save to fail validation for invalid activity_type %q", tc.wantValue)
			}
		})
	}
}
