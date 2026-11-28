package routes

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"

	"pocketbase/services/live"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/security"
)

func seedTestUserActorAndAPIToken(t *testing.T, app core.App) (user *core.Record, actorID string, jwt string, rawAPIToken string) {
	t.Helper()

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatalf("find users collection: %v", err)
	}
	u := core.NewRecord(usersCol)
	u.SetEmail("drumet@trasee.ro")
	u.SetPassword("ParolaMunteSigura123!")
	u.Set("username", "drumetro")
	u.Set("name", "Drumet Carpati")
	u.SetVerified(true)
	if err := app.Save(u); err != nil {
		t.Fatalf("save test user: %v", err)
	}

	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find activitypub_actors collection: %v", err)
	}
	actor, err := app.FindFirstRecordByFilter("activitypub_actors", "is_local = 1 && user = {:uid}", map[string]any{"uid": u.Id})
	if err != nil || actor == nil {
		actor = core.NewRecord(actorsCol)
		actor.Set("user", u.Id)
		actor.Set("username", "drumetro")
		actor.Set("preferred_username", "drumetro")
		actor.Set("domain", "localhost")
		actor.Set("is_local", true)
		actor.Set("iri", "https://localhost/activitypub/actor/"+u.Id)
		actor.Set("inbox", "https://localhost/activitypub/actor/"+u.Id+"/inbox")
		actor.Set("public_key", "test-pub")
		if saveErr := app.Save(actor); saveErr != nil {
			t.Fatalf("save test actor: %v", saveErr)
		}
	}

	tok, err := u.NewAuthToken()
	if err != nil {
		t.Fatalf("mint user auth token: %v", err)
	}

	rawKey := "hiiko_key_0123456789abcdef0123456789abcdef"
	tokensCol, err := app.FindCollectionByNameOrId("api_tokens")
	if err == nil && tokensCol != nil {
		apiRec := core.NewRecord(tokensCol)
		apiRec.Set("user", u.Id)
		apiRec.Set("name", "cli-test")
		apiRec.Set("token", security.SHA256(rawKey))
		_ = app.Save(apiRec)
	}

	return u, actor.Id, tok, rawKey
}

func TestResolveOptionalActorIDSupportsPbAuthCookieBearerJwtAndHiikoKey(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	_, wantActorID, jwt, rawAPIToken := seedTestUserActorAndAPIToken(t, app)
	cache := NewActorIDCache(10 * time.Minute)

	// 1. URL-encoded pb_auth cookie (standard SvelteKit / PocketBase JS SDK format)
	cookiePayload, _ := json.Marshal(map[string]any{
		"token": jwt,
		"record": map[string]any{
			"id": "ignored-client-side-field",
		},
	})
	reqCookie := httptest.NewRequest(http.MethodPost, "/api/v1/live/reports", nil)
	reqCookie.AddCookie(&http.Cookie{
		Name:  "pb_auth",
		Value: url.QueryEscape(string(cookiePayload)),
	})
	evCookie := &core.RequestEvent{App: app}
	evCookie.Request = reqCookie
	evCookie.Response = httptest.NewRecorder()

	if got := ResolveOptionalActorID(evCookie, cache); got != wantActorID {
		t.Fatalf("Cookie pb_auth actor mismatch: got=%q want=%q", got, wantActorID)
	}
	if setCookie := evCookie.Response.Header().Get("Set-Cookie"); setCookie != "" {
		t.Fatalf("ResolveOptionalActorID must never emit Set-Cookie, got %q", setCookie)
	}

	// 2. Authorization: Bearer <jwt>
	reqBearer := httptest.NewRequest(http.MethodPost, "/api/v1/live/reports", nil)
	reqBearer.Header.Set("Authorization", "Bearer "+jwt)
	evBearer := &core.RequestEvent{App: app}
	evBearer.Request = reqBearer
	evBearer.Response = httptest.NewRecorder()
	if got := ResolveOptionalActorID(evBearer, cache); got != wantActorID {
		t.Fatalf("Bearer JWT actor mismatch: got=%q want=%q", got, wantActorID)
	}

	// 3. Authorization: Bearer hiiko_key_...
	reqAPIKey := httptest.NewRequest(http.MethodPost, "/api/v1/live/reports", nil)
	reqAPIKey.Header.Set("Authorization", "Bearer "+rawAPIToken)
	evAPIKey := &core.RequestEvent{App: app}
	evAPIKey.Request = reqAPIKey
	evAPIKey.Response = httptest.NewRecorder()
	if got := ResolveOptionalActorID(evAPIKey, cache); got != wantActorID {
		t.Fatalf("Bearer hiiko_key actor mismatch: got=%q want=%q", got, wantActorID)
	}

	// 4. Anonymous zero-account hiker -> empty string
	reqAnon := httptest.NewRequest(http.MethodPost, "/api/v1/live/reports", nil)
	evAnon := &core.RequestEvent{App: app}
	evAnon.Request = reqAnon
	evAnon.Response = httptest.NewRecorder()
	if got := ResolveOptionalActorID(evAnon, cache); got != "" {
		t.Fatalf("expected empty actorID for anonymous hiker, got %q", got)
	}
}

