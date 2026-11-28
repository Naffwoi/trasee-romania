package routes

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"

	"pocketbase/services/env"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
)

type startPhotosTestFixture struct {
	t      *testing.T
	app    *core.BaseApp
	mux    http.Handler
	users  map[string]*core.Record
	tokens map[string]string
	actor  *core.Record
}

func newStartPhotosTestFixture(t *testing.T) *startPhotosTestFixture {
	t.Helper()
	t.Setenv("MAPILLARY_TOKEN", "")
	t.Setenv("MAPILLARY_ACCESS_TOKEN", "")
	t.Setenv("MAPILLARY_CLIENT_TOKEN", "")
	prevStreetSvc := startPhotoStreetPreviewService
	startPhotoStreetPreviewService = env.NewStreetPreviewService(nil, "", "", "")
	t.Cleanup(func() {
		startPhotoStreetPreviewService = prevStreetSvc
	})

	app := newRemoteRealSchemaApp(t)
	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	se := &core.ServeEvent{App: app, Router: pbRouter}
	RegisterTrailStartPhotoRoutes(se)
	RegisterPublicFilesAndRegionsRoutes(se)
	mux, err := pbRouter.BuildMux()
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

	f := &startPhotosTestFixture{
		t:      t,
		app:    app,
		mux:    mux,
		users:  map[string]*core.Record{},
		tokens: map[string]string{},
	}

	for _, name := range []string{"alice", "bob", "carol", "dave", "eve"} {
		u := core.NewRecord(usersCol)
		u.Set("username", name)
		u.Set("name", "Hiker "+name)
		u.Set("email", name+"@example.com")
		u.Set("password", "StrongPass123!")
		if err := app.Save(u); err != nil {
			t.Fatal(err)
		}
		tok, err := u.NewAuthToken()
		if err != nil {
			t.Fatal(err)
		}
		f.users[name] = u
		f.tokens[name] = tok
	}

	actor := core.NewRecord(actorsCol)
	actor.Set("user", f.users["alice"].Id)
	actor.Set("username", "alice")
	actor.Set("preferred_username", "alice")
	actor.Set("iri", "https://trasee.skillfy.ro/api/v1/activitypub/user/alice")
	actor.Set("is_local", true)
	if err := app.SaveNoValidate(actor); err != nil {
		t.Fatal(err)
	}
	f.actor = actor

	return f
}

func (f *startPhotosTestFixture) createTrail(name string, mapillaryStart map[string]any) *core.Record {
	f.t.Helper()
	trailsCol, err := f.app.FindCollectionByNameOrId("trails")
	if err != nil {
		f.t.Fatal(err)
	}
	rec := core.NewRecord(trailsCol)
	rec.Set("name", name)
	rec.Set("author", f.actor.Id)
	rec.Set("public", true)
	if mapillaryStart != nil {
		rec.Set("mapillary_start", mapillaryStart)
	}
	if err := f.app.SaveNoValidate(rec); err != nil {
		f.t.Fatal(err)
	}
	return rec
}

func (f *startPhotosTestFixture) uploadPhoto(userKey, path, filename, contentType string, raw []byte) *httptest.ResponseRecorder {
	f.t.Helper()
	req := buildMultipartReportRequest(f.t, path, nil, filename, contentType, raw)
	if userKey != "" {
		req.Header.Set("Authorization", "Bearer "+f.tokens[userKey])
	}
	rec := httptest.NewRecorder()
	f.mux.ServeHTTP(rec, req)
	return rec
}

