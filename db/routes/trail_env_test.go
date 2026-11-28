package routes

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/types"

	"pocketbase/services/env"
	"pocketbase/services/live"
)

func TestPublicAndInternalEnvRoutesAndAncpiWms(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	// Seed an actor, a gorge trail, and an active env_hazard
	actorsCol, _ := app.FindCollectionByNameOrId("activitypub_actors")
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "ro-env")
	actor.Set("preferred_username", "ro-env")
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/actors/ro-env")
	actor.Set("inbox", "https://local.example/actors/ro-env/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatal(err)
	}

	trailsCol, _ := app.FindCollectionByNameOrId("trails")
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Cheile Nerei Test")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("lat", 44.8912)
	trail.Set("lon", 21.7825)
	trail.Set("elevation_gain", 450)
	trail.Set("is_water_gorge", true)
	if err := app.Save(trail); err != nil {
		t.Fatal(err)
	}

	hazardsCol, _ := app.FindCollectionByNameOrId("env_hazards")
	haz := core.NewRecord(hazardsCol)
	detDT, _ := types.ParseDateTime(time.Now().UTC().Add(-1 * time.Hour))
	expDT, _ := types.ParseDateTime(time.Now().UTC().Add(24 * time.Hour))
	haz.Set("external_key", "firms:test:1")
	haz.Set("source", "nasa_firms")
	haz.Set("hazard_type", "wildfire")
	haz.Set("severity", "danger")
	haz.Set("title", "Focar activ test")
	haz.Set("lat", 44.8915)
	haz.Set("lon", 21.7830)
	haz.Set("radius_m", 1000)
	haz.Set("confidence", "high")
	haz.Set("affected_trail_ids", []string{trail.Id})
	haz.Set("detected_at", detDT)
	haz.Set("expires_at", expDT)
	if err := app.Save(haz); err != nil {
		t.Fatal(err)
	}

	// Mock external services (weather/flood/street/ancpi)
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.URL.Path == "/v1/forecast":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"elevation": 1050.0,
				"current": map[string]any{
					"temperature_2m": 12.0, "apparent_temperature": 11.0,
					"weather_code": 1, "wind_speed_10m": 15.0, "wind_gusts_10m": 25.0, "snow_depth": 0.0,
				},
				"hourly": map[string]any{
					"wind_speed_800hPa": []float64{30.0}, "wind_speed_700hPa": []float64{40.0},
					"freezing_level_height": []float64{2800.0}, "cape": []float64{100.0},
				},
			})
		case r.URL.Path == "/v1/flood":
			dis := make([]float64, 95)
			maxes := make([]float64, 95)
			for i := 0; i < 95; i++ {
				dis[i] = 2.0
				maxes[i] = 2.2
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"daily": map[string]any{"river_discharge": dis, "river_discharge_max": maxes},
			})
		case r.URL.Path == "/2.0/photo/":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"result": map[string]any{
					"data": []map[string]any{{
						"id": 101, "lat": "44.8912", "lng": "21.7825", "heading": "45",
						"shotDate": "2024-05-01 10:00:00", "imageLthUrl": "https://cdn.example/kv_lth.jpg",
						"imageProcUrl": "https://cdn.example/kv_proc.jpg",
					}},
				},
			})
		case strings.HasPrefix(r.URL.Path, "/wms"):
			w.Header().Set("Content-Type", "image/png")
			_, _ = w.Write([]byte{0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer upstream.Close()

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	handler.EnvService = env.NewEnvironmentService(upstream.Client(), upstream.URL+"/v1/forecast", upstream.URL+"/v1/flood")
	handler.StreetService = env.NewStreetPreviewService(upstream.Client(), upstream.URL+"/2.0/photo/", "", "")
	registerTrailLiveRouterGroups(pbRouter, handler)

	ancpi := NewAncpiProxyHandler(upstream.Client(), upstream.URL+"/wms?BBOX={bbox-epsg-3857}&Z={z}&X={x}&Y={y}")
	se := &core.ServeEvent{App: app, Router: pbRouter}
	registerMapEnvRoutesWithAncpi(se, ancpi)

	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatal(err)
	}

	// 1. Public & internal /trail/{id}/environment
	for _, path := range []string{
		"/api/v1/live/trail/" + trail.Id + "/environment",
		"/live/trail/" + trail.Id + "/environment",
	} {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		if strings.HasPrefix(path, "/live/") {
			req.Header.Set("X-Internal-Secret", testLiveSecret)
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("GET %s = %d: %s", path, rec.Code, rec.Body.String())
		}
		var body struct {
			Weather    *env.MountainWeatherDto `json:"weather"`
			GorgeFlood *env.GorgeFloodDto      `json:"gorgeFlood"`
			Hazards    []env.EnvHazardDto      `json:"hazards"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
			t.Fatal(err)
		}
		if body.Weather == nil || body.GorgeFlood == nil || len(body.Hazards) != 1 {
			t.Fatalf("unexpected environment payload from %s: %+v", path, body)
		}
	}

	// 2. Public & internal /street-preview
	for _, path := range []string{
		"/api/v1/live/street-preview?lat=44.8912&lon=21.7825",
		"/live/street-preview?lat=44.8912&lon=21.7825",
	} {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		if strings.HasPrefix(path, "/live/") {
			req.Header.Set("X-Internal-Secret", testLiveSecret)
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("GET %s = %d: %s", path, rec.Code, rec.Body.String())
		}
		var body struct {
			Photos []env.StreetPhotoDto `json:"photos"`
		}
		_ = json.Unmarshal(rec.Body.Bytes(), &body)
		if len(body.Photos) != 1 || body.Photos[0].Provider != "kartaview" {
			t.Fatalf("unexpected street-preview payload from %s: %+v", path, body)
		}
	}

	// 4. SSE env_hazard_alert broadcast
	sub, unsub := hub.Subscribe(44.8912, 21.7825, true, trail.Id, "dev-sse-1")
	defer unsub()
	hub.BroadcastEnvHazardUpdate(live.GeoTarget{
		TrailID:   trail.Id,
		Lat:       44.8915,
		Lon:       21.7830,
		HasCoords: true,
	}, env.EnvHazardDto{ID: haz.Id, HazardType: "wildfire", Severity: "danger"})
	select {
	case raw := <-sub.Ch:
		if !strings.Contains(string(raw), "event: env_hazard_alert\n") {
			t.Fatalf("expected env_hazard_alert SSE event, got %s", string(raw))
		}
	default:
		t.Fatal("expected SSE subscriber to receive env_hazard_alert")
	}

	// 5. ANCPI WMS proxy + ancpiOrthoAvailable probe
	statusReq := httptest.NewRequest(http.MethodGet, "/api/v1/map/ancpi-wms/status", nil)
	statusRec := httptest.NewRecorder()
	mux.ServeHTTP(statusRec, statusReq)
	if statusRec.Code != http.StatusOK {
		t.Fatalf("GET ancpi-wms/status = %d: %s", statusRec.Code, statusRec.Body.String())
	}
	var stBody map[string]bool
	_ = json.Unmarshal(statusRec.Body.Bytes(), &stBody)
	if !stBody["ancpiOrthoAvailable"] {
		t.Fatalf("expected ancpiOrthoAvailable=true, got %v", stBody)
	}

	wmsReq := httptest.NewRequest(http.MethodGet, "/api/v1/map/ancpi-wms?z=12&x=2338&y=1471", nil)
	wmsRec := httptest.NewRecorder()
	mux.ServeHTTP(wmsRec, wmsReq)
	if wmsRec.Code != http.StatusOK || wmsRec.Header().Get("Content-Type") != "image/png" {
		t.Fatalf("GET ancpi-wms tile = %d ct=%q", wmsRec.Code, wmsRec.Header().Get("Content-Type"))
	}

	// Invalid coords rejected
	badWms := httptest.NewRequest(http.MethodGet, "/api/v1/map/ancpi-wms?z=99&x=0&y=0", nil)
	badRec := httptest.NewRecorder()
	mux.ServeHTTP(badRec, badWms)
	if badRec.Code != http.StatusBadRequest {
		t.Fatalf("invalid z=99 status = %d, want 400", badRec.Code)
	}
}

func TestTrailEnvironmentArriveAtAndSummitCoords(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	actorsCol, _ := app.FindCollectionByNameOrId("activitypub_actors")
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "summit-env")
	actor.Set("preferred_username", "summit-env")
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/actors/summit-env")
	actor.Set("inbox", "https://local.example/actors/summit-env/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatal(err)
	}

	trailsCol, _ := app.FindCollectionByNameOrId("trails")
	trail := core.NewRecord(trailsCol)
	trail.Set("name", "Bucegi Summit Test")
	trail.Set("author", actor.Id)
	trail.Set("public", true)
	trail.Set("lat", 45.3000)
	trail.Set("lon", 25.4000)
	trail.Set("elevation_gain", 400)
	trail.Set("min_lat", 45.2900)
	trail.Set("max_lat", 45.4500)
	trail.Set("min_lon", 25.3900)
	trail.Set("max_lon", 25.4600)
	if err := app.Save(trail); err != nil {
		t.Fatal(err)
	}

	bucharest, err := time.LoadLocation("Europe/Bucharest")
	if err != nil {
		t.Fatal(err)
	}
	fixedNow := time.Date(2026, 6, 15, 10, 0, 0, 0, bucharest)

	var lastLat, lastLon, lastEle string
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		lastLat = q.Get("latitude")
		lastLon = q.Get("longitude")
		lastEle = q.Get("elevation")

		startDay := time.Date(2026, 6, 12, 0, 0, 0, 0, bucharest)
		dailyTime := make([]string, 10)
		dailyCode := make([]int, 10)
		dailyTMax := make([]float64, 10)
		dailyTMin := make([]float64, 10)
		dailyPrecip := make([]float64, 10)
		dailySunset := make([]string, 10)
		for d := 0; d < 10; d++ {
			day := startDay.AddDate(0, 0, d)
			dailyTime[d] = day.Format("2006-01-02")
			dailyTMax[d] = 16
			dailyTMin[d] = 6
			dailySunset[d] = dailyTime[d] + "T21:05"
		}
		hourlyTime := make([]string, 240)
		hourlyTemp := make([]float64, 240)
		hourlyW800 := make([]float64, 240)
		hourlyW700 := make([]float64, 240)
		hourlyFz := make([]float64, 240)
		hourlyCape := make([]float64, 240)
		hourlyProb := make([]int, 240)
		hourlyCode := make([]int, 240)
		for h := 0; h < 240; h++ {
			ts := startDay.Add(time.Duration(h) * time.Hour)
			hourlyTime[h] = ts.Format("2006-01-02T15:04")
			hourlyTemp[h] = 8.0
			hourlyW800[h] = 35.0
			hourlyW700[h] = 45.0
			hourlyFz[h] = 2800.0
			hourlyProb[h] = 20
			hourlyCode[h] = 3
		}
		_ = json.NewEncoder(w).Encode(map[string]any{
			"elevation": 2500.0,
			"current": map[string]any{
				"time":                 "2026-06-15T10:00",
				"temperature_2m":       9.0,
				"apparent_temperature": 7.0,
				"weather_code":         1,
				"wind_speed_10m":       12.0,
				"wind_gusts_10m":       22.0,
				"snow_depth":           0.0,
			},
			"hourly": map[string]any{
				"time":                      hourlyTime,
				"wind_speed_800hPa":         hourlyW800,
				"wind_speed_700hPa":         hourlyW700,
				"freezing_level_height":     hourlyFz,
				"cape":                      hourlyCape,
				"temperature_2m":            hourlyTemp,
				"precipitation_probability": hourlyProb,
				"weather_code":              hourlyCode,
			},
			"daily": map[string]any{
				"time":               dailyTime,
				"weather_code":       dailyCode,
				"temperature_2m_max": dailyTMax,
				"temperature_2m_min": dailyTMin,
				"precipitation_sum":  dailyPrecip,
				"sunset":             dailySunset,
			},
		})
	}))
	defer upstream.Close()

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	hub := live.NewTrailLiveHub()
	handler := NewTrailLiveHandler(hub)
	handler.Now = func() time.Time { return fixedNow.UTC() }
	handler.EnvService = env.NewEnvironmentService(upstream.Client(), upstream.URL+"/v1/forecast", upstream.URL+"/v1/flood")
	registerTrailLiveRouterGroups(pbRouter, handler)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatal(err)
	}

	// 1. Valid arriveAt (+3h) and summit coords/elevation override trail start coords
	arriveValid := fixedNow.Add(3 * time.Hour).Format(time.RFC3339)
	req1 := httptest.NewRequest(
		http.MethodGet,
		"/api/v1/live/trail/"+trail.Id+"/environment?arriveAt="+url.QueryEscape(arriveValid)+"&topEle=2505&topLat=45.4458&topLon=25.4563",
		nil,
	)
	rec1 := httptest.NewRecorder()
	mux.ServeHTTP(rec1, req1)
	if rec1.Code != http.StatusOK {
		t.Fatalf("status=%d body=%s", rec1.Code, rec1.Body.String())
	}
	if lastLat != "45.4458" || lastLon != "25.4563" || lastEle != "2500" {
		t.Fatalf("expected summit coords/ele (45.4458, 25.4563, 2500), got (%s, %s, %s)", lastLat, lastLon, lastEle)
	}
	var resp1 struct {
		Weather *env.MountainWeatherDto `json:"weather"`
	}
	if err := json.Unmarshal(rec1.Body.Bytes(), &resp1); err != nil {
		t.Fatal(err)
	}
	if resp1.Weather == nil || resp1.Weather.AtArrival == nil || resp1.Weather.AtArrival.Time != "2026-06-15T13:00:00+03:00" {
		t.Fatalf("expected AtArrival at 13:00+03:00, got %+v", resp1.Weather)
	}

	// 2. Out-of-range arriveAt (+8d, -3h, malformed) are ignored cleanly
	for _, rawArrive := range []string{
		fixedNow.Add(8 * 24 * time.Hour).Format(time.RFC3339),
		fixedNow.Add(-3 * time.Hour).Format(time.RFC3339),
		"not-a-timestamp",
	} {
		req := httptest.NewRequest(
			http.MethodGet,
			"/api/v1/live/trail/"+trail.Id+"/environment?arriveAt="+url.QueryEscape(rawArrive),
			nil,
		)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("arriveAt=%q status=%d", rawArrive, rec.Code)
		}
		var body struct {
			Weather *env.MountainWeatherDto `json:"weather"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
			t.Fatal(err)
		}
		if body.Weather == nil || body.Weather.AtArrival != nil {
			t.Fatalf("expected AtArrival=nil for ignored arriveAt=%q, got %+v", rawArrive, body.Weather)
		}
	}

	// 3. arriveAt within -2h (-1h) is accepted; incomplete topLat without topLon falls back to trail start coords
	arriveRecent := fixedNow.Add(-1 * time.Hour).Format(time.RFC3339)
	req3 := httptest.NewRequest(
		http.MethodGet,
		"/api/v1/live/trail/"+trail.Id+"/environment?arriveAt="+url.QueryEscape(arriveRecent)+"&topLat=45.4458",
		nil,
	)
	rec3 := httptest.NewRecorder()
	mux.ServeHTTP(rec3, req3)
	if rec3.Code != http.StatusOK {
		t.Fatalf("status=%d", rec3.Code)
	}
	if lastLat != "45.3000" || lastLon != "25.4000" {
		t.Fatalf("expected fallback to trail start coords (45.3000, 25.4000), got (%s, %s)", lastLat, lastLon)
	}
	var resp3 struct {
		Weather *env.MountainWeatherDto `json:"weather"`
	}
	_ = json.Unmarshal(rec3.Body.Bytes(), &resp3)
	if resp3.Weather == nil || resp3.Weather.AtArrival == nil || resp3.Weather.AtArrival.Time != "2026-06-15T09:00:00+03:00" {
		t.Fatalf("expected AtArrival at 09:00+03:00 for -1h arriveAt, got %+v", resp3.Weather)
	}

	// 4. Summit point far outside the trail bbox (arbitrary coordinates) is ignored.
	req4 := httptest.NewRequest(
		http.MethodGet,
		"/api/v1/live/trail/"+trail.Id+"/environment?topLat=10.1234&topLon=20.5678&topEle=1500",
		nil,
	)
	rec4 := httptest.NewRecorder()
	mux.ServeHTTP(rec4, req4)
	if rec4.Code != http.StatusOK {
		t.Fatalf("status=%d", rec4.Code)
	}
	if lastLat != "45.3000" || lastLon != "25.4000" {
		t.Fatalf("far summit coords must be ignored, upstream saw (%s, %s)", lastLat, lastLon)
	}
}

