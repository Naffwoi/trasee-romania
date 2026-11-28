package routes

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/env"
)

func setupGooglePhotosRouteTest(t *testing.T, svc *env.GooglePlacesPhotosService) (*core.BaseApp, http.Handler, *core.Record) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)

	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatal(err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "gp-route-test")
	actor.Set("preferred_username", "gp-route-test")
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/actors/gp-route-test")
	actor.Set("inbox", "https://local.example/actors/gp-route-test/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatal(err)
	}

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	se := &core.ServeEvent{App: app, Router: pbRouter}
	RegisterTrailGooglePhotosRoutesWithService(se, svc)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatal(err)
	}
	return app, mux, actor
}

func TestTrailGooglePhotosRoutesUnconfiguredAndPrivateTrail(t *testing.T) {
	t.Setenv("GOOGLE_PLACES_API_KEY", "")
	svc := env.NewGooglePlacesPhotosService(nil, "http://127.0.0.1:1", "")
	app, mux, actor := setupGooglePhotosRouteTest(t, svc)

	trailsCol, _ := app.FindCollectionByNameOrId("trails")

	pubNoPlace := core.NewRecord(trailsCol)
	pubNoPlace.Set("name", "Trail Without Place ID")
	pubNoPlace.Set("author", actor.Id)
	pubNoPlace.Set("public", true)
	if err := app.Save(pubNoPlace); err != nil {
		t.Fatal(err)
	}

	pubWithPlace := core.NewRecord(trailsCol)
	pubWithPlace.Set("name", "Trail With Place ID")
	pubWithPlace.Set("author", actor.Id)
	pubWithPlace.Set("public", true)
	pubWithPlace.Set("google_place_id", "ChIJValidPlace123")
	if err := app.Save(pubWithPlace); err != nil {
		t.Fatal(err)
	}

	privTrail := core.NewRecord(trailsCol)
	privTrail.Set("name", "Private Trail")
	privTrail.Set("author", actor.Id)
	privTrail.Set("public", false)
	privTrail.Set("google_place_id", "ChIJValidPlace123")
	if err := app.Save(privTrail); err != nil {
		t.Fatal(err)
	}

	// Empty place ID -> 200 {"photos":[],"configured":false}
	for _, id := range []string{pubNoPlace.Id, pubWithPlace.Id} {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/trails/"+id+"/google-photos", nil)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("GET %s = %d: %s", req.URL.Path, rec.Code, rec.Body.String())
		}
		if cc := rec.Header().Get("Cache-Control"); cc != "no-store" {
			t.Fatalf("Cache-Control = %q, want no-store", cc)
		}
		var body env.GooglePlacePhotosPayload
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
			t.Fatal(err)
		}
		if body.Configured || body.Photos == nil || len(body.Photos) != 0 {
			t.Fatalf("expected unconfigured empty slice, got %+v", body)
		}
	}

	// Private trail -> 404
	privReq := httptest.NewRequest(http.MethodGet, "/api/v1/trails/"+privTrail.Id+"/google-photos", nil)
	privRec := httptest.NewRecorder()
	mux.ServeHTTP(privRec, privReq)
	if privRec.Code != http.StatusNotFound {
		t.Fatalf("private trail status = %d, want 404", privRec.Code)
	}
}