func TestTrailStartPhotosUploadStripsExifAndAuthRequired(t *testing.T) {
	f := newStartPhotosTestFixture(t)
	trail := f.createTrail("Piatra Craiului Start", nil)

	// Build JPEG with EXIF GPS + phone model marker.
	dirtyJpeg := injectFakeApp1ExifAndComment(t, makeSampleJpeg(t, 400, 300))
	if !bytes.Contains(dirtyJpeg, []byte("SECRET_GPS")) {
		t.Fatal("precondition failed: dirty JPEG missing EXIF")
	}

	// Unauthenticated POST rejected (401).
	anonResp := f.uploadPhoto("", "/api/v1/trails/"+trail.Id+"/start-photos", "start.jpg", "image/jpeg", dirtyJpeg)
	if anonResp.Code != http.StatusUnauthorized {
		t.Fatalf("anon upload = %d, want 401 (%s)", anonResp.Code, anonResp.Body.String())
	}

	// Non-image upload rejected (400).
	badResp := f.uploadPhoto("alice", "/api/v1/trails/"+trail.Id+"/start-photos", "bad.pdf", "application/pdf", []byte("%PDF-1.7 fake"))
	if badResp.Code != http.StatusBadRequest {
		t.Fatalf("non-image upload = %d, want 400 (%s)", badResp.Code, badResp.Body.String())
	}

	// Missing trail -> 404.
	missingResp := f.uploadPhoto("alice", "/api/v1/trails/nonexistent123/start-photos", "start.jpg", "image/jpeg", dirtyJpeg)
	if missingResp.Code != http.StatusNotFound {
		t.Fatalf("missing trail upload = %d, want 404 (%s)", missingResp.Code, missingResp.Body.String())
	}

	// Authenticated upload succeeds and strips EXIF/GPS/comment bytes on disk.
	okResp := f.uploadPhoto("alice", "/api/v1/trails/"+trail.Id+"/start-photos", "start.jpg", "image/jpeg", dirtyJpeg)
	if okResp.Code != http.StatusCreated && okResp.Code != http.StatusOK {
		t.Fatalf("alice upload = %d, want 200/201 (%s)", okResp.Code, okResp.Body.String())
	}

	var uploadOut struct {
		Photo TrailStartPhotoDto `json:"photo"`
	}
	if err := json.Unmarshal(okResp.Body.Bytes(), &uploadOut); err != nil {
		t.Fatalf("decode upload response: %v (%s)", err, okResp.Body.String())
	}
	if uploadOut.Photo.ID == "" || uploadOut.Photo.Trail != trail.Id || uploadOut.Photo.Author != f.users["alice"].Id {
		t.Fatalf("unexpected upload photo dto: %+v", uploadOut.Photo)
	}
	if uploadOut.Photo.Status != "visible" || uploadOut.Photo.PhotoURL == "" || uploadOut.Photo.ThumbURL == "" {
		t.Fatalf("missing photo urls or status: %+v", uploadOut.Photo)
	}

	dbRec, err := f.app.FindRecordById("trail_start_photos", uploadOut.Photo.ID)
	if err != nil {
		t.Fatalf("find saved start photo record: %v", err)
	}
	storedPath := filepath.Join(f.app.DataDir(), "storage", dbRec.Collection().Id, dbRec.Id, dbRec.GetString("photo"))
	storedBytes, err := os.ReadFile(storedPath)
	if err != nil {
		t.Fatalf("read stored file %s: %v", storedPath, err)
	}
	if bytes.Contains(storedBytes, []byte("Exif")) || bytes.Contains(storedBytes, []byte("SECRET_GPS")) || bytes.Contains(storedBytes, []byte("private camera")) {
		t.Fatal("stored start photo leaked EXIF/GPS/comment metadata!")
	}
}

