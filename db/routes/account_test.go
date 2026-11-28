package routes

import (
	"archive/zip"
	"bytes"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"pocketbase/hooks"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
	"github.com/pocketbase/pocketbase/tools/security"
)

func setupAccountTestMux(t *testing.T) (*core.BaseApp, http.Handler, *AccountHandler) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	handler := NewAccountHandler()
	se := &core.ServeEvent{App: app, Router: pbRouter}
	se.Router.POST("/auth/token", AuthToken)
	registerAccountRoutesWithHandler(se, handler)
	RegisterLegalRoutes(se)

	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatal(err)
	}
	return app, mux, handler
}

func createAccountTestUser(t *testing.T, app core.App, username, email, password string) (*core.Record, string) {
	t.Helper()
	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	u := core.NewRecord(usersCol)
	u.Set("username", username)
	u.Set("email", email)
	u.Set("password", password)
	u.Set("passwordConfirm", password)
	u.Set("verified", true)
	u.Set("password_set", true)
	if err := app.Save(u); err != nil {
		t.Fatalf("create user %s: %v", username, err)
	}
	tok, err := u.NewAuthToken()
	if err != nil {
		t.Fatalf("new auth token: %v", err)
	}
	return u, tok
}

func createAccountTestActor(t *testing.T, app core.App, user *core.Record) *core.Record {
	t.Helper()
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatal(err)
	}
	uname := user.GetString("username")
	actor := core.NewRecord(actorsCol)
	actor.Set("username", uname)
	actor.Set("preferred_username", strings.ToLower(uname))
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/api/v1/activitypub/user/"+strings.ToLower(uname))
	actor.Set("inbox", "https://local.example/api/v1/activitypub/user/"+strings.ToLower(uname)+"/inbox")
	actor.Set("public_key", "test-pubkey-pem")
	actor.Set("user", user.Id)
	if err := app.Save(actor); err != nil {
		t.Fatalf("create actor: %v", err)
	}
	return actor
}

func doJSONReq(mux http.Handler, method, path, token string, body any) *httptest.ResponseRecorder {
	var r io.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		r = bytes.NewReader(b)
	}
	req := httptest.NewRequest(method, path, r)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

func TestAccountRequiresAuth(t *testing.T) {
	_, mux, _ := setupAccountTestMux(t)

	cases := []struct {
		method string
		path   string
		body   any
	}{
		{http.MethodGet, "/account", nil},
		{http.MethodPatch, "/account", map[string]any{"city": "Brasov"}},
		{http.MethodGet, "/account/emergency", nil},
		{http.MethodPut, "/account/emergency", map[string]any{"name": "Ana", "phone": "0712345678"}},
		{http.MethodGet, "/account/consents", nil},
		{http.MethodPost, "/account/consents", map[string]any{"document": "privacy", "version": "0.1-draft"}},
		{http.MethodGet, "/account/export", nil},
		{http.MethodPost, "/account/delete", map[string]any{"password": "secret"}},
	}

	for _, tc := range cases {
		rec := doJSONReq(mux, tc.method, tc.path, "", tc.body)
		if rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s without auth = %d, want 401 (body: %s)", tc.method, tc.path, rec.Code, rec.Body.String())
		}
	}
}

func TestAccountRejectsAPIKeys(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)
	user, _ := createAccountTestUser(t, app, "apikeyuser", "apikey@example.com", "strongpass123")

	rawKey := "hiiko_key_0123456789abcdef0123456789abcdef"
	apiTokensCol, err := app.FindCollectionByNameOrId("api_tokens")
	if err != nil {
		t.Fatalf("find api_tokens collection: %v", err)
	}
	tokRec := core.NewRecord(apiTokensCol)
	tokRec.Set("name", "test key")
	tokRec.Set("token", security.SHA256(rawKey))
	tokRec.Set("user", user.Id)
	if err := app.Save(tokRec); err != nil {
		t.Fatalf("save api token: %v", err)
	}

	cases := []struct {
		method string
		path   string
		body   any
	}{
		{http.MethodGet, "/account", nil},
		{http.MethodPatch, "/account", map[string]any{"city": "Brasov"}},
		{http.MethodGet, "/account/emergency", nil},
		{http.MethodPut, "/account/emergency", map[string]any{"name": "Ana", "phone": "0712345678"}},
		{http.MethodGet, "/account/consents", nil},
		{http.MethodPost, "/account/consents", map[string]any{"document": "privacy", "version": "0.1-draft"}},
		{http.MethodGet, "/account/export", nil},
		{http.MethodPost, "/account/delete", map[string]any{"password": "strongpass123"}},
	}

	for _, tc := range cases {
		rec := doJSONReq(mux, tc.method, tc.path, rawKey, tc.body)
		if rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s with Bearer hiiko_key = %d, want 401 (body: %s)", tc.method, tc.path, rec.Code, rec.Body.String())
		}
		var errBody map[string]string
		_ = json.Unmarshal(rec.Body.Bytes(), &errBody)
		if errBody["error"] != "api_key_not_allowed" {
			t.Errorf("%s %s with Bearer hiiko_key error = %q, want api_key_not_allowed", tc.method, tc.path, errBody["error"])
		}
	}

	// Also reject API key passed via pb_auth cookie.
	req := httptest.NewRequest(http.MethodGet, "/account", nil)
	req.AddCookie(&http.Cookie{Name: "pb_auth", Value: rawKey})
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Errorf("GET /account with cookie hiiko_key = %d, want 401 (body: %s)", rec.Code, rec.Body.String())
	}

	// Exchange real api_tokens row via POST /auth/token -> static non-refreshable JWT.
	exchRec := doJSONReq(mux, http.MethodPost, "/auth/token", "", map[string]string{"api_token": rawKey})
	if exchRec.Code != http.StatusOK {
		t.Fatalf("POST /auth/token = %d: %s", exchRec.Code, exchRec.Body.String())
	}
	var exchBody struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(exchRec.Body.Bytes(), &exchBody); err != nil || exchBody.Token == "" {
		t.Fatalf("decode /auth/token response: err=%v body=%s", err, exchRec.Body.String())
	}

	// Static JWT from /auth/token must be rejected by /account/export (and all /account/* endpoints) with 401 api_key_not_allowed.
	for _, tc := range cases {
		rec := doJSONReq(mux, tc.method, tc.path, exchBody.Token, tc.body)
		if rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s with static API-key JWT = %d, want 401 (body: %s)", tc.method, tc.path, rec.Code, rec.Body.String())
		}
		var errBody map[string]string
		_ = json.Unmarshal(rec.Body.Bytes(), &errBody)
		if errBody["error"] != "api_key_not_allowed" {
			t.Errorf("%s %s with static API-key JWT error = %q, want api_key_not_allowed (body: %s)", tc.method, tc.path, errBody["error"], rec.Body.String())
		}
	}

	// auth-refresh with the static token must fail.
	refreshRec := doJSONReq(mux, http.MethodPost, "/api/collections/users/auth-refresh", exchBody.Token, nil)
	if refreshRec.Code == http.StatusOK {
		t.Fatalf("POST /api/collections/users/auth-refresh with static token = 200, want failure (body: %s)", refreshRec.Body.String())
	}
}

func TestAccountProfileGetAndPatch(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)
	t.Setenv("ORIGIN", "https://trasee.skillfy.ro")

	user, token := createAccountTestUser(t, app, "montaniard", "munte@example.com", "strongpass123")
	actor := createAccountTestActor(t, app, user)

	// Attach avatar file to verify avatar_url formatting.
	f, err := filesystem.NewFileFromBytes(minimalPNGBytes(t), "pic.png")
	if err != nil {
		t.Fatal(err)
	}
	user.Set("avatar", f)
	if err := app.Save(user); err != nil {
		t.Fatal(err)
	}

	rec := doJSONReq(mux, http.MethodGet, "/account", token, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /account = %d: %s", rec.Code, rec.Body.String())
	}
	var prof accountProfileResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &prof); err != nil {
		t.Fatal(err)
	}
	if prof.ID != user.Id || prof.Email != "munte@example.com" || !prof.Verified || prof.DisplayName != "" {
		t.Fatalf("unexpected initial profile: %+v", prof)
	}
	if !strings.HasPrefix(prof.AvatarURL, "https://trasee.skillfy.ro/api/v1/files/_pb_users_auth_/"+user.Id+"/") {
		t.Fatalf("unexpected avatar_url: %q", prof.AvatarURL)
	}
	if prof.Created == "" {
		t.Fatal("expected non-empty created timestamp")
	}

	// Valid PATCH with real human name (spaces + Romanian diacritics) maps to users.name and never modifies username/actor.
	rec = doJSONReq(mux, http.MethodPatch, "/account", token, map[string]any{
		"display_name":     "  Ion Popescu Brașov  ",
		"phone":            "+40722111222",
		"city":             "Brașov",
		"language":         "ro",
		"experience_level": "intermediate",
	})
	if rec.Code != http.StatusOK {
		t.Fatalf("PATCH /account = %d: %s", rec.Code, rec.Body.String())
	}
	var updated accountProfileResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &updated); err != nil {
		t.Fatal(err)
	}
	if updated.DisplayName != "Ion Popescu Brașov" || updated.Phone != "+40722111222" || updated.City != "Brașov" ||
		updated.Language != "ro" || updated.ExperienceLevel != "intermediate" {
		t.Fatalf("unexpected updated profile: %+v", updated)
	}

	reloadedUser, err := app.FindRecordById("users", user.Id)
	if err != nil {
		t.Fatal(err)
	}
	if reloadedUser.GetString("name") != "Ion Popescu Brașov" {
		t.Fatalf("users.name = %q, want %q", reloadedUser.GetString("name"), "Ion Popescu Brașov")
	}
	if reloadedUser.GetString("username") != "montaniard" {
		t.Fatalf("users.username mutated to %q, want %q", reloadedUser.GetString("username"), "montaniard")
	}
	reloadedActor, err := app.FindRecordById("activitypub_actors", actor.Id)
	if err != nil {
		t.Fatal(err)
	}
	if reloadedActor.GetString("username") != "montaniard" || reloadedActor.GetString("preferred_username") != "montaniard" {
		t.Fatalf("actor username/preferred_username mutated: %q / %q",
			reloadedActor.GetString("username"), reloadedActor.GetString("preferred_username"))
	}

	// GET /account reflects users.name as display_name.
	rec = doJSONReq(mux, http.MethodGet, "/account", token, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /account after patch = %d: %s", rec.Code, rec.Body.String())
	}
	var afterGet accountProfileResponse
	_ = json.Unmarshal(rec.Body.Bytes(), &afterGet)
	if afterGet.DisplayName != "Ion Popescu Brașov" {
		t.Fatalf("GET display_name = %q, want %q", afterGet.DisplayName, "Ion Popescu Brașov")
	}

	// Display name exceeding 80 runes returns 400.
	rec = doJSONReq(mux, http.MethodPatch, "/account", token, map[string]any{
		"display_name": strings.Repeat("ă", 81),
	})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("PATCH >80 rune display_name = %d, want 400 (body: %s)", rec.Code, rec.Body.String())
	}

	// Partial PATCH touching only city leaves other fields intact
	rec = doJSONReq(mux, http.MethodPatch, "/account", token, map[string]any{"city": "Sibiu"})
	if rec.Code != http.StatusOK {
		t.Fatalf("PATCH /account city = %d: %s", rec.Code, rec.Body.String())
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &updated)
	if updated.City != "Sibiu" || updated.DisplayName != "Ion Popescu Brașov" || updated.Language != "ro" || updated.ExperienceLevel != "intermediate" {
		t.Fatalf("partial patch clobbered fields: %+v", updated)
	}

	// Invalid language returns 400
	rec = doJSONReq(mux, http.MethodPatch, "/account", token, map[string]any{"language": "de"})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("PATCH invalid language = %d, want 400", rec.Code)
	}

	// Invalid experience_level returns 400
	rec = doJSONReq(mux, http.MethodPatch, "/account", token, map[string]any{"experience_level": "expert"})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("PATCH invalid experience_level = %d, want 400", rec.Code)
	}
}

