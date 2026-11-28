package hooks

import (
	"bytes"
	"encoding/json"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/hook"
	"github.com/pocketbase/pocketbase/tools/types"

	_ "github.com/pocketbase/pocketbase/migrations"
)

type writeProtocolFixture struct {
	t      *testing.T
	app    *core.BaseApp
	mux    http.Handler
	userA  *core.Record
	tokenA string
	actorA *core.Record
	userB  *core.Record
	tokenB string
	actorB *core.Record
}

func newWriteProtocolFixture(t *testing.T, bindProtocolHooks bool) *writeProtocolFixture {
	t.Helper()
	t.Setenv("ORIGIN", "https://trasee.skillfy.ro")
	t.Setenv("POCKETBASE_ENCRYPTION_KEY", "0123456789abcdef0123456789abcdef")
	resetConsentCacheForTests()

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
		t.Fatalf("find users collection: %v", err)
	}
	if usersCol.Fields.GetByName("username") == nil {
		usersCol.Fields.Add(&core.TextField{Name: "username", Required: true})
	}
	usersCol.CreateRule = types.Pointer("")
	usersCol.UpdateRule = types.Pointer("id = @request.auth.id")
	if err := app.Save(usersCol); err != nil {
		t.Fatalf("save users collection: %v", err)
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
		t.Fatalf("save activitypub_actors: %v", err)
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
		&core.FileField{Name: "gpx", MaxSelect: 1, MaxSize: 5 * 1024 * 1024},
		&core.TextField{Name: "internal_secret", Hidden: true},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(trailsCol); err != nil {
		t.Fatalf("save trails: %v", err)
	}

	waypointsCol := core.NewBaseCollection("waypoints")
	waypointsCol.ListRule = types.Pointer("")
	waypointsCol.ViewRule = types.Pointer("")
	waypointsCol.CreateRule = types.Pointer(`@request.auth.id != ""`)
	waypointsCol.UpdateRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	waypointsCol.DeleteRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	waypointsCol.Fields.Add(
		&core.TextField{Name: "name"},
		&core.NumberField{Name: "lat"},
		&core.NumberField{Name: "lon"},
		&core.RelationField{Name: "trail", CollectionId: trailsCol.Id, MaxSelect: 1},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1},
		&core.TextField{Name: "internal_secret", Hidden: true},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(waypointsCol); err != nil {
		t.Fatalf("save waypoints: %v", err)
	}

	summitLogsCol := core.NewBaseCollection("summit_logs")
	summitLogsCol.ListRule = types.Pointer("")
	summitLogsCol.ViewRule = types.Pointer("")
	summitLogsCol.CreateRule = types.Pointer(`@request.auth.id != ""`)
	summitLogsCol.UpdateRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	summitLogsCol.DeleteRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	summitLogsCol.Fields.Add(
		&core.TextField{Name: "text"},
		&core.DateField{Name: "date"},
		&core.RelationField{Name: "trail", CollectionId: trailsCol.Id, Required: true, MaxSelect: 1},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1},
		&core.FileField{Name: "gpx", MaxSelect: 1, MaxSize: 5 * 1024 * 1024},
		&core.TextField{Name: "internal_secret", Hidden: true},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(summitLogsCol); err != nil {
		t.Fatalf("save summit_logs: %v", err)
	}

	listsCol := core.NewBaseCollection("lists")
	listsCol.ListRule = types.Pointer("")
	listsCol.ViewRule = types.Pointer("")
	listsCol.CreateRule = types.Pointer(`@request.auth.id != ""`)
	listsCol.UpdateRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	listsCol.DeleteRule = types.Pointer(`@request.auth.id != "" && author.user = @request.auth.id`)
	listsCol.Fields.Add(
		&core.TextField{Name: "name", Required: true},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, Required: true, MaxSelect: 1},
		&core.TextField{Name: "internal_secret", Hidden: true},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(listsCol); err != nil {
		t.Fatalf("save lists: %v", err)
	}

	commentsCol := core.NewBaseCollection("comments")
	commentsCol.CreateRule = types.Pointer(`@request.auth.id != ""`)
	commentsCol.UpdateRule = types.Pointer(`@request.auth.id != ""`)
	commentsCol.DeleteRule = types.Pointer(`@request.auth.id != ""`)
	commentsCol.Fields.Add(
		&core.TextField{Name: "text"},
		&core.RelationField{Name: "author", CollectionId: actorsCol.Id, MaxSelect: 1},
		&core.AutodateField{Name: "created", OnCreate: true},
		&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
	)
	if err := app.Save(commentsCol); err != nil {
		t.Fatalf("save comments: %v", err)
	}

	legalDocsCol := core.NewBaseCollection("legal_documents")
	legalDocsCol.ListRule = types.Pointer("")
	legalDocsCol.ViewRule = types.Pointer("")
	legalDocsCol.Fields.Add(
		&core.SelectField{Name: "document", Values: []string{"privacy", "terms"}, Required: true, MaxSelect: 1},
		&core.TextField{Name: "version", Required: true, Max: 32},
	)
	if err := app.Save(legalDocsCol); err != nil {
		t.Fatalf("save legal_documents: %v", err)
	}
	for _, doc := range []string{"privacy", "terms"} {
		rec := core.NewRecord(legalDocsCol)
		rec.Set("document", doc)
		rec.Set("version", "1.0")
		if err := app.Save(rec); err != nil {
			t.Fatalf("seed legal_document %s: %v", doc, err)
		}
	}

	consentsCol := core.NewBaseCollection("consents")
	// Open CreateRule in test fixture so we can also test direct POST /api/collections/consents/records.
	consentsCol.CreateRule = types.Pointer(`@request.auth.id != "" && @request.body.user = @request.auth.id`)
	consentsCol.Fields.Add(
		&core.RelationField{Name: "user", CollectionId: usersCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
		&core.SelectField{Name: "document", Values: []string{"privacy", "terms", "emergency_data"}, Required: true, MaxSelect: 1},
		&core.TextField{Name: "version", Required: true, Max: 32},
		&core.AutodateField{Name: "accepted_at", OnCreate: true},
	)
	if err := app.Save(consentsCol); err != nil {
		t.Fatalf("save consents: %v", err)
	}

	for _, exemptName := range []string{"emergency_contacts", "settings", "device_sessions"} {
		col := core.NewBaseCollection(exemptName)
		col.CreateRule = types.Pointer(`@request.auth.id != ""`)
		col.UpdateRule = types.Pointer(`@request.auth.id != ""`)
		col.DeleteRule = types.Pointer(`@request.auth.id != ""`)
		col.Fields.Add(
			&core.RelationField{Name: "user", CollectionId: usersCol.Id, Required: true, MaxSelect: 1, CascadeDelete: true},
			&core.TextField{Name: "label"},
		)
		if err := app.Save(col); err != nil {
			t.Fatalf("save %s: %v", exemptName, err)
		}
	}

	if bindProtocolHooks {
		app.OnRecordCreateRequest().BindFunc(ConsentWriteGuard())
		app.OnRecordUpdateRequest().BindFunc(ConsentWriteGuard())
		app.OnRecordDeleteRequest().BindFunc(ConsentWriteGuard())
		app.OnRecordAfterCreateSuccess("consents").BindFunc(ConsentCacheInvalidateHook())
		app.OnRecordCreateRequest("trails", "waypoints", "summit_logs").BindFunc(ClientIDCreateGuard())
		app.OnRecordUpdateRequest("trails", "waypoints", "summit_logs", "lists").BindFunc(UpdatePreconditionGuard())
	}

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("new router: %v", err)
	}
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("build mux: %v", err)
	}

	f := &writeProtocolFixture{t: t, app: app, mux: mux}
	f.userA, f.tokenA, f.actorA = f.createUserAndActor("alice")
	f.userB, f.tokenB, f.actorB = f.createUserAndActor("bob")
	return f
}

