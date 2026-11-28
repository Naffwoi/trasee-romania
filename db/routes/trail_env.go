package routes

import (
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/env"
	"pocketbase/util"
)

func (h *TrailLiveHandler) envService() *env.EnvironmentService {
	if h != nil && h.EnvService != nil {
		return h.EnvService
	}
	return env.DefaultEnvironmentService
}

func (h *TrailLiveHandler) streetService() *env.StreetPreviewService {
	if h != nil && h.StreetService != nil {
		return h.StreetService
	}
	return env.DefaultStreetPreviewService
}

func QueryActiveEnvHazards(
	app core.App,
	trailID string,
	lat, lon float64,
	hasCoords bool,
	radiusM float64,
	now time.Time,
) []env.EnvHazardDto {
	if _, colErr := app.FindCachedCollectionByNameOrId("env_hazards"); colErr != nil {
		return []env.EnvHazardDto{}
	}
	if radiusM <= 0 {
		radiusM = 5000.0
	}
	trailID = strings.TrimSpace(trailID)
	nowStr := toPBDateTime(now).String()

	filter := "(expires_at = '' || expires_at >= {:now})"
	params := dbx.Params{"now": nowStr}

	var scopeClauses []string
	if hasCoords {
		dLat := radiusM / 111320.0
		dLon := radiusM / (111320.0 * math.Max(0.1, math.Cos(lat*math.Pi/180.0)))
		params["minLat"] = lat - dLat
		params["maxLat"] = lat + dLat
		params["minLon"] = lon - dLon
		params["maxLon"] = lon + dLon
		scopeClauses = append(scopeClauses, "(lat >= {:minLat} && lat <= {:maxLat} && lon >= {:minLon} && lon <= {:maxLon})")
	}
	if trailID != "" {
		quotedTrailID, _ := json.Marshal(trailID)
		params["trailMatch"] = string(quotedTrailID)
		scopeClauses = append(scopeClauses, "affected_trail_ids ~ {:trailMatch}")
	}
	if len(scopeClauses) > 0 {
		filter += " && (" + strings.Join(scopeClauses, " || ") + ")"
	}

	records, err := app.FindRecordsByFilter(
		"env_hazards",
		filter,
		"-detected_at",
		200,
		0,
		params,
	)
	if err != nil {
		return []env.EnvHazardDto{}
	}
	out := make([]env.EnvHazardDto, 0, len(records))
	for _, rec := range records {
		dto := env.RecordToEnvHazardDto(rec)
		if trailID == "" && !hasCoords {
			out = append(out, dto)
			continue
		}
		matched := false
		if trailID != "" && slices.Contains(dto.AffectedTrailIDs, trailID) {
			matched = true
		}
		if !matched && hasCoords {
			if util.HaversineDistanceMeters(lat, lon, dto.Lat, dto.Lon) <= radiusM {
				matched = true
			}
		}
		if matched {
			out = append(out, dto)
		}
	}
	return out
}

// TrailEnvironment handles GET /live/trail/{id}/environment and /api/v1/live/trail/{id}/environment.
func (h *TrailLiveHandler) TrailEnvironment(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	trailRec, err := e.App.FindRecordById("trails", trailID)
	if err != nil || trailRec == nil {
		return e.NotFoundError("Trail not found", nil)
	}
	lat := trailRec.GetFloat("lat")
	lon := trailRec.GetFloat("lon")
	maxEle := math.Max(400, trailRec.GetFloat("elevation_gain")+600)
	q := e.Request.URL.Query()
	if qEle, errEle := strconv.ParseFloat(strings.TrimSpace(q.Get("maxEle")), 64); errEle == nil && !math.IsNaN(qEle) && !math.IsInf(qEle, 0) && qEle > 0 && qEle <= 9000 {
		maxEle = qEle
	}

	weatherLat, weatherLon, weatherEle := lat, lon, maxEle
	if topEleRaw := strings.TrimSpace(q.Get("topEle")); topEleRaw != "" {
		if topEle, errTopEle := strconv.ParseFloat(topEleRaw, 64); errTopEle == nil && !math.IsNaN(topEle) && !math.IsInf(topEle, 0) && topEle >= -500 && topEle <= 9000 {
			weatherEle = topEle
		}
	}
	if topLatRaw, topLonRaw := strings.TrimSpace(q.Get("topLat")), strings.TrimSpace(q.Get("topLon")); topLatRaw != "" && topLonRaw != "" {
		parsedLat, errLat := strconv.ParseFloat(topLatRaw, 64)
		parsedLon, errLon := strconv.ParseFloat(topLonRaw, 64)
		if errLat == nil && errLon == nil && validateLatLon(&parsedLat, &parsedLon) == nil &&
			summitNearTrail(trailRec, parsedLat, parsedLon) {
			weatherLat = parsedLat
			weatherLon = parsedLon
		}
	}

	now := h.nowUTC()
	var arriveAt *time.Time
	if arriveRaw := strings.TrimSpace(q.Get("arriveAt")); arriveRaw != "" {
		if parsed, parseErr := time.Parse(time.RFC3339Nano, arriveRaw); parseErr == nil {
			if !parsed.Before(now.Add(-2*time.Hour)) && !parsed.After(now.Add(7*24*time.Hour)) {
				arriveAt = &parsed
			}
		}
	}

	svc := h.envService()
	weather, _ := svc.FetchMountainWeather(e.Request.Context(), weatherLat, weatherLon, weatherEle, arriveAt)
	var flood *env.GorgeFloodDto
	if trailRec.GetBool("is_water_gorge") {
		flood, _ = svc.FetchGorgeFloodRisk(e.Request.Context(), lat, lon)
	}
	hazards := QueryActiveEnvHazards(e.App, trailID, 0, 0, false, 0, now)

	return e.JSON(http.StatusOK, map[string]any{
		"weather":    weather,
		"gorgeFlood": flood,
		"hazards":    hazards,
	})
}