func TestAccountEmergencyAndConsents(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)
	_, token := createAccountTestUser(t, app, "alpinist", "alpinist@example.com", "strongpass123")

	// Initially GET /account/emergency is 404
	rec := doJSONReq(mux, http.MethodGet, "/account/emergency", token, nil)
	if rec.Code != http.StatusNotFound {
		t.Fatalf("GET /account/emergency before create = %d, want 404", rec.Code)
	}

	// PUT /account/emergency with medical_notes BEFORE emergency_data consent -> 409 {"error":"consent_required"}
	rec = doJSONReq(mux, http.MethodPut, "/account/emergency", token, map[string]any{
		"name":          "Maria Popescu",
		"phone":         "+40744000111",
		"relation":      "soție",
		"medical_notes": "Alergie la penicilină",
	})
	if rec.Code != http.StatusConflict {
		t.Fatalf("PUT emergency without consent = %d, want 409 (body: %s)", rec.Code, rec.Body.String())
	}
	var errBody map[string]string
	_ = json.Unmarshal(rec.Body.Bytes(), &errBody)
	if errBody["error"] != "consent_required" {
		t.Fatalf("expected error=consent_required, got %v", errBody)
	}

	// PUT /account/emergency without medical_notes succeeds even without emergency_data consent
	rec = doJSONReq(mux, http.MethodPut, "/account/emergency", token, map[string]any{
		"name":     "Maria Popescu",
		"phone":    "+40744000111",
		"relation": "soție",
	})
	if rec.Code != http.StatusOK {
		t.Fatalf("PUT emergency without medical_notes = %d: %s", rec.Code, rec.Body.String())
	}

	// POST /account/consents: invalid document -> 400
	rec = doJSONReq(mux, http.MethodPost, "/account/consents", token, map[string]any{
		"document": "marketing",
		"version":  "1.0",
	})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("POST invalid consent doc = %d, want 400", rec.Code)
	}

	// POST /account/consents: version mismatch for privacy -> 409 {"error":"version_mismatch","expected_version":"0.1-draft"}
	rec = doJSONReq(mux, http.MethodPost, "/account/consents", token, map[string]any{
		"document": "privacy",
		"version":  "9.9-wrong",
	})
	if rec.Code != http.StatusConflict {
		t.Fatalf("POST wrong privacy version = %d, want 409", rec.Code)
	}
	var verErr map[string]string
	_ = json.Unmarshal(rec.Body.Bytes(), &verErr)
	if verErr["error"] != "version_mismatch" || verErr["expected_version"] != "0.1-draft" {
		t.Fatalf("unexpected version mismatch body: %v", verErr)
	}

	// POST /account/consents: valid privacy, terms, emergency_data -> 201
	for _, c := range []consentRequest{
		{Document: "privacy", Version: "0.1-draft"},
		{Document: "terms", Version: "0.1-draft"},
		{Document: "emergency_data", Version: "1.0"},
	} {
		rec = doJSONReq(mux, http.MethodPost, "/account/consents", token, c)
		if rec.Code != http.StatusCreated {
			t.Fatalf("POST consent %s = %d: %s", c.Document, rec.Code, rec.Body.String())
		}
		var created consentResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &created); err != nil {
			t.Fatal(err)
		}
		if created.Document != c.Document || created.Version != c.Version || created.AcceptedAt == "" {
			t.Fatalf("unexpected created consent: %+v", created)
		}
	}

	// GET /account/consents lists all 3
	rec = doJSONReq(mux, http.MethodGet, "/account/consents", token, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /account/consents = %d: %s", rec.Code, rec.Body.String())
	}
	var list []consentResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &list); err != nil {
		t.Fatal(err)
	}
	if len(list) != 3 {
		t.Fatalf("expected 3 consents, got %d: %+v", len(list), list)
	}

	// PUT /account/emergency with medical_notes now succeeds (200) and upserts the existing record
	rec = doJSONReq(mux, http.MethodPut, "/account/emergency", token, map[string]any{
		"name":          "Maria Popescu",
		"phone":         "+40744000111",
		"relation":      "soție",
		"medical_notes": "Alergie la penicilină",
	})
	if rec.Code != http.StatusOK {
		t.Fatalf("PUT emergency with consent = %d: %s", rec.Code, rec.Body.String())
	}

	// GET /account/emergency returns 200 with medical_notes
	rec = doJSONReq(mux, http.MethodGet, "/account/emergency", token, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /account/emergency = %d: %s", rec.Code, rec.Body.String())
	}
	var ec emergencyContactResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &ec); err != nil {
		t.Fatal(err)
	}
	if ec.Name != "Maria Popescu" || ec.Phone != "+40744000111" || ec.MedicalNotes != "Alergie la penicilină" {
		t.Fatalf("unexpected emergency contact: %+v", ec)
	}
}

func TestAccountEmergencyUpsertRace(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)
	user, token := createAccountTestUser(t, app, "raceruser", "racer@example.com", "strongpass123")

	// Launch concurrent PUT /account/emergency requests for the same fresh user;
	// RunInTransaction must serialize the upsert so every caller gets 200 OK
	// and exactly one row is persisted.
	const workers = 8
	start := make(chan struct{})
	var wg sync.WaitGroup
	errs := make(chan error, workers)

	for i := 0; i < workers; i++ {
		wg.Add(1)
		go func(idx int) {
			defer wg.Done()
			<-start
			rec := doJSONReq(mux, http.MethodPut, "/account/emergency", token, map[string]any{
				"name":     fmt.Sprintf("Contact %d", idx),
				"phone":    fmt.Sprintf("+4079988877%d", idx),
				"relation": "soț",
			})
			if rec.Code != http.StatusOK {
				errs <- fmt.Errorf("worker %d PUT /account/emergency = %d, want 200 (body: %s)", idx, rec.Code, rec.Body.String())
				return
			}
			var resp emergencyContactResponse
			if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
				errs <- fmt.Errorf("worker %d decode response: %w", idx, err)
				return
			}
			if resp.Name != fmt.Sprintf("Contact %d", idx) || resp.Relation != "soț" {
				errs <- fmt.Errorf("worker %d unexpected response: %+v", idx, resp)
			}
		}(i)
	}

	close(start)
	wg.Wait()
	close(errs)

	for err := range errs {
		t.Fatal(err)
	}

	rows, err := app.FindRecordsByFilter("emergency_contacts", "user = {:uid}", "", -1, 0, dbx.Params{"uid": user.Id})
	if err != nil || len(rows) != 1 || !strings.HasPrefix(rows[0].GetString("name"), "Contact ") {
		t.Fatalf("expected 1 persisted emergency_contacts row, got len=%d err=%v", len(rows), err)
	}
}