func (f *writeProtocolFixture) createUserAndActor(username string) (*core.Record, string, *core.Record) {
	f.t.Helper()
	usersCol, err := f.app.FindCollectionByNameOrId("users")
	if err != nil {
		f.t.Fatal(err)
	}
	u := core.NewRecord(usersCol)
	u.Set("username", username)
	u.Set("email", username+"@example.com")
	u.Set("password", "strongpass123")
	u.Set("verified", true)
	if err := f.app.Save(u); err != nil {
		f.t.Fatalf("save user %s: %v", username, err)
	}
	tok, err := u.NewAuthToken()
	if err != nil {
		f.t.Fatalf("auth token %s: %v", username, err)
	}

	actorsCol, err := f.app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		f.t.Fatal(err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("user", u.Id)
	actor.Set("username", username)
	actor.Set("preferred_username", username)
	actor.Set("is_local", true)
	actor.Set("iri", "https://trasee.skillfy.ro/api/v1/activitypub/user/"+username)
	if err := f.app.Save(actor); err != nil {
		f.t.Fatalf("save actor %s: %v", username, err)
	}
	return u, tok, actor
}

func (f *writeProtocolFixture) doJSON(method, path, token string, headers map[string]string, body any) *httptest.ResponseRecorder {
	f.t.Helper()
	var r io.Reader
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			f.t.Fatal(err)
		}
		r = bytes.NewReader(b)
	}
	req := httptest.NewRequest(method, path, r)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	rec := httptest.NewRecorder()
	f.mux.ServeHTTP(rec, req)
	return rec
}

func (f *writeProtocolFixture) doMultipart(method, path, token string, fields map[string]string, fileField, fileName string, fileBytes []byte) *httptest.ResponseRecorder {
	f.t.Helper()
	var buf bytes.Buffer
	mw := multipart.NewWriter(&buf)
	for k, v := range fields {
		if err := mw.WriteField(k, v); err != nil {
			f.t.Fatal(err)
		}
	}
	if fileField != "" {
		fw, err := mw.CreateFormFile(fileField, fileName)
		if err != nil {
			f.t.Fatal(err)
		}
		if _, err := fw.Write(fileBytes); err != nil {
			f.t.Fatal(err)
		}
	}
	if err := mw.Close(); err != nil {
		f.t.Fatal(err)
	}
	req := httptest.NewRequest(method, path, &buf)
	req.Header.Set("Content-Type", mw.FormDataContentType())
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	rec := httptest.NewRecorder()
	f.mux.ServeHTTP(rec, req)
	return rec
}