func TestTrailGooglePhotosRoutesListAndMediaRedirectAndSSRFGuard(t *testing.T) {
	const placeID = "ChIJPesteraVaduCrisului"
	const secretKey = "AIzaSecretRouteTestKey"

	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-Goog-Api-Key") != secretKey {
			w.WriteHeader(http.StatusForbidden)
			return
		}
		switch r.URL.Path {
		case "/places/" + placeID:
			_ = json.NewEncoder(w).Encode(map[string]any{
				"id":              placeID,
				"displayName":     map[string]any{"text": "Via Ferrata Casa Zmeului"},
				"rating":          4.9,
				"userRatingCount": 87,
				"googleMapsUri":   "https://maps.google.com/?cid=42",
				"photos": []map[string]any{{
					"name":     "places/" + placeID + "/photos/AZLasH1",
					"widthPx":  1200,
					"heightPx": 800,
					"authorAttributions": []map[string]any{{
						"displayName": "Ion Popescu",
						"uri":         "https://maps.google.com/maps/contrib/77",
					}},
				}},
			})
		case "/places/" + placeID + "/photos/AZLasH1/media":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"name":     "places/" + placeID + "/photos/AZLasH1/media",
				"photoUri": "https://lh3.googleusercontent.com/places/live-ephemeral-123",
			})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer upstream.Close()

	svc := env.NewGooglePlacesPhotosService(upstream.Client(), upstream.URL, secretKey)
	app, mux, actor := setupGooglePhotosRouteTest(t, svc)

	trailsCol, _ := app.FindCollectionByNameOrId("trails")
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Via Ferrata Casa Zmeului")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("google_place_id", placeID)
	if err := app.Save(trail); err != nil {
		t.Fatal(err)
	}

	// 1. Metadata list
	listReq := httptest.NewRequest(http.MethodGet, "/api/v1/trails/"+trail.Id+"/google-photos", nil)
	listRec := httptest.NewRecorder()
	mux.ServeHTTP(listRec, listReq)
	if listRec.Code != http.StatusOK {
		t.Fatalf("list status = %d: %s", listRec.Code, listRec.Body.String())
	}
	if listRec.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("expected Cache-Control: no-store, got %q", listRec.Header().Get("Cache-Control"))
	}
	if strings.Contains(listRec.Body.String(), secretKey) {
		t.Fatal("API key leaked in list response")
	}

	var payload env.GooglePlacePhotosPayload
	if err := json.Unmarshal(listRec.Body.Bytes(), &payload); err != nil {
		t.Fatal(err)
	}
	if !payload.Configured || len(payload.Photos) != 1 {
		t.Fatalf("unexpected payload: %+v", payload)
	}
	photo := payload.Photos[0]
	if photo.AuthorName != "Ion Popescu" || photo.Rating != 4.9 || photo.UserRatingCount != 87 {
		t.Fatalf("unexpected photo dto: %+v", photo)
	}

	// 2. Valid media redirect
	mediaReq := httptest.NewRequest(http.MethodGet, photo.ProxyURL, nil)
	mediaRec := httptest.NewRecorder()
	mux.ServeHTTP(mediaRec, mediaReq)
	if mediaRec.Code != http.StatusFound {
		t.Fatalf("media status = %d, want 302: %s", mediaRec.Code, mediaRec.Body.String())
	}
	if mediaRec.Header().Get("Location") != "https://lh3.googleusercontent.com/places/live-ephemeral-123" {
		t.Fatalf("unexpected Location: %q", mediaRec.Header().Get("Location"))
	}
	if mediaRec.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("expected Cache-Control: no-store on redirect, got %q", mediaRec.Header().Get("Cache-Control"))
	}
	if strings.Contains(mediaRec.Header().Get("Location"), secretKey) {
		t.Fatal("API key leaked in redirect Location")
	}

	// 3. SSRF / cross-place / invalid width rejections
	badPaths := []string{
		"/api/v1/trails/" + trail.Id + "/google-photos/media?name=" + url.QueryEscape("places/ChIJOtherPlace/photos/AZLasH1"),
		"/api/v1/trails/" + trail.Id + "/google-photos/media?name=" + url.QueryEscape("places/"+placeID+"/photos/bad/path"),
		"/api/v1/trails/" + trail.Id + "/google-photos/media?name=" + url.QueryEscape("places/"+placeID+"/photos/AZLasH1") + "&maxWidthPx=99999",
	}
	for _, p := range badPaths {
		req := httptest.NewRequest(http.MethodGet, p, nil)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("GET %s = %d, want 400", p, rec.Code)
		}
	}
}
