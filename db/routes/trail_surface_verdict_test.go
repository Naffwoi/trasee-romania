package routes

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"

	"pocketbase/services/env"
	"pocketbase/services/live"
)

func buildRideVerdictTestServer(
	t *testing.T,
	now time.Time,
	forecastPayload map[string]any,
) (*core.BaseApp, http.Handler, *TrailLiveHandler) {
	t.Helper()
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/v1/forecast" {
			_ = json.NewEncoder(w).Encode(forecastPayload)
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	t.Cleanup(upstream.Close)

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("apis.NewRouter: %v", err)
	}
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	handler.Now = func() time.Time { return now }
	handler.RateLimiters = live.NewDefaultLiveRateLimiterSet()
	handler.ActorCache = NewActorIDCache(0)
	envSvc := env.NewEnvironmentService(upstream.Client(), upstream.URL+"/v1/forecast", upstream.URL+"/v1/flood")
	envSvc.Now = func() time.Time { return now }
	handler.EnvService = envSvc

	registerTrailLiveRouterGroups(pbRouter, handler)

	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatalf("BuildMux: %v", err)
	}
	return app, mux, handler
}

func seedRideVerdictTrail(t *testing.T, app *core.BaseApp, name string) *core.Record {
	t.Helper()
	slug := strings.ToLower(strings.ReplaceAll(name, " ", "-"))
	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatalf("find activitypub_actors: %v", err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "verdict-author-"+slug)
	actor.Set("preferred_username", "verdict-author-"+slug)
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/actors/"+slug)
	actor.Set("inbox", "https://local.example/actors/"+slug+"/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatalf("save actor: %v", err)
	}

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatalf("find trails: %v", err)
	}
	trail := core.NewRecord(trailsCol)
	trail.Set("name", name)
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("lat", 45.4000)
	trail.Set("lon", 25.5000)
	trail.Set("elevation_gain", 1400)
	if err := app.Save(trail); err != nil {
		t.Fatalf("save trail: %v", err)
	}
	return trail
}

func insertSurfaceVoteAt(
	t *testing.T,
	app *core.BaseApp,
	trailID, actorKey, firmness string,
	snowDepthCm float64,
	cramponsNeeded bool,
	ts time.Time,
) *core.Record {
	t.Helper()
	col, err := app.FindCollectionByNameOrId("trail_surface_votes")
	if err != nil {
		t.Fatalf("find trail_surface_votes: %v", err)
	}
	rec := core.NewRecord(col)
	rec.Set("trail_id", trailID)
	rec.Set("actor_key", actorKey)
	rec.Set("firmness", firmness)
	rec.Set("snow_depth_cm", snowDepthCm)
	rec.Set("crampons_needed", cramponsNeeded)
	rec.Set("voted_day", ts.In(bucharestLocation()).Format("2006-01-02"))
	if err := app.Save(rec); err != nil {
		t.Fatalf("save surface vote: %v", err)
	}
	setSurfaceVoteTimestamp(t, app, rec.Id, ts)
	return rec
}

func setSurfaceVoteTimestamp(t *testing.T, app *core.BaseApp, id string, ts time.Time) {
	t.Helper()
	pbTS := toPBDateTime(ts).String()
	_, err := app.DB().NewQuery(
		"UPDATE trail_surface_votes SET created = {:ts}, updated = {:ts} WHERE id = {:id}",
	).Bind(dbx.Params{"ts": pbTS, "id": id}).Execute()
	if err != nil {
		t.Fatalf("update vote timestamps: %v", err)
	}
}