func decodeBodyMap(t *testing.T, rec *httptest.ResponseRecorder) map[string]any {
	t.Helper()
	var out map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
		t.Fatalf("decode JSON (%d %s): %v", rec.Code, rec.Body.String(), err)
	}
	return out
}

// TestPocketBaseCreateRequestExposesClientIDBeforeUniquenessValidation proves how
// PocketBase v0.38 populates e.Record.Id and e.RequestInfo().Body["id"] inside
// OnRecordCreateRequest for both application/json and multipart/form-data requests
// BEFORE e.Next() runs form.Submit() uniqueness validation.
func TestPocketBaseCreateRequestExposesClientIDBeforeUniquenessValidation(t *testing.T) {
	f := newWriteProtocolFixture(t, false)

	type captured struct {
		recordID string
		bodyID   any
		hasBody  bool
	}
	var seen []captured

	// Intercept before e.Next() and short-circuit when stop==true so we can observe
	// duplicate IDs reaching the hook BEFORE PocketBase uniqueness validation runs.
	stopBeforeSubmit := false
	f.app.OnRecordCreateRequest("trails").BindFunc(func(e *core.RecordRequestEvent) error {
		info, err := e.RequestInfo()
		if err != nil {
			return err
		}
		val, ok := info.Body["id"]
		seen = append(seen, captured{
			recordID: e.Record.Id,
			bodyID:   val,
			hasBody:  ok,
		})
		if stopBeforeSubmit {
			return e.JSON(http.StatusTeapot, map[string]any{"intercepted_id": e.Record.Id})
		}
		return e.Next()
	})

	// 1. JSON create with client-supplied id -> exposed on both e.Record.Id and info.Body["id"].
	const jsonID = "clientjson00001"
	rec := f.doJSON(http.MethodPost, "/api/collections/trails/records", f.tokenA, nil, map[string]any{
		"id":     jsonID,
		"name":   "JSON Trail",
		"author": f.actorA.Id,
	})
	if rec.Code != http.StatusOK {
		t.Fatalf("JSON create = %d: %s", rec.Code, rec.Body.String())
	}
	if len(seen) != 1 || seen[0].recordID != jsonID || seen[0].bodyID != jsonID || !seen[0].hasBody {
		t.Fatalf("JSON create hook observation = %+v, want recordID=%q bodyID=%q", seen, jsonID, jsonID)
	}

	// 2. Duplicate multipart/form-data create with the SAME existing jsonID still reaches
	// OnRecordCreateRequest BEFORE uniqueness validation, with e.Record.Id == jsonID!
	stopBeforeSubmit = true
	gpxBytes := []byte(`<?xml version="1.0"?><gpx version="1.1"><trk><trkseg><trkpt lat="45.5" lon="25.5"/></trkseg></trk></gpx>`)
	rec = f.doMultipart(http.MethodPost, "/api/collections/trails/records", f.tokenA, map[string]string{
		"id":     jsonID,
		"name":   "Multipart Duplicate Trail",
		"author": f.actorA.Id,
	}, "gpx", "track.gpx", gpxBytes)
	if rec.Code != http.StatusTeapot {
		t.Fatalf("multipart duplicate hook intercept = %d, want 418 before uniqueness check (body: %s)", rec.Code, rec.Body.String())
	}
	if len(seen) != 2 || seen[1].recordID != jsonID || seen[1].bodyID != jsonID {
		t.Fatalf("multipart hook observation = %+v, want recordID=%q bodyID=%q", seen[1], jsonID, jsonID)
	}

	// 3. Create without client-supplied id -> e.Record.Id is "" before e.Next().
	stopBeforeSubmit = false
	rec = f.doJSON(http.MethodPost, "/api/collections/trails/records", f.tokenA, nil, map[string]any{
		"name":   "Auto ID Trail",
		"author": f.actorA.Id,
	})
	if rec.Code != http.StatusOK {
		t.Fatalf("auto-id create = %d: %s", rec.Code, rec.Body.String())
	}
	if len(seen) != 3 || seen[2].recordID != "" || seen[2].hasBody {
		t.Fatalf("auto-id hook observation = %+v, want empty recordID and no body id", seen[2])
	}
}

