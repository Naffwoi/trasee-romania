package env

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"

	"pocketbase/util"
)

const (
	defaultGooglePlacesBaseURL  = "https://places.googleapis.com/v1"
	googlePlaceDetailsFieldMask = "id,displayName,photos,rating,userRatingCount,googleMapsUri"
	maxGooglePlacePhotos        = 6
	defaultGooglePhotoMaxWidth  = 1200
	maxGooglePhotoMaxWidth      = 4800
	googlePlacesRequestTimeout  = 8 * time.Second
	maxGooglePlacesRespBytes    = 2 << 20
)

var (
	ErrGooglePlacesNotConfigured = errors.New("GOOGLE_PLACES_API_KEY not configured")
	ErrInvalidGooglePlaceID      = errors.New("invalid google_place_id")
	ErrInvalidGooglePhotoName    = errors.New("invalid google photo name")
	ErrInvalidGooglePhotoWidth   = errors.New("invalid maxWidthPx")

	googlePlaceIDRe   = regexp.MustCompile(`^[A-Za-z0-9_-]{4,256}$`)
	googlePhotoNameRe = regexp.MustCompile(`^places/[A-Za-z0-9_-]+/photos/[A-Za-z0-9_-]+$`)
)

// GooglePlacePhotoDto represents a single live Google Places API (New) photo reference
// and its required attribution metadata. No image binaries or permanent photo URLs are stored.
type GooglePlacePhotoDto struct {
	Name            string  `json:"name"`
	WidthPx         int     `json:"widthPx,omitempty"`
	HeightPx        int     `json:"heightPx,omitempty"`
	AuthorName      string  `json:"authorName,omitempty"`
	AuthorURI       string  `json:"authorUri,omitempty"`
	GoogleMapsURI   string  `json:"googleMapsUri,omitempty"`
	Rating          float64 `json:"rating,omitempty"`
	UserRatingCount int     `json:"userRatingCount,omitempty"`
	ProxyURL        string  `json:"proxyUrl"`
}

// GooglePlacePhotosPayload is the JSON response for GET /api/v1/trails/{id}/google-photos.
type GooglePlacePhotosPayload struct {
	Configured      bool                  `json:"configured"`
	PlaceID         string                `json:"placeId,omitempty"`
	DisplayName     string                `json:"displayName,omitempty"`
	GoogleMapsURI   string                `json:"googleMapsUri,omitempty"`
	Rating          float64               `json:"rating,omitempty"`
	UserRatingCount int                   `json:"userRatingCount,omitempty"`
	Photos          []GooglePlacePhotoDto `json:"photos"`
}

// GooglePlacesPhotosService proxies live Google Places API (New) photo metadata and
// ephemeral media redirects without persisting photo binaries/URLs or exposing API keys.
type GooglePlacesPhotosService struct {
	client  util.HTTPDoer
	baseURL string
	apiKey  string
}

func NewGooglePlacesPhotosService(client util.HTTPDoer, baseURL, apiKey string) *GooglePlacesPhotosService {
	if client == nil {
		client = &http.Client{Timeout: googlePlacesRequestTimeout}
	}
	baseURL = strings.TrimRight(strings.TrimSpace(baseURL), "/")
	if baseURL == "" {
		baseURL = defaultGooglePlacesBaseURL
	}
	return &GooglePlacesPhotosService{
		client:  client,
		baseURL: baseURL,
		apiKey:  strings.TrimSpace(apiKey),
	}
}

var DefaultGooglePlacesPhotosService = NewGooglePlacesPhotosService(nil, "", "")

func (s *GooglePlacesPhotosService) effectiveAPIKey() string {
	if s != nil && s.apiKey != "" {
		return s.apiKey
	}
	return strings.TrimSpace(os.Getenv("GOOGLE_PLACES_API_KEY"))
}

func (s *GooglePlacesPhotosService) effectiveBaseURL() string {
	if s != nil && s.baseURL != "" {
		return s.baseURL
	}
	return defaultGooglePlacesBaseURL
}

