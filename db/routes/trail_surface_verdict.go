package routes

import (
	"math"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/env"
)

const (
	surfaceVoteWindowHours = 72.0
	surfaceDecayTauHours   = 36.0
	surfaceMaxSnowDepthCm  = 2000.0
	surfaceMaxTrailIDLen   = 128
)

var surfaceFirmnessOrder = []string{
	"icy",
	"wet",
	"mud",
	"granular",
	"powder",
	"packed",
}

var allowedSurfaceFirmness = map[string]bool{
	"powder":   true,
	"packed":   true,
	"granular": true,
	"icy":      true,
	"wet":      true,
	"mud":      true,
}

// TrailRideVerdict is the fused community + weather surface condition verdict for a trail.
type TrailRideVerdict struct {
	TrailID             string             `json:"trailId"`
	Firmness            string             `json:"firmness"`
	FirmnessScores      map[string]float64 `json:"firmnessScores"`
	RecentVotesCount    int                `json:"recentVotesCount"`
	IsWeatherEstimated  bool               `json:"isWeatherEstimated"`
	CramponsRecommended bool               `json:"cramponsRecommended"`
	WindHoldRisk        bool               `json:"windHoldRisk"`
	SnowDepthCm         float64            `json:"snowDepthCm"`
	UpdatedAt           string             `json:"updatedAt"`
}

type postRideVerdictRequest struct {
	Firmness       string   `json:"firmness"`
	SnowDepthCm    *float64 `json:"snowDepthCm"`
	CramponsNeeded bool     `json:"cramponsNeeded"`
}

// GetTrailRideVerdict handles GET /live/trail/{id}/ride-verdict and /api/v1/live/trail/{id}/ride-verdict.
func (h *TrailLiveHandler) GetTrailRideVerdict(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" || len(trailID) > surfaceMaxTrailIDLen {
		return e.BadRequestError("Invalid trail id", nil)
	}

	verdict, err := h.buildTrailRideVerdict(e, trailID)
	if err != nil {
		return err
	}
	return e.JSON(http.StatusOK, verdict)
}

// PostTrailRideVerdict handles POST /live/trail/{id}/ride-verdict and /api/v1/live/trail/{id}/ride-verdict.
func (h *TrailLiveHandler) PostTrailRideVerdict(e *core.RequestEvent) error {
	if err := verifyLiveInternalSecret(e); err != nil {
		return err
	}
	trailID := strings.TrimSpace(e.Request.PathValue("id"))
	if trailID == "" || len(trailID) > surfaceMaxTrailIDLen {
		return e.BadRequestError("Invalid trail id", nil)
	}

	deviceHash, actorID, err := h.requireHighlightActorIdentity(e)
	if err != nil {
		return err
	}

	var req postRideVerdictRequest
	if err := e.BindBody(&req); err != nil {
		return e.BadRequestError("Invalid JSON body", err)
	}

	firmness := strings.ToLower(strings.TrimSpace(req.Firmness))
	if !allowedSurfaceFirmness[firmness] {
		return e.BadRequestError("Invalid firmness", nil)
	}

	var snowDepthCm float64
	if req.SnowDepthCm != nil {
		v := *req.SnowDepthCm
		if math.IsNaN(v) || math.IsInf(v, 0) || v < 0 || v > surfaceMaxSnowDepthCm {
			return e.BadRequestError("Invalid snowDepthCm", nil)
		}
		snowDepthCm = math.Round(v*10) / 10
	}

	now := h.nowUTC()
	votedDay := now.In(bucharestLocation()).Format("2006-01-02")
	actorKey := highlightActorKey(actorID, deviceHash)

	votesCol, err := e.App.FindCachedCollectionByNameOrId("trail_surface_votes")
	if err != nil {
		return err
	}

	if txErr := e.App.RunInTransaction(func(txApp core.App) error {
		existing, findErr := txApp.FindFirstRecordByFilter(
			"trail_surface_votes",
			"trail_id = {:tid} && actor_key = {:ak} && voted_day = {:vd}",
			dbx.Params{"tid": trailID, "ak": actorKey, "vd": votedDay},
		)
		if findErr == nil && existing != nil {
			existing.Set("firmness", firmness)
			existing.Set("snow_depth_cm", snowDepthCm)
			existing.Set("crampons_needed", req.CramponsNeeded)
			return txApp.Save(existing)
		}

		rec := core.NewRecord(votesCol)
		rec.Set("trail_id", trailID)
		rec.Set("actor_key", actorKey)
		rec.Set("firmness", firmness)
		rec.Set("snow_depth_cm", snowDepthCm)
		rec.Set("crampons_needed", req.CramponsNeeded)
		rec.Set("voted_day", votedDay)
		return txApp.Save(rec)
	}); txErr != nil {
		return txErr
	}

	verdict, err := h.buildTrailRideVerdict(e, trailID)
	if err != nil {
		return err
	}
	return e.JSON(http.StatusOK, verdict)
}