// summitWeatherMarginDeg is the allowed distance (~3 km) of a client-supplied summit
// point outside the trail's bounding box.
const summitWeatherMarginDeg = 0.03

// summitNearTrail reports whether (lat, lon) lies within a few km of the trail's
// bounding box (falling back to the trail's start point when no bbox is stored).
// It stops callers from using the endpoint to query weather for arbitrary coordinates.
func summitNearTrail(trailRec *core.Record, lat, lon float64) bool {
	minLat, maxLat := trailRec.GetFloat("min_lat"), trailRec.GetFloat("max_lat")
	minLon, maxLon := trailRec.GetFloat("min_lon"), trailRec.GetFloat("max_lon")
	if minLat == 0 && maxLat == 0 && minLon == 0 && maxLon == 0 {
		minLat, maxLat = trailRec.GetFloat("lat"), trailRec.GetFloat("lat")
		minLon, maxLon = trailRec.GetFloat("lon"), trailRec.GetFloat("lon")
	}
	lonMargin := summitWeatherMarginDeg / math.Max(0.2, math.Cos(((minLat+maxLat)/2)*math.Pi/180))
	return lat >= minLat-summitWeatherMarginDeg && lat <= maxLat+summitWeatherMarginDeg &&
		lon >= minLon-lonMargin && lon <= maxLon+lonMargin
}

// StreetPreview handles GET /live/street-preview and /api/v1/live/street-preview.
func (h *TrailLiveHandler) StreetPreview(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	q := e.Request.URL.Query()
	lat, err1 := strconv.ParseFloat(q.Get("lat"), 64)
	lon, err2 := strconv.ParseFloat(q.Get("lon"), 64)
	if err1 != nil || err2 != nil || validateLatLon(&lat, &lon) != nil {
		return e.BadRequestError("Invalid lat/lon", nil)
	}
	trailID := strings.TrimSpace(q.Get("trail_id"))
	svc := h.streetService()
	photos, _ := svc.FetchNearby(e.Request.Context(), lat, lon)
	if trailID != "" && e.App != nil {
		if trailRec, findErr := e.App.FindRecordById("trails", trailID); findErr == nil && trailRec != nil {
			if meta := unmarshalTrailMapillaryStart(trailRec); len(meta) > 0 {
				if precomputed, resolveErr := svc.ResolvePrecomputedMapillary(e.Request.Context(), meta, lat, lon); resolveErr == nil && precomputed != nil && strings.TrimSpace(precomputed.ThumbUrl) != "" {
					merged := make([]env.StreetPhotoDto, 0, len(photos)+1)
					merged = append(merged, *precomputed)
					for _, p := range photos {
						if p.ID != "" && p.ID == precomputed.ID {
							continue
						}
						merged = append(merged, p)
					}
					photos = merged
				}
			}
		}
	}
	if photos == nil {
		photos = []env.StreetPhotoDto{}
	}
	return e.JSON(http.StatusOK, map[string]any{"photos": photos})
}