func TestAccountExportZip(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)
	user, token := createAccountTestUser(t, app, "exporter", "export@example.com", "strongpass123")
	actor := createAccountTestActor(t, app, user)

	// Record consent + emergency contact
	doJSONReq(mux, http.MethodPost, "/account/consents", token, consentRequest{Document: "emergency_data", Version: "1.0"})
	doJSONReq(mux, http.MethodPut, "/account/emergency", token, emergencyContactRequest{
		Name: "Ion", Phone: "+40700111222", Relation: "frate", MedicalNotes: "Grupa O1",
	})

	// Seed a trail authored by this user's actor with a GPX file
	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatal(err)
	}
	gpxPayload := `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><name>Bucegi</name></trk></gpx>`
	gpxFile, err := filesystem.NewFileFromBytes([]byte(gpxPayload), "bucegi.gpx")
	if err != nil {
		t.Fatal(err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Vârful Omu")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("gpx", gpxFile)
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}

	// Seed a summit log (with GPX), a list, and a comment authored by this user's actor.
	summitCol, err := app.FindCollectionByNameOrId("summit_logs")
	if err != nil {
		t.Fatal(err)
	}
	summitGpxPayload := `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1"><trk><name>SummitRun</name></trk></gpx>`
	summitGpxFile, err := filesystem.NewFileFromBytes([]byte(summitGpxPayload), "summit.gpx")
	if err != nil {
		t.Fatal(err)
	}
	summitLog := core.NewRecord(summitCol)
	summitLog.Set("text", "Ajuns pe Vârful Omu")
	summitLog.Set("author", actor.Id)
	summitLog.Set("trail", trail.Id)
	summitLog.Set("gpx", summitGpxFile)
	if err := app.Save(summitLog); err != nil {
		t.Fatalf("save summit_log: %v", err)
	}

	listsCol, err := app.FindCollectionByNameOrId("lists")
	if err != nil {
		t.Fatal(err)
	}
	list := core.NewRecord(listsCol)
	list.Set("name", "Favorite Făgăraș")
	list.Set("author", actor.Id)
	if err := app.Save(list); err != nil {
		t.Fatalf("save list: %v", err)
	}

	commentsCol, err := app.FindCollectionByNameOrId("comments")
	if err != nil {
		t.Fatal(err)
	}
	comment := core.NewRecord(commentsCol)
	comment.Set("text", "Potecă excelentă")
	comment.Set("author", actor.Id)
	comment.Set("trail", trail.Id)
	if err := app.Save(comment); err != nil {
		t.Fatalf("save comment: %v", err)
	}

	rec := doJSONReq(mux, http.MethodGet, "/account/export", token, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /account/export = %d: %s", rec.Code, rec.Body.String())
	}
	if ct := rec.Header().Get("Content-Type"); ct != "application/zip" {
		t.Errorf("Content-Type = %q, want application/zip", ct)
	}
	if cd := rec.Header().Get("Content-Disposition"); cd != `attachment; filename="trasee-romania-date.zip"` {
		t.Errorf("Content-Disposition = %q", cd)
	}

	zr, err := zip.NewReader(bytes.NewReader(rec.Body.Bytes()), int64(rec.Body.Len()))
	if err != nil {
		t.Fatalf("open zip: %v", err)
	}

	entries := make(map[string][]byte, len(zr.File))
	for _, f := range zr.File {
		rc, err := f.Open()
		if err != nil {
			t.Fatal(err)
		}
		data, err := io.ReadAll(rc)
		_ = rc.Close()
		if err != nil {
			t.Fatal(err)
		}
		entries[f.Name] = data
	}

	expectedGpxEntry := "gpx/" + trail.Id + ".gpx"
	expectedSummitGpxEntry := "summit_logs_gpx/" + summitLog.Id + ".gpx"
	for _, required := range []string{
		"profile.json",
		"emergency.json",
		"consents.json",
		"trails.json",
		"summit_logs.json",
		"lists.json",
		"comments.json",
		expectedGpxEntry,
		expectedSummitGpxEntry,
	} {
		if _, ok := entries[required]; !ok {
			t.Fatalf("zip missing %q; entries: %v", required, keysOf(entries))
		}
	}

	if string(entries[expectedGpxEntry]) != gpxPayload {
		t.Errorf("gpx entry mismatch: got %q, want %q", string(entries[expectedGpxEntry]), gpxPayload)
	}
	if string(entries[expectedSummitGpxEntry]) != summitGpxPayload {
		t.Errorf("summit gpx entry mismatch: got %q, want %q", string(entries[expectedSummitGpxEntry]), summitGpxPayload)
	}

	var trailsOut []map[string]any
	if err := json.Unmarshal(entries["trails.json"], &trailsOut); err != nil {
		t.Fatalf("decode trails.json: %v", err)
	}
	if len(trailsOut) != 1 || trailsOut[0]["id"] != trail.Id {
		t.Fatalf("unexpected trails.json: %+v", trailsOut)
	}

	var summitOut []map[string]any
	if err := json.Unmarshal(entries["summit_logs.json"], &summitOut); err != nil {
		t.Fatalf("decode summit_logs.json: %v", err)
	}
	if len(summitOut) != 1 || summitOut[0]["id"] != summitLog.Id {
		t.Fatalf("unexpected summit_logs.json: %+v", summitOut)
	}

	var listsOut []map[string]any
	if err := json.Unmarshal(entries["lists.json"], &listsOut); err != nil {
		t.Fatalf("decode lists.json: %v", err)
	}
	if len(listsOut) != 1 || listsOut[0]["id"] != list.Id {
		t.Fatalf("unexpected lists.json: %+v", listsOut)
	}

	var commentsOut []map[string]any
	if err := json.Unmarshal(entries["comments.json"], &commentsOut); err != nil {
		t.Fatalf("decode comments.json: %v", err)
	}
	if len(commentsOut) != 1 || commentsOut[0]["id"] != comment.Id {
		t.Fatalf("unexpected comments.json: %+v", commentsOut)
	}
}

func TestAccountExportContainsNoOtherUsersData(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)

	userA, tokenA := createAccountTestUser(t, app, "usera", "usera@example.com", "strongpass123")
	actorA := createAccountTestActor(t, app, userA)
	userB, tokenB := createAccountTestUser(t, app, "userb", "userb@example.com", "strongpass123")
	actorB := createAccountTestActor(t, app, userB)

	doJSONReq(mux, http.MethodPatch, "/account", tokenA, map[string]any{"display_name": "Alice Hiker", "city": "Cluj", "phone": "+40711000001"})
	doJSONReq(mux, http.MethodPatch, "/account", tokenB, map[string]any{"display_name": "Bob Secret", "city": "SecretCity", "phone": "+40722999999"})

	doJSONReq(mux, http.MethodPost, "/account/consents", tokenA, consentRequest{Document: "privacy", Version: "0.1-draft"})
	doJSONReq(mux, http.MethodPost, "/account/consents", tokenB, consentRequest{Document: "terms", Version: "0.1-draft"})
	doJSONReq(mux, http.MethodPost, "/account/consents", tokenB, consentRequest{Document: "emergency_data", Version: "1.0"})

	doJSONReq(mux, http.MethodPut, "/account/emergency", tokenA, emergencyContactRequest{Name: "Alice Contact", Phone: "+40711000002"})
	doJSONReq(mux, http.MethodPut, "/account/emergency", tokenB, emergencyContactRequest{
		Name: "Bob Emergency Secret", Phone: "+40722888888", MedicalNotes: "BobSecretMedicalNote",
	})

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatal(err)
	}
	gpxA, _ := filesystem.NewFileFromBytes([]byte(`<gpx><trk><name>AliceTrack</name></trk></gpx>`), "a.gpx")
	trailA := core.NewRecord(trailsCol)
	trailA.Set("name", "Alice Trail")
	trailA.Set("author", actorA.Id)
	trailA.Set("gpx", gpxA)
	if err := app.Save(trailA); err != nil {
		t.Fatal(err)
	}

	gpxB, _ := filesystem.NewFileFromBytes([]byte(`<gpx><trk><name>BobSecretTrack</name></trk></gpx>`), "b.gpx")
	trailB := core.NewRecord(trailsCol)
	trailB.Set("name", "Bob Secret Trail")
	trailB.Set("author", actorB.Id)
	trailB.Set("gpx", gpxB)
	if err := app.Save(trailB); err != nil {
		t.Fatal(err)
	}

	// Seed summit_logs (with GPX), lists, and comments for both A and B.
	summitCol, _ := app.FindCollectionByNameOrId("summit_logs")
	summitGpxA, _ := filesystem.NewFileFromBytes([]byte(`<gpx><trk><name>AliceSummitGPX</name></trk></gpx>`), "sa.gpx")
	summitA := core.NewRecord(summitCol)
	summitA.Set("text", "Alice Summit Note")
	summitA.Set("author", actorA.Id)
	summitA.Set("trail", trailA.Id)
	summitA.Set("gpx", summitGpxA)
	if err := app.Save(summitA); err != nil {
		t.Fatal(err)
	}

	summitGpxB, _ := filesystem.NewFileFromBytes([]byte(`<gpx><trk><name>BobSecretSummitGPX</name></trk></gpx>`), "sb.gpx")
	summitB := core.NewRecord(summitCol)
	summitB.Set("text", "Bob Secret Summit Note")
	summitB.Set("author", actorB.Id)
	summitB.Set("trail", trailB.Id)
	summitB.Set("gpx", summitGpxB)
	if err := app.Save(summitB); err != nil {
		t.Fatal(err)
	}

	listsCol, _ := app.FindCollectionByNameOrId("lists")
	listA := core.NewRecord(listsCol)
	listA.Set("name", "Alice List")
	listA.Set("author", actorA.Id)
	if err := app.Save(listA); err != nil {
		t.Fatal(err)
	}
	listB := core.NewRecord(listsCol)
	listB.Set("name", "Bob Secret List")
	listB.Set("author", actorB.Id)
	if err := app.Save(listB); err != nil {
		t.Fatal(err)
	}

	commentsCol, _ := app.FindCollectionByNameOrId("comments")
	commentA := core.NewRecord(commentsCol)
	commentA.Set("text", "Alice Comment")
	commentA.Set("author", actorA.Id)
	commentA.Set("trail", trailA.Id)
	if err := app.Save(commentA); err != nil {
		t.Fatal(err)
	}
	commentB := core.NewRecord(commentsCol)
	commentB.Set("text", "Bob Secret Comment")
	commentB.Set("author", actorB.Id)
	commentB.Set("trail", trailA.Id)
	if err := app.Save(commentB); err != nil {
		t.Fatal(err)
	}

	rec := doJSONReq(mux, http.MethodGet, "/account/export", tokenA, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /account/export = %d: %s", rec.Code, rec.Body.String())
	}

	zr, err := zip.NewReader(bytes.NewReader(rec.Body.Bytes()), int64(rec.Body.Len()))
	if err != nil {
		t.Fatalf("open zip: %v", err)
	}

	entries := make(map[string]string, len(zr.File))
	for _, f := range zr.File {
		rc, err := f.Open()
		if err != nil {
			t.Fatal(err)
		}
		data, err := io.ReadAll(rc)
		_ = rc.Close()
		if err != nil {
			t.Fatal(err)
		}
		entries[f.Name] = string(data)
	}

	if _, leaked := entries["gpx/"+trailB.Id+".gpx"]; leaked {
		t.Fatalf("export leaked user B's GPX entry gpx/%s.gpx", trailB.Id)
	}
	if _, leaked := entries["summit_logs_gpx/"+summitB.Id+".gpx"]; leaked {
		t.Fatalf("export leaked user B's summit GPX entry summit_logs_gpx/%s.gpx", summitB.Id)
	}

	forbidden := []string{
		userB.Id,
		"userb@example.com",
		"Bob Secret",
		"SecretCity",
		"+40722999999",
		"Bob Emergency Secret",
		"BobSecretMedicalNote",
		trailB.Id,
		"Bob Secret Trail",
		"BobSecretTrack",
		summitB.Id,
		"Bob Secret Summit Note",
		"BobSecretSummitGPX",
		listB.Id,
		"Bob Secret List",
		commentB.Id,
		"Bob Secret Comment",
	}
	for name, content := range entries {
		for _, needle := range forbidden {
			if strings.Contains(content, needle) {
				t.Errorf("zip entry %q leaked other user's data %q", name, needle)
			}
		}
	}

	var consentsA []consentResponse
	if err := json.Unmarshal([]byte(entries["consents.json"]), &consentsA); err != nil {
		t.Fatal(err)
	}
	if len(consentsA) != 1 || consentsA[0].Document != "privacy" {
		t.Fatalf("unexpected consents.json for user A: %+v", consentsA)
	}
}