func TestTrailStartPhotosPerHikerCap3CapOrderingAndMapillaryNeedsPhoto(t *testing.T) {
	f := newStartPhotosTestFixture(t)
	trailEmpty := f.createTrail("Empty Trail", nil)
	trailWithMly := f.createTrail("Mapillary Trail", map[string]any{
		"image_id":         "mly-111",
		"lat":              45.4,
		"lon":              25.5,
		"creator_username": "mly_user",
	})

	// 1. Empty trail without Mapillary -> needs_photo=true, can_contribute=true.
	getEmptyReq := httptest.NewRequest(http.MethodGet, "/api/v1/trails/"+trailEmpty.Id+"/start-photos", nil)
	getEmptyRec := httptest.NewRecorder()
	f.mux.ServeHTTP(getEmptyRec, getEmptyReq)
	if getEmptyRec.Code != http.StatusOK {
		t.Fatalf("GET empty = %d: %s", getEmptyRec.Code, getEmptyRec.Body.String())
	}
	var emptyBody struct {
		Photos         []TrailStartPhotoDto `json:"photos"`
		VisibleCount   int                  `json:"visible_count"`
		NeedsPhoto     bool                 `json:"needs_photo"`
		CanContribute  bool                 `json:"can_contribute"`
		MapillaryStart map[string]any       `json:"mapillary_start"`
	}
	if err := json.Unmarshal(getEmptyRec.Body.Bytes(), &emptyBody); err != nil {
		t.Fatal(err)
	}
	if emptyBody.VisibleCount != 0 || !emptyBody.NeedsPhoto || !emptyBody.CanContribute || emptyBody.MapillaryStart != nil {
		t.Fatalf("unexpected empty GET body: %+v", emptyBody)
	}

	// 2. Trail with Mapillary -> needs_photo=false, mapillary_start unmarshaled.
	getMlyReq := httptest.NewRequest(http.MethodGet, "/trails/"+trailWithMly.Id+"/start-photos", nil)
	getMlyRec := httptest.NewRecorder()
	f.mux.ServeHTTP(getMlyRec, getMlyReq)
	if getMlyRec.Code != http.StatusOK {
		t.Fatalf("GET mapillary = %d: %s", getMlyRec.Code, getMlyRec.Body.String())
	}
	var mlyBody struct {
		VisibleCount   int            `json:"visible_count"`
		NeedsPhoto     bool           `json:"needs_photo"`
		CanContribute  bool           `json:"can_contribute"`
		MapillaryStart map[string]any `json:"mapillary_start"`
	}
	if err := json.Unmarshal(getMlyRec.Body.Bytes(), &mlyBody); err != nil {
		t.Fatal(err)
	}
	if mlyBody.NeedsPhoto || !mlyBody.CanContribute || mlyBody.MapillaryStart["image_id"] != "mly-111" {
		t.Fatalf("unexpected mapillary GET body: %+v", mlyBody)
	}

	// 3. Upload 1st photo by alice -> duplicate upload by alice returns 409 already_uploaded.
	cleanJpg := makeSampleJpeg(t, 200, 200)
	if r := f.uploadPhoto("alice", "/trails/"+trailEmpty.Id+"/start-photos", "a.jpg", "image/jpeg", cleanJpg); r.Code != http.StatusCreated && r.Code != http.StatusOK {
		t.Fatalf("alice upload #1 = %d: %s", r.Code, r.Body.String())
	}
	dupResp := f.uploadPhoto("alice", "/api/v1/trails/"+trailEmpty.Id+"/start-photos", "a2.jpg", "image/jpeg", cleanJpg)
	if dupResp.Code != http.StatusConflict {
		t.Fatalf("alice duplicate upload = %d, want 409 (%s)", dupResp.Code, dupResp.Body.String())
	}
	var dupErr map[string]any
	_ = json.Unmarshal(dupResp.Body.Bytes(), &dupErr)
	if dupErr["code"] != "already_uploaded" {
		t.Fatalf("duplicate code = %v, want already_uploaded (%s)", dupErr, dupResp.Body.String())
	}

	// Sleep slightly between uploads so created timestamps are strictly ordered, and also test rowid order.
	time.Sleep(5 * time.Millisecond)
	if r := f.uploadPhoto("bob", "/api/v1/trails/"+trailEmpty.Id+"/start-photos", "b.jpg", "image/jpeg", cleanJpg); r.Code != http.StatusCreated && r.Code != http.StatusOK {
		t.Fatalf("bob upload = %d: %s", r.Code, r.Body.String())
	}
	time.Sleep(5 * time.Millisecond)
	if r := f.uploadPhoto("carol", "/api/v1/trails/"+trailEmpty.Id+"/start-photos", "c.jpg", "image/jpeg", cleanJpg); r.Code != http.StatusCreated && r.Code != http.StatusOK {
		t.Fatalf("carol upload = %d: %s", r.Code, r.Body.String())
	}

	// 4. 4th hiker (dave) blocked by 3-visible cap -> 409 start_photos_full.
	fullResp := f.uploadPhoto("dave", "/api/v1/trails/"+trailEmpty.Id+"/start-photos", "d.jpg", "image/jpeg", cleanJpg)
	if fullResp.Code != http.StatusConflict {
		t.Fatalf("4th upload = %d, want 409 (%s)", fullResp.Code, fullResp.Body.String())
	}
	var fullErr map[string]any
	_ = json.Unmarshal(fullResp.Body.Bytes(), &fullErr)
	if fullErr["code"] != "start_photos_full" {
		t.Fatalf("full code = %v, want start_photos_full (%s)", fullErr, fullResp.Body.String())
	}

	// 5. GET returns newest first (carol, bob, alice), visible_count=3, needs_photo=false, can_contribute=false.
	getReq := httptest.NewRequest(http.MethodGet, "/api/v1/trails/"+trailEmpty.Id+"/start-photos", nil)
	getRec := httptest.NewRecorder()
	f.mux.ServeHTTP(getRec, getReq)
	if getRec.Code != http.StatusOK {
		t.Fatalf("GET full = %d: %s", getRec.Code, getRec.Body.String())
	}
	if err := json.Unmarshal(getRec.Body.Bytes(), &emptyBody); err != nil {
		t.Fatal(err)
	}
	if emptyBody.VisibleCount != 3 || emptyBody.NeedsPhoto || emptyBody.CanContribute {
		t.Fatalf("unexpected counts/flags on full trail: %+v", emptyBody)
	}
	if len(emptyBody.Photos) != 3 ||
		emptyBody.Photos[0].Author != f.users["carol"].Id ||
		emptyBody.Photos[1].Author != f.users["bob"].Id ||
		emptyBody.Photos[2].Author != f.users["alice"].Id {
		t.Fatalf("expected newest-first [carol, bob, alice], got %+v", emptyBody.Photos)
	}
}