func (s *GooglePlacesPhotosService) effectiveClient() util.HTTPDoer {
	if s != nil && s.client != nil {
		return s.client
	}
	return &http.Client{Timeout: googlePlacesRequestTimeout}
}

// Configured reports whether a Google Places API key is available.
func (s *GooglePlacesPhotosService) Configured() bool {
	return s.effectiveAPIKey() != ""
}

// ValidateGooglePlaceID checks that placeID is a syntactically safe Place ID.
func ValidateGooglePlaceID(placeID string) error {
	if !googlePlaceIDRe.MatchString(strings.TrimSpace(placeID)) {
		return ErrInvalidGooglePlaceID
	}
	return nil
}

// ValidateGooglePhotoNameForPlace verifies that photoName matches Google's photo resource
// format and is strictly scoped under the trail's own google_place_id.
func ValidateGooglePhotoNameForPlace(photoName, placeID string) error {
	photoName = strings.TrimSpace(photoName)
	placeID = strings.TrimSpace(placeID)
	if !googlePlaceIDRe.MatchString(placeID) {
		return ErrInvalidGooglePlaceID
	}
	if !googlePhotoNameRe.MatchString(photoName) {
		return ErrInvalidGooglePhotoName
	}
	if !strings.HasPrefix(photoName, "places/"+placeID+"/photos/") {
		return ErrInvalidGooglePhotoName
	}
	return nil
}

// ParseGooglePhotoMaxWidth parses an optional maxWidthPx query parameter.
func ParseGooglePhotoMaxWidth(raw string) (int, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return defaultGooglePhotoMaxWidth, nil
	}
	w, err := strconv.Atoi(raw)
	if err != nil || w < 1 || w > maxGooglePhotoMaxWidth {
		return 0, ErrInvalidGooglePhotoWidth
	}
	return w, nil
}

func sanitizeGoogleURI(raw string) string {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return ""
	}
	if strings.HasPrefix(raw, "//") {
		raw = "https:" + raw
	}
	u, err := url.Parse(raw)
	if err != nil || u.Host == "" {
		return ""
	}
	if u.Scheme != "http" && u.Scheme != "https" {
		return ""
	}
	return raw
}