type failOnceResponseWriter struct {
	*httptest.ResponseRecorder
	failed   bool
	afterErr bytes.Buffer
}

func (w *failOnceResponseWriter) Write(p []byte) (int, error) {
	if !w.failed {
		w.failed = true
		return 0, errors.New("simulated write failure")
	}
	w.afterErr.Write(p)
	return len(p), nil
}

func TestAccountExportDoesNotWriteJSONErrorAfterHeaders(t *testing.T) {
	app, mux, handler := setupAccountTestMux(t)
	user, token := createAccountTestUser(t, app, "streamfail", "streamfail@example.com", "strongpass123")

	// 1. Direct handler invocation: once zip headers are written, write errors are logged
	// and swallowed (returns nil) so PocketBase's router can never write a JSON error into the zip stream.
	rwDirect := &failOnceResponseWriter{ResponseRecorder: httptest.NewRecorder()}
	reqDirect := httptest.NewRequest(http.MethodGet, "/account/export", nil)
	reqDirect.Header.Set("Authorization", "Bearer "+token)
	re := &core.RequestEvent{App: app, Auth: user}
	re.Request = reqDirect
	re.Response = rwDirect
	if err := handler.ExportData(re); err != nil {
		t.Fatalf("ExportData returned non-nil error after writing zip headers: %v", err)
	}

	// 2. Full router invocation: verify no JSON API error is appended to the stream.
	req := httptest.NewRequest(http.MethodGet, "/account/export", nil)
	req.Header.Set("Authorization", "Bearer "+token)

	rw := &failOnceResponseWriter{ResponseRecorder: httptest.NewRecorder()}
	mux.ServeHTTP(rw, req)

	if rw.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200", rw.Code)
	}
	if ct := rw.Header().Get("Content-Type"); ct != "application/zip" {
		t.Fatalf("Content-Type = %q, want application/zip", ct)
	}
	after := rw.afterErr.String()
	if strings.Contains(after, `"status"`) || strings.Contains(after, `"message"`) || strings.Contains(after, "Something went wrong") {
		t.Fatalf("unexpected JSON error written into zip stream after headers: %q", after)
	}
}

func TestAccountDeleteWrongPasswordRateLimitAndSuccess(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)

	// Bind real actor-delete hook plus a spy verifying that actor deletion happens FIRST
	// while the actor's trails, follows, and activities are still intact.
	var (
		spyCalled             bool
		spyActorID            string
		spySawTrailBeforeDel  bool
		spySawFollowBeforeDel bool
		spySawActBeforeDel    bool
	)
	app.OnRecordDelete("activitypub_actors").BindFunc(func(e *core.RecordEvent) error {
		spyCalled = true
		spyActorID = e.Record.Id
		trails, _ := e.App.FindRecordsByFilter("trails", "author = {:aid}", "", -1, 0, dbx.Params{"aid": e.Record.Id})
		spySawTrailBeforeDel = len(trails) > 0
		follows, _ := e.App.FindRecordsByFilter("follows", "follower = {:aid}", "", -1, 0, dbx.Params{"aid": e.Record.Id})
		spySawFollowBeforeDel = len(follows) > 0
		acts, _ := e.App.FindRecordsByFilter("activitypub_activities", "actor = {:iri}", "", -1, 0, dbx.Params{"iri": e.Record.GetString("iri")})
		spySawActBeforeDel = len(acts) > 0
		return e.Next()
	})
	app.OnRecordDelete("activitypub_actors").BindFunc(hooks.CollectActorDeleteRecipientsHandler())

	// User 1: test wrong password (400 invalid_password) + rate limit (429 after 5 attempts)
	_, tokenRL := createAccountTestUser(t, app, "ratelimited", "rl@example.com", "correctpass123")
	for i := 1; i <= 5; i++ {
		rec := doJSONReq(mux, http.MethodPost, "/account/delete", tokenRL, map[string]string{"password": "wrong"})
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("attempt %d wrong password = %d, want 400 (body: %s)", i, rec.Code, rec.Body.String())
		}
		var errBody map[string]string
		_ = json.Unmarshal(rec.Body.Bytes(), &errBody)
		if errBody["error"] != "invalid_password" {
			t.Fatalf("attempt %d error = %q, want invalid_password", i, errBody["error"])
		}
	}
	rec := doJSONReq(mux, http.MethodPost, "/account/delete", tokenRL, map[string]string{"password": "wrong"})
	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("6th attempt = %d, want 429 (body: %s)", rec.Code, rec.Body.String())
	}

	// User 2 (victim to be deleted) + User 3 (survivor) + User 4 (follow target for survivor)
	user, token := createAccountTestUser(t, app, "deleteme", "del@example.com", "correctpass123")
	actor := createAccountTestActor(t, app, user)

	survivor, survivorToken := createAccountTestUser(t, app, "survivor", "surv@example.com", "correctpass123")
	survivorActor := createAccountTestActor(t, app, survivor)

	otherUser, _ := createAccountTestUser(t, app, "otherhiker", "other@example.com", "correctpass123")
	otherActor := createAccountTestActor(t, app, otherUser)

	doJSONReq(mux, http.MethodPost, "/account/consents", token, consentRequest{Document: "privacy", Version: "0.1-draft"})
	doJSONReq(mux, http.MethodPut, "/account/emergency", token, emergencyContactRequest{Name: "Contact 1", Phone: "0700000001"})

	doJSONReq(mux, http.MethodPost, "/account/consents", survivorToken, consentRequest{Document: "privacy", Version: "0.1-draft"})
	doJSONReq(mux, http.MethodPut, "/account/emergency", survivorToken, emergencyContactRequest{Name: "Survivor Contact", Phone: "0700000002"})

	trailsCol, _ := app.FindCollectionByNameOrId("trails")
	gpxFile, _ := filesystem.NewFileFromBytes([]byte("<gpx/>"), "del.gpx")
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Trail to delete")
	trail.Set("author", actor.Id)
	trail.Set("gpx", gpxFile)
	if err := app.Save(trail); err != nil {
		t.Fatal(err)
	}
	gpxKey := trail.BaseFilesPath() + "/" + trail.GetString("gpx")

	survivorGpx, _ := filesystem.NewFileFromBytes([]byte("<gpx>keep</gpx>"), "keep.gpx")
	survivorTrail := core.NewRecord(trailsCol)
	survivorTrail.Set("name", "Survivor Trail")
	survivorTrail.Set("author", survivorActor.Id)
	survivorTrail.Set("gpx", survivorGpx)
	if err := app.Save(survivorTrail); err != nil {
		t.Fatal(err)
	}
	survivorGpxKey := survivorTrail.BaseFilesPath() + "/" + survivorTrail.GetString("gpx")

	listsCol, _ := app.FindCollectionByNameOrId("lists")
	list := core.NewRecord(listsCol)
	list.Set("name", "List to delete")
	list.Set("author", actor.Id)
	if err := app.Save(list); err != nil {
		t.Fatal(err)
	}

	commentsCol, _ := app.FindCollectionByNameOrId("comments")
	comment := core.NewRecord(commentsCol)
	comment.Set("text", "Comment to delete")
	comment.Set("author", actor.Id)
	comment.Set("trail", trail.Id)
	if err := app.Save(comment); err != nil {
		t.Fatal(err)
	}

	followsCol, _ := app.FindCollectionByNameOrId("follows")
	follow1 := core.NewRecord(followsCol)
	follow1.Set("follower", actor.Id)
	follow1.Set("followee", survivorActor.Id)
	follow1.Set("status", "accepted")
	if err := app.Save(follow1); err != nil {
		t.Fatal(err)
	}
	survivorFollow := core.NewRecord(followsCol)
	survivorFollow.Set("follower", survivorActor.Id)
	survivorFollow.Set("followee", otherActor.Id)
	survivorFollow.Set("status", "accepted")
	if err := app.Save(survivorFollow); err != nil {
		t.Fatal(err)
	}

	likeCol, _ := app.FindCollectionByNameOrId("trail_like")
	like1 := core.NewRecord(likeCol)
	like1.Set("actor", actor.Id)
	like1.Set("trail", survivorTrail.Id)
	if err := app.Save(like1); err != nil {
		t.Fatal(err)
	}

	reportsCol, _ := app.FindCollectionByNameOrId("trail_reports")
	report1 := core.NewRecord(reportsCol)
	report1.Set("trail_id", survivorTrail.Id)
	report1.Set("author_actor", actor.Id)
	report1.Set("note", "User1 report")
	if err := app.Save(report1); err != nil {
		t.Fatal(err)
	}
	survivorReport := core.NewRecord(reportsCol)
	survivorReport.Set("trail_id", survivorTrail.Id)
	survivorReport.Set("author_actor", survivorActor.Id)
	survivorReport.Set("note", "Survivor report")
	if err := app.Save(survivorReport); err != nil {
		t.Fatal(err)
	}

	votesCol, _ := app.FindCollectionByNameOrId("trail_report_votes")
	victimVote1 := core.NewRecord(votesCol)
	victimVote1.Set("report_id", report1.Id)
	victimVote1.Set("device_hash", "dev-voter-1")
	victimVote1.Set("vote", "confirm")
	if err := app.Save(victimVote1); err != nil {
		t.Fatal(err)
	}
	victimVote2 := core.NewRecord(votesCol)
	victimVote2.Set("report_id", report1.Id)
	victimVote2.Set("device_hash", "dev-voter-2")
	victimVote2.Set("vote", "confirm")
	if err := app.Save(victimVote2); err != nil {
		t.Fatal(err)
	}
	survivorVote := core.NewRecord(votesCol)
	survivorVote.Set("report_id", survivorReport.Id)
	survivorVote.Set("device_hash", "dev-voter-3")
	survivorVote.Set("vote", "confirm")
	if err := app.Save(survivorVote); err != nil {
		t.Fatal(err)
	}

	actCol, _ := app.FindCollectionByNameOrId("activitypub_activities")
	act := core.NewRecord(actCol)
	act.Set("iri", "https://local.example/api/v1/activitypub/activity/testdel1")
	act.Set("type", "Create")
	act.Set("actor", actor.GetString("iri"))
	act.Set("object", "https://local.example/api/v1/activitypub/trail/"+trail.Id)
	act.Set("published", time.Now().UTC())
	if err := app.Save(act); err != nil {
		t.Fatal(err)
	}

	// Execute deletion with correct password
	rec = doJSONReq(mux, http.MethodPost, "/account/delete", token, map[string]string{"password": "correctpass123"})
	if rec.Code != http.StatusAccepted {
		t.Fatalf("POST /account/delete = %d, want 202 (body: %s)", rec.Code, rec.Body.String())
	}

	// Verify actor-delete hook was invoked FIRST, before cascades/cleanup removed trails/follows/activities.
	if !spyCalled || spyActorID != actor.Id {
		t.Fatalf("expected actor-delete hook to be invoked for %s, got called=%v id=%q", actor.Id, spyCalled, spyActorID)
	}
	if !spySawTrailBeforeDel || !spySawFollowBeforeDel || !spySawActBeforeDel {
		t.Fatalf("actor-delete hook must fire BEFORE cascades/cleanup: sawTrail=%v sawFollow=%v sawActivity=%v",
			spySawTrailBeforeDel, spySawFollowBeforeDel, spySawActBeforeDel)
	}

	// Verify everything owned by deleted user is gone
	checks := []struct {
		col string
		id  string
	}{
		{"users", user.Id},
		{"activitypub_actors", actor.Id},
		{"trails", trail.Id},
		{"lists", list.Id},
		{"comments", comment.Id},
		{"follows", follow1.Id},
		{"trail_like", like1.Id},
		{"trail_reports", report1.Id},
		{"trail_report_votes", victimVote1.Id},
		{"trail_report_votes", victimVote2.Id},
		{"activitypub_activities", act.Id},
	}
	for _, ch := range checks {
		if _, err := app.FindRecordById(ch.col, ch.id); !errors.Is(err, sql.ErrNoRows) {
			t.Errorf("%s/%s still exists (err=%v)", ch.col, ch.id, err)
		}
	}

	if recs, _ := app.FindRecordsByFilter("emergency_contacts", "user = {:uid}", "", -1, 0, dbx.Params{"uid": user.Id}); len(recs) != 0 {
		t.Errorf("expected 0 emergency_contacts for deleted user, got %d", len(recs))
	}
	if recs, _ := app.FindRecordsByFilter("consents", "user = {:uid}", "", -1, 0, dbx.Params{"uid": user.Id}); len(recs) != 0 {
		t.Errorf("expected 0 consents for deleted user, got %d", len(recs))
	}

	// Verify GPX file of deleted user was cleaned up from storage while survivor's GPX file remains.
	fsys, err := app.NewFilesystem()
	if err != nil {
		t.Fatal(err)
	}
	defer fsys.Close()
	if exists, _ := fsys.Exists(gpxKey); exists {
		t.Errorf("expected GPX file %q to be deleted from storage", gpxKey)
	}
	if exists, _ := fsys.Exists(survivorGpxKey); !exists {
		t.Errorf("expected survivor GPX file %q to remain in storage", survivorGpxKey)
	}

	// Verify survivor's records all remain intact.
	survChecks := []struct {
		col string
		id  string
	}{
		{"users", survivor.Id},
		{"activitypub_actors", survivorActor.Id},
		{"trails", survivorTrail.Id},
		{"follows", survivorFollow.Id},
		{"trail_reports", survivorReport.Id},
		{"trail_report_votes", survivorVote.Id},
	}
	for _, ch := range survChecks {
		if _, err := app.FindRecordById(ch.col, ch.id); err != nil {
			t.Errorf("survivor %s/%s disappeared: %v", ch.col, ch.id, err)
		}
	}
	if recs, _ := app.FindRecordsByFilter("emergency_contacts", "user = {:uid}", "", -1, 0, dbx.Params{"uid": survivor.Id}); len(recs) != 1 {
		t.Errorf("expected survivor emergency_contact to survive, got %d", len(recs))
	}
	if recs, _ := app.FindRecordsByFilter("consents", "user = {:uid}", "", -1, 0, dbx.Params{"uid": survivor.Id}); len(recs) != 1 {
		t.Errorf("expected survivor consent to survive, got %d", len(recs))
	}
}