func (h *TrailLiveHandler) buildTrailRideVerdict(e *core.RequestEvent, trailID string) (TrailRideVerdict, error) {
	now := h.nowUTC()
	cutoff := toPBDateTime(now.Add(-time.Duration(surfaceVoteWindowHours) * time.Hour)).String()

	records, err := e.App.FindRecordsByFilter(
		"trail_surface_votes",
		"trail_id = {:tid} && updated >= {:cutoff}",
		"-updated",
		500,
		0,
		dbx.Params{"tid": trailID, "cutoff": cutoff},
	)
	if err != nil {
		return TrailRideVerdict{}, err
	}

	weather := h.fetchRideVerdictWeather(e, trailID, now)
	return computeTrailRideVerdict(trailID, records, weather, now), nil
}

func (h *TrailLiveHandler) fetchRideVerdictWeather(
	e *core.RequestEvent,
	trailID string,
	now time.Time,
) *env.MountainWeatherDto {
	var lat, lon, ele float64
	var hasCoords bool
	var trailRec *core.Record

	if rec, err := e.App.FindRecordById("trails", trailID); err == nil && rec != nil {
		trailRec = rec
		lat = rec.GetFloat("lat")
		lon = rec.GetFloat("lon")
		ele = math.Max(400, rec.GetFloat("elevation_gain")+600)
		hasCoords = validateLatLon(&lat, &lon) == nil && (lat != 0 || lon != 0)
	}

	q := e.Request.URL.Query()
	if !hasCoords {
		if qLat, errLat := strconv.ParseFloat(strings.TrimSpace(q.Get("lat")), 64); errLat == nil {
			if qLon, errLon := strconv.ParseFloat(strings.TrimSpace(q.Get("lon")), 64); errLon == nil {
				if validateLatLon(&qLat, &qLon) == nil {
					lat, lon = qLat, qLon
					ele = 1200
					hasCoords = true
				}
			}
		}
	}
	if !hasCoords {
		return nil
	}

	if qEle, errEle := strconv.ParseFloat(strings.TrimSpace(q.Get("maxEle")), 64); errEle == nil && !math.IsNaN(qEle) && !math.IsInf(qEle, 0) && qEle > 0 && qEle <= 9000 {
		ele = qEle
	}
	if topEleRaw := strings.TrimSpace(q.Get("topEle")); topEleRaw != "" {
		if topEle, errTopEle := strconv.ParseFloat(topEleRaw, 64); errTopEle == nil && !math.IsNaN(topEle) && !math.IsInf(topEle, 0) && topEle >= -500 && topEle <= 9000 {
			ele = topEle
		}
	}
	if trailRec != nil {
		if topLatRaw, topLonRaw := strings.TrimSpace(q.Get("topLat")), strings.TrimSpace(q.Get("topLon")); topLatRaw != "" && topLonRaw != "" {
			parsedLat, errLat := strconv.ParseFloat(topLatRaw, 64)
			parsedLon, errLon := strconv.ParseFloat(topLonRaw, 64)
			if errLat == nil && errLon == nil && validateLatLon(&parsedLat, &parsedLon) == nil &&
				summitNearTrail(trailRec, parsedLat, parsedLon) {
				lat = parsedLat
				lon = parsedLon
			}
		}
	}

	var arriveAt *time.Time
	if arriveRaw := strings.TrimSpace(q.Get("arriveAt")); arriveRaw != "" {
		if parsed, parseErr := time.Parse(time.RFC3339Nano, arriveRaw); parseErr == nil {
			if !parsed.Before(now.Add(-2*time.Hour)) && !parsed.After(now.Add(7*24*time.Hour)) {
				arriveAt = &parsed
			}
		}
	}

	weather, _ := h.envService().FetchMountainWeather(e.Request.Context(), lat, lon, ele, arriveAt)
	return weather
}