func TestTrailSurfaceVerdict_TemporalDecayAndUpsertSameDay(t *testing.T) {
	now := time.Now().UTC().Truncate(time.Second)
	dryWeather := map[string]any{
		"elevation": 2000.0,
		"current": map[string]any{
			"time":                 now.Format("2006-01-02T15:04"),
			"temperature_2m":       8.0,
			"apparent_temperature": 6.0,
			"weather_code":         1,
			"wind_speed_10m":       10.0,
			"wind_gusts_10m":       20.0,
			"snow_depth":           0.0,
		},
		"hourly": map[string]any{
			"freezing_level_height": []float64{3200.0},
		},
		"daily": map[string]any{
			"time": []string{
				now.AddDate(0, 0, -3).Format("2006-01-02"),
				now.AddDate(0, 0, -2).Format("2006-01-02"),
				now.AddDate(0, 0, -1).Format("2006-01-02"),
				now.Format("2006-01-02"),
			},
			"precipitation_sum": []float64{0.0, 0.0, 0.0, 0.0},
		},
	}

	app, mux, _ := buildRideVerdictTestServer(t, now, dryWeather)
	trail := seedRideVerdictTrail(t, app, "Bucegi Decay Test")

	// Two 68h-old powder votes (each weight ~ exp(-68/36) = 0.151 -> sum ~0.302)
	insertSurfaceVoteAt(t, app, trail.Id, "device:old-1", "powder", 30.0, false, now.Add(-68*time.Hour))
	insertSurfaceVoteAt(t, app, trail.Id, "device:old-2", "powder", 30.0, false, now.Add(-68*time.Hour))
	// One expired 80h-old mud vote (must be excluded from 72h window)
	insertSurfaceVoteAt(t, app, trail.Id, "device:expired-1", "mud", 0.0, false, now.Add(-80*time.Hour))

	tok := strings.Repeat("a", 64)
	deviceHash, err := live.ComputeDeviceHash(tok, "")
	if err != nil {
		t.Fatalf("ComputeDeviceHash: %v", err)
	}
	actorKey := "device:" + deviceHash

	// 1. First vote today: powder (cramponsNeeded=false)
	postBody1 := `{"firmness":"powder","snowDepthCm":10,"cramponsNeeded":false}`
	req1 := httptest.NewRequest(http.MethodPost, "/api/v1/live/trail/"+trail.Id+"/ride-verdict", strings.NewReader(postBody1))
	req1.Header.Set("Content-Type", "application/json")
	req1.Header.Set("X-Device-Token", tok)
	rec1 := httptest.NewRecorder()
	mux.ServeHTTP(rec1, req1)
	if rec1.Code != http.StatusOK {
		t.Fatalf("POST 1 = %d: %s", rec1.Code, rec1.Body.String())
	}

	// 2. Second vote same day from same actor: updates cleanly to icy + cramponsNeeded=true
	postBody2 := `{"firmness":"icy","snowDepthCm":18,"cramponsNeeded":true}`
	req2 := httptest.NewRequest(http.MethodPost, "/api/v1/live/trail/"+trail.Id+"/ride-verdict", strings.NewReader(postBody2))
	req2.Header.Set("Content-Type", "application/json")
	req2.Header.Set("X-Device-Token", tok)
	rec2 := httptest.NewRecorder()
	mux.ServeHTTP(rec2, req2)
	if rec2.Code != http.StatusOK {
		t.Fatalf("POST 2 upsert = %d: %s", rec2.Code, rec2.Body.String())
	}

	// Verify only 1 record exists for (trail_id, actor_key, voted_day)
	votedDay := now.In(bucharestLocation()).Format("2006-01-02")
	countForActor, err := app.CountRecords(
		"trail_surface_votes",
		dbx.NewExp("trail_id = {:tid} AND actor_key = {:ak} AND voted_day = {:vd}", dbx.Params{
			"tid": trail.Id,
			"ak":  actorKey,
			"vd":  votedDay,
		}),
	)
	if err != nil {
		t.Fatalf("CountRecords: %v", err)
	}
	if countForActor != 1 {
		t.Fatalf("expected 1 upserted record for same actor/day, got %d", countForActor)
	}

	// Age the upserted vote to 2h old: exp(-2/36) = 0.946 > 2 * exp(-68/36) = 0.302
	upsertedRec, err := app.FindFirstRecordByFilter(
		"trail_surface_votes",
		"trail_id = {:tid} && actor_key = {:ak} && voted_day = {:vd}",
		dbx.Params{"tid": trail.Id, "ak": actorKey, "vd": votedDay},
	)
	if err != nil || upsertedRec == nil {
		t.Fatalf("expected upserted record: %v", err)
	}
	setSurfaceVoteTimestamp(t, app, upsertedRec.Id, now.Add(-2*time.Hour))

	// GET on public /api/v1/live/... and internal /live/...
	for _, path := range []string{
		"/api/v1/live/trail/" + trail.Id + "/ride-verdict",
		"/live/trail/" + trail.Id + "/ride-verdict",
	} {
		getReq := httptest.NewRequest(http.MethodGet, path, nil)
		if strings.HasPrefix(path, "/live/") {
			getReq.Header.Set("X-Internal-Secret", testLiveSecret)
		}
		getRec := httptest.NewRecorder()
		mux.ServeHTTP(getRec, getReq)
		if getRec.Code != http.StatusOK {
			t.Fatalf("GET %s = %d: %s", path, getRec.Code, getRec.Body.String())
		}

		var verdict struct {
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
		if err := json.Unmarshal(getRec.Body.Bytes(), &verdict); err != nil {
			t.Fatalf("unmarshal verdict: %v", err)
		}
		if verdict.TrailID != trail.Id {
			t.Fatalf("trailId = %q, want %q", verdict.TrailID, trail.Id)
		}
		if verdict.Firmness != "icy" {
			t.Fatalf("expected 2h-old icy vote to outweigh two 68h-old powder votes, got firmness=%q scores=%+v", verdict.Firmness, verdict.FirmnessScores)
		}
		if verdict.RecentVotesCount != 3 {
			t.Fatalf("expected recentVotesCount=3 (excluding 80h vote & no duplicate upsert), got %d", verdict.RecentVotesCount)
		}
		if verdict.IsWeatherEstimated {
			t.Fatalf("expected isWeatherEstimated=false with 3 votes")
		}
		if !verdict.CramponsRecommended {
			t.Fatalf("expected cramponsRecommended=true")
		}
		if verdict.WindHoldRisk {
			t.Fatalf("expected windHoldRisk=false")
		}
		if verdict.FirmnessScores["icy"] <= verdict.FirmnessScores["powder"] {
			t.Fatalf("expected icy score > powder score, got %+v", verdict.FirmnessScores)
		}
		if verdict.UpdatedAt == "" {
			t.Fatalf("expected non-empty updatedAt")
		}
	}
}

func TestTrailSurfaceVerdict_WeatherFusionIcyAndWindHold(t *testing.T) {
	now := time.Now().UTC().Truncate(time.Second)
	icyRainyWeather := map[string]any{
		"elevation": 2000.0,
		"current": map[string]any{
			"time":                 now.Format("2006-01-02T15:04"),
			"temperature_2m":       -2.0,
			"apparent_temperature": -8.0,
			"weather_code":         71,
			"wind_speed_10m":       35.0,
			"wind_gusts_10m":       92.0,
			"snow_depth":           0.12, // 12 cm
		},
		"hourly": map[string]any{
			"wind_speed_800hPa":     []float64{70.0},
			"wind_speed_700hPa":     []float64{90.0},
			"wind_gusts_10m":        []float64{92.0},
			"freezing_level_height": []float64{1800.0}, // <= 2000 + 150 => FreezingOnTrail=true
		},
		"daily": map[string]any{
			"time": []string{
				now.AddDate(0, 0, -3).Format("2006-01-02"),
				now.AddDate(0, 0, -2).Format("2006-01-02"),
				now.AddDate(0, 0, -1).Format("2006-01-02"),
				now.Format("2006-01-02"),
			},
			"precipitation_sum": []float64{2.0, 2.5, 2.0, 0.0}, // Rain3dMm = 6.5 >= 5
		},
	}

	app, mux, _ := buildRideVerdictTestServer(t, now, icyRainyWeather)
	trail := seedRideVerdictTrail(t, app, "Fagaras Weather Fusion")

	getVerdict := func() map[string]any {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/live/trail/"+trail.Id+"/ride-verdict", nil)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("GET = %d: %s", rec.Code, rec.Body.String())
		}
		var out map[string]any
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
			t.Fatalf("unmarshal: %v", err)
		}
		return out
	}

	// 0 community votes -> weather fusion synthesizes icy + cramponsRecommended + windHoldRisk
	v0 := getVerdict()
	if v0["firmness"] != "icy" {
		t.Fatalf("0 votes: expected firmness=icy, got %v", v0["firmness"])
	}
	if v0["cramponsRecommended"] != true {
		t.Fatalf("0 votes: expected cramponsRecommended=true, got %v", v0["cramponsRecommended"])
	}
	if v0["isWeatherEstimated"] != true {
		t.Fatalf("0 votes: expected isWeatherEstimated=true, got %v", v0["isWeatherEstimated"])
	}
	if v0["windHoldRisk"] != true {
		t.Fatalf("0 votes: expected windHoldRisk=true, got %v", v0["windHoldRisk"])
	}
	if v0["snowDepthCm"] != 12.0 {
		t.Fatalf("0 votes: expected snowDepthCm=12, got %v", v0["snowDepthCm"])
	}

	// 1 community vote (< 2): weather freeze-rain rule still synthesizes icy + cramponsRecommended
	insertSurfaceVoteAt(t, app, trail.Id, "device:single-1", "powder", 14.0, false, now.Add(-1*time.Hour))
	v1 := getVerdict()
	if v1["firmness"] != "icy" {
		t.Fatalf("1 vote (<2): expected weather fusion firmness=icy, got %v", v1["firmness"])
	}
	if v1["cramponsRecommended"] != true {
		t.Fatalf("1 vote (<2): expected cramponsRecommended=true, got %v", v1["cramponsRecommended"])
	}
	if v1["isWeatherEstimated"] != true {
		t.Fatalf("1 vote (<2): expected isWeatherEstimated=true, got %v", v1["isWeatherEstimated"])
	}

	// 2nd community vote (>= 2): community consensus wins
	insertSurfaceVoteAt(t, app, trail.Id, "device:single-2", "powder", 16.0, false, now.Add(-1*time.Hour))
	v2 := getVerdict()
	if v2["firmness"] != "powder" {
		t.Fatalf("2 votes: expected community firmness=powder, got %v", v2["firmness"])
	}
	if v2["cramponsRecommended"] != false {
		t.Fatalf("2 votes: expected cramponsRecommended=false, got %v", v2["cramponsRecommended"])
	}
	if v2["isWeatherEstimated"] != false {
		t.Fatalf("2 votes: expected isWeatherEstimated=false, got %v", v2["isWeatherEstimated"])
	}
	if v2["windHoldRisk"] != true {
		t.Fatalf("2 votes: expected windHoldRisk=true, got %v", v2["windHoldRisk"])
	}
}