func TestAccountDeleteOAuthOnly(t *testing.T) {
	app, mux, handler := setupAccountTestMux(t)

	now := time.Date(2026, 11, 19, 12, 0, 0, 0, time.UTC)
	handler.Now = func() time.Time { return now }

	createOAuthUser := func(username, email, providerID string, lastStrong time.Time) (*core.Record, string) {
		usersCol, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			t.Fatal(err)
		}
		u := core.NewRecord(usersCol)
		u.Set("username", username)
		u.Set("email", email)
		u.SetRandomPassword()
		u.Set("verified", true)
		u.Set("password_set", false)
		if !lastStrong.IsZero() {
			u.Set("last_strong_auth_at", lastStrong)
		}
		if err := app.Save(u); err != nil {
			t.Fatalf("create oauth user %s: %v", username, err)
		}
		ext := core.NewExternalAuth(app)
		ext.SetCollectionRef(usersCol.Id)
		ext.SetRecordRef(u.Id)
		ext.SetProvider("google")
		ext.SetProviderId(providerID)
		if err := app.Save(ext); err != nil {
			t.Fatalf("save external auth: %v", err)
		}
		tok, err := u.NewAuthToken()
		if err != nil {
			t.Fatal(err)
		}
		return u, tok
	}

	// (a) Password user (password_set == true) + linked OAuth, empty password, fresh token -> 400 {"error":"invalid_password"}.
	pwOAuthUser, pwOAuthTok := createAccountTestUser(t, app, "pwoauth", "pwoauth@example.com", "strongpass123")
	pwOAuthUser.Set("last_strong_auth_at", now.Add(-1*time.Minute))
	if err := app.Save(pwOAuthUser); err != nil {
		t.Fatal(err)
	}
	ext := core.NewExternalAuth(app)
	ext.SetCollectionRef(pwOAuthUser.Collection().Id)
	ext.SetRecordRef(pwOAuthUser.Id)
	ext.SetProvider("google")
	ext.SetProviderId("sub-linked-pw")
	if err := app.Save(ext); err != nil {
		t.Fatal(err)
	}
	rec := doJSONReq(mux, http.MethodPost, "/account/delete", pwOAuthTok, map[string]string{})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("(a) password+OAuth empty password = %d, want 400 (body: %s)", rec.Code, rec.Body.String())
	}
	var errBody map[string]string
	_ = json.Unmarshal(rec.Body.Bytes(), &errBody)
	if errBody["error"] != "invalid_password" {
		t.Fatalf("(a) expected error=invalid_password, got %v", errBody)
	}
	if _, err := app.FindRecordById("users", pwOAuthUser.Id); err != nil {
		t.Fatalf("(a) password+OAuth user should NOT have been deleted: %v", err)
	}

	// (b) OAuth-only user (password_set == false), last_strong_auth_at 2 min ago -> 202.
	freshUser, freshTok := createOAuthUser("oauthfresh", "oauthfresh@example.com", "sub-fresh", now.Add(-2*time.Minute))
	rec = doJSONReq(mux, http.MethodPost, "/account/delete", freshTok, map[string]string{})
	if rec.Code != http.StatusAccepted {
		t.Fatalf("(b) OAuth-only delete with 2m-old strong auth = %d, want 202 (body: %s)", rec.Code, rec.Body.String())
	}
	if _, err := app.FindRecordById("users", freshUser.Id); !errors.Is(err, sql.ErrNoRows) {
		t.Fatalf("(b) expected OAuth fresh user to be deleted, err=%v", err)
	}

	// (c) OAuth-only user, last_strong_auth_at 10 min ago, then auth-refresh -> STILL 403 {"error":"reauth_required"}.
	staleUser, staleTok := createOAuthUser("oauthstale", "oauthstale@example.com", "sub-stale", now.Add(-10*time.Minute))
	refreshRec := doJSONReq(mux, http.MethodPost, "/api/collections/users/auth-refresh", staleTok, nil)
	if refreshRec.Code != http.StatusOK {
		t.Fatalf("(c) auth-refresh failed = %d: %s", refreshRec.Code, refreshRec.Body.String())
	}
	var refreshResp struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(refreshRec.Body.Bytes(), &refreshResp); err != nil || refreshResp.Token == "" {
		t.Fatalf("(c) decode auth-refresh: err=%v body=%s", err, refreshRec.Body.String())
	}
	rec = doJSONReq(mux, http.MethodPost, "/account/delete", refreshResp.Token, map[string]string{})
	if rec.Code != http.StatusForbidden {
		t.Fatalf("(c) OAuth-only delete after auth-refresh = %d, want 403 (body: %s)", rec.Code, rec.Body.String())
	}
	errBody = nil
	_ = json.Unmarshal(rec.Body.Bytes(), &errBody)
	if errBody["error"] != "reauth_required" {
		t.Fatalf("(c) expected error=reauth_required, got %v", errBody)
	}
	if _, err := app.FindRecordById("users", staleUser.Id); err != nil {
		t.Fatalf("(c) stale OAuth user should NOT have been deleted: %v", err)
	}

	// (d) Password user wrong password -> 400 {"error":"invalid_password"} (and NOT reauth_required).
	pwUser, pwTok := createAccountTestUser(t, app, "pwonly", "pwonly@example.com", "strongpass123")
	rec = doJSONReq(mux, http.MethodPost, "/account/delete", pwTok, map[string]string{"password": "wrongpassword"})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("(d) password user wrong password = %d, want 400 (body: %s)", rec.Code, rec.Body.String())
	}
	errBody = nil
	_ = json.Unmarshal(rec.Body.Bytes(), &errBody)
	if errBody["error"] != "invalid_password" {
		t.Fatalf("(d) expected error=invalid_password, got %v", errBody)
	}
	if _, err := app.FindRecordById("users", pwUser.Id); err != nil {
		t.Fatalf("(d) password user should NOT have been deleted: %v", err)
	}
}

