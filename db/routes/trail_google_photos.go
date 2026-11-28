package routes

import (
	"database/sql"
	"errors"
	"net/http"
	"strings"

	"github.com/pocketbase/pocketbase/core"

	"pocketbase/internal/apierr"
	"pocketbase/services/env"
)

// TrailGooglePhotosHandler serves live, ToS-compliant Google Places API (New) photos
// and ephemeral media redirects without storing Google image binaries or URLs.
type TrailGooglePhotosHandler struct {
	Service *env.GooglePlacesPhotosService
}

func NewTrailGooglePhotosHandler(svc *env.GooglePlacesPhotosService) *TrailGooglePhotosHandler {
	if svc == nil {
		svc = env.DefaultGooglePlacesPhotosService
	}
	return &TrailGooglePhotosHandler{Service: svc}
}

func (h *TrailGooglePhotosHandler) service() *env.GooglePlacesPhotosService {
	if h != nil && h.Service != nil {
		return h.Service
	}
	return env.DefaultGooglePlacesPhotosService
}

// RegisterTrailGooglePhotosRoutes mounts public Google Places photo metadata and media proxy routes.
func RegisterTrailGooglePhotosRoutes(se *core.ServeEvent) {
	RegisterTrailGooglePhotosRoutesWithService(se, nil)
}

// RegisterTrailGooglePhotosRoutesWithService mounts Google Places routes with an explicit service (for tests).
func RegisterTrailGooglePhotosRoutesWithService(se *core.ServeEvent, svc *env.GooglePlacesPhotosService) {
	if se == nil || se.Router == nil {
		return
	}
	h := NewTrailGooglePhotosHandler(svc)
	se.Router.GET("/api/v1/trails/{id}/google-photos", h.List)
	se.Router.GET("/trails/{id}/google-photos", h.List)
	se.Router.GET("/api/v1/trails/{id}/google-photos/media", h.Media)
	se.Router.GET("/trails/{id}/google-photos/media", h.Media)
}

func findPublicTrailForGooglePhotos(e *core.RequestEvent) (*core.Record, error) {
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" {
		return nil, apierr.Write(e, http.StatusBadRequest, "bad_request", "Missing trail id", nil)
	}
	trailRec, err := e.App.FindRecordById("trails", trailID)
	if err != nil || trailRec == nil || !trailRec.GetBool("public") {
		if err == nil || errors.Is(err, sql.ErrNoRows) || (trailRec != nil && !trailRec.GetBool("public")) {
			return nil, apierr.Write(e, http.StatusNotFound, "not_found", "Trail not found", nil)
		}
		return nil, err
	}
	return trailRec, nil
}

// List handles GET /api/v1/trails/{id}/google-photos.
func (h *TrailGooglePhotosHandler) List(e *core.RequestEvent) error {
	trailRec, err := findPublicTrailForGooglePhotos(e)
	if err != nil {
		return err
	}

	e.Response.Header().Set("Cache-Control", "no-store")
	placeID := strings.TrimSpace(trailRec.GetString("google_place_id"))
	svc := h.service()
	if placeID == "" || !svc.Configured() {
		return e.JSON(http.StatusOK, env.GooglePlacePhotosPayload{
			Configured: false,
			Photos:     []env.GooglePlacePhotoDto{},
		})
	}

	payload, fetchErr := svc.FetchPlacePhotos(e.Request.Context(), trailRec.Id, placeID)
	if fetchErr != nil {
		if errors.Is(fetchErr, env.ErrInvalidGooglePlaceID) {
			return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid google_place_id on trail", nil)
		}
		return apierr.Write(e, http.StatusBadGateway, "upstream_error", "Failed to fetch Google Places photos", nil)
	}
	return e.JSON(http.StatusOK, payload)
}

// Media handles GET /api/v1/trails/{id}/google-photos/media.
func (h *TrailGooglePhotosHandler) Media(e *core.RequestEvent) error {
	trailRec, err := findPublicTrailForGooglePhotos(e)
	if err != nil {
		return err
	}

	e.Response.Header().Set("Cache-Control", "no-store")
	placeID := strings.TrimSpace(trailRec.GetString("google_place_id"))
	if placeID == "" {
		return apierr.Write(e, http.StatusNotFound, "not_found", "Trail has no Google Place ID", nil)
	}

	svc := h.service()
	if !svc.Configured() {
		return apierr.Write(e, http.StatusServiceUnavailable, "not_configured", "Google Places API key is not configured", nil)
	}

	q := e.Request.URL.Query()
	photoName := strings.TrimSpace(q.Get("name"))
	if err := env.ValidateGooglePhotoNameForPlace(photoName, placeID); err != nil {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid Google photo name", nil)
	}

	maxWidthPx, widthErr := env.ParseGooglePhotoMaxWidth(q.Get("maxWidthPx"))
	if widthErr != nil {
		return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid maxWidthPx", nil)
	}

	photoURI, resolveErr := svc.ResolvePhotoMediaURI(e.Request.Context(), placeID, photoName, maxWidthPx)
	if resolveErr != nil {
		switch {
		case errors.Is(resolveErr, env.ErrGooglePlacesNotConfigured):
			return apierr.Write(e, http.StatusServiceUnavailable, "not_configured", "Google Places API key is not configured", nil)
		case errors.Is(resolveErr, env.ErrInvalidGooglePhotoName),
			errors.Is(resolveErr, env.ErrInvalidGooglePlaceID),
			errors.Is(resolveErr, env.ErrInvalidGooglePhotoWidth):
			return apierr.Write(e, http.StatusBadRequest, "bad_request", "Invalid Google photo media parameters", nil)
		default:
			return apierr.Write(e, http.StatusBadGateway, "upstream_error", "Failed to resolve Google photo media", nil)
		}
	}

	e.Response.Header().Set("Cache-Control", "no-store")
	return e.Redirect(http.StatusFound, photoURI)
}