func TestClientIDCreateGuard(t *testing.T) {
	f := newWriteProtocolFixture(t, true)

	// Create a parent trail owned by user A for waypoints and summit_logs.
	parentTrailRec := f.doJSON(http.MethodPost, "/api/collections/trails/records", f.tokenA, nil, map[string]any{
		"name":   "Parent Trail",
		"author": f.actorA.Id,
		"public": true,
	})
	if parentTrailRec.Code != http.StatusOK {
		t.Fatalf("create parent trail = %d: %s", parentTrailRec.Code, parentTrailRec.Body.String())
	}
	parentTrailID := decodeBodyMap(t, parentTrailRec)["id"].(string)

	cases := []struct {
		collection string
		clientID   string
		multipart  bool
		makeFields func(authorID string) map[string]string
		makeJSON   func(authorID string) map[string]any
	}{
		{
			collection: "trails",
			clientID:   "trailclient0001",
			multipart:  true,
			makeFields: func(authorID string) map[string]string {
				return map[string]string{
					"id":     "trailclient0001",
					"name":   "Bucegi Loop",
					"author": authorID,
				}
			},
			makeJSON: func(authorID string) map[string]any {
				return map[string]any{
					"id":     "trailclient0001",
					"name":   "Bucegi Loop",
					"author": authorID,
				}
			},
		},
		{
			collection: "waypoints",
			clientID:   "wayptclient0001",
			multipart:  false,
			makeJSON: func(authorID string) map[string]any {
				return map[string]any{
					"id":     "wayptclient0001",
					"name":   "Cabana Omu",
					"lat":    45.445,
					"lon":    25.456,
					"trail":  parentTrailID,
					"author": authorID,
				}
			},
		},
		{
			collection: "summit_logs",
			clientID:   "sumlgclient0001",
			multipart:  true,
			makeFields: func(authorID string) map[string]string {
				return map[string]string{
					"id":     "sumlgclient0001",
					"text":   "Clear sky at the peak",
					"date":   "2026-11-19 10:00:00.000Z",
					"trail":  parentTrailID,
					"author": authorID,
				}
			},
			makeJSON: func(authorID string) map[string]any {
				return map[string]any{
					"id":     "sumlgclient0001",
					"text":   "Clear sky at the peak",
					"date":   "2026-11-19 10:00:00.000Z",
					"trail":  parentTrailID,
					"author": authorID,
				}
			},
		},
	}

	for _, tc := range cases {
		t.Run(tc.collection, func(t *testing.T) {
			url := "/api/collections/" + tc.collection + "/records"

			// 1. Create with client id X as user A -> 200 OK.
			var createRec *httptest.ResponseRecorder
			if tc.multipart {
				createRec = f.doMultipart(http.MethodPost, url, f.tokenA, tc.makeFields(f.actorA.Id), "", "", nil)
			} else {
				createRec = f.doJSON(http.MethodPost, url, f.tokenA, nil, tc.makeJSON(f.actorA.Id))
			}
			if createRec.Code != http.StatusOK {
				t.Fatalf("first create as user A = %d: %s", createRec.Code, createRec.Body.String())
			}
			createdBody := decodeBodyMap(t, createRec)
			if createdBody["id"] != tc.clientID {
				t.Fatalf("created id = %v, want %q", createdBody["id"], tc.clientID)
			}

			// 2. Repeat with id X as user A -> 409 already_exists with details.id == X.
			var repeatARec *httptest.ResponseRecorder
			if tc.multipart {
				repeatARec = f.doMultipart(http.MethodPost, url, f.tokenA, tc.makeFields(f.actorA.Id), "", "", nil)
			} else {
				repeatARec = f.doJSON(http.MethodPost, url, f.tokenA, nil, tc.makeJSON(f.actorA.Id))
			}
			if repeatARec.Code != http.StatusConflict {
				t.Fatalf("repeat create as user A = %d, want 409 (body: %s)", repeatARec.Code, repeatARec.Body.String())
			}
			errA := decodeBodyMap(t, repeatARec)
			if errA["code"] != "already_exists" || errA["error"] != "already_exists" {
				t.Fatalf("repeat create as user A envelope = %+v, want code=already_exists", errA)
			}
			detailsA, _ := errA["details"].(map[string]any)
			if detailsA["id"] != tc.clientID {
				t.Fatalf("repeat create as user A details = %+v, want id=%q", detailsA, tc.clientID)
			}

			// 3. Repeat with id X as user B -> 409 id_taken (with no details leak).
			repeatBRec := f.doJSON(http.MethodPost, url, f.tokenB, nil, tc.makeJSON(f.actorB.Id))
			if repeatBRec.Code != http.StatusConflict {
				t.Fatalf("repeat create as user B = %d, want 409 (body: %s)", repeatBRec.Code, repeatBRec.Body.String())
			}
			errB := decodeBodyMap(t, repeatBRec)
			if errB["code"] != "id_taken" || errB["error"] != "id_taken" {
				t.Fatalf("repeat create as user B envelope = %+v, want code=id_taken", errB)
			}
			if _, hasDetails := errB["details"]; hasDetails {
				t.Fatalf("id_taken must not include details, got %+v", errB["details"])
			}

			// 4. Create without client id -> 200 OK with server-generated 15-char id.
			noIDPayload := tc.makeJSON(f.actorA.Id)
			delete(noIDPayload, "id")
			noIDRec := f.doJSON(http.MethodPost, url, f.tokenA, nil, noIDPayload)
			if noIDRec.Code != http.StatusOK {
				t.Fatalf("create without client id = %d: %s", noIDRec.Code, noIDRec.Body.String())
			}
			autoID, _ := decodeBodyMap(t, noIDRec)["id"].(string)
			if len(autoID) != 15 || autoID == tc.clientID {
				t.Fatalf("unexpected auto-generated id = %q", autoID)
			}
		})
	}

	t.Run("secondary actor belonging to same user still returns already_exists", func(t *testing.T) {
		actorsCol, err := f.app.FindCollectionByNameOrId("activitypub_actors")
		if err != nil {
			t.Fatal(err)
		}
		secondActor := core.NewRecord(actorsCol)
		secondActor.Set("user", f.userA.Id)
		secondActor.Set("username", "alice2")
		secondActor.Set("preferred_username", "alice2")
		secondActor.Set("is_local", true)
		secondActor.Set("iri", "https://trasee.skillfy.ro/api/v1/activitypub/user/alice2")
		if err := f.app.Save(secondActor); err != nil {
			t.Fatal(err)
		}

		const multiActorID = "trailmultiact01"
		rec1 := f.doJSON(http.MethodPost, "/api/collections/trails/records", f.tokenA, nil, map[string]any{
			"id":     multiActorID,
			"name":   "Second Actor Trail",
			"author": secondActor.Id,
		})
		if rec1.Code != http.StatusOK {
			t.Fatalf("create with second actor = %d: %s", rec1.Code, rec1.Body.String())
		}

		rec2 := f.doJSON(http.MethodPost, "/api/collections/trails/records", f.tokenA, nil, map[string]any{
			"id":     multiActorID,
			"name":   "Retry Trail",
			"author": f.actorA.Id,
		})
		if rec2.Code != http.StatusConflict {
			t.Fatalf("retry with primary actor = %d, want 409: %s", rec2.Code, rec2.Body.String())
		}
		body := decodeBodyMap(t, rec2)
		if body["code"] != "already_exists" {
			t.Fatalf("code = %v, want already_exists", body["code"])
		}
	})
}