func TestTrailStartPhotosReportAutoHideAndIdempotency(t *testing.T) {
	f := newStartPhotosTestFixture(t)
	trail := f.createTrail("Moderation Trail", nil)

	// Upload photo as alice.
	upResp := f.uploadPhoto("alice", "/api/v1/trails/"+trail.Id+"/start-photos", "a.jpg", "image/jpeg", makeSampleJpeg(t, 100, 100))
	if upResp.Code != http.StatusCreated && upResp.Code != http.StatusOK {
		t.Fatalf("upload = %d: %s", upResp.Code, upResp.Body.String())
	}
	var upOut struct {
		Photo TrailStartPhotoDto `json:"photo"`
	}
	_ = json.Unmarshal(upResp.Body.Bytes(), &upOut)
	photoID := upOut.Photo.ID

	sendReport := func(userKey, path, bodyJSON string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodPost, path, bytes.NewBufferString(bodyJSON))
		req.Header.Set("Content-Type", "application/json")
		if userKey != "" {
			req.Header.Set("Authorization", "Bearer "+f.tokens[userKey])
		}
		rec := httptest.NewRecorder()
		f.mux.ServeHTTP(rec, req)
		return rec
	}

	// Unauthenticated report rejected (401).
	if r := sendReport("", "/api/v1/trail-start-photos/"+photoID+"/report", `{"reason":"blurry"}`); r.Code != http.StatusUnauthorized {
		t.Fatalf("anon report = %d, want 401", r.Code)
	}

	// Non-existent photo -> 404.
	if r := sendReport("bob", "/api/v1/trail-start-photos/missing123/report", `{"reason":"spam"}`); r.Code != http.StatusNotFound {
		t.Fatalf("missing photo report = %d, want 404", r.Code)
	}

	// 1st distinct report by bob -> report_count=1, still visible.
	r1 := sendReport("bob", "/api/v1/trail-start-photos/"+photoID+"/report", `{"reason":"wrong location"}`)
	if r1.Code != http.StatusCreated && r1.Code != http.StatusOK {
		t.Fatalf("bob report = %d: %s", r1.Code, r1.Body.String())
	}
	var rep1 struct {
		AlreadyReported bool   `json:"already_reported"`
		ReportCount     int    `json:"report_count"`
		Status          string `json:"status"`
		Hidden          bool   `json:"hidden"`
	}
	_ = json.Unmarshal(r1.Body.Bytes(), &rep1)
	if rep1.AlreadyReported || rep1.ReportCount != 1 || rep1.Status != "visible" || rep1.Hidden {
		t.Fatalf("unexpected 1st report response: %+v", rep1)
	}

	// Duplicate report by bob -> 200 already_reported idempotent, report_count remains 1, still visible!
	rDup := sendReport("bob", "/trail-start-photos/"+photoID+"/report", `{"reason":"wrong location"}`)
	if rDup.Code != http.StatusOK {
		t.Fatalf("duplicate report = %d, want 200 (%s)", rDup.Code, rDup.Body.String())
	}
	var repDup struct {
		AlreadyReported bool   `json:"already_reported"`
		ReportCount     int    `json:"report_count"`
		Status          string `json:"status"`
		Hidden          bool   `json:"hidden"`
	}
	_ = json.Unmarshal(rDup.Body.Bytes(), &repDup)
	if !repDup.AlreadyReported || repDup.ReportCount != 1 || repDup.Status != "visible" || repDup.Hidden {
		t.Fatalf("unexpected duplicate report response: %+v", repDup)
	}

	// 2nd distinct report by carol -> report_count=2, auto-hidden (status="hidden")!
	r2 := sendReport("carol", "/api/v1/trail-start-photos/"+photoID+"/report", `{"reason":"inappropriate"}`)
	if r2.Code != http.StatusCreated && r2.Code != http.StatusOK {
		t.Fatalf("carol report = %d: %s", r2.Code, r2.Body.String())
	}
	var rep2 struct {
		AlreadyReported bool   `json:"already_reported"`
		ReportCount     int    `json:"report_count"`
		Status          string `json:"status"`
		Hidden          bool   `json:"hidden"`
	}
	_ = json.Unmarshal(r2.Body.Bytes(), &rep2)
	if rep2.AlreadyReported || rep2.ReportCount != 2 || rep2.Status != "hidden" || !rep2.Hidden {
		t.Fatalf("expected auto-hide on 2nd report, got: %+v", rep2)
	}

	// GET now excludes the hidden photo and allows new contributors (can_contribute=true, visible_count=0).
	getReq := httptest.NewRequest(http.MethodGet, "/api/v1/trails/"+trail.Id+"/start-photos", nil)
	getRec := httptest.NewRecorder()
	f.mux.ServeHTTP(getRec, getReq)
	var getOut struct {
		Photos        []TrailStartPhotoDto `json:"photos"`
		VisibleCount  int                  `json:"visible_count"`
		NeedsPhoto    bool                 `json:"needs_photo"`
		CanContribute bool                 `json:"can_contribute"`
	}
	_ = json.Unmarshal(getRec.Body.Bytes(), &getOut)
	if getOut.VisibleCount != 0 || len(getOut.Photos) != 0 || !getOut.NeedsPhoto || !getOut.CanContribute {
		t.Fatalf("expected hidden photo excluded from GET, got: %+v", getOut)
	}
}