func TestAccountDeleteRateLimitWindowResetsAfter15Minutes(t *testing.T) {
	app, mux, handler := setupAccountTestMux(t)

	now := time.Date(2026, 11, 19, 12, 0, 0, 0, time.UTC)
	handler.DeleteLimiter = newAccountDeleteRateLimiter(deleteRateLimitMax, deleteRateLimitWindow, func() time.Time {
		return now
	})

	_, token := createAccountTestUser(t, app, "rlreset", "rlreset@example.com", "correctpass123")

	for i := 1; i <= 5; i++ {
		rec := doJSONReq(mux, http.MethodPost, "/account/delete", token, map[string]string{"password": "wrong"})
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("attempt %d = %d, want 400", i, rec.Code)
		}
	}

	// 6th attempt within window -> 429
	rec := doJSONReq(mux, http.MethodPost, "/account/delete", token, map[string]string{"password": "wrong"})
	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("6th attempt at t=0 = %d, want 429", rec.Code)
	}

	// After 14 minutes -> still 429
	now = now.Add(14 * time.Minute)
	rec = doJSONReq(mux, http.MethodPost, "/account/delete", token, map[string]string{"password": "wrong"})
	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("attempt at t=14m = %d, want 429", rec.Code)
	}

	// After 15m01s -> window has reset; attempt is allowed again.
	now = now.Add(1*time.Minute + time.Second)
	rec = doJSONReq(mux, http.MethodPost, "/account/delete", token, map[string]string{"password": "wrong"})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("attempt at t=15m01s with wrong password = %d, want 400 (window should have reset)", rec.Code)
	}
	rec = doJSONReq(mux, http.MethodPost, "/account/delete", token, map[string]string{"password": "correctpass123"})
	if rec.Code != http.StatusAccepted {
		t.Fatalf("attempt after window reset with correct password = %d, want 202 (body: %s)", rec.Code, rec.Body.String())
	}
}

func TestAccountLoginConsentHeader(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)
	_, token := createAccountTestUser(t, app, "consentuser", "consent@example.com", "strongpass123")

	login := func() *httptest.ResponseRecorder {
		return doJSONReq(mux, http.MethodPost, "/api/collections/users/auth-with-password", "", map[string]string{
			"identity": "consent@example.com",
			"password": "strongpass123",
		})
	}

	// 1. Before any consents: X-Consent-Required: privacy,terms
	rec := login()
	if rec.Code != http.StatusOK {
		t.Fatalf("login 1 = %d: %s", rec.Code, rec.Body.String())
	}
	if got := rec.Header().Get("X-Consent-Required"); got != "privacy,terms" {
		t.Fatalf("login 1 X-Consent-Required = %q, want %q", got, "privacy,terms")
	}

	// 2. Accept privacy only -> X-Consent-Required: terms
	res := doJSONReq(mux, http.MethodPost, "/account/consents", token, consentRequest{Document: "privacy", Version: "0.1-draft"})
	if res.Code != http.StatusCreated {
		t.Fatalf("accept privacy = %d: %s", res.Code, res.Body.String())
	}
	rec = login()
	if rec.Code != http.StatusOK {
		t.Fatalf("login 2 = %d: %s", rec.Code, rec.Body.String())
	}
	if got := rec.Header().Get("X-Consent-Required"); got != "terms" {
		t.Fatalf("login 2 X-Consent-Required = %q, want %q", got, "terms")
	}

	// 3. Accept terms -> X-Consent-Required absent
	res = doJSONReq(mux, http.MethodPost, "/account/consents", token, consentRequest{Document: "terms", Version: "0.1-draft"})
	if res.Code != http.StatusCreated {
		t.Fatalf("accept terms = %d: %s", res.Code, res.Body.String())
	}
	rec = login()
	if rec.Code != http.StatusOK {
		t.Fatalf("login 3 = %d: %s", rec.Code, rec.Body.String())
	}
	if got := rec.Header().Get("X-Consent-Required"); got != "" {
		t.Fatalf("login 3 X-Consent-Required = %q, want empty", got)
	}

	// 4. Bump privacy version to 0.2 -> X-Consent-Required: privacy
	privacyDoc, err := app.FindFirstRecordByFilter("legal_documents", "document = 'privacy'", nil)
	if err != nil {
		t.Fatal(err)
	}
	privacyDoc.Set("version", "0.2")
	if err := app.Save(privacyDoc); err != nil {
		t.Fatal(err)
	}
	rec = login()
	if rec.Code != http.StatusOK {
		t.Fatalf("login 4 = %d: %s", rec.Code, rec.Body.String())
	}
	if got := rec.Header().Get("X-Consent-Required"); got != "privacy" {
		t.Fatalf("login 4 X-Consent-Required = %q, want %q", got, "privacy")
	}

	// 5. Accept privacy 0.2 -> X-Consent-Required absent again
	res = doJSONReq(mux, http.MethodPost, "/account/consents", token, consentRequest{Document: "privacy", Version: "0.2"})
	if res.Code != http.StatusCreated {
		t.Fatalf("accept privacy 0.2 = %d: %s", res.Code, res.Body.String())
	}
	rec = login()
	if rec.Code != http.StatusOK {
		t.Fatalf("login 5 = %d: %s", rec.Code, rec.Body.String())
	}
	if got := rec.Header().Get("X-Consent-Required"); got != "" {
		t.Fatalf("login 5 X-Consent-Required = %q, want empty", got)
	}
}