// AncpiProxyHandler exposes ANCPI orthophoto probe/status and safe WMS/XYZ tile proxy.
type AncpiProxyHandler struct {
	Service *env.AncpiService
}

func NewAncpiProxyHandler(doer util.HTTPDoer, templateURL string) *AncpiProxyHandler {
	if doer == nil && templateURL == "" {
		return &AncpiProxyHandler{Service: env.DefaultAncpiService}
	}
	return &AncpiProxyHandler{Service: env.NewAncpiService(doer, templateURL)}
}

func (a *AncpiProxyHandler) service() *env.AncpiService {
	if a != nil && a.Service != nil {
		return a.Service
	}
	return env.DefaultAncpiService
}

func (a *AncpiProxyHandler) Status(e *core.RequestEvent) error {
	avail := a.service().ProbeAvailable(e.Request.Context())
	e.Response.Header().Set("Cache-Control", "public, max-age=300")
	return e.JSON(http.StatusOK, map[string]any{
		"ancpiOrthoAvailable": avail,
	})
}

func (a *AncpiProxyHandler) ProxyTile(e *core.RequestEvent) error {
	q := e.Request.URL.Query()
	if probe := strings.ToLower(strings.TrimSpace(q.Get("probe"))); probe == "1" || probe == "true" {
		return a.Status(e)
	}

	zRaw := strings.TrimSpace(e.Request.PathValue("z"))
	xRaw := strings.TrimSpace(e.Request.PathValue("x"))
	yRaw := strings.TrimSpace(e.Request.PathValue("y"))
	if zRaw == "" {
		zRaw = strings.TrimSpace(q.Get("z"))
		xRaw = strings.TrimSpace(q.Get("x"))
		yRaw = strings.TrimSpace(q.Get("y"))
	}
	var body []byte
	var ct string
	var status int
	var err error

	if bboxRaw := strings.TrimSpace(q.Get("bbox")); bboxRaw != "" && zRaw == "" {
		parts := strings.Split(bboxRaw, ",")
		if len(parts) != 4 {
			return e.BadRequestError("Invalid bbox parameter", nil)
		}
		var coords [4]float64
		for i, p := range parts {
			v, pErr := strconv.ParseFloat(strings.TrimSpace(p), 64)
			if pErr != nil {
				return e.BadRequestError("Invalid bbox parameter", nil)
			}
			coords[i] = v
		}
		body, ct, status, err = a.service().FetchBbox(e.Request.Context(), coords[0], coords[1], coords[2], coords[3])
	} else {
		z, errZ := strconv.Atoi(zRaw)
		x, errX := strconv.Atoi(xRaw)
		y, errY := strconv.Atoi(yRaw)
		if errZ != nil || errX != nil || errY != nil {
			return e.BadRequestError("Invalid tile coordinates", nil)
		}
		body, ct, status, err = a.service().FetchTile(e.Request.Context(), z, x, y)
	}
	if err != nil {
		switch {
		case errors.Is(err, env.ErrAncpiNotConfigured):
			return e.JSON(http.StatusNotFound, map[string]any{
				"message":             "ancpi_ortho_not_configured",
				"ancpiOrthoAvailable": false,
			})
		case errors.Is(err, env.ErrAncpiInvalidTile), errors.Is(err, env.ErrAncpiInvalidURL):
			return e.BadRequestError(err.Error(), nil)
		default:
			if status < 400 {
				status = http.StatusBadGateway
			}
			return e.JSON(status, map[string]any{"message": "ancpi_upstream_error"})
		}
	}

	e.Response.Header().Set("Content-Type", ct)
	e.Response.Header().Set("Cache-Control", "public, max-age=86400")
	e.Response.Header().Set("X-Content-Type-Options", "nosniff")
	e.Response.WriteHeader(http.StatusOK)
	_, _ = e.Response.Write(body)
	return nil
}

// RegisterMapEnvRoutes mounts public /api/v1/map/ancpi-wms endpoints on se.Router.
func RegisterMapEnvRoutes(se *core.ServeEvent) {
	registerMapEnvRoutesWithAncpi(se, NewAncpiProxyHandler(nil, ""))
}

func registerMapEnvRoutesWithAncpi(se *core.ServeEvent, ancpi *AncpiProxyHandler) {
	se.Router.GET("/api/v1/map/ancpi-wms", ancpi.ProxyTile)
	se.Router.GET("/api/v1/map/ancpi-wms/status", ancpi.Status)
	se.Router.GET("/api/v1/map/ancpi-wms/{z}/{x}/{y}", ancpi.ProxyTile)
}