func TestQueryActiveEnvHazardsBboxAndTrailFilter(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	hazardsCol, err := app.FindCollectionByNameOrId("env_hazards")
	if err != nil {
		t.Fatal(err)
	}

	now := time.Date(2026, 6, 15, 12, 0, 0, 0, time.UTC)
	trailID := "trail-bucegi"
	trailLat, trailLon := 45.4000, 25.4500

	saveHazard := func(extKey string, lat, lon float64, affected []string, detectedAt, expiresAt time.Time) *core.Record {
		t.Helper()
		rec := core.NewRecord(hazardsCol)
		rec.Set("external_key", extKey)
		rec.Set("source", "nasa_firms")
		rec.Set("hazard_type", "wildfire")
		rec.Set("severity", "warning")
		rec.Set("title", extKey)
		rec.Set("lat", lat)
		rec.Set("lon", lon)
		rec.Set("radius_m", 1000)
		rec.Set("confidence", "nominal")
		if affected != nil {
			rec.Set("affected_trail_ids", affected)
		}
		detDT, err := types.ParseDateTime(detectedAt)
		if err != nil {
			t.Fatal(err)
		}
		rec.Set("detected_at", detDT)
		if !expiresAt.IsZero() {
			expDT, err := types.ParseDateTime(expiresAt)
			if err != nil {
				t.Fatal(err)
			}
			rec.Set("expires_at", expDT)
		}
		if err := app.Save(rec); err != nil {
			t.Fatal(err)
		}
		return rec
	}

	// 1. Seed 250 active far-away hazards with newer detected_at timestamps
	// so any global LIMIT 200 without spatial/trail SQL filtering drops older matches.
	for i := 0; i < 250; i++ {
		saveHazard(
			fmt.Sprintf("firms:far:%03d", i),
			47.5000+float64(i)*0.001,
			27.5000,
			[]string{"trail-bucegi-other"},
			now.Add(-time.Duration(i+1)*time.Minute),
			now.Add(24*time.Hour),
		)
	}

	// 2. Active hazard within default 5000m radius (~1.1km north) with an older detected_at.
	nearRec := saveHazard(
		"firms:near:1",
		trailLat+0.01,
		trailLon,
		nil,
		now.Add(-12*time.Hour),
		now.Add(24*time.Hour),
	)

	// 3. Active hazard far outside radius (e.g. >100km away), but explicitly linked via affected_trail_ids, also older.
	linkedFarRec := saveHazard(
		"firms:linked-far:1",
		46.8000,
		23.6000,
		[]string{"other-trail", trailID},
		now.Add(-13*time.Hour),
		now.Add(24*time.Hour),
	)

	// 4. Bbox corner hazard: inside the lat/lon bounding box for 5000m (dLat~0.0449, dLon~0.0639)
	// but outside the 5000m Haversine circle (~5.9km away). Must be excluded by exact Haversine check.
	saveHazard(
		"firms:corner-outside:1",
		trailLat+0.038,
		trailLon+0.052,
		nil,
		now.Add(-10*time.Minute),
		now.Add(24*time.Hour),
	)

	// 5. Expired near hazard must not be returned.
	saveHazard(
		"firms:expired-near:1",
		trailLat+0.005,
		trailLon,
		[]string{trailID},
		now.Add(-20*time.Hour),
		now.Add(-1*time.Minute),
	)

	// With hasCoords=true and radiusM=0 (defaults to 5000m):
	// should return nearRec and linkedFarRec, and NOT drop them behind the 250 newer far hazards.
	got := QueryActiveEnvHazards(app, trailID, trailLat, trailLon, true, 0, now)
	gotKeys := make(map[string]bool, len(got))
	for _, h := range got {
		gotKeys[h.ID] = true
	}
	if !gotKeys[nearRec.Id] {
		t.Fatalf("expected near hazard %s to be returned despite 250 newer far hazards; got %d hazards", nearRec.Id, len(got))
	}
	if !gotKeys[linkedFarRec.Id] {
		t.Fatalf("expected trail-linked far hazard %s to be returned when hasCoords=true; got %d hazards", linkedFarRec.Id, len(got))
	}
	if len(got) != 2 {
		t.Fatalf("expected exactly 2 matching hazards (near + trail-linked), got %d: %+v", len(got), got)
	}

	// With hasCoords=true and trailID="" (spatial-only query): should return only nearRec.
	gotSpatialOnly := QueryActiveEnvHazards(app, "", trailLat, trailLon, true, 5000, now)
	if len(gotSpatialOnly) != 1 || gotSpatialOnly[0].ID != nearRec.Id {
		t.Fatalf("expected only near hazard %s for spatial-only query, got %+v", nearRec.Id, gotSpatialOnly)
	}

	// With hasCoords=false and trailID set (as called by TrailEnvironment): should still find linkedFarRec.
	gotTrailOnly := QueryActiveEnvHazards(app, trailID, 0, 0, false, 0, now)
	if len(gotTrailOnly) != 1 || gotTrailOnly[0].ID != linkedFarRec.Id {
		t.Fatalf("expected only trail-linked hazard %s when hasCoords=false, got %+v", linkedFarRec.Id, gotTrailOnly)
	}
}