func TestTrailSurfaceVerdict_ValidationAndRateLimit(t *testing.T) {
	now := time.Now().UTC().Truncate(time.Second)
	app, mux, handler := buildRideVerdictTestServer(t, now, map[string]any{})
	trail := seedRideVerdictTrail(t, app, "Validation Trail")
	tok := strings.Repeat("b", 64)

	// Missing X-Device-Token -> 400
	reqNoTok := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trail/"+trail.Id+"/ride-verdict",
		strings.NewReader(`{"firmness":"packed","cramponsNeeded":false}`),
	)
	reqNoTok.Header.Set("Content-Type", "application/json")
	recNoTok := httptest.NewRecorder()
	mux.ServeHTTP(recNoTok, reqNoTok)
	if recNoTok.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 without token, got %d (%s)", recNoTok.Code, recNoTok.Body.String())
	}

	// Invalid firmness -> 400
	reqBadFirmness := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trail/"+trail.Id+"/ride-verdict",
		strings.NewReader(`{"firmness":"lava","cramponsNeeded":false}`),
	)
	reqBadFirmness.Header.Set("Content-Type", "application/json")
	reqBadFirmness.Header.Set("X-Device-Token", tok)
	recBadFirmness := httptest.NewRecorder()
	mux.ServeHTTP(recBadFirmness, reqBadFirmness)
	if recBadFirmness.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for invalid firmness, got %d (%s)", recBadFirmness.Code, recBadFirmness.Body.String())
	}

	// Negative snowDepthCm -> 400
	reqNegSnow := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trail/"+trail.Id+"/ride-verdict",
		bytes.NewBufferString(`{"firmness":"powder","snowDepthCm":-5,"cramponsNeeded":false}`),
	)
	reqNegSnow.Header.Set("Content-Type", "application/json")
	reqNegSnow.Header.Set("X-Device-Token", tok)
	recNegSnow := httptest.NewRecorder()
	mux.ServeHTTP(recNegSnow, reqNegSnow)
	if recNegSnow.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for negative snowDepthCm, got %d (%s)", recNegSnow.Code, recNegSnow.Body.String())
	}

	// Exhaust Votes rate limiter -> 429
	handler.RateLimiters.Votes = live.NewSlidingWindowLimiter(2, time.Minute)
	for i := 0; i < 2; i++ {
		r := httptest.NewRequest(
			http.MethodPost,
			"/api/v1/live/trail/"+trail.Id+"/ride-verdict",
			strings.NewReader(`{"firmness":"packed","cramponsNeeded":false}`),
		)
		r.Header.Set("Content-Type", "application/json")
		r.Header.Set("X-Device-Token", tok)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != http.StatusOK {
			t.Fatalf("expected 200 on request %d, got %d (%s)", i, w.Code, w.Body.String())
		}
	}
	r3 := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/live/trail/"+trail.Id+"/ride-verdict",
		strings.NewReader(`{"firmness":"packed","cramponsNeeded":false}`),
	)
	r3.Header.Set("Content-Type", "application/json")
	r3.Header.Set("X-Device-Token", tok)
	w3 := httptest.NewRecorder()
	mux.ServeHTTP(w3, r3)
	if w3.Code != http.StatusTooManyRequests {
		t.Fatalf("expected 429 when Votes limiter exhausted, got %d (%s)", w3.Code, w3.Body.String())
	}
}