func TestTrailStartPhotosResolvesMapillaryPhotoAndFallsBackCleanly(t *testing.T) {
	f := newStartPhotosTestFixture(t)

	graphCalls := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		graphCalls++
		switch r.URL.Path {
		case "/987654321":
			if r.Header.Get("Authorization") != "OAuth MLY|start-photo-test" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"id":             "987654321",
				"thumb_1024_url": "https://scontent.mapillary.com/start_987654321.jpg",
				"compass_angle":  142.5,
				"captured_at":    1752278400000,
				"is_pano":        true,
				"creator":        map[string]any{"username": "trail_mapper"},
			})
		case "/500500500":
			w.WriteHeader(http.StatusBadGateway)
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	prevSvc := startPhotoStreetPreviewService
	startPhotoStreetPreviewService = env.NewStreetPreviewService(srv.Client(), "", srv.URL+"/images", "MLY|start-photo-test")
	t.Cleanup(func() {
		startPhotoStreetPreviewService = prevSvc
	})

	createTrailAt := func(name string, lat, lon float64, mly map[string]any) *core.Record {
		rec := f.createTrail(name, mly)
		rec.Set("lat", lat)
		rec.Set("lon", lon)
		if err := f.app.SaveNoValidate(rec); err != nil {
			t.Fatal(err)
		}
		return rec
	}

	trailOK := createTrailAt("Resolved Mapillary Trail", 45.4000, 25.5000, map[string]any{
		"image_id":         "987654321",
		"lat":              45.4001,
		"lon":              25.5001,
		"captured_at":      "2025-07-12",
		"is_pano":          true,
		"creator_username": "trail_mapper",
	})
	trailUpstreamErr := createTrailAt("Upstream Error Trail", 45.4000, 25.5000, map[string]any{
		"image_id": "500500500",
		"lat":      45.4002,
		"lon":      25.5002,
	})
	trailEmpty := createTrailAt("No Mapillary Trail", 45.4000, 25.5000, nil)

	type listResp struct {
		Photos         []TrailStartPhotoDto `json:"photos"`
		VisibleCount   int                  `json:"visible_count"`
		NeedsPhoto     bool                 `json:"needs_photo"`
		CanContribute  bool                 `json:"can_contribute"`
		MapillaryStart map[string]any       `json:"mapillary_start"`
		MapillaryPhoto *env.StreetPhotoDto  `json:"mapillary_photo"`
	}

	getList := func(trailID string) listResp {
		t.Helper()
		req := httptest.NewRequest(http.MethodGet, "/api/v1/trails/"+trailID+"/start-photos", nil)
		rec := httptest.NewRecorder()
		f.mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("GET start-photos (%s) = %d: %s", trailID, rec.Code, rec.Body.String())
		}
		var out listResp
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
			t.Fatalf("decode start-photos (%s): %v (%s)", trailID, err, rec.Body.String())
		}
		return out
	}

	// 1. Successful Graph API resolution populates mapillary_photo alongside all existing keys.
	okOut := getList(trailOK.Id)
	if okOut.VisibleCount != 0 || okOut.NeedsPhoto || !okOut.CanContribute || okOut.MapillaryStart["image_id"] != "987654321" {
		t.Fatalf("existing keys altered on resolved response: %+v", okOut)
	}
	if okOut.MapillaryPhoto == nil {
		t.Fatal("expected non-nil mapillary_photo when Mapillary lookup succeeds")
	}
	if okOut.MapillaryPhoto.ID != "mly-987654321" ||
		okOut.MapillaryPhoto.Provider != "mapillary" ||
		okOut.MapillaryPhoto.ThumbUrl != "https://scontent.mapillary.com/start_987654321.jpg" ||
		okOut.MapillaryPhoto.FullUrl != "https://scontent.mapillary.com/start_987654321.jpg" ||
		okOut.MapillaryPhoto.Heading != 142.5 ||
		okOut.MapillaryPhoto.Creator != "trail_mapper" ||
		okOut.MapillaryPhoto.CapturedAt != "2025-07-12" ||
		okOut.MapillaryPhoto.DistanceM <= 0 {
		t.Fatalf("unexpected resolved mapillary_photo: %+v", okOut.MapillaryPhoto)
	}

	// 2. Upstream Mapillary error falls back cleanly: 200 OK, mapillary_photo=nil, mapillary_start preserved.
	errOut := getList(trailUpstreamErr.Id)
	if errOut.MapillaryPhoto != nil || errOut.NeedsPhoto || errOut.MapillaryStart["image_id"] != "500500500" {
		t.Fatalf("expected clean fallback on upstream error, got: %+v", errOut)
	}

	// 3. Trail without mapillary_start returns mapillary_photo=nil without hitting Mapillary.
	callsBeforeEmpty := graphCalls
	emptyOut := getList(trailEmpty.Id)
	if emptyOut.MapillaryPhoto != nil || emptyOut.MapillaryStart != nil || !emptyOut.NeedsPhoto || graphCalls != callsBeforeEmpty {
		t.Fatalf("unexpected empty trail response (calls %d -> %d): %+v", callsBeforeEmpty, graphCalls, emptyOut)
	}

	// 4. Without Mapillary token: returns metadata DTO with empty ThumbUrl and no upstream call.
	startPhotoStreetPreviewService = env.NewStreetPreviewService(srv.Client(), "", srv.URL+"/images", "")
	callsBeforeNoTok := graphCalls
	noTokOut := getList(trailOK.Id)
	if graphCalls != callsBeforeNoTok || noTokOut.MapillaryPhoto == nil ||
		noTokOut.MapillaryPhoto.ID != "mly-987654321" ||
		noTokOut.MapillaryPhoto.Provider != "mapillary" ||
		noTokOut.MapillaryPhoto.ThumbUrl != "" {
		t.Fatalf("unexpected no-token response (calls %d -> %d): %+v", callsBeforeNoTok, graphCalls, noTokOut)
	}

	// 5. Nil service seam degrades cleanly without panicking.
	startPhotoStreetPreviewService = nil
	nilSvcOut := getList(trailOK.Id)
	if nilSvcOut.MapillaryPhoto != nil || nilSvcOut.MapillaryStart["image_id"] != "987654321" {
		t.Fatalf("unexpected nil-service response: %+v", nilSvcOut)
	}
}