func TestStreetPreviewPrependsPrecomputedMapillaryAndDedupes(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)
	t.Setenv("MAPILLARY_TOKEN", "")
	t.Setenv("MAPILLARY_ACCESS_TOKEN", "")
	t.Setenv("MAPILLARY_CLIENT_TOKEN", "")

	actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors")
	if err != nil {
		t.Fatal(err)
	}
	actor := core.NewRecord(actorsCol)
	actor.Set("username", "mly-street")
	actor.Set("preferred_username", "mly-street")
	actor.Set("domain", "local.example")
	actor.Set("is_local", true)
	actor.Set("iri", "https://local.example/actors/mly-street")
	actor.Set("inbox", "https://local.example/actors/mly-street/inbox")
	actor.Set("public_key", "pem")
	if err := app.Save(actor); err != nil {
		t.Fatal(err)
	}

	trailsCol, err := app.FindCollectionByNameOrId("trails")
	if err != nil {
		t.Fatal(err)
	}
	trailWithMly := core.NewRecord(trailsCol)
	trailWithMly.Set("name", "Precomputed Mapillary Trail")
	trailWithMly.Set("author", actor.Id)
	trailWithMly.Set("public", true)
	trailWithMly.Set("lat", 45.4000)
	trailWithMly.Set("lon", 25.5000)
	trailWithMly.Set("mapillary_start", map[string]any{
		"image_id":         "987654321",
		"lat":              45.4001,
		"lon":              25.5001,
		"captured_at":      "2025-07-12",
		"is_pano":          true,
		"creator_username": "precomp_creator",
	})
	if err := app.SaveNoValidate(trailWithMly); err != nil {
		t.Fatal(err)
	}

	trailNoMly := core.NewRecord(trailsCol)
	trailNoMly.Set("name", "Plain Trail")
	trailNoMly.Set("author", actor.Id)
	trailNoMly.Set("public", true)
	trailNoMly.Set("lat", 44.8912)
	trailNoMly.Set("lon", 21.7825)
	if err := app.SaveNoValidate(trailNoMly); err != nil {
		t.Fatal(err)
	}

	fixedNow := time.Date(2026, 11, 26, 12, 0, 0, 0, time.UTC)
	recentMs := fixedNow.AddDate(-1, 0, 0).UnixMilli()

	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/987654321":
			if r.Header.Get("Authorization") != "OAuth MLY|street-test" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"id":             "987654321",
				"thumb_1024_url": "https://scontent.mapillary.com/precomp_987654321.jpg",
				"compass_angle":  88.0,
				"captured_at":    recentMs,
				"is_pano":        true,
				"creator":        map[string]any{"username": "precomp_creator"},
			})
		case "/images":
			if strings.Contains(r.URL.Query().Get("bbox"), "45.39") || strings.Contains(r.URL.Query().Get("bbox"), "45.40") {
				_ = json.NewEncoder(w).Encode(map[string]any{
					"data": []map[string]any{
						{
							"id":             "other-222",
							"compass_angle":  10.0,
							"captured_at":    recentMs,
							"is_pano":        false,
							"quality_score":  0.8,
							"creator":        map[string]any{"username": "nearby_user"},
							"thumb_1024_url": "https://scontent.mapillary.com/other_222.jpg",
							"geometry":       map[string]any{"coordinates": []float64{25.50002, 45.40002}},
						},
						{
							"id":             "987654321",
							"compass_angle":  88.0,
							"captured_at":    recentMs,
							"is_pano":        true,
							"quality_score":  0.9,
							"creator":        map[string]any{"username": "precomp_creator"},
							"thumb_1024_url": "https://scontent.mapillary.com/precomp_987654321.jpg",
							"geometry":       map[string]any{"coordinates": []float64{25.5001, 45.4001}},
						},
					},
				})
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{"data": []any{}})
		case "/2.0/photo/":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"result": map[string]any{
					"data": []map[string]any{{
						"id":           505,
						"lat":          "44.8912",
						"lng":          "21.7825",
						"heading":      "45",
						"shotDate":     "2024-05-01 10:00:00",
						"imageLthUrl":  "https://cdn.example/kv_505_lth.jpg",
						"imageProcUrl": "https://cdn.example/kv_505_proc.jpg",
					}},
				},
			})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer upstream.Close()

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatal(err)
	}
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	streetSvc := env.NewStreetPreviewService(upstream.Client(), upstream.URL+"/2.0/photo/", upstream.URL+"/images", "MLY|street-test")
	streetSvc.Now = func() time.Time { return fixedNow }
	handler.StreetService = streetSvc
	registerTrailLiveRouterGroups(pbRouter, handler)
	mux, err := pbRouter.BuildMux()
	if err != nil {
		t.Fatal(err)
	}

	fetchPhotos := func(path string) []env.StreetPhotoDto {
		t.Helper()
		req := httptest.NewRequest(http.MethodGet, path, nil)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("GET %s = %d: %s", path, rec.Code, rec.Body.String())
		}
		var body struct {
			Photos []env.StreetPhotoDto `json:"photos"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
			t.Fatalf("decode %s: %v", path, err)
		}
		return body.Photos
	}

	// 1. trail_id with mapillary_start prepends resolved photo ahead of nearby KartaView photos.
	withTrail := fetchPhotos("/api/v1/live/street-preview?lat=44.8912&lon=21.7825&trail_id=" + url.QueryEscape(trailWithMly.Id))
	if len(withTrail) != 2 {
		t.Fatalf("expected 2 photos (precomputed + kv-505), got %d: %+v", len(withTrail), withTrail)
	}
	if withTrail[0].ID != "mly-987654321" ||
		withTrail[0].Provider != "mapillary" ||
		withTrail[0].ThumbUrl != "https://scontent.mapillary.com/precomp_987654321.jpg" ||
		withTrail[0].Creator != "precomp_creator" ||
		withTrail[1].ID != "kv-505" {
		t.Fatalf("unexpected prepended street-preview order: %+v", withTrail)
	}

	// 2. Identical lat/lon WITHOUT trail_id returns only nearby photos (cached slice not mutated).
	latLonOnly := fetchPhotos("/api/v1/live/street-preview?lat=44.8912&lon=21.7825")
	if len(latLonOnly) != 1 || latLonOnly[0].ID != "kv-505" {
		t.Fatalf("expected lat/lon-only behavior unchanged [kv-505], got %+v", latLonOnly)
	}

	// 3. When FetchNearby already includes the same Mapillary ID, prepending deduplicates by ID.
	deduped := fetchPhotos("/api/v1/live/street-preview?lat=45.4000&lon=25.5000&trail_id=" + url.QueryEscape(trailWithMly.Id))
	if len(deduped) != 2 || deduped[0].ID != "mly-987654321" || deduped[1].ID != "mly-other-222" {
		t.Fatalf("expected precomputed prepended and deduplicated [mly-987654321, mly-other-222], got %+v", deduped)
	}

	// 4. Missing trail_id or trail without mapillary_start falls back to nearby photos cleanly.
	for _, tid := range []string{"nonexistent-trail-id", trailNoMly.Id} {
		fallback := fetchPhotos("/api/v1/live/street-preview?lat=44.8912&lon=21.7825&trail_id=" + url.QueryEscape(tid))
		if len(fallback) != 1 || fallback[0].ID != "kv-505" {
			t.Fatalf("trail_id=%q: expected fallback [kv-505], got %+v", tid, fallback)
		}
	}

	// 5. When no Mapillary token is configured, metadata-only DTO (empty ThumbUrl) is NOT prepended.
	noTokSvc := env.NewStreetPreviewService(upstream.Client(), upstream.URL+"/2.0/photo/", upstream.URL+"/images", "")
	noTokSvc.Now = func() time.Time { return fixedNow }
	handler.StreetService = noTokSvc
	noTokPhotos := fetchPhotos("/api/v1/live/street-preview?lat=44.8912&lon=21.7825&trail_id=" + url.QueryEscape(trailWithMly.Id))
	if len(noTokPhotos) != 1 || noTokPhotos[0].ID != "kv-505" {
		t.Fatalf("expected empty-ThumbUrl precomputed photo not prepended, got %+v", noTokPhotos)
	}
}