func computeTrailRideVerdict(
	trailID string,
	votes []*core.Record,
	weather *env.MountainWeatherDto,
	now time.Time,
) TrailRideVerdict {
	rawScores := make(map[string]float64, len(surfaceFirmnessOrder))
	var totalWeight float64
	var cramponsWeight float64
	var snowWeightedSum float64
	var snowWeight float64
	recentCount := 0

	for _, rec := range votes {
		firmness := strings.ToLower(strings.TrimSpace(rec.GetString("firmness")))
		if !allowedSurfaceFirmness[firmness] {
			continue
		}
		ts := rec.GetDateTime("updated").Time()
		if ts.IsZero() {
			ts = rec.GetDateTime("created").Time()
		}
		if ts.IsZero() {
			continue
		}
		ageHours := now.Sub(ts).Hours()
		if ageHours > surfaceVoteWindowHours {
			continue
		}
		if ageHours < 0 {
			ageHours = 0
		}

		w := math.Exp(-ageHours / surfaceDecayTauHours)
		rawScores[firmness] += w
		totalWeight += w
		if rec.GetBool("crampons_needed") {
			cramponsWeight += w
		}
		if depth := rec.GetFloat("snow_depth_cm"); depth > 0 && !math.IsNaN(depth) && !math.IsInf(depth, 0) {
			snowWeightedSum += depth * w
			snowWeight += w
		}
		recentCount++
	}

	firmnessScores := make(map[string]float64, len(rawScores))
	dominant := "packed"
	bestScore := -1.0
	if totalWeight > 0 {
		for _, f := range surfaceFirmnessOrder {
			w := rawScores[f]
			if w <= 0 {
				continue
			}
			norm := math.Round((w/totalWeight)*10000) / 10000
			firmnessScores[f] = norm
			if w > bestScore {
				bestScore = w
				dominant = f
			}
		}
	}

	windHoldRisk := weather != nil && (weather.RidgeWindSeverity == "warning" || weather.RidgeWindSeverity == "danger")

	var snowDepthCm float64
	if snowWeight > 0 {
		snowDepthCm = math.Round((snowWeightedSum/snowWeight)*10) / 10
	} else if weather != nil && weather.SnowDepthCm > 0 {
		snowDepthCm = math.Round(weather.SnowDepthCm*10) / 10
	}

	var isWeatherEstimated bool
	var cramponsRecommended bool

	if recentCount >= 2 {
		isWeatherEstimated = false
		cramponsRecommended = (totalWeight > 0 && cramponsWeight/totalWeight >= 0.5) || dominant == "icy"
	} else if weather != nil && weather.FreezingOnTrail && weather.Rain3dMm >= 5 {
		dominant = "icy"
		cramponsRecommended = true
		isWeatherEstimated = true
		if recentCount == 0 {
			firmnessScores["icy"] = 1.0
		}
	} else if recentCount == 1 {
		isWeatherEstimated = false
		cramponsRecommended = (totalWeight > 0 && cramponsWeight/totalWeight >= 0.5) || dominant == "icy"
	} else if weather != nil {
		isWeatherEstimated = true
		dominant = weatherFallbackFirmness(weather)
		firmnessScores[dominant] = 1.0
		cramponsRecommended = dominant == "icy"
	}

	return TrailRideVerdict{
		TrailID:             trailID,
		Firmness:            dominant,
		FirmnessScores:      firmnessScores,
		RecentVotesCount:    recentCount,
		IsWeatherEstimated:  isWeatherEstimated,
		CramponsRecommended: cramponsRecommended,
		WindHoldRisk:        windHoldRisk,
		SnowDepthCm:         snowDepthCm,
		UpdatedAt:           now.UTC().Format(time.RFC3339),
	}
}

func weatherFallbackFirmness(w *env.MountainWeatherDto) string {
	switch {
	case w.FreezingOnTrail && w.Rain3dMm >= 5:
		return "icy"
	case w.SnowDepthCm >= 20 && w.FreezingOnTrail:
		return "powder"
	case w.SnowDepthCm >= 5 && w.TemperatureC > 2.0:
		return "granular"
	case w.SnowDepthCm >= 5:
		return "packed"
	case w.Rain3dMm >= 10:
		return "mud"
	case w.Rain3dMm >= 3:
		return "wet"
	default:
		return "packed"
	}
}