func TestUpdatePreconditionGuard(t *testing.T) {
	f := newWriteProtocolFixture(t, true)

	createTrail := func(name string) *core.Record {
		t.Helper()
		trailsCol, err := f.app.FindCollectionByNameOrId("trails")
		if err != nil {
			t.Fatal(err)
		}
		rec := core.NewRecord(trailsCol)
		rec.Set("name", name)
		rec.Set("description", "Initial description")
		rec.Set("author", f.actorA.Id)
		rec.Set("internal_secret", "top-secret-never-leak")
		if err := f.app.Save(rec); err != nil {
			t.Fatal(err)
		}
		loaded, err := f.app.FindRecordById("trails", rec.Id)
		if err != nil {
			t.Fatal(err)
		}
		return loaded
	}

	t.Run("matching X-Expected-Updated succeeds", func(t *testing.T) {
		trail := createTrail("Original Name")
		expected := trail.GetDateTime("updated").String()

		rec := f.doJSON(
			http.MethodPatch,
			"/api/collections/trails/records/"+trail.Id,
			f.tokenA,
			map[string]string{"X-Expected-Updated": "  " + expected + "  "},
			map[string]any{"name": "Updated Name"},
		)
		if rec.Code != http.StatusOK {
			t.Fatalf("PATCH with matching X-Expected-Updated = %d: %s", rec.Code, rec.Body.String())
		}
		body := decodeBodyMap(t, rec)
		if body["name"] != "Updated Name" {
			t.Fatalf("updated name = %v, want Updated Name", body["name"])
		}
	})

	t.Run("stale X-Expected-Updated returns 409 conflict with server snapshot and no hidden fields", func(t *testing.T) {
		trail := createTrail("Server Current Name")
		stale := trail.GetDateTime("updated").Add(-5 * time.Second).String()

		rec := f.doJSON(
			http.MethodPatch,
			"/api/collections/trails/records/"+trail.Id,
			f.tokenA,
			map[string]string{"X-Expected-Updated": stale},
			map[string]any{"name": "Client Overwrite Attempt"},
		)
		if rec.Code != http.StatusConflict {
			t.Fatalf("PATCH with stale X-Expected-Updated = %d, want 409 (body: %s)", rec.Code, rec.Body.String())
		}
		body := decodeBodyMap(t, rec)
		if body["code"] != "conflict" || body["error"] != "conflict" {
			t.Fatalf("conflict envelope = %+v, want code=conflict", body)
		}
		details, _ := body["details"].(map[string]any)
		serverSnap, _ := details["server"].(map[string]any)
		if serverSnap["id"] != trail.Id || serverSnap["name"] != "Server Current Name" {
			t.Fatalf("details.server = %+v, want id=%q name=Server Current Name", serverSnap, trail.Id)
		}
		if _, leaked := serverSnap["internal_secret"]; leaked {
			t.Fatalf("hidden field internal_secret leaked in details.server: %+v", serverSnap)
		}

		// Ensure the database record was NOT modified.
		reloaded, err := f.app.FindRecordById("trails", trail.Id)
		if err != nil {
			t.Fatal(err)
		}
		if reloaded.GetString("name") != "Server Current Name" {
			t.Fatalf("record mutated despite 409 conflict: name=%q", reloaded.GetString("name"))
		}
	})

	t.Run("unparsable or zero X-Expected-Updated returns 400 bad_request", func(t *testing.T) {
		trail := createTrail("Unparsable Target")
		for _, badVal := range []string{"not-a-timestamp", "0001-01-01 00:00:00.000Z"} {
			rec := f.doJSON(
				http.MethodPatch,
				"/api/collections/trails/records/"+trail.Id,
				f.tokenA,
				map[string]string{"X-Expected-Updated": badVal},
				map[string]any{"name": "Blocked"},
			)
			if rec.Code != http.StatusBadRequest {
				t.Fatalf("PATCH with X-Expected-Updated=%q = %d, want 400 (body: %s)", badVal, rec.Code, rec.Body.String())
			}
			body := decodeBodyMap(t, rec)
			if body["code"] != "bad_request" || body["error"] != "bad_request" {
				t.Fatalf("bad_request envelope = %+v", body)
			}
		}
	})

	t.Run("If-Unmodified-Since fallback compares at second precision and rejects bad/stale values", func(t *testing.T) {
		trail := createTrail("HTTP Date Trail")
		// Set an explicit timestamp with non-zero milliseconds to prove second-precision comparison.
		ts := time.Date(2026, time.November, 19, 18, 30, 45, 678*int(time.Millisecond), time.UTC)
		if _, err := f.app.DB().NewQuery("UPDATE trails SET updated = {:u} WHERE id = {:id}").
			Bind(dbx.Params{"u": ts.Format(types.DefaultDateLayout), "id": trail.Id}).Execute(); err != nil {
			t.Fatal(err)
		}

		// Unparsable If-Unmodified-Since -> 400 bad_request.
		badRec := f.doJSON(
			http.MethodPatch,
			"/api/collections/trails/records/"+trail.Id,
			f.tokenA,
			map[string]string{"If-Unmodified-Since": "invalid-http-date"},
			map[string]any{"name": "Nope"},
		)
		if badRec.Code != http.StatusBadRequest {
			t.Fatalf("bad If-Unmodified-Since = %d, want 400: %s", badRec.Code, badRec.Body.String())
		}
		if decodeBodyMap(t, badRec)["code"] != "bad_request" {
			t.Fatalf("expected bad_request code, got %s", badRec.Body.String())
		}

		// Stale If-Unmodified-Since -> 409 conflict.
		staleHTTP := ts.Add(-2 * time.Second).UTC().Format(http.TimeFormat)
		staleRec := f.doJSON(
			http.MethodPatch,
			"/api/collections/trails/records/"+trail.Id,
			f.tokenA,
			map[string]string{"If-Unmodified-Since": staleHTTP},
			map[string]any{"name": "Stale Attempt"},
		)
		if staleRec.Code != http.StatusConflict {
			t.Fatalf("stale If-Unmodified-Since = %d, want 409: %s", staleRec.Code, staleRec.Body.String())
		}
		staleBody := decodeBodyMap(t, staleRec)
		if staleBody["code"] != "conflict" {
			t.Fatalf("stale If-Unmodified-Since code = %v, want conflict", staleBody["code"])
		}

		// Matching If-Unmodified-Since (same second despite .678Z ms in DB) -> 200 OK.
		matchHTTP := ts.UTC().Format(http.TimeFormat)
		okRec := f.doJSON(
			http.MethodPatch,
			"/api/collections/trails/records/"+trail.Id,
			f.tokenA,
			map[string]string{"If-Unmodified-Since": matchHTTP},
			map[string]any{"name": "HTTP Date Updated"},
		)
		if okRec.Code != http.StatusOK {
			t.Fatalf("matching If-Unmodified-Since = %d, want 200: %s", okRec.Code, okRec.Body.String())
		}
	})

	t.Run("no precondition header leaves update behaviour unchanged across all guarded collections", func(t *testing.T) {
		trail := createTrail("No Header Trail")

		wpCol, _ := f.app.FindCollectionByNameOrId("waypoints")
		wp := core.NewRecord(wpCol)
		wp.Set("name", "WP1")
		wp.Set("trail", trail.Id)
		wp.Set("author", f.actorA.Id)
		if err := f.app.Save(wp); err != nil {
			t.Fatal(err)
		}

		slCol, _ := f.app.FindCollectionByNameOrId("summit_logs")
		sl := core.NewRecord(slCol)
		sl.Set("text", "Log1")
		sl.Set("trail", trail.Id)
		sl.Set("author", f.actorA.Id)
		if err := f.app.Save(sl); err != nil {
			t.Fatal(err)
		}

		listCol, _ := f.app.FindCollectionByNameOrId("lists")
		lst := core.NewRecord(listCol)
		lst.Set("name", "List1")
		lst.Set("author", f.actorA.Id)
		if err := f.app.Save(lst); err != nil {
			t.Fatal(err)
		}

		for _, item := range []struct {
			col     string
			rec     *core.Record
			payload map[string]any
		}{
			{"trails", trail, map[string]any{"name": "Trail Renamed"}},
			{"waypoints", wp, map[string]any{"name": "WP Renamed"}},
			{"summit_logs", sl, map[string]any{"text": "Log Edited"}},
			{"lists", lst, map[string]any{"name": "List Renamed"}},
		} {
			noHdrRec := f.doJSON(http.MethodPatch, "/api/collections/"+item.col+"/records/"+item.rec.Id, f.tokenA, nil, item.payload)
			if noHdrRec.Code != http.StatusOK {
				t.Fatalf("%s update without header = %d: %s", item.col, noHdrRec.Code, noHdrRec.Body.String())
			}

			// Verify stale header fails on all 4 collections too.
			staleRec := f.doJSON(
				http.MethodPatch,
				"/api/collections/"+item.col+"/records/"+item.rec.Id,
				f.tokenA,
				map[string]string{"X-Expected-Updated": "2020-01-01 00:00:00.000Z"},
				item.payload,
			)
			if staleRec.Code != http.StatusConflict {
				t.Fatalf("%s update with stale header = %d, want 409: %s", item.col, staleRec.Code, staleRec.Body.String())
			}
		}
	})
}

