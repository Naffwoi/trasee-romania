package routes

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
	"github.com/pocketbase/pocketbase/tools/security"

	"pocketbase/services/live"
)

func TestTrailLeaderboardRankingPeriodsMeAndAccess(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	// Fix clock to 2026-11-20 12:00 UTC (14:00 Europe/Bucharest).
	fixedNow := time.Date(2026, 11, 20, 12, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return fixedNow }
	handler.ActorCache = NewActorIDCache(0)
	registerTrailLiveRouterGroups(pbRouter, handler)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}

	usersCol, _ := app.FindCollectionByNameOrId("users")
	actorsCol, _ := app.FindCollectionByNameOrId("activitypub_actors")
	trailsCol, _ := app.FindCollectionByNameOrId("trails")
	logsCol, _ := app.FindCollectionByNameOrId("summit_logs")
	followsCol, _ := app.FindCollectionByNameOrId("follows")
	sessionsCol, _ := app.FindCollectionByNameOrId("device_sessions")

	makeUser := func(username, displayName string) (*core.Record, *core.Record, string) {
		t.Helper()
		u := core.NewRecord(usersCol)
		u.Set("username", username)
		u.SetEmail(username + "@example.com")
		u.SetPassword("StrongPass123!")
		u.Set("verified", true)
		if err := app.Save(u); err != nil {
			t.Fatalf("save user %s: %v", username, err)
		}
		a := core.NewRecord(actorsCol)
		a.Set("actor_type", "person")
		a.Set("user", u.Id)
		a.Set("username", displayName)
		a.Set("preferred_username", username)
		a.Set("domain", "local.example")
		a.Set("icon", "https://local.example/avatar/"+username+".png")
		a.Set("is_local", true)
		a.Set("iri", "https://local.example/api/v1/activitypub/user/"+username)
		a.Set("inbox", "https://local.example/api/v1/activitypub/user/"+username+"/inbox")
		a.Set("outbox", "https://local.example/api/v1/activitypub/user/"+username+"/outbox")
		a.Set("followers", "https://local.example/api/v1/activitypub/user/"+username+"/followers")
		a.Set("following", "https://local.example/api/v1/activitypub/user/"+username+"/following")
		a.Set("public_key", "-----BEGIN PUBLIC KEY-----\ntest\n-----END PUBLIC KEY-----")
		if err := app.Save(a); err != nil {
			t.Fatalf("save actor %s: %v", username, err)
		}
		rawWDS := "wds_" + username + "0123456789abcdef0123456789abcdef"
		sess := core.NewRecord(sessionsCol)
		sess.Set("user", u.Id)
		sess.Set("token_hash", security.SHA256(rawWDS))
		sess.Set("name", "Test Phone")
		sess.Set("platform", "ios")
		if err := app.Save(sess); err != nil {
			t.Fatalf("save device session %s: %v", username, err)
		}
		return u, a, rawWDS
	}

	_, actorAlice, wdsAlice := makeUser("alice", "Alice Munte")
	userBob, actorBob, _ := makeUser("bob", "Bob Creasta")
	_, actorCarol, _ := makeUser("carol", "Carol Vale")
	_, actorDan, _ := makeUser("dan", "Dan Octombrie")

	// Alice follows Bob (accepted) and Carol (pending -> must NOT appear in friends).
	fBob := core.NewRecord(followsCol)
	fBob.Set("follower", actorAlice.Id)
	fBob.Set("followee", actorBob.Id)
	fBob.Set("status", "accepted")
	if err := app.Save(fBob); err != nil {
		t.Fatalf("save follow bob: %v", err)
	}
	fCarol := core.NewRecord(followsCol)
	fCarol.Set("follower", actorAlice.Id)
	fCarol.Set("followee", actorCarol.Id)
	fCarol.Set("status", "pending")
	if err := app.Save(fCarol); err != nil {
		t.Fatalf("save follow carol: %v", err)
	}

	// Create public trail with GPX summit at (45.4450, 25.4560, ele 2505.0) + a private trail.
	trailGPX := []byte(`<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><trkseg>` +
		`<trkpt lat="45.4000" lon="25.5000"><ele>1000</ele></trkpt>` +
		`<trkpt lat="45.4450" lon="25.4560"><ele>2505</ele></trkpt>` +
		`</trkseg></trk></gpx>`)
	gpxFile, err := filesystem.NewFileFromBytes(trailGPX, "omu.gpx")
	if err != nil {
		t.Fatal(err)
	}
	pubTrail := core.NewRecord(trailsCol)
	pubTrail.Set("name", "Vf. Omu")
	pubTrail.Set("author", actorAlice.Id)
	pubTrail.Set("public", true)
	pubTrail.Set("difficulty", "difficult")
	pubTrail.Set("gpx", gpxFile)
	if err := app.Save(pubTrail); err != nil {
		t.Fatalf("save pubTrail: %v", err)
	}

	privTrail := core.NewRecord(trailsCol)
	privTrail.Set("name", "Secret Trail")
	privTrail.Set("author", actorAlice.Id)
	privTrail.Set("public", false)
	privTrail.Set("difficulty", "easy")
	if err := app.Save(privTrail); err != nil {
		t.Fatalf("save privTrail: %v", err)
	}

	addLog := func(actor *core.Record, dateUTC string, sec int, verified bool) *core.Record {
		t.Helper()
		l := core.NewRecord(logsCol)
		l.Set("trail", pubTrail.Id)
		l.Set("author", actor.Id)
		l.Set("date", dateUTC)
		l.Set("ascent_seconds", sec)
		l.Set("ascent_verified", verified)
		if err := app.Save(l); err != nil {
			t.Fatalf("save summit_log: %v", err)
		}
		return l
	}

	// Seed ascents:
	// - Alice: 3 verified ascents: Oct 10 (5400s), Nov 5 (5100s = previous), Nov 18 (4500s = last & best!) + 1 unverified (1200s, ignored).
	addLog(actorAlice, "2026-10-10 09:00:00.000Z", 5400, true)
	addLog(actorAlice, "2026-11-05 09:00:00.000Z", 5100, true)
	aliceBestLog := addLog(actorAlice, "2026-11-18 09:00:00.000Z", 4500, true)
	addLog(actorAlice, "2026-11-19 09:00:00.000Z", 1200, false) // unverified -> must be ignored!

	// - Bob (friend): 4200s on 2026-10-31 22:30 UTC == 2026-11-01 00:30 Europe/Bucharest (counts in November!).
	bobLog := addLog(actorBob, "2026-10-31 22:30:00.000Z", 4200, true)

	// - Carol (not accepted friend): 4800s in November.
	addLog(actorCarol, "2026-11-12 10:00:00.000Z", 4800, true)

	// - Dan: 3900s on 2026-10-31 21:30 UTC == 2026-10-31 23:30 Europe/Bucharest (October -> excluded from month, #1 in all!).
	danLog := addLog(actorDan, "2026-10-31 21:30:00.000Z", 3900, true)

	// 1. Private trail & unknown trail -> 404 not_found envelope.
	for _, badID := range []string{privTrail.Id, "missingtrail001"} {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/"+badID+"/leaderboard", nil)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusNotFound {
			t.Fatalf("trail %s: status = %d, want 404 (body: %s)", badID, rec.Code, rec.Body.String())
		}
		var errBody map[string]any
		_ = json.Unmarshal(rec.Body.Bytes(), &errBody)
		if errBody["code"] != "not_found" {
			t.Fatalf("trail %s: code = %v, want not_found (body: %s)", badID, errBody["code"], rec.Body.String())
		}
	}

	// 2. Default period=month via public route with Alice's wds_ token:
	// Ranked in November (Europe/Bucharest): #1 Bob (4200s), #2 Alice (4500s), #3 Carol (4800s). Dan is in October.
	reqMonth := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/"+pubTrail.Id+"/leaderboard", nil)
	reqMonth.Header.Set("Authorization", "Bearer "+wdsAlice)
	recMonth := httptest.NewRecorder()
	mux.ServeHTTP(recMonth, reqMonth)
	if recMonth.Code != http.StatusOK {
		t.Fatalf("month status = %d: %s", recMonth.Code, recMonth.Body.String())
	}
	var monthResp map[string]any
	if err := json.Unmarshal(recMonth.Body.Bytes(), &monthResp); err != nil {
		t.Fatalf("unmarshal month: %v", err)
	}
	if monthResp["trail"] != pubTrail.Id || monthResp["period"] != "month" || monthResp["total_ascents"] != float64(7) {
		t.Fatalf("unexpected header fields: %#v", monthResp)
	}
	summit, ok := monthResp["summit"].(map[string]any)
	if !ok || summit["lat"] != 45.445 || summit["lon"] != 25.456 || summit["ele"] != 2505.0 {
		t.Fatalf("unexpected summit: %#v", monthResp["summit"])
	}
	rowsMonth, _ := monthResp["rows"].([]any)
	if len(rowsMonth) != 3 {
		t.Fatalf("month rows len = %d, want 3: %#v", len(rowsMonth), rowsMonth)
	}
	r0 := rowsMonth[0].(map[string]any)
	r1 := rowsMonth[1].(map[string]any)
	if r0["rank"] != float64(1) || r0["summit_log"] != bobLog.Id || r0["ascent_seconds"] != float64(4200) {
		t.Fatalf("month row 0 = %#v", r0)
	}
	if r1["rank"] != float64(2) || r1["summit_log"] != aliceBestLog.Id || r1["ascent_seconds"] != float64(4500) {
		t.Fatalf("month row 1 = %#v", r1)
	}
	meMonth, ok := monthResp["me"].(map[string]any)
	if !ok {
		t.Fatalf("expected me object, got %#v", monthResp["me"])
	}
	if meMonth["rank"] != float64(2) || meMonth["total"] != float64(3) ||
		meMonth["best_seconds"] != float64(4500) ||
		meMonth["last_seconds"] != float64(4500) ||
		meMonth["previous_seconds"] != float64(5100) {
		t.Fatalf("unexpected me object: %#v", meMonth)
	}

	// 3. period=all via internal route (/live/trail/{id}/leaderboard) with limit=2:
	// Ranked all-time: #1 Dan (3900), #2 Bob (4200), #3 Alice (4500), #4 Carol (4800).
	reqAll := httptest.NewRequest(http.MethodGet, fmt.Sprintf("/live/trail/%s/leaderboard?period=all&limit=2", pubTrail.Id), nil)
	reqAll.Header.Set("X-Internal-Secret", testLiveSecret)
	reqAll.Header.Set("Authorization", "Bearer "+wdsAlice)
	recAll := httptest.NewRecorder()
	mux.ServeHTTP(recAll, reqAll)
	if recAll.Code != http.StatusOK {
		t.Fatalf("all status = %d: %s", recAll.Code, recAll.Body.String())
	}
	var allResp map[string]any
	_ = json.Unmarshal(recAll.Body.Bytes(), &allResp)
	rowsAll, _ := allResp["rows"].([]any)
	if len(rowsAll) != 2 {
		t.Fatalf("all rows (limit=2) len = %d, want 2", len(rowsAll))
	}
	if rowsAll[0].(map[string]any)["summit_log"] != danLog.Id {
		t.Fatalf("expected Dan #1 in all-time, got %#v", rowsAll[0])
	}
	meAll := allResp["me"].(map[string]any)
	if meAll["rank"] != float64(3) || meAll["total"] != float64(4) {
		t.Fatalf("expected Alice #3 of 4 in all-time even when limit=2, got %#v", meAll)
	}

	// 4. period=friends for Alice -> only Bob (#1, 4200) and Alice (#2, 4500); Carol (pending) & Dan excluded.
	reqFriends := httptest.NewRequest(http.MethodGet, fmt.Sprintf("/api/v1/live/trail/%s/leaderboard?period=friends", pubTrail.Id), nil)
	reqFriends.Header.Set("Authorization", "Bearer "+wdsAlice)
	recFriends := httptest.NewRecorder()
	mux.ServeHTTP(recFriends, reqFriends)
	if recFriends.Code != http.StatusOK {
		t.Fatalf("friends status = %d: %s", recFriends.Code, recFriends.Body.String())
	}
	var friendsResp map[string]any
	_ = json.Unmarshal(recFriends.Body.Bytes(), &friendsResp)
	rowsFriends, _ := friendsResp["rows"].([]any)
	if len(rowsFriends) != 2 {
		t.Fatalf("friends rows len = %d, want 2 (Bob + Alice): %#v", len(rowsFriends), rowsFriends)
	}

	// 5. Anonymous caller -> me: null, and period=friends returns rows: [].
	reqAnon := httptest.NewRequest(http.MethodGet, fmt.Sprintf("/api/v1/live/trail/%s/leaderboard?period=friends", pubTrail.Id), nil)
	recAnon := httptest.NewRecorder()
	mux.ServeHTTP(recAnon, reqAnon)
	if recAnon.Code != http.StatusOK {
		t.Fatalf("anon friends status = %d: %s", recAnon.Code, recAnon.Body.String())
	}
	var anonResp map[string]any
	_ = json.Unmarshal(recAnon.Body.Bytes(), &anonResp)
	if anonResp["me"] != nil {
		t.Fatalf("expected anonymous me == nil, got %#v", anonResp["me"])
	}
	anonRows, ok := anonResp["rows"].([]any)
	if !ok || len(anonRows) != 0 {
		t.Fatalf("expected anonymous friends rows == [], got %#v", anonResp["rows"])
	}

	// 6. Cookie pb_auth authentication for Bob (only 1 verified ascent -> previous_seconds: null) + limit=0 clamped to 1.
	bobJWT, err := userBob.NewAuthToken()
	if err != nil {
		t.Fatalf("bob jwt: %v", err)
	}
	reqCookie := httptest.NewRequest(http.MethodGet, fmt.Sprintf("/api/v1/live/trail/%s/leaderboard?period=month&limit=0", pubTrail.Id), nil)
	reqCookie.AddCookie(&http.Cookie{Name: "pb_auth", Value: bobJWT})
	recCookie := httptest.NewRecorder()
	mux.ServeHTTP(recCookie, reqCookie)
	if recCookie.Code != http.StatusOK {
		t.Fatalf("cookie auth status = %d: %s", recCookie.Code, recCookie.Body.String())
	}
	var cookieResp map[string]any
	_ = json.Unmarshal(recCookie.Body.Bytes(), &cookieResp)
	cookieRows, _ := cookieResp["rows"].([]any)
	if len(cookieRows) != 1 {
		t.Fatalf("limit=0 should clamp to 1 row, got %d", len(cookieRows))
	}
	bobActorMap := cookieRows[0].(map[string]any)["actor"].(map[string]any)
	if bobActorMap["id"] != actorBob.Id || bobActorMap["username"] != "Bob Creasta" || bobActorMap["preferred_username"] != "bob" || bobActorMap["domain"] != "" {
		t.Fatalf("unexpected actor dto: %#v", bobActorMap)
	}
	meBob, ok := cookieResp["me"].(map[string]any)
	if !ok || meBob["rank"] != float64(1) || meBob["best_seconds"] != float64(4200) || meBob["last_seconds"] != float64(4200) || meBob["previous_seconds"] != nil {
		t.Fatalf("expected Bob me with previous_seconds==nil, got %#v", cookieResp["me"])
	}
}