// FetchPlacePhotos calls Places API (New) GET /v1/places/{place_id} live and returns up to 6
// photo metadata records pointing to the local media redirect proxy.
func (s *GooglePlacesPhotosService) FetchPlacePhotos(ctx context.Context, trailID, placeID string) (GooglePlacePhotosPayload, error) {
	placeID = strings.TrimSpace(placeID)
	apiKey := s.effectiveAPIKey()
	if placeID == "" || apiKey == "" {
		return GooglePlacePhotosPayload{
			Configured: false,
			Photos:     []GooglePlacePhotoDto{},
		}, nil
	}
	if err := ValidateGooglePlaceID(placeID); err != nil {
		return GooglePlacePhotosPayload{}, err
	}

	endpoint := fmt.Sprintf("%s/places/%s", s.effectiveBaseURL(), url.PathEscape(placeID))
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return GooglePlacePhotosPayload{}, err
	}
	req.Header.Set("X-Goog-Api-Key", apiKey)
	req.Header.Set("X-Goog-FieldMask", googlePlaceDetailsFieldMask)
	req.Header.Set("Accept", "application/json")

	resp, err := s.effectiveClient().Do(req)
	if err != nil {
		return GooglePlacePhotosPayload{}, err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return GooglePlacePhotosPayload{}, fmt.Errorf("google places details HTTP %d", resp.StatusCode)
	}

	var raw struct {
		ID          string `json:"id"`
		DisplayName struct {
			Text string `json:"text"`
		} `json:"displayName"`
		Rating          float64 `json:"rating"`
		UserRatingCount int     `json:"userRatingCount"`
		GoogleMapsURI   string  `json:"googleMapsUri"`
		Photos          []struct {
			Name               string `json:"name"`
			WidthPx            int    `json:"widthPx"`
			HeightPx           int    `json:"heightPx"`
			GoogleMapsURI      string `json:"googleMapsUri"`
			AuthorAttributions []struct {
				DisplayName string `json:"displayName"`
				URI         string `json:"uri"`
			} `json:"authorAttributions"`
		} `json:"photos"`
	}

	if err := json.NewDecoder(io.LimitReader(resp.Body, maxGooglePlacesRespBytes)).Decode(&raw); err != nil {
		return GooglePlacePhotosPayload{}, err
	}

	placeMapsURI := sanitizeGoogleURI(raw.GoogleMapsURI)
	photos := make([]GooglePlacePhotoDto, 0, min(len(raw.Photos), maxGooglePlacePhotos))
	for _, p := range raw.Photos {
		if len(photos) >= maxGooglePlacePhotos {
			break
		}
		if err := ValidateGooglePhotoNameForPlace(p.Name, placeID); err != nil {
			continue
		}
		var authorName, authorURI string
		if len(p.AuthorAttributions) > 0 {
			authorName = strings.TrimSpace(p.AuthorAttributions[0].DisplayName)
			authorURI = sanitizeGoogleURI(p.AuthorAttributions[0].URI)
		}
		photoMapsURI := sanitizeGoogleURI(p.GoogleMapsURI)
		if photoMapsURI == "" {
			photoMapsURI = placeMapsURI
		}
		proxyURL := fmt.Sprintf(
			"/api/v1/trails/%s/google-photos/media?name=%s&maxWidthPx=%d",
			url.PathEscape(strings.TrimSpace(trailID)),
			url.QueryEscape(p.Name),
			defaultGooglePhotoMaxWidth,
		)
		photos = append(photos, GooglePlacePhotoDto{
			Name:            p.Name,
			WidthPx:         p.WidthPx,
			HeightPx:        p.HeightPx,
			AuthorName:      authorName,
			AuthorURI:       authorURI,
			GoogleMapsURI:   photoMapsURI,
			Rating:          raw.Rating,
			UserRatingCount: raw.UserRatingCount,
			ProxyURL:        proxyURL,
		})
	}

	return GooglePlacePhotosPayload{
		Configured:      true,
		PlaceID:         placeID,
		DisplayName:     strings.TrimSpace(raw.DisplayName.Text),
		GoogleMapsURI:   placeMapsURI,
		Rating:          raw.Rating,
		UserRatingCount: raw.UserRatingCount,
		Photos:          photos,
	}, nil
}

// ResolvePhotoMediaURI calls Places API (New) GET /v1/{photoName}/media?maxWidthPx=...&skipHttpRedirect=true
// server-side with X-Goog-Api-Key and returns the ephemeral photoUri without downloading image bytes.
func (s *GooglePlacesPhotosService) ResolvePhotoMediaURI(ctx context.Context, placeID, photoName string, maxWidthPx int) (string, error) {
	apiKey := s.effectiveAPIKey()
	if apiKey == "" {
		return "", ErrGooglePlacesNotConfigured
	}
	if err := ValidateGooglePhotoNameForPlace(photoName, placeID); err != nil {
		return "", err
	}
	if maxWidthPx <= 0 {
		maxWidthPx = defaultGooglePhotoMaxWidth
	}
	if maxWidthPx > maxGooglePhotoMaxWidth {
		return "", ErrInvalidGooglePhotoWidth
	}

	endpoint := fmt.Sprintf(
		"%s/%s/media?maxWidthPx=%d&skipHttpRedirect=true",
		s.effectiveBaseURL(),
		strings.TrimSpace(photoName),
		maxWidthPx,
	)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("X-Goog-Api-Key", apiKey)
	req.Header.Set("Accept", "application/json")

	resp, err := s.effectiveClient().Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("google places media HTTP %d", resp.StatusCode)
	}

	var raw struct {
		PhotoURI string `json:"photoUri"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, maxGooglePlacesRespBytes)).Decode(&raw); err != nil {
		return "", err
	}

	photoURI := sanitizeGoogleURI(raw.PhotoURI)
	if photoURI == "" {
		return "", errors.New("missing or invalid photoUri in Google Places response")
	}
	return photoURI, nil
}