func TestLiveActorAuthDeviceSessionCacheExpiryAndRevocation(t *testing.T) {
	app, mux := setupDeviceSessionTestMux(t)
	user, wantActorID, jwt, rawAPIToken := seedTestUserActorAndAPIToken(t, app)
	actorCache := NewActorIDCache(10 * time.Minute)

	// Mint a wds_ device session token
	createRec := doDeviceReq(mux, http.MethodPost, "/auth/device-session", jwt, nil, map[string]any{
		"name":     "Garmin / iPhone",
		"platform": "ios",
	})
	if createRec.Code != http.StatusCreated {
		t.Fatalf("POST /auth/device-session = %d (%s)", createRec.Code, createRec.Body.String())
	}
	var minted struct {
		ID    string `json:"id"`
		Token string `json:"token"`
	}
	_ = json.Unmarshal(createRec.Body.Bytes(), &minted)

	// 1. Bearer wds_ resolves user and actor without Set-Cookie
	reqWDS := httptest.NewRequest(http.MethodPost, "/api/v1/live/reports", nil)
	reqWDS.Header.Set("Authorization", "Bearer "+minted.Token)
	evWDS := &core.RequestEvent{App: app}
	evWDS.Request = reqWDS
	evWDS.Response = httptest.NewRecorder()

	if gotUser := ResolveAuthUserRecordFromRequest(app, reqWDS); gotUser == nil || gotUser.Id != user.Id {
		t.Fatalf("Bearer wds_ user = %v, want %s", gotUser, user.Id)
	}
	if gotActor := ResolveOptionalActorID(evWDS, actorCache); gotActor != wantActorID {
		t.Fatalf("Bearer wds_ actor = %q, want %q", gotActor, wantActorID)
	}
	if setCookie := evWDS.Response.Header().Get("Set-Cookie"); setCookie != "" {
		t.Fatalf("must never emit Set-Cookie, got %q", setCookie)
	}

	// 2. wds_ stuffed inside pb_auth cookie must NOT resolve
	reqCookieWDS := httptest.NewRequest(http.MethodPost, "/api/v1/live/reports", nil)
	reqCookieWDS.AddCookie(&http.Cookie{Name: "pb_auth", Value: minted.Token})
	if got := ResolveAuthUserRecordFromRequest(app, reqCookieWDS); got != nil {
		t.Fatalf("wds_ in pb_auth cookie must not authenticate, got %v", got)
	}

	// 3. hiiko_key and PocketBase JWT branches remain untouched
	reqKey := httptest.NewRequest(http.MethodPost, "/api/v1/live/reports", nil)
	reqKey.Header.Set("Authorization", "Bearer "+rawAPIToken)
	if got := ResolveAuthUserRecordFromRequest(app, reqKey); got == nil || got.Id != user.Id {
		t.Fatalf("hiiko_key branch broken: got %v", got)
	}
	reqJWT := httptest.NewRequest(http.MethodPost, "/api/v1/live/reports", nil)
	reqJWT.Header.Set("Authorization", "Bearer "+jwt)
	if got := ResolveAuthUserRecordFromRequest(app, reqJWT); got == nil || got.Id != user.Id {
		t.Fatalf("JWT branch broken: got %v", got)
	}

	// 4. Prove 60s in-process cache hit + 60s TTL expiration + immediate eviction on official revocation!
	now := time.Now().UTC()
	prevNow := deviceSessionNow
	deviceSessionNow = func() time.Time { return now }
	t.Cleanup(func() { deviceSessionNow = prevNow })

	// Populate cache at t=now
	defaultDeviceSessionAuthCache.invalidateByTokenHash(app, security.SHA256(minted.Token))
	if got := ResolveAuthUserRecordFromRequest(app, reqWDS); got == nil || got.Id != user.Id {
		t.Fatalf("expected initial lookup to resolve user, got %v", got)
	}

	// Raw SQL update bypassing revocation API stays cached at +30s (<60s TTL)
	if _, err := app.DB().NewQuery(
		"UPDATE device_sessions SET last_used_at = {:stale} WHERE id = {:id}",
	).Bind(dbx.Params{
		"stale": now.Add(-200 * 24 * time.Hour).Format("2006-01-02 15:04:05.000Z"),
		"id":    minted.ID,
	}).Execute(); err != nil {
		t.Fatal(err)
	}
	now = now.Add(30 * time.Second)
	if gotCached := ResolveAuthUserRecordFromRequest(app, reqWDS); gotCached == nil || gotCached.Id != user.Id {
		t.Fatalf("expected 60s in-process cache hit at +30s, got %v", gotCached)
	}

	// At +61s (>60s TTL), cache expires and re-reads DB (seeing stale >180d -> nil)
	now = now.Add(31 * time.Second)
	if gotExpired := ResolveAuthUserRecordFromRequest(app, reqWDS); gotExpired != nil {
		t.Fatalf("expected cache miss after 61s TTL, got %s", gotExpired.Id)
	}

	// Restore fresh last_used_at, re-warm cache, then prove official DELETE clears cache immediately (<60s)!
	if _, err := app.DB().NewQuery(
		"UPDATE device_sessions SET last_used_at = {:fresh} WHERE id = {:id}",
	).Bind(dbx.Params{
		"fresh": now.Format("2006-01-02 15:04:05.000Z"),
		"id":    minted.ID,
	}).Execute(); err != nil {
		t.Fatal(err)
	}
	if gotRewarmed := ResolveAuthUserRecordFromRequest(app, reqWDS); gotRewarmed == nil || gotRewarmed.Id != user.Id {
		t.Fatalf("expected re-warmed cache hit, got %v", gotRewarmed)
	}
	delRec := doDeviceReq(mux, http.MethodDelete, "/account/devices/"+minted.ID, jwt, nil, nil)
	if delRec.Code != http.StatusNoContent {
		t.Fatalf("DELETE device = %d, want 204", delRec.Code)
	}
	if gotAfterRevoke := ResolveAuthUserRecordFromRequest(app, reqWDS); gotAfterRevoke != nil {
		t.Fatalf("expected nil immediately after revocation cleared cache, got %s", gotAfterRevoke.Id)
	}

	// 5. Cold lookup of unused > 180d session returns nil
	createStale := doDeviceReq(mux, http.MethodPost, "/auth/device-session", jwt, nil, map[string]any{
		"name":     "Old Phone",
		"platform": "android",
	})
	var staleMinted struct {
		ID    string `json:"id"`
		Token string `json:"token"`
	}
	_ = json.Unmarshal(createStale.Body.Bytes(), &staleMinted)
	if _, err := app.DB().NewQuery(
		"UPDATE device_sessions SET last_used_at = '', created = {:stale} WHERE id = {:id}",
	).Bind(dbx.Params{
		"stale": time.Now().UTC().Add(-181 * 24 * time.Hour).Format("2006-01-02 15:04:05.000Z"),
		"id":    staleMinted.ID,
	}).Execute(); err != nil {
		t.Fatal(err)
	}
	reqStale := httptest.NewRequest(http.MethodPost, "/api/v1/live/reports", nil)
	reqStale.Header.Set("Authorization", "Bearer "+staleMinted.Token)
	if got := ResolveAuthUserRecordFromRequest(app, reqStale); got != nil {
		t.Fatalf("expected >180d unused wds_ token to resolve nil, got %s", got.Id)
	}
}