func TestAccountProfileMissingConsents(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)
	_, token := createAccountTestUser(t, app, "missingc", "missingc@example.com", "strongpass123")

	// 1. Fresh user: both privacy and terms are missing.
	rec := doJSONReq(mux, http.MethodGet, "/account", token, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /account = %d: %s", rec.Code, rec.Body.String())
	}
	var body struct {
		MissingConsents []string `json:"missing_consents"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if len(body.MissingConsents) != 2 || body.MissingConsents[0] != "privacy" || body.MissingConsents[1] != "terms" {
		t.Fatalf("initial missing_consents = %v, want [privacy terms]", body.MissingConsents)
	}

	// 2. Accept privacy and terms -> missing_consents is empty JSON array [] (never null).
	doJSONReq(mux, http.MethodPost, "/account/consents", token, consentRequest{Document: "privacy", Version: "0.1-draft"})
	doJSONReq(mux, http.MethodPost, "/account/consents", token, consentRequest{Document: "terms", Version: "0.1-draft"})

	rec = doJSONReq(mux, http.MethodGet, "/account", token, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /account after accepting all = %d: %s", rec.Code, rec.Body.String())
	}
	if !strings.Contains(rec.Body.String(), `"missing_consents":[]`) {
		t.Fatalf("expected non-null empty array \"missing_consents\":[], got: %s", rec.Body.String())
	}

	// 3. Bump terms version to 0.2 -> missing_consents is ["terms"].
	termsDoc, err := app.FindFirstRecordByFilter("legal_documents", "document = 'terms'", nil)
	if err != nil {
		t.Fatal(err)
	}
	termsDoc.Set("version", "0.2")
	if err := app.Save(termsDoc); err != nil {
		t.Fatal(err)
	}

	rec = doJSONReq(mux, http.MethodGet, "/account", token, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /account after bump = %d: %s", rec.Code, rec.Body.String())
	}
	body.MissingConsents = nil
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if len(body.MissingConsents) != 1 || body.MissingConsents[0] != "terms" {
		t.Fatalf("missing_consents after terms bump = %v, want [terms]", body.MissingConsents)
	}
}

func TestAccountStrongAuthHooks(t *testing.T) {
	// Run across two distinct apps in the same process to verify per-app hook binding
	// (a package-level sync.Once would break the second app!).
	for appIdx := 0; appIdx < 2; appIdx++ {
		app, mux, handler := setupAccountTestMux(t)

		now := time.Date(2026, 11, 19, 14, 0, 0, 0, time.UTC)
		handler.Now = func() time.Time { return now }

		// 1. Email/password signup via POST /api/collections/users/records -> password_set = true.
		signupRec := doJSONReq(mux, http.MethodPost, "/api/collections/users/records", "", map[string]any{
			"username":        "signupuser",
			"email":           "signup@example.com",
			"password":        "StrongPass123!",
			"passwordConfirm": "StrongPass123!",
		})
		if signupRec.Code != http.StatusOK {
			t.Fatalf("app#%d signup = %d: %s", appIdx, signupRec.Code, signupRec.Body.String())
		}
		signedUp, err := app.FindAuthRecordByEmail("users", "signup@example.com")
		if err != nil {
			t.Fatalf("app#%d find signed up user: %v", appIdx, err)
		}
		if !signedUp.GetBool("password_set") {
			t.Fatalf("app#%d expected password_set=true after email/password signup", appIdx)
		}

		// 2. Password login sets last_strong_auth_at = now; failed login does NOT.
		badLogin := doJSONReq(mux, http.MethodPost, "/api/collections/users/auth-with-password", "", map[string]string{
			"identity": "signup@example.com",
			"password": "WrongPassword!",
		})
		if badLogin.Code == http.StatusOK {
			t.Fatalf("app#%d bad login unexpectedly succeeded", appIdx)
		}
		reloaded, _ := app.FindRecordById("users", signedUp.Id)
		if !reloaded.GetDateTime("last_strong_auth_at").IsZero() {
			t.Fatalf("app#%d failed login should not set last_strong_auth_at, got %v", appIdx, reloaded.GetDateTime("last_strong_auth_at"))
		}

		goodLogin := doJSONReq(mux, http.MethodPost, "/api/collections/users/auth-with-password", "", map[string]string{
			"identity": "signup@example.com",
			"password": "StrongPass123!",
		})
		if goodLogin.Code != http.StatusOK {
			t.Fatalf("app#%d login = %d: %s", appIdx, goodLogin.Code, goodLogin.Body.String())
		}
		var loginResp struct {
			Token string `json:"token"`
		}
		_ = json.Unmarshal(goodLogin.Body.Bytes(), &loginResp)

		reloaded, _ = app.FindRecordById("users", signedUp.Id)
		firstStrong := reloaded.GetDateTime("last_strong_auth_at").Time()
		if !firstStrong.Equal(now) {
			t.Fatalf("app#%d last_strong_auth_at after password login = %v, want %v", appIdx, firstStrong, now)
		}

		// 3. auth-refresh must NOT update last_strong_auth_at.
		now = now.Add(10 * time.Minute)
		refreshRec := doJSONReq(mux, http.MethodPost, "/api/collections/users/auth-refresh", loginResp.Token, nil)
		if refreshRec.Code != http.StatusOK {
			t.Fatalf("app#%d auth-refresh = %d: %s", appIdx, refreshRec.Code, refreshRec.Body.String())
		}
		reloaded, _ = app.FindRecordById("users", signedUp.Id)
		if !reloaded.GetDateTime("last_strong_auth_at").Time().Equal(firstStrong) {
			t.Fatalf("app#%d auth-refresh mutated last_strong_auth_at to %v, want %v",
				appIdx, reloaded.GetDateTime("last_strong_auth_at").Time(), firstStrong)
		}

		// 4. OAuth2 hook: new user sets password_set=false and last_strong_auth_at=now;
		// existing password user keeps password_set=true and updates last_strong_auth_at=now.
		usersCol, _ := app.FindCollectionByNameOrId("users")
		oauthNewUser := core.NewRecord(usersCol)
		oauthNewUser.Set("username", "oauthnew")
		oauthNewUser.Set("email", "oauthnew@example.com")
		oauthNewUser.SetRandomPassword()
		oauthNewUser.Set("password_set", true) // simulate pre-hook state to prove hook sets false on IsNewRecord
		if err := app.Save(oauthNewUser); err != nil {
			t.Fatal(err)
		}

		now = now.Add(5 * time.Minute)
		oauthNewEv := &core.RecordAuthWithOAuth2RequestEvent{
			RequestEvent: &core.RequestEvent{App: app},
			Record:       oauthNewUser,
			IsNewRecord:  true,
		}
		oauthNewEv.Collection = usersCol
		if err := app.OnRecordAuthWithOAuth2Request().Trigger(oauthNewEv, func(e *core.RecordAuthWithOAuth2RequestEvent) error {
			return nil
		}); err != nil {
			t.Fatalf("app#%d trigger oauth2 new: %v", appIdx, err)
		}
		oauthNewReloaded, _ := app.FindRecordById("users", oauthNewUser.Id)
		if oauthNewReloaded.GetBool("password_set") {
			t.Fatalf("app#%d expected password_set=false for new OAuth2 user", appIdx)
		}
		if !oauthNewReloaded.GetDateTime("last_strong_auth_at").Time().Equal(now) {
			t.Fatalf("app#%d expected last_strong_auth_at=%v for new OAuth2 user, got %v",
				appIdx, now, oauthNewReloaded.GetDateTime("last_strong_auth_at").Time())
		}

		// Existing password user signing in / linking via OAuth2 keeps password_set=true.
		now = now.Add(5 * time.Minute)
		signedUpFresh, _ := app.FindRecordById("users", signedUp.Id)
		oauthExistingEv := &core.RecordAuthWithOAuth2RequestEvent{
			RequestEvent: &core.RequestEvent{App: app},
			Record:       signedUpFresh,
			IsNewRecord:  false,
		}
		oauthExistingEv.Collection = usersCol
		if err := app.OnRecordAuthWithOAuth2Request().Trigger(oauthExistingEv, func(e *core.RecordAuthWithOAuth2RequestEvent) error {
			return nil
		}); err != nil {
			t.Fatalf("app#%d trigger oauth2 existing: %v", appIdx, err)
		}
		signedUpAfterOAuth, _ := app.FindRecordById("users", signedUp.Id)
		if !signedUpAfterOAuth.GetBool("password_set") {
			t.Fatalf("app#%d OAuth2 login flipped existing user's password_set to false!", appIdx)
		}
		if !signedUpAfterOAuth.GetDateTime("last_strong_auth_at").Time().Equal(now) {
			t.Fatalf("app#%d expected last_strong_auth_at=%v after OAuth2 login, got %v",
				appIdx, now, signedUpAfterOAuth.GetDateTime("last_strong_auth_at").Time())
		}

		// 5. Updating a non-password field via PATCH /api/collections/users/records/{id} keeps password_set=false;
		// changing password via confirm-password-reset flips password_set=true.
		oauthTok, err := oauthNewReloaded.NewAuthToken()
		if err != nil {
			t.Fatal(err)
		}
		patchNoPw := doJSONReq(mux, http.MethodPatch, "/api/collections/users/records/"+oauthNewReloaded.Id, oauthTok, map[string]any{
			"name": "OAuth Hiker",
		})
		if patchNoPw.Code != http.StatusOK {
			t.Fatalf("app#%d PATCH user name = %d: %s", appIdx, patchNoPw.Code, patchNoPw.Body.String())
		}
		oauthAfterName, _ := app.FindRecordById("users", oauthNewReloaded.Id)
		if oauthAfterName.GetBool("password_set") {
			t.Fatalf("app#%d PATCH without password flipped password_set to true", appIdx)
		}

		resetTok, err := oauthAfterName.NewPasswordResetToken()
		if err != nil {
			t.Fatal(err)
		}
		resetRec := doJSONReq(mux, http.MethodPost, "/api/collections/users/confirm-password-reset", "", map[string]string{
			"token":           resetTok,
			"password":        "NewResetPass123!",
			"passwordConfirm": "NewResetPass123!",
		})
		if resetRec.Code != http.StatusNoContent {
			t.Fatalf("app#%d confirm-password-reset = %d: %s", appIdx, resetRec.Code, resetRec.Body.String())
		}
		oauthAfterReset, _ := app.FindRecordById("users", oauthNewReloaded.Id)
		if !oauthAfterReset.GetBool("password_set") {
			t.Fatalf("app#%d confirm-password-reset did not set password_set=true", appIdx)
		}

		// 6. Changing password via PATCH /api/collections/users/records/{id} also sets password_set=true.
		oauthUser2 := core.NewRecord(usersCol)
		oauthUser2.Set("username", "oauthpatchpw")
		oauthUser2.Set("email", "oauthpatchpw@example.com")
		oauthUser2.SetPassword("InitPass123!")
		oauthUser2.Set("password_set", false)
		if err := app.Save(oauthUser2); err != nil {
			t.Fatal(err)
		}
		oauthTok2, _ := oauthUser2.NewAuthToken()
		patchPw := doJSONReq(mux, http.MethodPatch, "/api/collections/users/records/"+oauthUser2.Id, oauthTok2, map[string]any{
			"oldPassword":     "InitPass123!",
			"password":        "UpdatedPass456!",
			"passwordConfirm": "UpdatedPass456!",
		})
		if patchPw.Code != http.StatusOK {
			t.Fatalf("app#%d PATCH password = %d: %s", appIdx, patchPw.Code, patchPw.Body.String())
		}
		oauth2AfterPw, _ := app.FindRecordById("users", oauthUser2.Id)
		if !oauth2AfterPw.GetBool("password_set") {
			t.Fatalf("app#%d PATCH password did not set password_set=true", appIdx)
		}
	}
}

func TestAccountOAuth2LinkBypassAndStrongAuth(t *testing.T) {
	app, mux, handler := setupAccountTestMux(t)

	t0 := time.Date(2026, 11, 19, 10, 0, 0, 0, time.UTC)
	now := t0
	handler.Now = func() time.Time { return now }

	var (
		oidcSub   string
		oidcEmail string
	)
	oidcSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/token":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"access_token": "mock-access-token",
				"token_type":   "Bearer",
				"expires_in":   3600,
			})
		case "/userinfo":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"sub":            oidcSub,
				"name":           "OAuth Tester",
				"email":          oidcEmail,
				"email_verified": true,
			})
		default:
			http.NotFound(w, r)
		}
	}))
	defer oidcSrv.Close()

	usersCol, err := app.FindCollectionByNameOrId("users")
	if err != nil {
		t.Fatal(err)
	}
	usersCol.OAuth2.Enabled = true
	usersCol.OAuth2.Providers = []core.OAuth2ProviderConfig{
		{
			Name:         "oidc",
			ClientId:     "test-client-id",
			ClientSecret: "test-client-secret",
			AuthURL:      oidcSrv.URL + "/auth",
			TokenURL:     oidcSrv.URL + "/token",
			UserInfoURL:  oidcSrv.URL + "/userinfo",
		},
	}
	if err := app.Save(usersCol); err != nil {
		t.Fatalf("enable oidc on users: %v", err)
	}

	victim, victimToken := createAccountTestUser(t, app, "oauthvictim", "victim@example.com", "strongpass123")
	initialStrongAuth := t0.Add(-10 * time.Minute)
	victim.Set("last_strong_auth_at", initialStrongAuth)
	if err := app.Save(victim); err != nil {
		t.Fatal(err)
	}

	// Create a real api_tokens row and exchange via POST /auth/token -> static JWT.
	rawKey := "hiiko_key_oauth_bypass_0123456789abcdef01234567"
	apiTokensCol, err := app.FindCollectionByNameOrId("api_tokens")
	if err != nil {
		t.Fatal(err)
	}
	tokRec := core.NewRecord(apiTokensCol)
	tokRec.Set("name", "attacker key")
	tokRec.Set("token", security.SHA256(rawKey))
	tokRec.Set("user", victim.Id)
	if err := app.Save(tokRec); err != nil {
		t.Fatal(err)
	}
	exchRec := doJSONReq(mux, http.MethodPost, "/auth/token", "", map[string]string{"api_token": rawKey})
	if exchRec.Code != http.StatusOK {
		t.Fatalf("POST /auth/token = %d: %s", exchRec.Code, exchRec.Body.String())
	}
	var exchBody struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(exchRec.Body.Bytes(), &exchBody); err != nil || exchBody.Token == "" {
		t.Fatalf("decode /auth/token: err=%v body=%s", err, exchRec.Body.String())
	}

	oauthReqBody := map[string]any{
		"provider":     "oidc",
		"code":         "mock-code",
		"codeVerifier": "mock-verifier",
		"redirectURL":  "https://trasee.skillfy.ro/login/redirect",
	}

	// (a) Static API-key token + OAuth2 -> 401 {"error":"api_key_not_allowed"}, NO ExternalAuth row created, last_strong_auth_at unchanged.
	oidcSub = "attacker-google-sub-999"
	oidcEmail = "attacker@evil.example"
	recStatic := doJSONReq(mux, http.MethodPost, "/api/collections/users/auth-with-oauth2", exchBody.Token, oauthReqBody)
	if recStatic.Code != http.StatusUnauthorized {
		t.Fatalf("(a) static token + OAuth2 = %d, want 401 (body: %s)", recStatic.Code, recStatic.Body.String())
	}
	var errBody map[string]string
	_ = json.Unmarshal(recStatic.Body.Bytes(), &errBody)
	if errBody["error"] != "api_key_not_allowed" {
		t.Fatalf("(a) static token + OAuth2 error = %q, want api_key_not_allowed (body: %s)", errBody["error"], recStatic.Body.String())
	}
	if ext, extErr := app.FindFirstExternalAuthByExpr(dbx.HashExp{
		"collectionRef": usersCol.Id,
		"provider":      "oidc",
		"providerId":    oidcSub,
	}); extErr == nil || ext != nil {
		t.Fatalf("(a) ExternalAuth row was unexpectedly created for static token attack: %+v", ext)
	}
	victimAfterStatic, _ := app.FindRecordById("users", victim.Id)
	if !victimAfterStatic.GetDateTime("last_strong_auth_at").Time().Equal(initialStrongAuth) {
		t.Fatalf("(a) static token + OAuth2 mutated last_strong_auth_at to %v, want %v",
			victimAfterStatic.GetDateTime("last_strong_auth_at").Time(), initialStrongAuth)
	}

	// (b) Normal refreshable session token + OAuth2 (= provider linking) -> 200, ExternalAuth linked, last_strong_auth_at UNCHANGED.
	oidcSub = "victim-linked-sub-123"
	oidcEmail = "victim-alias@example.com"
	now = t0.Add(2 * time.Minute)
	recLink := doJSONReq(mux, http.MethodPost, "/api/collections/users/auth-with-oauth2", victimToken, oauthReqBody)
	if recLink.Code != http.StatusOK {
		t.Fatalf("(b) normal token + OAuth2 link = %d, want 200 (body: %s)", recLink.Code, recLink.Body.String())
	}
	extLinked, extErr := app.FindFirstExternalAuthByExpr(dbx.HashExp{
		"collectionRef": usersCol.Id,
		"provider":      "oidc",
		"providerId":    oidcSub,
	})
	if extErr != nil || extLinked == nil || extLinked.RecordRef() != victim.Id {
		t.Fatalf("(b) expected ExternalAuth row linked to victim %s, got ext=%+v err=%v", victim.Id, extLinked, extErr)
	}
	victimAfterLink, _ := app.FindRecordById("users", victim.Id)
	if !victimAfterLink.GetDateTime("last_strong_auth_at").Time().Equal(initialStrongAuth) {
		t.Fatalf("(b) OAuth2 link mutated last_strong_auth_at to %v, want unchanged %v",
			victimAfterLink.GetDateTime("last_strong_auth_at").Time(), initialStrongAuth)
	}

	// (c) Plain OAuth2 login (no Authorization header) -> 200 and stamps last_strong_auth_at = now.
	now = t0.Add(5 * time.Minute)
	recLogin := doJSONReq(mux, http.MethodPost, "/api/collections/users/auth-with-oauth2", "", oauthReqBody)
	if recLogin.Code != http.StatusOK {
		t.Fatalf("(c) plain OAuth2 login = %d, want 200 (body: %s)", recLogin.Code, recLogin.Body.String())
	}
	victimAfterLogin, _ := app.FindRecordById("users", victim.Id)
	if !victimAfterLogin.GetDateTime("last_strong_auth_at").Time().Equal(now) {
		t.Fatalf("(c) plain OAuth2 login last_strong_auth_at = %v, want %v",
			victimAfterLogin.GetDateTime("last_strong_auth_at").Time(), now)
	}
}

func TestAccountCollectionsLockedFromDirectCollectionAPI(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)
	user, userToken := createAccountTestUser(t, app, "lockeduser", "locked@example.com", "strongpass123")

	// Seed consent + emergency contact with medical notes via /account/* endpoints.
	res := doJSONReq(mux, http.MethodPost, "/account/consents", userToken, consentRequest{
		Document: "emergency_data",
		Version:  "1.0",
	})
	if res.Code != http.StatusCreated {
		t.Fatalf("POST /account/consents = %d: %s", res.Code, res.Body.String())
	}
	res = doJSONReq(mux, http.MethodPut, "/account/emergency", userToken, emergencyContactRequest{
		Name:         "Ion Salvamont",
		Phone:        "+40722000111",
		Relation:     "frate",
		MedicalNotes: "Alergie severă la penicilină",
	})
	if res.Code != http.StatusOK {
		t.Fatalf("PUT /account/emergency = %d: %s", res.Code, res.Body.String())
	}

	ecRec, err := app.FindFirstRecordByFilter("emergency_contacts", "user = {:uid}", dbx.Params{"uid": user.Id})
	if err != nil {
		t.Fatalf("find emergency_contacts record: %v", err)
	}
	consentRec, err := app.FindFirstRecordByFilter("consents", "user = {:uid}", dbx.Params{"uid": user.Id})
	if err != nil {
		t.Fatalf("find consents record: %v", err)
	}

	// Also exchange a real api_tokens row for a static API-key JWT.
	rawKey := "hiiko_key_medical_lock_0123456789abcdef0123456"
	apiTokensCol, err := app.FindCollectionByNameOrId("api_tokens")
	if err != nil {
		t.Fatal(err)
	}
	tokRec := core.NewRecord(apiTokensCol)
	tokRec.Set("name", "lock test key")
	tokRec.Set("token", security.SHA256(rawKey))
	tokRec.Set("user", user.Id)
	if err := app.Save(tokRec); err != nil {
		t.Fatal(err)
	}
	exchRec := doJSONReq(mux, http.MethodPost, "/auth/token", "", map[string]string{"api_token": rawKey})
	if exchRec.Code != http.StatusOK {
		t.Fatalf("POST /auth/token = %d: %s", exchRec.Code, exchRec.Body.String())
	}
	var exchBody struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(exchRec.Body.Bytes(), &exchBody); err != nil || exchBody.Token == "" {
		t.Fatalf("decode /auth/token: err=%v body=%s", err, exchRec.Body.String())
	}

	// Direct PocketBase collection API reads for emergency_contacts and consents must be blocked (403/404)
	// for both regular user tokens and static API-key tokens.
	blockedPaths := []string{
		"/api/collections/emergency_contacts/records",
		"/api/collections/emergency_contacts/records/" + ecRec.Id,
		"/api/collections/consents/records",
		"/api/collections/consents/records/" + consentRec.Id,
	}
	for label, tok := range map[string]string{"user_token": userToken, "api_key_jwt": exchBody.Token} {
		for _, path := range blockedPaths {
			rec := doJSONReq(mux, http.MethodGet, path, tok, nil)
			if rec.Code != http.StatusForbidden && rec.Code != http.StatusNotFound {
				t.Fatalf("%s GET %s = %d, want 403/404 (body: %s)", label, path, rec.Code, rec.Body.String())
			}
		}
	}

	// /account/emergency and /account/consents (publicly /api/v1/account/*) still work for the user's session token.
	ecResp := doJSONReq(mux, http.MethodGet, "/account/emergency", userToken, nil)
	if ecResp.Code != http.StatusOK || !strings.Contains(ecResp.Body.String(), "Alergie severă la penicilină") {
		t.Fatalf("GET /account/emergency with user token = %d: %s", ecResp.Code, ecResp.Body.String())
	}
	consentsResp := doJSONReq(mux, http.MethodGet, "/account/consents", userToken, nil)
	if consentsResp.Code != http.StatusOK || !strings.Contains(consentsResp.Body.String(), "emergency_data") {
		t.Fatalf("GET /account/consents with user token = %d: %s", consentsResp.Code, consentsResp.Body.String())
	}

	// Static API-key JWT is also rejected on /account/emergency with 401 api_key_not_allowed.
	ecKeyResp := doJSONReq(mux, http.MethodGet, "/account/emergency", exchBody.Token, nil)
	if ecKeyResp.Code != http.StatusUnauthorized {
		t.Fatalf("GET /account/emergency with api key JWT = %d, want 401", ecKeyResp.Code)
	}
}

func TestAccountProfileFieldsHiddenFromUsersCollectionAPI(t *testing.T) {
	app, mux, _ := setupAccountTestMux(t)
	user, userToken := createAccountTestUser(t, app, "hiddenprofile", "hiddenprofile@example.com", "strongpass123")

	res := doJSONReq(mux, http.MethodPatch, "/account", userToken, map[string]any{
		"display_name": "Ion Popescu", "phone": "+40722111222", "city": "Brasov",
		"language": "ro", "experience_level": "advanced",
	})
	if res.Code != http.StatusOK {
		t.Fatalf("PATCH /account = %d: %s", res.Code, res.Body.String())
	}

	rawKey := "hiiko_key_hidden_profile_0123456789abcdef012345"
	apiTokensCol, err := app.FindCollectionByNameOrId("api_tokens")
	if err != nil {
		t.Fatal(err)
	}
	tokRec := core.NewRecord(apiTokensCol)
	tokRec.Set("name", "hidden test key")
	tokRec.Set("token", security.SHA256(rawKey))
	tokRec.Set("user", user.Id)
	if err := app.Save(tokRec); err != nil {
		t.Fatal(err)
	}
	exch := doJSONReq(mux, http.MethodPost, "/auth/token", "", map[string]string{"api_token": rawKey})
	var exchBody struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(exch.Body.Bytes(), &exchBody); err != nil || exchBody.Token == "" {
		t.Fatalf("exchange: %v %s", err, exch.Body.String())
	}

	for label, tok := range map[string]string{"api_key_jwt": exchBody.Token, "session": userToken} {
		rec := doJSONReq(mux, http.MethodGet, "/api/collections/users/records/"+user.Id, tok, nil)
		if rec.Code != http.StatusOK {
			t.Fatalf("%s GET user record = %d: %s", label, rec.Code, rec.Body.String())
		}
		var body map[string]any
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
			t.Fatal(err)
		}
		for _, f := range []string{"phone", "city", "name", "experience_level"} {
			if _, ok := body[f]; ok {
				t.Fatalf("%s: users.%s exposed by collection API: %s", label, f, rec.Body.String())
			}
		}
	}

	res = doJSONReq(mux, http.MethodGet, "/account", userToken, nil)
	var prof accountProfileResponse
	if err := json.Unmarshal(res.Body.Bytes(), &prof); err != nil {
		t.Fatal(err)
	}
	if res.Code != http.StatusOK || prof.Phone != "+40722111222" || prof.City != "Brasov" ||
		prof.DisplayName != "Ion Popescu" || prof.ExperienceLevel != "advanced" {
		t.Fatalf("GET /account lost profile fields: %d %s", res.Code, res.Body.String())
	}
}

func keysOf(m map[string][]byte) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	return keys
}
