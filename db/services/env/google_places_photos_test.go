package env

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestGooglePlacesPhotosServiceUnconfiguredAndEmptyPlaceID(t *testing.T) {
	t.Setenv("GOOGLE_PLACES_API_KEY", "")
	svc := NewGooglePlacesPhotosService(nil, "http://127.0.0.1:1", "")

	res, err := svc.FetchPlacePhotos(context.Background(), "trail123", "ChIJValidPlace123")
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if res.Configured || len(res.Photos) != 0 {
		t.Fatalf("expected configured=false and empty photos, got %+v", res)
	}

	svcWithKey := NewGooglePlacesPhotosService(nil, "http://127.0.0.1:1", "secret-key")
	resEmpty, err := svcWithKey.FetchPlacePhotos(context.Background(), "trail123", "")
	if err != nil {
		t.Fatalf("unexpected error for empty placeId: %v", err)
	}
	if resEmpty.Configured || len(resEmpty.Photos) != 0 {
		t.Fatalf("expected configured=false for empty placeId, got %+v", resEmpty)
	}
}

func TestGooglePlacesPhotosServiceFetchAndMediaResolution(t *testing.T) {
	const placeID = "ChIJCasaZmeului123"
	const apiKey = "AIzaTestKeyNeverLeak"

	var gotFieldMask string
	var gotDetailsKey string
	var gotMediaKey string
	var gotMediaQuery string

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/places/" + placeID:
			gotFieldMask = r.Header.Get("X-Goog-FieldMask")
			gotDetailsKey = r.Header.Get("X-Goog-Api-Key")

			photos := make([]map[string]any, 0, 8)
			for i := 1; i <= 8; i++ {
				photos = append(photos, map[string]any{
					"name":     fmt.Sprintf("places/%s/photos/photo_%d", placeID, i),
					"widthPx":  1600,
					"heightPx": 1200,
					"authorAttributions": []map[string]any{{
						"displayName": fmt.Sprintf("Hiker %d", i),
						"uri":         "//maps.google.com/maps/contrib/12345",
					}},
				})
			}
			// Inject an out-of-scope photo name that must be filtered out.
			photos[0]["name"] = "places/ChIJOtherPlace/photos/evil"

			_ = json.NewEncoder(w).Encode(map[string]any{
				"id":              placeID,
				"displayName":     map[string]any{"text": "Via Ferrata Casa Zmeului"},
				"rating":          4.8,
				"userRatingCount": 214,
				"googleMapsUri":   "https://maps.google.com/?cid=999",
				"photos":          photos,
			})
		case "/places/" + placeID + "/photos/photo_2/media":
			gotMediaKey = r.Header.Get("X-Goog-Api-Key")
			gotMediaQuery = r.URL.RawQuery
			_ = json.NewEncoder(w).Encode(map[string]any{
				"name":     "places/" + placeID + "/photos/photo_2/media",
				"photoUri": "https://lh3.googleusercontent.com/places/ephemeral-photo-uri",
			})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	svc := NewGooglePlacesPhotosService(srv.Client(), srv.URL, apiKey)
	payload, err := svc.FetchPlacePhotos(context.Background(), "trail_vf_1", placeID)
	if err != nil {
		t.Fatalf("FetchPlacePhotos failed: %v", err)
	}

	if gotDetailsKey != apiKey {
		t.Fatalf("X-Goog-Api-Key = %q, want %q", gotDetailsKey, apiKey)
	}
	if gotFieldMask != "id,displayName,photos,rating,userRatingCount,googleMapsUri" {
		t.Fatalf("unexpected field mask %q", gotFieldMask)
	}
	if !payload.Configured || payload.Rating != 4.8 || payload.UserRatingCount != 214 {
		t.Fatalf("unexpected payload header: %+v", payload)
	}
	if payload.GoogleMapsURI != "https://maps.google.com/?cid=999" {
		t.Fatalf("unexpected googleMapsUri: %q", payload.GoogleMapsURI)
	}
	// 1 invalid + 7 valid -> capped to 6.
	if len(payload.Photos) != 6 {
		t.Fatalf("expected 6 capped photos, got %d", len(payload.Photos))
	}
	first := payload.Photos[0]
	if first.Name != "places/"+placeID+"/photos/photo_2" {
		t.Fatalf("unexpected first photo name %q", first.Name)
	}
	if first.AuthorURI != "https://maps.google.com/maps/contrib/12345" {
		t.Fatalf("expected protocol-relative authorUri normalized to https, got %q", first.AuthorURI)
	}
	if !strings.Contains(first.ProxyURL, "/api/v1/trails/trail_vf_1/google-photos/media?") ||
		!strings.Contains(first.ProxyURL, "maxWidthPx=1200") {
		t.Fatalf("unexpected proxyUrl: %q", first.ProxyURL)
	}
	if strings.Contains(first.ProxyURL, apiKey) {
		t.Fatal("API key must never appear in proxyUrl")
	}

	// Verify media resolution.
	uri, err := svc.ResolvePhotoMediaURI(context.Background(), placeID, first.Name, 1200)
	if err != nil {
		t.Fatalf("ResolvePhotoMediaURI failed: %v", err)
	}
	if uri != "https://lh3.googleusercontent.com/places/ephemeral-photo-uri" {
		t.Fatalf("unexpected photoUri %q", uri)
	}
	if gotMediaKey != apiKey {
		t.Fatalf("media X-Goog-Api-Key = %q, want %q", gotMediaKey, apiKey)
	}
	if gotMediaQuery != "maxWidthPx=1200&skipHttpRedirect=true" {
		t.Fatalf("unexpected media query %q", gotMediaQuery)
	}
}

func TestGooglePlacesPhotoNameValidationBlocksSSRF(t *testing.T) {
	const placeID = "ChIJCasaZmeului123"
	cases := []string{
		"",
		"places/ChIJOtherPlace/photos/p1",
		"places/" + placeID + "/photos/p1/../other",
		"places/" + placeID + "/photos/p1?evil=1",
		"https://evil.example/places/" + placeID + "/photos/p1",
		"places/" + placeID + "/reviews/r1",
	}
	for _, tc := range cases {
		if err := ValidateGooglePhotoNameForPlace(tc, placeID); !errors.Is(err, ErrInvalidGooglePhotoName) {
			t.Fatalf("ValidateGooglePhotoNameForPlace(%q) = %v, want ErrInvalidGooglePhotoName", tc, err)
		}
	}
}