func TestLiveActorAuthLiveGroupsAndReportsWithDeviceSessionBearer(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	se := &core.ServeEvent{App: app, Router: pbRouter}
	registerAccountRoutesWithHandler(se, NewAccountHandler())
	RegisterDeviceSessionRoutes(se)

	hub := live.NewTrailLiveHub()
	liveHandler := NewTrailLiveHandler(hub)
	liveHandler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	liveHandler.ActorCache = NewActorIDCache(0)
	registerTrailLiveRouterGroups(pbRouter, liveHandler)

	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatal(err)
	}

	user, wantActorID, jwt, _ := seedTestUserActorAndAPIToken(t, app)
	deviceToken := strings.Repeat("c", 64)

	// Mint active wds_ session
	mintRec := doDeviceReq(mux, http.MethodPost, "/auth/device-session", jwt, nil, map[string]any{
		"name":     "Trail App",
		"platform": "ios",
	})
	if mintRec.Code != http.StatusCreated {
		t.Fatalf("POST /auth/device-session = %d (%s)", mintRec.Code, mintRec.Body.String())
	}
	var sess struct {
		ID    string `json:"id"`
		Token string `json:"token"`
	}
	_ = json.Unmarshal(mintRec.Body.Bytes(), &sess)

	// 1. Active Bearer wds_ on /live/groups (auth resolution + public group create) and /api/v1/live/reports
	reqGroupsAuth := httptest.NewRequest(http.MethodPost, "/live/groups", strings.NewReader(`{"displayName":"Andrei"}`))
	reqGroupsAuth.Header.Set("Authorization", "Bearer "+sess.Token)
	evGroupsAuth := &core.RequestEvent{App: app}
	evGroupsAuth.Request = reqGroupsAuth
	evGroupsAuth.Response = httptest.NewRecorder()
	if gotUser := ResolveAuthUserRecordFromRequest(app, reqGroupsAuth); gotUser == nil || gotUser.Id != user.Id {
		t.Fatalf("/live/groups active Bearer wds_ user = %v, want %s", gotUser, user.Id)
	}
	if gotActor := ResolveOptionalActorID(evGroupsAuth, liveHandler.ActorCache); gotActor != wantActorID {
		t.Fatalf("/live/groups active Bearer wds_ actor = %q, want %q", gotActor, wantActorID)
	}

	grpActiveRec := doDeviceReq(mux, http.MethodPost, "/api/v1/live/groups", sess.Token, map[string]string{
		"X-Device-Token": deviceToken,
	}, map[string]any{"displayName": "Andrei", "lat": 45.4, "lon": 25.5})
	if grpActiveRec.Code != http.StatusOK {
		t.Fatalf("POST /api/v1/live/groups with active wds_ = %d (%s)", grpActiveRec.Code, grpActiveRec.Body.String())
	}

	repActiveRec := doDeviceReq(mux, http.MethodPost, "/api/v1/live/reports", sess.Token, map[string]string{
		"X-Device-Token": deviceToken,
	}, map[string]any{"category": "fallen_tree_terrain", "lat": 45.41, "lon": 25.51, "note": "Arbore cazut"})
	if repActiveRec.Code != http.StatusOK {
		t.Fatalf("POST /api/v1/live/reports with active wds_ = %d (%s)", repActiveRec.Code, repActiveRec.Body.String())
	}
	var repActiveBody struct {
		Report struct {
			ID string `json:"id"`
		} `json:"report"`
	}
	_ = json.Unmarshal(repActiveRec.Body.Bytes(), &repActiveBody)
	savedActiveRep, err := app.FindRecordById("trail_reports", repActiveBody.Report.ID)
	if err != nil {
		t.Fatalf("find active trail_report: %v", err)
	}
	if gotAuthor := savedActiveRep.GetString("author_actor"); gotAuthor != wantActorID {
		t.Fatalf("active wds_ report author_actor = %q, want %q", gotAuthor, wantActorID)
	}

	// 2. Revoke wds_ session -> /live/groups and /api/v1/live/reports fall back cleanly to anonymous!
	delRec := doDeviceReq(mux, http.MethodDelete, "/account/devices/"+sess.ID, jwt, nil, nil)
	if delRec.Code != http.StatusNoContent {
		t.Fatalf("DELETE device = %d, want 204", delRec.Code)
	}

	if gotUser := ResolveAuthUserRecordFromRequest(app, reqGroupsAuth); gotUser != nil {
		t.Fatalf("/live/groups revoked Bearer wds_ expected nil (anonymous), got %s", gotUser.Id)
	}
	if gotActor := ResolveOptionalActorID(evGroupsAuth, liveHandler.ActorCache); gotActor != "" {
		t.Fatalf("/live/groups revoked Bearer wds_ expected empty actor (anonymous), got %q", gotActor)
	}

	grpRevokedRec := doDeviceReq(mux, http.MethodPost, "/api/v1/live/groups", sess.Token, map[string]string{
		"X-Device-Token": deviceToken,
	}, map[string]any{"displayName": "Andrei", "lat": 45.42, "lon": 25.52})
	if grpRevokedRec.Code != http.StatusOK {
		t.Fatalf("POST /api/v1/live/groups with revoked wds_ = %d, want 200 anonymous (%s)", grpRevokedRec.Code, grpRevokedRec.Body.String())
	}

	repRevokedRec := doDeviceReq(mux, http.MethodPost, "/api/v1/live/reports", sess.Token, map[string]string{
		"X-Device-Token": deviceToken,
	}, map[string]any{"category": "ice_mud", "lat": 45.48, "lon": 25.58, "note": "Noroi"})
	if repRevokedRec.Code != http.StatusOK {
		t.Fatalf("POST /api/v1/live/reports with revoked wds_ = %d, want 200 anonymous (%s)", repRevokedRec.Code, repRevokedRec.Body.String())
	}
	var repRevokedBody struct {
		Report struct {
			ID string `json:"id"`
		} `json:"report"`
	}
	_ = json.Unmarshal(repRevokedRec.Body.Bytes(), &repRevokedBody)
	savedRevokedRep, err := app.FindRecordById("trail_reports", repRevokedBody.Report.ID)
	if err != nil {
		t.Fatalf("find revoked trail_report: %v", err)
	}
	if gotAuthor := savedRevokedRep.GetString("author_actor"); gotAuthor != "" {
		t.Fatalf("revoked wds_ report author_actor = %q, want empty (anonymous)", gotAuthor)
	}
}