func TestConsentWriteGuard(t *testing.T) {
	f := newWriteProtocolFixture(t, true)

	now := time.Date(2026, time.November, 19, 21, 0, 0, 0, time.UTC)
	prevNow := consentNow
	consentNow = func() time.Time { return now }
	t.Cleanup(func() {
		consentNow = prevNow
		resetConsentCacheForTests()
	})

	// User A accepts "privacy" only -> still missing "terms".
	consentsCol, err := f.app.FindCollectionByNameOrId("consents")
	if err != nil {
		t.Fatal(err)
	}
	privacyConsent := core.NewRecord(consentsCol)
	privacyConsent.Set("user", f.userA.Id)
	privacyConsent.Set("document", "privacy")
	privacyConsent.Set("version", "1.0")
	if err := f.app.Save(privacyConsent); err != nil {
		t.Fatal(err)
	}

	// 1. Flag off -> create, update, and delete all succeed despite missing "terms".
	t.Setenv("CONSENT_ENFORCE_WRITES", "false")
	createOff := f.doJSON(http.MethodPost, "/api/collections/trails/records", f.tokenA, nil, map[string]any{
		"name":   "Flag Off Trail",
		"author": f.actorA.Id,
	})
	if createOff.Code != http.StatusOK {
		t.Fatalf("flag off create = %d: %s", createOff.Code, createOff.Body.String())
	}
	trailID := decodeBodyMap(t, createOff)["id"].(string)

	updateOff := f.doJSON(http.MethodPatch, "/api/collections/trails/records/"+trailID, f.tokenA, nil, map[string]any{
		"name": "Flag Off Updated",
	})
	if updateOff.Code != http.StatusOK {
		t.Fatalf("flag off update = %d: %s", updateOff.Code, updateOff.Body.String())
	}

	// 2. Flag on + missing "terms" -> 403 consent_required with details.missing == ["terms"]
	// on create, update, and delete.
	t.Setenv("CONSENT_ENFORCE_WRITES", "true")
	for _, op := range []struct {
		name   string
		method string
		path   string
		body   any
	}{
		{"create", http.MethodPost, "/api/collections/trails/records", map[string]any{"name": "Blocked", "author": f.actorA.Id}},
		{"update", http.MethodPatch, "/api/collections/trails/records/" + trailID, map[string]any{"name": "Blocked"}},
		{"delete", http.MethodDelete, "/api/collections/trails/records/" + trailID, nil},
	} {
		rec := f.doJSON(op.method, op.path, f.tokenA, nil, op.body)
		if rec.Code != http.StatusForbidden {
			t.Fatalf("flag on %s = %d, want 403 (body: %s)", op.name, rec.Code, rec.Body.String())
		}
		body := decodeBodyMap(t, rec)
		if body["code"] != "consent_required" || body["error"] != "consent_required" {
			t.Fatalf("flag on %s envelope = %+v, want code=consent_required", op.name, body)
		}
		details, _ := body["details"].(map[string]any)
		rawMissing, _ := details["missing"].([]any)
		gotMissing := make([]string, len(rawMissing))
		for i, v := range rawMissing {
			gotMissing[i], _ = v.(string)
		}
		if !slices.Equal(gotMissing, []string{"terms"}) {
			t.Fatalf("flag on %s details.missing = %v, want [terms]", op.name, gotMissing)
		}
	}

	// 3. Exempt collections (consents, emergency_contacts, settings, device_sessions, users)
	// are NEVER blocked even while userB is missing both privacy and terms!
	for _, exemptCol := range []string{"emergency_contacts", "settings", "device_sessions"} {
		rec := f.doJSON(http.MethodPost, "/api/collections/"+exemptCol+"/records", f.tokenB, nil, map[string]any{
			"user":  f.userB.Id,
			"label": "allowed",
		})
		if rec.Code != http.StatusOK {
			t.Fatalf("exempt collection %s create = %d, want 200: %s", exemptCol, rec.Code, rec.Body.String())
		}
	}
	userPatch := f.doJSON(http.MethodPatch, "/api/collections/users/records/"+f.userB.Id, f.tokenB, nil, map[string]any{
		"username": "bob_updated",
	})
	if userPatch.Code != http.StatusOK {
		t.Fatalf("exempt users update = %d, want 200: %s", userPatch.Code, userPatch.Body.String())
	}

	// 4. Direct consents create is NEVER blocked, AND triggers OnRecordAfterCreateSuccess("consents")
	// which immediately invalidates userA's cached missing consents!
	consentRec := f.doJSON(http.MethodPost, "/api/collections/consents/records", f.tokenA, nil, map[string]any{
		"user":     f.userA.Id,
		"document": "terms",
		"version":  "1.0",
	})
	if consentRec.Code != http.StatusOK {
		t.Fatalf("consents create = %d, want 200 (never blocked): %s", consentRec.Code, consentRec.Body.String())
	}

	// Without advancing the clock, userA's cache was invalidated -> write now succeeds with 200!
	afterConsent := f.doJSON(http.MethodPost, "/api/collections/trails/records", f.tokenA, nil, map[string]any{
		"name":   "Allowed After Consent",
		"author": f.actorA.Id,
	})
	if afterConsent.Code != http.StatusOK {
		t.Fatalf("create after posting consent = %d, want 200: %s", afterConsent.Code, afterConsent.Body.String())
	}

	// 5. Verify 60s cache TTL using userB: first write populates cache with missing=[privacy, terms];
	// raw SQL insert bypasses hook so cache still blocks at +30s, then expires at +61s.
	blockedB := f.doJSON(http.MethodPost, "/api/collections/trails/records", f.tokenB, nil, map[string]any{
		"name":   "Blocked B",
		"author": f.actorB.Id,
	})
	if blockedB.Code != http.StatusForbidden {
		t.Fatalf("userB initial write = %d, want 403", blockedB.Code)
	}
	for _, doc := range []string{"privacy", "terms"} {
		if _, err := f.app.DB().NewQuery(
			"INSERT INTO consents (id, user, document, version, accepted_at) VALUES ({:id}, {:u}, {:d}, '1.0', '2026-11-19 21:00:00.000Z')",
		).Bind(dbx.Params{"id": "rawconsent" + doc[:4] + "1", "u": f.userB.Id, "d": doc}).Execute(); err != nil {
			t.Fatal(err)
		}
	}

	now = now.Add(30 * time.Second)
	stillCachedB := f.doJSON(http.MethodPost, "/api/collections/trails/records", f.tokenB, nil, map[string]any{
		"name":   "Still Cached B",
		"author": f.actorB.Id,
	})
	if stillCachedB.Code != http.StatusForbidden {
		t.Fatalf("userB write within 60s cache TTL = %d, want 403 from cache", stillCachedB.Code)
	}

	now = now.Add(31 * time.Second) // +61s total
	expiredCacheB := f.doJSON(http.MethodPost, "/api/collections/trails/records", f.tokenB, nil, map[string]any{
		"name":   "Expired Cache B",
		"author": f.actorB.Id,
	})
	if expiredCacheB.Code != http.StatusOK {
		t.Fatalf("userB write after 60s cache TTL = %d, want 200: %s", expiredCacheB.Code, expiredCacheB.Body.String())
	}

	// 6. Verify exempt request paths, nil auth, and non-users auth skip the guard.
	userC, _, _ := f.createUserAndActor("carol")
	commentsCol, _ := f.app.FindCollectionByNameOrId("comments")
	commentRec := core.NewRecord(commentsCol)

	for _, exemptPath := range []string{
		"/live/heartbeat",
		"/api/v1/live/reports",
		"/account/consents",
		"/account/delete",
		"/account/export",
		"/legal/privacy",
		"/auth/device-session",
	} {
		req := httptest.NewRequest(http.MethodPost, exemptPath, strings.NewReader(`{}`))
		resp := httptest.NewRecorder()
		re := &core.RequestEvent{
			App:  f.app,
			Auth: userC,
		}
		re.Request = req
		re.Response = resp
		ev := new(core.RecordRequestEvent)
		ev.RequestEvent = re
		ev.Collection = commentsCol
		ev.Record = commentRec
		reached := false
		h := &hook.Hook[*core.RecordRequestEvent]{}
		h.BindFunc(ConsentWriteGuard())
		if err := h.Trigger(ev, func(*core.RecordRequestEvent) error {
			reached = true
			return nil
		}); err != nil || !reached {
			t.Fatalf("exempt path %s blocked: reached=%v err=%v code=%d", exemptPath, reached, err, resp.Code)
		}
	}

	// Nil auth and superuser auth skip ConsentWriteGuard even on non-exempt paths/collections.
	superCol, err := f.app.FindCollectionByNameOrId(core.CollectionNameSuperusers)
	if err != nil {
		t.Fatal(err)
	}
	superuser := core.NewRecord(superCol)
	superuser.Id = "superuser000001"
	for _, authRec := range []*core.Record{nil, superuser} {
		req := httptest.NewRequest(http.MethodPost, "/api/collections/comments/records", strings.NewReader(`{}`))
		resp := httptest.NewRecorder()
		re := &core.RequestEvent{App: f.app, Auth: authRec}
		re.Request = req
		re.Response = resp
		ev := new(core.RecordRequestEvent)
		ev.RequestEvent = re
		ev.Collection = commentsCol
		ev.Record = commentRec
		reached := false
		h := &hook.Hook[*core.RecordRequestEvent]{}
		h.BindFunc(ConsentWriteGuard())
		if err := h.Trigger(ev, func(*core.RecordRequestEvent) error {
			reached = true
			return nil
		}); err != nil || !reached {
			t.Fatalf("auth=%v should skip ConsentWriteGuard: reached=%v err=%v", authRec, reached, err)
		}
	}
}
